#Requires -Version 7.2
<#
.SYNOPSIS
Build a portable ZIP and a per-user installer from the Release net48 build.
.DESCRIPTION
Needs PowerShell 7 and Inno Setup 6.7 or later. -TestInstall runs both
installer languages on a disposable GitHub-hosted Windows runner only.
Use -VerifyOnly with -TestInstall to check existing artifacts on a second
architecture without building a different copy of the installer.
#>
[CmdletBinding()]
param(
    [switch]$TestInstall,
    [switch]$VerifyOnly,
    [string]$Compiler
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Find-GuardCompiler {
    param([string]$Requested)
    if ($Requested) {
        $file = Get-Item -LiteralPath $Requested
        if ($file.Name -ne 'ISCC.exe') { throw 'Specify a path to ISCC.exe.' }
        return $file.FullName
    }
    foreach ($folder in @([Environment]::GetFolderPath('ProgramFilesX86'),
                          $env:ProgramFiles, "$env:LOCALAPPDATA\Programs")) {
        if (!$folder) { continue }
        $path = Join-Path $folder 'Inno Setup 6\ISCC.exe'
        if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    }
    $command = Get-Command ISCC.exe -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($command) { return $command.Source }
    throw 'Install Inno Setup 6.7+ or pass -Compiler with the full path to ISCC.exe.'
}

function Test-GuardExecutable {
    param([string]$Exe, [string]$Version)
    $assembly = [System.Reflection.AssemblyName]::GetAssemblyName($Exe)
    if ($assembly.Name -cne 'SkydiveWeChatGuard' -or $assembly.Version.ToString(3) -ne $Version) {
        throw 'The Release executable name or version does not match the project.'
    }
    $stream = [System.IO.File]::OpenRead($Exe)
    try {
        $reader = [System.Reflection.PortableExecutable.PEReader]::new($stream)
        try {
            $headers = $reader.PEHeaders
            $flags = $headers.CorHeader.Flags
            if ($headers.PEHeader.Subsystem -ne 'WindowsGui' -or
                $headers.CoffHeader.Machine -ne 'I386' -or
                !$flags.HasFlag([System.Reflection.PortableExecutable.CorFlags]::ILOnly) -or
                $flags.HasFlag([System.Reflection.PortableExecutable.CorFlags]::Requires32Bit) -or
                $flags.HasFlag([System.Reflection.PortableExecutable.CorFlags]::Prefers32Bit)) {
                throw 'Expected an AnyCPU GUI executable with Prefer32Bit disabled.'
            }
        } finally { $reader.Dispose() }
    } finally { $stream.Dispose() }
}

function Test-GuardArchive {
    param([string]$Zip, [hashtable]$Expected)
    $archive = [System.IO.Compression.ZipFile]::OpenRead($Zip)
    try {
        $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($entry in $archive.Entries) {
            if (!$entry.FullName.StartsWith('SkydiveWeChatGuard/', [StringComparison]::Ordinal)) {
                throw 'Unexpected ZIP root.'
            }
            $name = $entry.FullName.Substring('SkydiveWeChatGuard/'.Length)
            if ($name -cnotin $Expected.Keys -or !$seen.Add($name)) {
                throw "Unexpected or repeated ZIP file $name."
            }
            $stream = $entry.Open()
            try {
                $hash = (Get-FileHash -Algorithm SHA256 -InputStream $stream).Hash
                if ($hash -ne $Expected[$name]) { throw "ZIP mismatch for $name." }
            } finally { $stream.Dispose() }
        }
        if ($seen.Count -ne $Expected.Count) { throw 'Missing ZIP files.' }
    } finally { $archive.Dispose() }
    Write-Host "Verified $($Expected.Count) allowlisted ZIP files against the original build and documentation."
}

function Invoke-GuardSetup {
    param([string]$File, [string]$Arguments)
    $result = Start-Process -FilePath $File -ArgumentList $Arguments -PassThru -Wait
    if ($result.ExitCode -ne 0) { throw "Setup or uninstall failed with exit code $($result.ExitCode)." }
}

function Test-GuardInstall {
    param([string]$Installer, [string]$Work, [hashtable]$Expected,
          [string]$Language, [string]$DisplayName, [bool]$DesktopIcon)
    $menu = Join-Path ([Environment]::GetFolderPath('Programs')) "$DisplayName.lnk"
    $desktop = Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) "$DisplayName.lnk"
    $login = Join-Path ([Environment]::GetFolderPath('Startup')) 'Skydive Guard for WeChat.lnk'
    $registration = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\SkydiveWeChatGuard.Desktop_is1'
    $target = Join-Path $Work "Test $Language\安装"
    foreach ($path in @($registration, $menu, $desktop, $login, $target)) {
        if (Test-Path -LiteralPath $path) { throw 'Install checks require a fresh hosted runner.' }
    }

    $uninstaller = Join-Path $target 'unins000.exe'
    $quiet = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'
    $options = "$quiet /SP- /LANG=$Language /DIR=""$target"""
    if ($DesktopIcon) { $options += ' /TASKS=desktopicon' }
    try {
        Invoke-GuardSetup $Installer $options
        if (!(Test-Path -LiteralPath $uninstaller -PathType Leaf)) { throw 'Missing uninstaller.' }
        foreach ($name in $Expected.Keys) {
            $file = Join-Path $target $name
            if ((Get-FileHash -Algorithm SHA256 -LiteralPath $file).Hash -ne $Expected[$name]) {
                throw "Installed file does not match the ZIP for $name."
            }
        }
        if (!(Test-Path -LiteralPath $menu) -or (Test-Path -LiteralPath $desktop) -ne $DesktopIcon -or
            (Test-Path -LiteralPath $login)) { throw "Unexpected shortcuts for $Language." }
        # Shell.Application reads the Unicode shell link, including paths outside
        # the current ANSI code page.
        $shell = New-Object -ComObject Shell.Application
        $links = @($menu)
        if ($DesktopIcon) { $links += $desktop }
        foreach ($link in $links) {
            $entry = $shell.NameSpace((Split-Path -Parent $link)).ParseName((Split-Path -Leaf $link))
            $item = $entry.GetLink
            $expectedPath = Join-Path $target 'SkydiveWeChatGuard.exe'
            if ($item.Path -ne $expectedPath -or $item.Arguments) {
                throw "Link $link points to [$($item.Path)] with [$($item.Arguments)]. Expected [$expectedPath]."
            }
        }
        $tester = Join-Path $root 'Tests\bin\Guard.WindowsTests\Release\net48\Guard.WindowsTests.exe'
        & $tester --verify-installed (Join-Path $target 'SkydiveWeChatGuard.exe')
        if ($LASTEXITCODE -ne 0) { throw "Launch test failed for $Language." }
        $portableOwner = $Language -eq 'zhCN'
        $owner = if ($portableOwner) { Join-Path $Work 'Portable 免安装\SkydiveWeChatGuard' } else { $target }
        $loginExe = Join-Path $owner 'SkydiveWeChatGuard.exe'
        & $tester --prepare-login-test $loginExe
        if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $login)) { throw 'Missing test login shortcut.' }
    } finally {
        if (Test-Path -LiteralPath $uninstaller -PathType Leaf) { Invoke-GuardSetup $uninstaller $quiet }
    }
    if ($portableOwner) {
        & $tester --finish-login-test $loginExe
        if ($LASTEXITCODE -ne 0) { throw "Uninstall changed the portable copy's login shortcut." }
        Write-Host 'Verified uninstall preserved a separate portable login item.'
    } elseif (Test-Path -LiteralPath $login) { throw 'Uninstall left its own login shortcut.' }
    else { Write-Host 'Verified uninstall cleaned up its own login item.' }
    foreach ($path in @($registration, $menu, $desktop, $login) + @($Expected.Keys | ForEach-Object {
        Join-Path $target $_
    })) {
        if (Test-Path -LiteralPath $path) { throw 'Uninstall left an application file, shortcut or registration.' }
    }
    Write-Host "Verified silent install, file contents, shortcut choices and uninstall for $Language."
}

