using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Xml;
using System.Xml.Linq;

namespace Guard;

public sealed record Preferences(GuardMode Mode, PairBinding? Binding, bool Mask, bool Chime,
                                 string Language, bool Strict, AppRule[] Rules)
{
    public static Preferences Default => new(GuardMode.Remind, null, false, false, "system", false, Array.Empty<AppRule>());
    public bool HostReminders { get; init; }

    public bool Valid => (Mode == GuardMode.AutoQuit ? Binding?.Valid == true :
            (Mode == GuardMode.Observe || Mode == GuardMode.Remind) && Binding == null)
        && Language is "system" or "zh" or "en" && ValidRules(Rules, Strict);

    public static bool ValidRules(AppRule[] rules, bool strict) => rules != null &&
        ((!strict && rules.Length == 0) || WindowsPolicy.Validate(rules, strict) == PolicyError.None);
}

/// <summary>Rules-only exports never contain the launch setting, app path, file hash, or quit authorization.</summary>
public static class PreferenceCodec
{
    public const int Limit = 1_048_576;
    private static XAttribute A(string name, object value) => new(name, value);
    private static XElement FileElement(string name, VerifiedFile file) => new(name,
        A("path", file.Path), A("subject", file.Publisher), A("product", file.Product),
        A("original", file.OriginalName), A("sha256", file.Digest));
    private static XElement List(Preferences p) =>
        new("rules", A("strict", p.Strict), p.Rules.Select(rule => new XElement("item",
            A("aumid", rule.Aumid), A("subject", rule.Publisher), A("product", rule.Product),
            A("binary", rule.Binary), A("deny", rule.Deny))));

    public static byte[] Encode(Preferences p, bool backup = false)
    {
        if (!p.Valid) throw new InvalidDataException();
        var root = backup ? new XElement("guard-rules", A("version", "1"), List(p)) :
            new XElement("guard", A("version", "1"), A("mode", p.Mode.ToString()),
                A("mask", p.Mask), A("chime", p.Chime), A("language", p.Language),
                A("hostReminders", p.HostReminders), List(p),
                p.Binding is null ? null : FileElement("chat", p.Binding.Chat),
                p.Binding is null ? null : FileElement("controller", p.Binding.Controller));
        var bytes = new UTF8Encoding(false, true).GetBytes(root.ToString());
        if (bytes.Length > Limit) throw new InvalidDataException();
        return bytes;
    }

    private static void Require(bool ok) { if (!ok) throw new InvalidDataException(); }

    private static void Shape(XElement element, string name, string fields)
    {
        Require(element.Name == name && element.Nodes().All(x => x is XElement));
        var required = fields.Split(' ');
        Require(element.Attributes().Count() == required.Length && required.All(s => element.Attribute(s) != null));
    }
    private static string Get(XElement node, string key) =>
        node.Attribute(key)?.Value ?? throw new InvalidDataException();
    private static bool Flag(XElement node, string key) => Get(node, key) switch
    {
        "true" => true, "false" => false, _ => throw new InvalidDataException()
    };
    private static VerifiedFile ReadFile(XElement node, string tag)
    {
        Shape(node, tag, "path subject product original sha256");
        Require(!node.HasElements);
        return new(Get(node, "path"), Get(node, "subject"), Get(node, "product"),
                   Get(node, "original"), Get(node, "sha256"));
    }
    private static AppRule ReadRule(XElement node)
    {
        Shape(node, "item", "aumid subject product binary deny");
        Require(!node.HasElements);
        return new(Get(node, "aumid"), Get(node, "subject"), Get(node, "product"),
                   Get(node, "binary"), Flag(node, "deny"));
    }

