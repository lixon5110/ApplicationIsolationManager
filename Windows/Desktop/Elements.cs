using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;
using System.Windows.Shell;
using static Guard.Theme;

namespace Guard;

/// <summary>Layout helpers shared by the tray, settings and confirmation windows.</summary>
internal static class Ui
{
    public static string Title => T("Skydive 微信守护", "Skydive Guard for WeChat");
    public static string AppName(bool chat, bool masked) => masked
        ? (chat ? T("敏感应用", "Private app") : T("控制端", "Controller")) : chat ? T("微信", "WeChat") : "Skydive";
    public static TElement Id<TElement>(this TElement e, string id) where TElement : FrameworkElement
    {
        AutomationProperties.SetAutomationId(e, id);
        return e;
    }
    public static TElement Space<TElement>(this TElement e, double top = 0, double bottom = 0,
                                            double left = 0, double right = 0) where TElement : FrameworkElement
    {
        e.Margin = new Thickness(left, top, right, bottom);
        return e;
    }
    public static void Tint(TextBlock text, string key) =>
        text.SetResourceReference(TextBlock.ForegroundProperty, key);

    public static TextBlock Text(string value, double size = 14, string color = "Ink", bool bold = false)
    {
        var result = new TextBlock
        {
            Text = value, FontSize = size, TextWrapping = TextWrapping.Wrap,
            FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal,
            VerticalAlignment = VerticalAlignment.Center,
            LineHeight = Math.Ceiling(size * 1.43)
        };
        Tint(result, color);
        return result;
    }

    public static TextBlock Small(string value, string color = "Muted") => Text(value, 12.5, color);
    public static TextBlock H2(string value) => Text(value, 14, "Ink", true).Space(18, 8);
    public static StackPanel Copy(string title, string detail) => Stack(
        Text(title, 14, "Ink", true), Small(detail).Space(3));

    public static StackPanel Stack(params UIElement[] children)
    {
        var stack = new StackPanel();
        foreach (var child in children) stack.Children.Add(child);
        return stack;
    }
    public static StackPanel Inline(params UIElement[] children)
    {
        var stack = Stack(children);
        stack.Orientation = Orientation.Horizontal;
        stack.VerticalAlignment = VerticalAlignment.Center;
        return stack;
    }