if (!$IsWindows) { throw 'Package.ps1 requires Windows.' }
if ($TestInstall -and ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted')) {
    throw 'Install tests only run on a disposable GitHub-hosted runner.'
}
if ($VerifyOnly -and !$TestInstall) { throw 'Verification requires -TestInstall on a hosted runner.' }
if (!$VerifyOnly) { $iscc = Find-GuardCompiler $Compiler }
$root = Split-Path -Parent $PSScriptRoot
$bin = Join-Path $root 'Desktop/bin/Release/net48'
$out = Join-Path $root 'out'
$project = [xml](Get-Content -LiteralPath (Join-Path $root 'Directory.Build.props') -Raw)
$version = [string]$project.Project.PropertyGroup.Version
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw 'Expected a three-part release version.' }

$tempRoot = if ($TestInstall) { $env:RUNNER_TEMP } else { [System.IO.Path]::GetTempPath() }
$work = Join-Path $tempRoot ("Guard-" + [guid]::NewGuid().ToString('N'))
$payload = Join-Path $work 'SkydiveWeChatGuard'
$zip = Join-Path $work 'SkydiveWeChatGuard-Windows.zip'
$installer = Join-Path $work 'SkydiveWeChatGuard-Windows-Setup.exe'
$binaries = @('SkydiveWeChatGuard.exe', 'SkydiveWeChatGuard.exe.config', 'Guard.Core.dll', 'Tomlyn.dll')
$documents = @('README.md', 'README.en.md', 'BOUNDARIES.md', 'Tomlyn-LICENSE.txt',
               'Examples/packaged.toml', 'Examples/signed-desktop.toml', 'Examples/strict.toml')