    public static Preferences Decode(byte[] data, bool backup = false)
    {
        Require(data.Length > 0 && data.Length <= Limit);
        var limits = new XmlReaderSettings
        {
            XmlResolver = null, DtdProcessing = DtdProcessing.Prohibit, MaxCharactersInDocument = Limit,
            IgnoreWhitespace = true, IgnoreComments = true, IgnoreProcessingInstructions = true
        };
        string xml = new UTF8Encoding(false, true).GetString(data);
        // Cap depth and node count before materializing a tree from an untrusted backup.
        using (var scan = XmlReader.Create(new StringReader(xml), limits))
        {
            int count = 0;
            while (scan.Read()) Require(scan.Depth <= 2 && ++count <= 2 * WindowsPolicy.MaxRules + 16);
        }
        using var cursor = XmlReader.Create(new StringReader(xml), limits);
        var root = XElement.Load(cursor);
        bool hasHostSetting = !backup && root.Attribute("hostReminders") != null;
        Shape(root, backup ? "guard-rules" : "guard", backup ? "version" :
            "version mode mask chime language" + (hasHostSetting ? " hostReminders" : ""));
        Require(Get(root, "version") == "1");
        var nodes = root.Elements().ToArray();
        Require(nodes.Length >= 1);
        Shape(nodes[0], "rules", "strict");
        var prefs = Preferences.Default with
        {
            Strict = Flag(nodes[0], "strict"), Rules = nodes[0].Elements().Select(ReadRule).ToArray()
        };
        if (!backup)
        {
            var mode = Get(root, "mode") switch
            {
                "Observe" => GuardMode.Observe, "Remind" => GuardMode.Remind,
                "AutoQuit" => GuardMode.AutoQuit, _ => throw new InvalidDataException()
            };
            Require(nodes.Length == (mode == GuardMode.AutoQuit ? 3 : 1));
            prefs = prefs with
            {
                Mode = mode, Mask = Flag(root, "mask"), Chime = Flag(root, "chime"), Language = Get(root, "language"),
                HostReminders = hasHostSetting && Flag(root, "hostReminders"),
                Binding = mode == GuardMode.AutoQuit ? new PairBinding(ReadFile(nodes[1], "chat"),
                                                                       ReadFile(nodes[2], "controller")) : null
            };
        }
        else Require(nodes.Length == 1);
        Require(prefs.Valid);
        return prefs;
    }
}

public static class LocalFiles
{
    public static byte[] Read(string path, int limit = PreferenceCodec.Limit)
    {
        if (limit <= 0 || limit > PreferenceCodec.Limit) throw new ArgumentOutOfRangeException(nameof(limit));
        var flags = File.GetAttributes(path);
        if ((flags & (FileAttributes.Directory | FileAttributes.Device | FileAttributes.ReparsePoint)) != 0)
            throw new InvalidDataException();
        using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
        return Read(stream, limit);
    }

    // Read from the already validated handle. Ownership stays with the caller.
    public static byte[] Read(FileStream stream, int limit)
    {
        if (limit <= 0 || limit > PreferenceCodec.Limit) throw new ArgumentOutOfRangeException(nameof(limit));
        if (!stream.CanRead || !stream.CanSeek || stream.Position != 0) throw new InvalidDataException();
        long length = stream.Length;
        if (length > limit) throw new InvalidDataException();
        byte[] data = new byte[(int)length];
        int read = 0;
        while (read < data.Length)
        {
            int count = stream.Read(data, read, data.Length - read);
            if (count == 0) throw new EndOfStreamException();
            read += count;
        }
        if (stream.ReadByte() != -1) throw new InvalidDataException();
        return data;
    }

    public static void Create(string path, byte[] data)
    {
        using var stream = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None);
        stream.Write(data, 0, data.Length);
        stream.Flush(true);
    }

    /// <summary>Only for this application's own preferences file. Never called on config.toml.</summary>
    public static void SaveSettings(string directory, Preferences next)
    {
        byte[] encoded = PreferenceCodec.Encode(next);
        Directory.CreateDirectory(directory);
        string path = Path.Combine(directory, "preferences.xml");
        string tmp = Path.Combine(directory, Guid.NewGuid().ToString("N") + ".tmp");
        try
        {
            Create(tmp, encoded);
            if (File.Exists(path))
            {
                if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0) throw new InvalidDataException();
                File.Replace(tmp, path, null);
            }
            else File.Move(tmp, path);
        }
        finally { if (File.Exists(tmp)) File.Delete(tmp); }
    }
}
