using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Xml;

namespace Guard.Tests;

internal static class SettingsTests
{
    public static void Run()
    {
        static VerifiedFile FileOf(string name) => new(@"C:\Local Apps\" + name + ".exe",
            "CN=Example Corp., O=Example", "Example " + name, name + ".exe", new string('A', 64));
        var chat = FileOf("Weixin");
        var controller = FileOf("SkydiveHelper");
        var pair = new PairBinding(chat, controller);
        Check.That(pair.Valid, "local explicitly identified pair");
        foreach (string name in new[] { "Codex", "ChatGPT", "SkydiveUpdater", "WeChat", "SkydiveHelper " })
        {
            Check.That(!FileOf(name).ValidFor(AppRole.Controller), "reject foreign executable " + name);
        }
        foreach (string path in new[] { @"\\server\WeChat.exe", @"C:\.\WeChat.exe", @"C:\..\WeChat.exe",
            @"C:\Folder.\WeChat.exe", @"C:\a.exe:WeChat.exe", @"C:WeChat.exe", "file://WeChat.exe",
            "C:\\a\u202e\\WeChat.exe", "C:\\App\0\\WeChat.exe" })
            Check.That(!(chat with { Path = path }).ValidFor(AppRole.Chat), "reject ambiguous paths");
        Check.That(!(controller with { Digest = "not a digest" }).ValidFor(AppRole.Controller), "invalid digest");
        Check.That(!(controller with { OriginalName = "Codex.exe" }).ValidFor(AppRole.Controller), "renamed host");
        var p = Preferences.Default with { Mode = GuardMode.AutoQuit, Binding = pair, Mask = true, HostReminders = true,
            Chime = true, Strict = true, Language = "en", Rules = new[]
            {
                AppRule.FromFile(chat), AppRule.Packaged("Example.Sample_publisher!App", false)
            }
        };
        Check.That(p.Valid, "full fixture");
        byte[] data = PreferenceCodec.Encode(p);
        Preferences restored = PreferenceCodec.Decode(data);
        Check.That(restored with { Rules = p.Rules } == p && restored.Rules.SequenceEqual(p.Rules), "settings roundtrip");
        var legacy = Encoding.UTF8.GetString(data).Replace(" hostReminders=\"true\"", "");
        Check.That(!PreferenceCodec.Decode(Encoding.UTF8.GetBytes(legacy)).HostReminders &&
                   !Preferences.Default.HostReminders, "no implicit host reminders on startup or upgrade");
        var limited = PreferenceCodec.Encode(p, true);
        Check.That(!Encoding.UTF8.GetString(limited).Contains("Skydive") &&
                   !Encoding.UTF8.GetString(limited).Contains("Local Apps"), "no binding or paths in backup");
        var backup = PreferenceCodec.Decode(limited, true);
        Check.That(backup.Mode == GuardMode.Remind && backup.Binding == null &&
                   !backup.Mask && !backup.Chime && !backup.HostReminders && backup.Rules.SequenceEqual(p.Rules) &&
                   backup.Strict, "rules only");
        Check.Throws<InvalidDataException>(() => PreferenceCodec.Decode(data, true), "settings cannot be imported");
        Check.Throws<InvalidDataException>(() => PreferenceCodec.Decode(limited), "backup cannot be used as preferences");
        Check.Throws<InvalidDataException>(() => PreferenceCodec.Encode(p with { Binding = null }), "consent required");
        Check.Throws<InvalidDataException>(() => PreferenceCodec.Encode(p with { Mode = GuardMode.Observe }), "unexpected binding");
        Check.Throws<InvalidDataException>(() => PreferenceCodec.Encode(p with { Rules = new[] { p.Rules[0] } }), "missing allow");
        Check.Throws<InvalidDataException>(() => PreferenceCodec.Decode(new byte[PreferenceCodec.Limit + 1]), "size");
        Check.Throws<DecoderFallbackException>(() => PreferenceCodec.Decode(new byte[] { 0xff }), "corrupt bytes");
        Check.Throws<XmlException>(() => PreferenceCodec.Decode(Encoding.UTF8.GetBytes(
            "<!DOCTYPE a [<!ENTITY x 'dummy'>]><guard>&x;</guard>")), "no DTDs");
        Check.Throws<InvalidDataException>(() => PreferenceCodec.Decode(Encoding.UTF8.GetBytes(
            "<a><b><c><d/></c></b></a>")), "bounded XML depth");
        void Alter(string from, string to)
        {
            byte[] changed = Encoding.UTF8.GetBytes(Encoding.UTF8.GetString(data).Replace(from, to));
            Check.Throws<InvalidDataException>(() => PreferenceCodec.Decode(changed), "changed " + from);
        }
        Alter("AutoQuit", "2");
        Alter("hostReminders=\"true\"", "hostReminders=\"1\"");
        Alter("version=\"1\"", "version=\"7\"");
        Alter("SkydiveHelper.exe", "Codex.exe");
        Alter("strict=\"true\"", "strict=\"yes\"");
        Alter("<rules ", "<rules ignored=\"true\" ");
        Alter("</guard>", "<controller/></guard>");
        string temp = Path.Combine(Path.GetTempPath(), "GuardTest-" + Guid.NewGuid().ToString("N"));
        string file = Path.Combine(temp, "preferences.xml");
        try
        {
            LocalFiles.SaveSettings(temp, Preferences.Default);
            Check.That(PreferenceCodec.Decode(LocalFiles.Read(file)).Mode == GuardMode.Remind, "default non-destructive");
            LocalFiles.SaveSettings(temp, p);
            Check.That(LocalFiles.Read(file).SequenceEqual(data), "atomic save");
            Check.Throws<IOException>(() => LocalFiles.Create(file, limited), "no overwrite on export");
            Check.Throws<InvalidDataException>(() => LocalFiles.Read(file, 8), "bounded read");
            Check.Throws<InvalidDataException>(() => LocalFiles.Read(temp), "directory");
            Check.Throws<InvalidDataException>(() => LocalFiles.SaveSettings(temp, p with { Binding = null }), "bad data");
            Check.That(LocalFiles.Read(file).SequenceEqual(data) && Directory.GetFiles(temp).Length == 1,
                       "failed write preserves file");
        }
        finally
        {
            if (File.Exists(file)) File.Delete(file);
            if (Directory.Exists(temp)) Directory.Delete(temp);
        }
    }
}
