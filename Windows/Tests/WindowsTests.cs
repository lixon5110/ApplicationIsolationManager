using System;
using System.Threading;
using System.Windows;
using System.Windows.Threading;

namespace Guard.Tests;

internal static class WindowsTests
{
    [STAThread]
    public static int Main(string[] args)
    {
        try
        {
            if (WindowsAppsTests.RunFixture(args)) return 0;
            Console.WriteLine("Windows {0}, CLR {1}, process {2} bit", Environment.OSVersion,
                Environment.Version, IntPtr.Size * 8);
            WindowsAppsTests.Run();
            var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
            SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext(app.Dispatcher));
            try
            {
                Theme.Install();
                Check.Group("WPF session", SessionTests.Run);
                Check.Group("Startup shortcut", GuiTests.Shortcut);
                Check.Group("WPF interaction and layouts", GuiTests.Views);
                Console.WriteLine("Windows checks complete, {0} assertions passed", Check.Count);
            }
            finally { app.Shutdown(); }
            return 0;
        }
        catch (Exception e)
        {
            Console.Error.WriteLine(e);
            return 1;
        }
    }
}
