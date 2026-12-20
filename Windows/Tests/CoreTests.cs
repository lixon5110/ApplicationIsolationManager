using System;

namespace Guard.Tests;

internal static class CoreTests
{
    public static int Main()
    {
        try
        {
            Check.Group("Engine", EngineTests.Run);
            Check.Group("Windows policy", PolicyTests.Run);
            Check.Group("Settings and backups", SettingsTests.Run);
            Console.WriteLine("Core checks complete, {0} assertions passed", Check.Count);
            return 0;
        }
        catch (Exception e) { Console.Error.WriteLine(e); return 1; }
    }
}
