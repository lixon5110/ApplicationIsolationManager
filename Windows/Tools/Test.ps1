#Requires -Version 7.2
[CmdletBinding()]
param([switch]$Hosted)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Set-StrictMode -Version Latest
Push-Location (Resolve-Path (Join-Path $PSScriptRoot '../..'))
try {
    if (!$IsWindows) { throw 'The WPF checks require Windows.' }
    if ($Hosted -and ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted')) {
        throw 'Use -Hosted only on disposable GitHub runners.'
    }
    Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber,OSArchitecture
    Write-Host "OS architecture $([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture)"
    Push-Location Windows
    try {
        # Resolve Windows/global.json even if the runner also includes newer SDKs.
        $sdk = dotnet --version
        if ($sdk -notlike '10.0.*') { throw "Expected .NET 10 SDK, got $sdk" }
        Write-Host ".NET SDK $sdk"
        foreach ($project in 'Guard.CoreTests', 'Guard.WindowsTests') {
            $path = "Tests/$project.csproj"
            dotnet restore $path --locked-mode
            dotnet build $path --configuration Release --no-restore
        }
    } finally { Pop-Location }
    & ./Windows/Tests/bin/Guard.CoreTests/Release/net48/Guard.CoreTests.exe
    if ($Hosted) {
        # Only the test renderer sees this font. No system installation, no app dependency.
        $folder = Join-Path $env:RUNNER_TEMP 'GuardTestFont'
        New-Item -ItemType Directory -Path $folder -Force | Out-Null
        $font = Join-Path $folder 'NotoSansCJKsc-Regular.otf'
        $source = 'https://raw.githubusercontent.com/notofonts/noto-cjk/f8d157532fbfaeda587e826d4cd5b21a49186f7c/Sans/OTF/SimplifiedChinese/NotoSansCJKsc-Regular.otf'
        Invoke-WebRequest -Uri $source -OutFile $font -MaximumRetryCount 2 -TimeoutSec 60
        if ((Get-FileHash $font).Hash -ne '2c76254f6fc379fddfce0a7e84fb5385bb135d3e399294f6eeb6680d0365b74b') {
            throw 'Unexpected fixture font digest.'
        }
        $env:GUARD_FIXTURE_FONT = $folder
    }
    & ./Windows/Tests/bin/Guard.WindowsTests/Release/net48/Guard.WindowsTests.exe
} finally {
    Pop-Location
}
