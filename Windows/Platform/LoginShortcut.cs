using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Text;

namespace Guard;

internal enum StartupState { Off, On, Other, Unavailable }

/// <summary>Manage a single, visible shortcut in the current user's Startup folder.</summary>
internal sealed class LoginShortcut
{
    private readonly string folder;
    private readonly string executable;
    private string Shortcut => Path.Combine(folder, "Skydive Guard for WeChat.lnk");
    private const string Args = "--background";

    public LoginShortcut(string executable, string? testFolder = null)
    {
        this.executable = executable;
        folder = testFolder ?? Environment.GetFolderPath(Environment.SpecialFolder.Startup);
    }

    public StartupState State()
    {
        if (string.IsNullOrWhiteSpace(folder) || !Directory.Exists(folder)) return StartupState.Unavailable;
        try
        {
            if (!File.Exists(Shortcut)) return StartupState.Off;
            if ((File.GetAttributes(Shortcut) & FileAttributes.ReparsePoint) != 0) return StartupState.Other;
            var link = (IShellLinkW)new ShellLink();
            try
            {
                ((IPersistFile)link).Load(Shortcut, 0);
                var path = new StringBuilder(32768);
                var args = new StringBuilder(2048);
                link.GetPath(path, path.Capacity, IntPtr.Zero, 4);
                link.GetArguments(args, args.Capacity);
                return string.Equals(executable, path.ToString(), StringComparison.OrdinalIgnoreCase) &&
                    string.Equals(Args, args.ToString(), StringComparison.Ordinal) ? StartupState.On : StartupState.Other;
            }
            finally { Marshal.FinalReleaseComObject(link); }
        }
        catch (Exception ex) when (GuardSession.DataError(ex)) { return StartupState.Unavailable; }
    }

    public bool Set(bool enabled)
    {
        var prior = State();
        if (prior is StartupState.Other or StartupState.Unavailable) return false;
        if (enabled == (prior == StartupState.On)) return true;
        try
        {
            if (!enabled) File.Delete(Shortcut);
            else
            {
                var link = (IShellLinkW)new ShellLink();
                string tmp = Path.Combine(folder, Guid.NewGuid().ToString("N") + ".tmp");
                try
                {
                    link.SetPath(executable);
                    link.SetArguments(Args);
                    link.SetWorkingDirectory(Path.GetDirectoryName(executable)!);
                    link.SetDescription("Skydive Guard for WeChat");
                    ((IPersistFile)link).Save(tmp, true);
                    File.Move(tmp, Shortcut);
                }
                finally
                {
                    Marshal.FinalReleaseComObject(link);
                    if (File.Exists(tmp)) File.Delete(tmp);
                }
            }
            return State() == (enabled ? StartupState.On : StartupState.Off);
        }
        catch (Exception ex) when (GuardSession.DataError(ex)) { return false; }
    }

    [ComImport, Guid("00021401-0000-0000-C000-000000000046")]
    private class ShellLink {}

    // IShellLinkW vtable order. Only absolute path and literal arguments for this executable are written.
    [ComImport, Guid("000214F9-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IShellLinkW
    {
        void GetPath([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder path, int length, IntPtr findData, uint flags);
        void GetIDList(out IntPtr list);
        void SetIDList(IntPtr list);
        void GetDescription([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder text, int length);
        void SetDescription([MarshalAs(UnmanagedType.LPWStr)] string text);
        void GetWorkingDirectory([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder dir, int length);
        void SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string dir);
        void GetArguments([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder args, int length);
        void SetArguments([MarshalAs(UnmanagedType.LPWStr)] string args);
        void GetHotkey(out ushort key);
        void SetHotkey(ushort key);
        void GetShowCmd(out int cmd);
        void SetShowCmd(int cmd);
        void GetIconLocation([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder path, int length, out int index);
        void SetIconLocation([MarshalAs(UnmanagedType.LPWStr)] string path, int index);
        void SetRelativePath([MarshalAs(UnmanagedType.LPWStr)] string path, uint unused);
        void Resolve(IntPtr hwnd, uint flags);
        void SetPath([MarshalAs(UnmanagedType.LPWStr)] string path);
    }
}
