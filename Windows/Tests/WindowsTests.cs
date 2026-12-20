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
            if (args.Length == 2 && args[0] == "--verify-installed" && LaunchTests.Hosted)
            {
                Check.Group("Installed binary launch", () => LaunchTests.Run(args[1]));
                return 0;
            }
            if (args.Length == 2 && (args[0] == "--prepare-login-test" || args[0] == "--finish-login-test") &&
                LaunchTests.Hosted)
            {
                LaunchTests.VerifyLoginFixture(args[1], args[0] == "--prepare-login-test");
                return 0;
            }
            Console.WriteLine("Windows {0}, CLR {1}, process {2} bit", Environment.OSVersion,
                Environment.Version, IntPtr.Size * 8);
            WindowsAppsTests.Run();
            if (LaunchTests.Hosted)
                Check.Group("Real WinExe and single instance", () => LaunchTests.Run(typeof(DesktopHost).Assembly.Location));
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