$files = @{}
$null = New-Item -Path $work -ItemType Directory
try {
    $null = New-Item -Path (Join-Path $payload 'Examples') -ItemType Directory -Force
    foreach ($name in $binaries + $documents) {
        $source = if ($name -in $binaries) { Join-Path $bin $name } else { Join-Path $root $name }
        $item = Get-Item -LiteralPath $source
        if (!$item.Length -or $item.Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint)) {
            throw "Expected a regular, nonempty file for $name."
        }
        $files[$name] = (Get-FileHash -Algorithm SHA256 -LiteralPath $source).Hash
        Copy-Item -LiteralPath $source -Destination (Join-Path $payload $name)
    }
    Test-GuardExecutable (Join-Path $payload 'SkydiveWeChatGuard.exe') $version
    if ($VerifyOnly) {
        $zip = Join-Path $out 'SkydiveWeChatGuard-Windows.zip'
        $installer = Join-Path $out 'SkydiveWeChatGuard-Windows-Setup.exe'
    } else {
        [System.IO.Compression.ZipFile]::CreateFromDirectory(
            $payload, $zip, [System.IO.Compression.CompressionLevel]::Optimal, $true)
    }
    Test-GuardArchive $zip $files

    if (!$VerifyOnly) {
        & $iscc '/Qp' "/DGuardPayload=$payload" "/DGuardVersion=$version" "/O$work" (Join-Path $PSScriptRoot 'Setup.iss')
        if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $installer)) {
            throw "Inno Setup compilation failed with exit code $LASTEXITCODE."
        }
    }
    if ($TestInstall) {
        $destDir = Join-Path $work 'Portable 免安装'
        [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $destDir)
        $tester = Join-Path $root 'Tests\bin\Guard.WindowsTests\Release\net48\Guard.WindowsTests.exe'
        & $tester --verify-installed (Join-Path $destDir 'SkydiveWeChatGuard\SkydiveWeChatGuard.exe')
        if ($LASTEXITCODE -ne 0) { throw 'Launch test failed for portable ZIP.' }
        Write-Host 'Verified launch after extracting the portable ZIP.'
        Test-GuardInstall $installer $work $files 'english' 'Skydive Guard for WeChat' $false
        Test-GuardInstall $installer $work $files 'zhCN' 'Skydive 微信守护' $true
    }
    $null = New-Item -ItemType Directory -Path $out -Force
    foreach ($artifact in @($zip, $installer)) {
        $dest = Join-Path $out (Split-Path -Leaf $artifact)
        if (!$VerifyOnly) { Copy-Item -LiteralPath $artifact -Destination $dest -Force }
        Write-Host "$(Split-Path -Leaf $dest) SHA256 $((Get-FileHash -Algorithm SHA256 -LiteralPath $dest).Hash)"
    }
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force
}
