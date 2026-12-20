using System;

namespace Guard.Tests;

internal static class Check
{
    public static int Count { get; private set; }
    public static void That(bool condition, string title)
    {
        if (!condition) throw new InvalidOperationException("Assertion failed: " + title);
        Count++;
    }
    public static void Throws<T>(Action action, string title) where T : Exception
    {
        try { action(); }
        catch (T) { Count++; return; }
        throw new InvalidOperationException("Expected " + typeof(T).Name + ": " + title);
    }
    public static void Group(string name, Action test)
    {
        int start = Count;
        test();
        Console.WriteLine("PASS {0} ({1} assertions)", name, Count - start);
    }
}
