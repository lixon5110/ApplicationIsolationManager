using System;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using Microsoft.Win32.SafeHandles;

namespace Guard;

/// <summary>
/// Validate a local executable with the Windows Authenticode policy provider.
/// No executable is launched, and no certificate is added to the trust store.
/// </summary>
internal static class Signatures
{
    // Hold a read-only handle without sharing writes or deletion during the check.
    // Exclude mapped network drives, device paths, link targets and cloud placeholders.
    internal static FileStream? Open(string path)
    {
        if (!Names.IsLocalPath(path) || !path.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) ||
            new DriveInfo(path.Substring(0, 3)).DriveType is not (DriveType.Fixed or DriveType.Removable))
            return null;
        for (int i = 3; i <= path.Length; i++)
        {
            if (i < path.Length && path[i] != '\\') continue;
            var attributes = File.GetAttributes(path.Substring(0, i));
            if ((attributes & (FileAttributes.ReparsePoint | FileAttributes.Offline | FileAttributes.Device)) != 0)
                return null;
        }
        return new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 65536, FileOptions.SequentialScan);
    }

    internal static bool IsCurrent(FileStream file, long startedUtcTicks)
    {
        // Reject an executable that appears to have been replaced or updated
        // after this process started. A remembered path alone is insufficient.
        var name = new char[32768];
        uint length = GetFinalPathNameByHandleW(file.SafeFileHandle, name, name.Length, 0);
        if (length == 0 || length >= name.Length ||
            !string.Equals(new string(name, 0, (int)length), @"\\?\" + file.Name, StringComparison.OrdinalIgnoreCase))
            return false;
        long created = File.GetCreationTimeUtc(file.Name).Ticks;
        long modified = File.GetLastWriteTimeUtc(file.Name).Ticks;
        // File.Get*TimeUtc can return the FILETIME epoch for a missing path.
        long epoch = DateTime.FromFileTimeUtc(0).Ticks;
        return created > epoch && modified > epoch && created <= startedUtcTicks && modified <= startedUtcTicks;
    }

    internal static VerifiedFile? Read(FileStream file)
    {
        if (!IsCurrent(file, DateTime.MaxValue.Ticks) || file.Length == 0) return null;
        var publisher = TrustedSubject(file);
        if (string.IsNullOrEmpty(publisher) || !VersionFields(file.Name, out var product, out var original))
            return null;
        file.Position = 0;
        using var sha = SHA256.Create();
        string digest = BitConverter.ToString(sha.ComputeHash(file)).Replace("-", "");
        var identity = new VerifiedFile(file.Name, publisher!, product, original, digest);
        return AppRule.FromFile(identity).Valid ? identity : null;
    }

    private static string? TrustedSubject(FileStream file)
    {
        var policy = new Guid("00AAC56B-CD44-11d0-8CC2-00C04FC295EE"); // WINTRUST_ACTION_GENERIC_VERIFY_V2
        var info = new TrustFile { Size = Marshal.SizeOf<TrustFile>(), Handle = file.SafeFileHandle.DangerousGetHandle() };
        var data = new TrustData
        {
            Size = Marshal.SizeOf<TrustData>(),
            UiChoice = 2,        // WTD_UI_NONE
            Choice = 1,          // WTD_CHOICE_FILE
            Action = 1,          // WTD_STATEACTION_VERIFY
            // Keep Windows' Authenticode trust policy. Only the local URL cache
            // is available. This is not a live certificate revocation lookup.
            Flags = 0x1000 | 0x2000 // WTD_CACHE_ONLY_URL_RETRIEVAL | WTD_DISABLE_MD2_MD4
        };
        try
        {
            info.Path = Marshal.StringToHGlobalUni(file.Name);
            data.File = Marshal.AllocHGlobal(info.Size);
            Marshal.StructureToPtr(info, data.File, false);
            try
            {
                // WinVerifyTrust returns a LONG. Only zero indicates trust.
                if (WinVerifyTrust(new IntPtr(-1), ref policy, ref data) != 0 || data.State == IntPtr.Zero)
                    return null;
                var provider = WTHelperProvDataFromStateData(data.State);
                if (provider == IntPtr.Zero) return null;
                var signer = WTHelperGetProvSignerFromChain(provider, 0, false, 0);
                if (signer == IntPtr.Zero) return null;
                var first = WTHelperGetProvCertFromChain(signer, 0);
                if (first == IntPtr.Zero) return null;
                var leaf = Marshal.PtrToStructure<ProviderCertHeader>(first);
                if (leaf.Size < Marshal.SizeOf<ProviderCertHeader>() || leaf.Context == IntPtr.Zero) return null;

                // Read the verified signer's X.500 name from this trust state.
                // CompanyName, filename and an independently parsed certificate
                // are not evidence of which signer Windows actually trusted.
                using var certificate = new X509Certificate2(leaf.Context);
                return certificate.Subject;
            }
            finally
            {
                data.Action = 2; // WTD_STATEACTION_CLOSE, including unsuccessful verification
                _ = WinVerifyTrust(new IntPtr(-1), ref policy, ref data);
            }
        }
        finally
        {
            Marshal.FreeHGlobal(data.File);
            Marshal.FreeHGlobal(info.Path);
            GC.KeepAlive(file);
        }
    }

    // Use the executable's own version table without requesting localized MUI
    // overlays. Refuse conflicting identities instead of guessing a translation.
    private static bool VersionFields(string path, out string product, out string original)
    {
        product = original = "";
        int size = GetFileVersionInfoSizeExW(0, path, out _);
        if (size <= 0 || size > 4 * 1024 * 1024) return false;
        var block = Marshal.AllocHGlobal(size);
        try
        {
            if (!GetFileVersionInfoExW(0, path, 0, size, block) ||
                !VerQueryValueW(block, @"\VarFileInfo\Translation", out var languages, out uint bytes) ||
                bytes == 0 || bytes > 1024 || bytes % 4 != 0 || !Inside(block, size, languages, bytes)) return false;
            for (int offset = 0; offset < bytes; offset += 4)
            {
                var lang = unchecked((ushort)Marshal.ReadInt16(languages, offset));
                var page = unchecked((ushort)Marshal.ReadInt16(languages, offset + 2));
                string table = string.Format(CultureInfo.InvariantCulture, @"\StringFileInfo\{0:X4}{1:X4}\", lang, page);
                var name = VersionString(block, size, table + "ProductName");
                var binary = VersionString(block, size, table + "OriginalFilename");
                if (string.IsNullOrWhiteSpace(name) || binary == null ||
                    (offset > 0 && (name != product || !string.Equals(binary, original, StringComparison.OrdinalIgnoreCase))))
                    return false;
                product = name!;
                original = binary;
            }
            return true;
        }
        finally { Marshal.FreeHGlobal(block); }
    }

    private static bool Inside(IntPtr block, int size, IntPtr field, uint bytes)
    {
        long offset = field.ToInt64() - block.ToInt64();
        return field != IntPtr.Zero && offset >= 0 && offset <= size - bytes;
    }

    private static string? VersionString(IntPtr block, int size, string key)
    {
        if (!VerQueryValueW(block, key, out var ptr, out uint chars)) return "";
        if (chars == 0 || chars > 1024 || !Inside(block, size, ptr, 2 * chars)) return null;
        return Marshal.PtrToStringUni(ptr, (int)chars)?.TrimEnd('\0');
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct TrustFile
    {
        public int Size;
        public IntPtr Path, Handle, Subject;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct TrustData
    {
        public int Size;
        public IntPtr CallbackData, ClientData;
        public int UiChoice, RevocationChecks, Choice;
        public IntPtr File;
        public int Action;
        public IntPtr State, Reference;
        public int Flags, UiContext;
        public IntPtr SignatureSettings;
    }

    // Only the first two fields of CRYPT_PROVIDER_CERT are needed.
    [StructLayout(LayoutKind.Sequential)]
    private struct ProviderCertHeader
    {
        public int Size;
        public IntPtr Context;
    }

    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [DllImport("wintrust.dll", ExactSpelling = true)]
    private static extern int WinVerifyTrust(IntPtr hwnd, ref Guid action, ref TrustData data);

    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [DllImport("wintrust.dll", ExactSpelling = true)]
    private static extern IntPtr WTHelperProvDataFromStateData(IntPtr state);

    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [DllImport("wintrust.dll", ExactSpelling = true)]
    private static extern IntPtr WTHelperGetProvSignerFromChain(IntPtr provider, uint index, bool counter, uint counterIndex);

    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [DllImport("wintrust.dll", ExactSpelling = true)]
    private static extern IntPtr WTHelperGetProvCertFromChain(IntPtr signer, uint index);

    [DllImport("kernel32.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern uint GetFinalPathNameByHandleW(SafeFileHandle file, [Out] char[] path, int capacity, uint flags);

    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [DllImport("version.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern int GetFileVersionInfoSizeExW(uint flags, string path, out int handle);

    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [DllImport("version.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern bool GetFileVersionInfoExW(uint flags, string path, int handle, int size, IntPtr data);

    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [DllImport("version.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern bool VerQueryValueW(IntPtr block, string subBlock, out IntPtr data, out uint length);
}
