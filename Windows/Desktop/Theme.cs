using System;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shell;
using Microsoft.Win32;

namespace Guard;

internal static class Theme
{
    internal static readonly Assembly Assembly = typeof(Theme).Assembly;
    public static Stream Asset(string name) =>
        Assembly.GetManifestResourceStream(name) ?? throw new FileNotFoundException(name);

    public static FontFamily Typeface { get; set; } =
        new("Segoe UI Variable Text, Segoe UI, Microsoft YaHei UI, Microsoft YaHei");
    public static bool Dark { get; private set; }
    public static bool Contrast { get; private set; }
    public static bool English { get; set; }
    public static string T(string zh, string en) => English ? en : zh;
    public static void Language(string name) =>
        English = name == "en" || (name == "system" && CultureInfo.CurrentUICulture.TwoLetterISOLanguageName != "zh");

    public static void Install()
    {
        // The styles are part of this executable. No XAML is loaded from disk or from configuration.
        using var resource = Asset("Styles.xaml");
        Application.Current.Resources.MergedDictionaries.Add((ResourceDictionary)XamlReader.Load(resource));
        Palette();
    }

    private static bool Personalization(string name, int fallback = 1)
    {
        try
        {
            return (int)Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                name, fallback) != 0;
        }
        catch (Exception e) when (e is UnauthorizedAccessException or System.Security.SecurityException
                                   or IOException or InvalidCastException or NullReferenceException) { return true; }
    }

    public static void Palette(bool? dark = null, bool? highContrast = null)
    {
        Dark = dark ?? !Personalization("AppsUseLightTheme");
        Contrast = highContrast ?? SystemParameters.HighContrast;
        var app = Application.Current;
        void Add(string key, string light, string night, Brush hc)
        {
            var brush = new SolidColorBrush((Color)ColorConverter.ConvertFromString(Dark ? night : light));
            brush.Freeze();
            app.Resources[key] = Contrast ? hc : brush;
        }
        Add("Canvas", "#F6F8FA", "#1B2025", SystemColors.WindowBrush);
        Add("Rail", "#EAF1F4", "#151A1F", SystemColors.WindowBrush);
        Add("Card", "#FFFFFF", "#242B31", SystemColors.WindowBrush);
        Add("Ink", "#18262C", "#F3F7F8", SystemColors.WindowTextBrush);
        Add("Muted", "#526269", "#B7C9CE", SystemColors.WindowTextBrush);
        Add("Line", "#D9E1E5", "#3D4A52", SystemColors.WindowTextBrush);
        Add("Faint", "#E8EDF0", "#354148", SystemColors.WindowTextBrush);
        Add("Accent", "#006558", "#6AE4CC", SystemColors.HotTrackBrush);
        Add("Action", "#006959", "#7FE6D3", SystemColors.HighlightBrush);
        Add("ActionInk", "#FFFFFF", "#052F2B", SystemColors.HighlightTextBrush);
        Add("Selected", "#D3EAE4", "#203F3B", SystemColors.WindowBrush);
        Add("Focus", "#005EAD", "#BCDEFF", SystemColors.HighlightBrush);
        Add("Warn", "#964009", "#FFBC82", SystemColors.WindowTextBrush);
        Add("WarnWash", "#FFF2E3", "#442F21", SystemColors.WindowBrush);
        Add("Danger", "#AB2137", "#FFACB6", SystemColors.WindowTextBrush);
        Add("Hover", "#0E114843", "#13FFFFFF", SystemColors.ControlBrush);
        Add("Press", "#1A10483D", "#24FFFFFF", SystemColors.ControlBrush);
    }

    public static BitmapFrame Logo(int size)
    {
        using var stream = Asset("Guard.ico");
        var decoder = new IconBitmapDecoder(stream, BitmapCreateOptions.PreservePixelFormat, BitmapCacheOption.OnLoad);
        var image = decoder.Frames.OrderBy(f => Math.Abs(f.PixelWidth - size)).First();
        image.Freeze();
        return image;
    }

    public static void WindowDefaults(Window window, bool floating = false)
    {
        window.FontFamily = Typeface;
        window.FontSize = 14;
        window.UseLayoutRounding = true;
        window.SnapsToDevicePixels = true;
        window.SetResourceReference(Window.ForegroundProperty, "Ink");
        window.SetResourceReference(Window.BackgroundProperty, "Canvas");
        window.WindowStyle = WindowStyle.None;
        window.ShowInTaskbar = false;
        window.Icon = Logo(32);
        window.ResizeMode = floating ? ResizeMode.NoResize : ResizeMode.CanResize;
        window.WindowStartupLocation = floating ? WindowStartupLocation.Manual : WindowStartupLocation.CenterScreen;
        WindowChrome.SetWindowChrome(window, new WindowChrome
        {
            CaptionHeight = floating ? 0 : 42, GlassFrameThickness = new Thickness(0),
            UseAeroCaptionButtons = false, ResizeBorderThickness = new Thickness(floating ? 0 : 5),
            CornerRadius = new CornerRadius(0)
        });
        window.SourceInitialized += (_, _) => SetChrome(window);
    }

    // Windows 11 lets DWM draw corners, dark non-client areas and the Mica material.
    // Windows 10, high contrast and disabled transparency use opaque system-friendly surfaces.
    private static void SetChrome(Window window)
    {
        var handle = new WindowInteropHelper(window).Handle;
        if (Environment.OSVersion.Version.Build < 22000 || handle == IntPtr.Zero) return;
        int rounded = Contrast ? 1 : 2;
        int dim = Dark ? 1 : 0;
        DwmSetWindowAttribute(handle, 33, ref rounded, sizeof(int));
        DwmSetWindowAttribute(handle, 20, ref dim, sizeof(int));
    }

    public static void Backdrop(Window window, FrameworkElement rail)
    {
        SetChrome(window);
        var handle = new WindowInteropHelper(window).Handle;
        if (handle == IntPtr.Zero || Environment.OSVersion.Version.Build < 22621) return;
        bool enabled = !Contrast && Personalization("EnableTransparency", 0);
        int kind = enabled ? 2 : 1;
        var chrome = WindowChrome.GetWindowChrome(window);
        if (DwmSetWindowAttribute(handle, 38, ref kind, sizeof(int)) == 0 && enabled && chrome != null)
        {
            var surface = HwndSource.FromHwnd(handle)?.CompositionTarget;
            if (surface != null) surface.BackgroundColor = Colors.Transparent;
            chrome.GlassFrameThickness = new Thickness(-1);
            window.Background = Brushes.Transparent;
            rail.SetValue(System.Windows.Controls.Panel.BackgroundProperty, Brushes.Transparent);
        }
        else
        {
            if (chrome != null) chrome.GlassFrameThickness = new Thickness(0);
            window.SetResourceReference(Window.BackgroundProperty, "Canvas");
            rail.SetResourceReference(System.Windows.Controls.Panel.BackgroundProperty, "Rail");
        }
    }

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr window, int setting, ref int value, int length);
}
