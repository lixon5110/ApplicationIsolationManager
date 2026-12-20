using System;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace Guard;

/// <summary>Open a user-selected local file once, without sharing writes or deletes.</summary>
internal static class LocalDocument
{
    internal static bool LocalDrive(DriveType type) => type is DriveType.Fixed or DriveType.Removable;

    internal static bool Regular(FileAttributes attributes, bool directory)
    {
        const FileAttributes excluded = FileAttributes.ReparsePoint | FileAttributes.Offline | FileAttributes.Device;
        return (attributes & excluded) == 0 && ((attributes & FileAttributes.Directory) != 0) == directory;
    }

    // Check the drive before querying any file or directory on it. At each level,
    // refuse a redirection before inspecting the next component of the path.
    internal static FileStream? Open(string path, string extension, long limit)
    {
        if (!Names.IsLocalPath(path) || !path.EndsWith(extension, StringComparison.OrdinalIgnoreCase) ||
            !LocalDrive(new DriveInfo(path.Substring(0, 3)).DriveType)) return null;
        for (int i = 3; i <= path.Length; i++)
        {
            if (i < path.Length && path[i] != '\\') continue;
            if (!Regular(File.GetAttributes(path.Substring(0, i)), i < path.Length)) return null;
        }

        var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 65536, FileOptions.SequentialScan);
        bool keep = false;
        try
        {
            // Recheck the object we actually opened, before reading contents or
            // installing a watcher. The caller keeps this handle for the read.
            keep = file.CanSeek && MatchesPath(file.SafeFileHandle, file.Name) &&
                GetFileInformationByHandle(file.SafeFileHandle, out var info) &&
                Regular(info.Attributes, false) && file.Length <= limit;
            return keep ? file : null;
        }
        finally { if (!keep) file.Dispose(); }
    }

    internal static bool MatchesPath(SafeFileHandle handle, string path)
    {
        var name = new char[32768];
        uint length = GetFinalPathNameByHandleW(handle, name, name.Length, 0);
        return length != 0 && length < name.Length &&
            string.Equals(new string(name, 0, (int)length), @"\\?\" + path, StringComparison.OrdinalIgnoreCase);
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct FileInformation
    {
        public FileAttributes Attributes;
        public System.Runtime.InteropServices.ComTypes.FILETIME Created, Accessed, Written;
        public uint Volume, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
    }

    [DllImport("kernel32.dll", ExactSpelling = true)]
    private static extern bool GetFileInformationByHandle(SafeFileHandle handle, out FileInformation info);

    [DllImport("kernel32.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern uint GetFinalPathNameByHandleW(SafeFileHandle file, [Out] char[] path, int capacity, uint flags);
}