    public static Grid Row(FrameworkElement left, FrameworkElement right, bool rightFills = false)
    {
        var grid = new Grid();
        var star = new GridLength(1, GridUnitType.Star);
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = rightFills ? GridLength.Auto : star });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = rightFills ? star : GridLength.Auto });
        Grid.SetColumn(right, 1);
        grid.Children.Add(left);
        grid.Children.Add(right);
        return grid;
    }
    public static Border Surface(FrameworkElement child, double padding = 0, string color = "Card",
                                 bool rim = true, double radius = 9)
    {
        var shell = new Border
        {
            Child = child, Padding = new Thickness(padding), CornerRadius = new CornerRadius(radius),
            BorderThickness = new Thickness(rim ? 1 : 0), SnapsToDevicePixels = true
        };
        shell.SetResourceReference(Border.BackgroundProperty, color);
        if (rim) shell.SetResourceReference(Border.BorderBrushProperty, "Line");
        return shell;
    }
    public static Border Divider(double inset = 0)
    {
        var line = new Border { Height = 1, Margin = new Thickness(inset, 0, inset, 0) };
        line.SetResourceReference(Border.BackgroundProperty, "Faint");
        return line;
    }
    public static ScrollViewer Scroll(FrameworkElement element) => new()
    {
        Content = element,
        HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
        VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
        CanContentScroll = false,
        Focusable = false,
        PanningMode = PanningMode.VerticalOnly
    };

    public static Button Btn(string title, Action click, string key = "")
    {
        var button = new Button { Content = title, VerticalAlignment = VerticalAlignment.Center };
        if (key.Length > 0) button.SetResourceReference(FrameworkElement.StyleProperty, key);
        AutomationProperties.SetName(button, title);
        button.Click += (_, _) => click();
        return button;
    }
    public static Button Symbol(string icon, string title, Action click)
    {
        var b = Btn(title, click, "Flat");
        b.Content = Glyph(icon, 16);
        b.ToolTip = title;
        b.Padding = new Thickness(7);
        return b;
    }

    public static CheckBox Switch(string title, string detail, bool value, Action<bool> changed)
    {
        var checkbox = new CheckBox { Content = Copy(title, detail), IsChecked = value };
        AutomationProperties.SetName(checkbox, title);
        AutomationProperties.SetHelpText(checkbox, detail);
        checkbox.Click += (_, _) => changed(checkbox.IsChecked == true);
        return checkbox;
    }
    public static RadioButton Choice(string group, string title, string detail, bool selected, Action click)
    {
        var b = new RadioButton { GroupName = group, IsChecked = selected,
            Content = detail.Length == 0 ? Text(title) : Copy(title, detail) };
        b.SetResourceReference(FrameworkElement.StyleProperty, "Choice");
        AutomationProperties.SetName(b, title);
        AutomationProperties.SetHelpText(b, detail);
        b.Click += (_, _) => click();
        return b;
    }

    public static Grid TitleBar(string label, Action close)
    {
        var button = Symbol("close", T("关闭", "Close"), close).Id("Close");
        WindowChrome.SetIsHitTestVisibleInChrome(button, true);
        var bar = Row(Inline(new Image { Source = Logo(48), Width = 21, Height = 21 }.Space(right: 10),
            Text(label, 13, "Ink", true)), button);
        bar.Height = 44;
        return bar.Space(left: 17, right: 7);
    }

    public static FrameworkElement Glyph(string icon, double size = 18, string color = "Ink")
    {
        var data = icon switch
        {
            "chat" => "M21 10.8C21 6.4 17 3 12 3S3 6.4 3 10.8c0 2.5 1.3 4.6 3.5 6.2L5 21l5.8-2.4c5.9.5 10.2-3.1 10.2-7.8Z M8 10.8h.3M12 10.8h.3M16 10.8h.3",
            "pointer" => "M4 3l16 8-7 2 5 7-3 1.5L10 14l-4 6Z",
            "eye" => "M2 12Q12 -3 22 12Q12 27 2 12Z M15.5 12a3.5 3.5 0 1 1-7 0a3.5 3.5 0 1 1 7 0",
            "hidden" => "M4 4l16 16M8 6Q15 2 22 12l-3 3M16 18Q8 22 2 12l3-3M9 10Q7 16 14 15",
            "home" => "M12 2l8 3v6q0 6-8 11-8-5-8-11V5Z M7 12h3l2-5 2 8 2-3h1",
            "rules" => "M3 5l2 2 4-4M12 6h9M3 12l2 2 4-4M12 13h9M4 20h4M12 20h9",
            "clock" => "M3 12a9 9 0 1 0 2.7-6.4L3 8M3 3v5h5M12 7v5l3 2",
            "settings" => "M3 7h9M16 7h5M3 17h5M12 17h9M16 7a2 2 0 1 1-4 0a2 2 0 1 1 4 0M12 17a2 2 0 1 1-4 0a2 2 0 1 1 4 0",
            "lock" => "M5 10h14v11H5ZM8 10V7a4 4 0 1 1 8 0v3M12 14v3",
            "close" => "M5.5 5.5L18.5 18.5M5.5 18.5L18.5 5.5",
            "alert" => "M10.3 4a2 2 0 0 1 3.4 0l8 14a2 2 0 0 1-1.8 3H4a2 2 0 0 1-1.8-3Z M12 9v5M12 17v.3",
            "arrow" => "M9 5l7 7-7 7",
            "trash" => "M3 6h18M9 6V3h6v3M6 6l1 15h10l1-15M10 10v7M14 10v7",
            "edit" => "M4 16L17 3l4 4L8 20l-5 1Z M14 6l4 4",
            "power" => "M12 2v10M7 5a9 9 0 1 0 10 0",
            _ => throw new ArgumentException(nameof(icon))
        };
        var mark = new Path
        {
            Data = Geometry.Parse(data), StrokeThickness = 1.8,
            StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round,
            StrokeLineJoin = PenLineJoin.Round
        };
        mark.SetResourceReference(Shape.StrokeProperty, color);
        var grid = new Grid { Width = 24, Height = 24 };
        grid.Children.Add(mark);
        return new Viewbox { Width = size, Height = size, Child = grid, VerticalAlignment = VerticalAlignment.Center };
    }

    public static bool ToClipboard(string text)
    {
        try { Clipboard.SetText(text); return true; }
        catch (Exception e) when (GuardSession.DataError(e) || e is InvalidOperationException) { return false; }
    }
}
