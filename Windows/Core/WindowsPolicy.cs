using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using Tomlyn;
using Tomlyn.Model;

namespace Guard;

/// <summary>Computer Use identifies a packaged application by its registered AUMID,
/// or an unpackaged executable by the signing subject and signed version fields.</summary>
public sealed record AppRule(string Aumid, string Publisher, string Product, string Binary, bool Deny)
{
    public AppRule() : this("", "", "", "", true) { }
    public static AppRule Packaged(string aumid, bool deny = true) => new(aumid, "", "", "", deny);
    public static AppRule Executable(string publisher, string product, string binary = "", bool deny = true) =>
        new("", publisher, product, binary, deny);
    public static AppRule FromFile(VerifiedFile file, bool deny = true) =>
        Executable(file.Publisher, file.Product, file.OriginalName, deny);

    public bool IsPackaged => !string.IsNullOrEmpty(Aumid);

    public bool Valid
    {
        get
        {
            if (IsPackaged)
            {
                int separator = Aumid.IndexOf('!');
                return Publisher == "" && Product == "" && Binary == "" &&
                    Aumid.Length <= 128 && separator > 0 && separator < Aumid.Length - 1 &&
                    Aumid.LastIndexOf('!') == separator &&
                    Aumid.All(c => LetterOrDigit(c) || c is '.' or '-' or '_' or '!');
            }

            if (Aumid != "" || !ValidText(Publisher, 2048) || !ValidText(Product, 256)) return false;
            // This is only a shape check. Trust is established when selecting the signed file.
            int equals = Publisher.IndexOf('=');
            if (equals <= 0 || equals == Publisher.Length - 1 ||
                !Publisher.Take(equals).All(c => LetterOrDigit(c) || c == '.')) return false;
            return Binary == "" || (ValidText(Binary, 256) && !Binary.EndsWith(".", StringComparison.Ordinal) &&
                Binary.IndexOfAny(new[] { '/', '\\', ':', '"', '*', '?', '|', '<', '>' }) == -1);
        }
    }

    private static bool LetterOrDigit(char c) => c is >= 'A' and <= 'Z' or >= 'a' and <= 'z' or >= '0' and <= '9';

    private static bool ValidText(string? value, int max)
    {
        if (value == null || value.Length == 0 || value.Length > max || value != value.Trim()) return false;
        for (int i = 0; i < value.Length; i++)
        {
            char c = value[i];
            if (char.IsControl(c) || c is '\u2028' or '\u2029' or '\ufffe' or '\uffff' ||
                char.GetUnicodeCategory(c) == System.Globalization.UnicodeCategory.Format) return false;
            if (!char.IsSurrogate(c)) continue;
            if (!char.IsSurrogatePair(value, i)) return false;
            i++;
        }
        return true;
    }

    // Binary is OriginalFilename. Only this field has case-insensitive identity semantics.
    internal bool SameTarget(AppRule other) => Aumid == other.Aumid && Publisher == other.Publisher &&
        Product == other.Product && Folded(Binary, other.Binary);

    // A broad executable rule can shadow a more specific one. Treat case lookalikes
    // conservatively too, without counting them as an exact decision.
    internal bool Overlaps(AppRule other) => IsPackaged == other.IsPackaged &&
        (IsPackaged ? Folded(Aumid, other.Aumid) :
        Folded(Publisher, other.Publisher) && Folded(Product, other.Product) &&
        (Binary == "" || other.Binary == "" || Folded(Binary, other.Binary)));

    private static bool Folded(string a, string b) => string.Equals(a, b, StringComparison.OrdinalIgnoreCase);
}

public enum PolicyError { None, Empty, TooMany, InvalidRule, Duplicate, Overlap, MissingAllow }
public enum RuleStatus { Match, Missing, Opposite, Ambiguous }
public enum ReviewStatus { Match, Differences, InvalidRules, InvalidFile, TooLarge }
public sealed record RuleFinding(AppRule Rule, RuleStatus Status);
public sealed record PolicyReview(ReviewStatus Status, bool DefaultMismatch, int ExtraAllows, RuleFinding[] Findings)
{
    public bool Matches => Status == ReviewStatus.Match;
}

/// <summary>Build or compare personal Windows Computer Use rules. No file writes,
/// application control or inference about enforcement by a client.</summary>
public static class WindowsPolicy
{
    public const int MaxBytes = 1_048_576;
    public const int MaxRules = 128;
    private const int MaxFileRules = 512;
    private static readonly UTF8Encoding Utf8 = new(false, true);

    public static PolicyError Validate(IEnumerable<AppRule> rules, bool strict) =>
        ValidateList(Bounded(rules), strict);

    private static AppRule[] Bounded(IEnumerable<AppRule> rules) =>
        rules?.Take(MaxRules + 1).ToArray() ?? Array.Empty<AppRule>();

    private static PolicyError ValidateList(AppRule[] items, bool strict)
    {
        if (items.Length == 0) return PolicyError.Empty;
        if (items.Length > MaxRules) return PolicyError.TooMany;
        for (int i = 0; i < items.Length; i++)
        {
            var rule = items[i];
            if (rule == null || !rule.Valid) return PolicyError.InvalidRule;
            for (int j = 0; j < i; j++)
            {
                if (rule.SameTarget(items[j])) return PolicyError.Duplicate;
                if (rule.Overlaps(items[j])) return PolicyError.Overlap;
            }
        }
        return strict && !items.Any(x => !x.Deny) ? PolicyError.MissingAllow : PolicyError.None;
    }

    public static string Generate(IEnumerable<AppRule> rules, bool strict)
    {
        var items = Bounded(rules);
        var error = ValidateList(items, strict);
        if (error != PolicyError.None) throw new ArgumentException(error.ToString(), nameof(rules));

        var text = new StringBuilder("# Windows Computer Use. Review before merging. Skydive coverage is unverified.\n");
        if (strict) text.Append("\n[computer_use]\ndefault_app_access = \"deny\"\n");
        if (items.Any(x => x.IsPackaged))
        {
            text.Append("\n[computer_use.windows.aumids]\n");
            foreach (var rule in items.Where(x => x.IsPackaged).OrderBy(x => x.Aumid, StringComparer.Ordinal))
                text.Append(Quote(rule.Aumid)).Append(" = ").Append(Decision(rule)).Append('\n');
        }

        var exes = items.Where(x => !x.IsPackaged).OrderBy(x => x.Publisher, StringComparer.Ordinal)
            .ThenBy(x => x.Product, StringComparer.Ordinal).ThenBy(x => x.Binary, StringComparer.Ordinal);
        foreach (var rule in exes)
        {
            text.Append("\n[[computer_use.windows.exes]]\n")
                .Append("publisher_name = ").Append(Quote(rule.Publisher)).Append('\n')
                .Append("product_name = ").Append(Quote(rule.Product)).Append('\n');
            if (rule.Binary.Length > 0) text.Append("binary_name = ").Append(Quote(rule.Binary)).Append('\n');
            text.Append("access = ").Append(Decision(rule)).Append('\n');
        }
        return text.ToString();
    }

    private static string Quote(string value) => "\"" + value.Replace("\\", "\\\\").Replace("\"", "\\\"") + "\"";
    private static string Decision(AppRule rule) => rule.Deny ? "\"deny\"" : "\"allow\"";

    public static PolicyReview Review(IEnumerable<AppRule> rules, bool strict, byte[] data)
    {
        var expected = Bounded(rules);
        if (ValidateList(expected, strict) != PolicyError.None) return Failed(ReviewStatus.InvalidRules);
        if (data == null) return Failed(ReviewStatus.InvalidFile);
        if (data.Length > MaxBytes) return Failed(ReviewStatus.TooLarge);
        try
        {
            int bom = data.Length >= 3 && data[0] == 0xef && data[1] == 0xbb && data[2] == 0xbf ? 3 : 0;
            var text = Utf8.GetString(data, bom, data.Length - bom);
            if (!WithinBudget(text)) return Failed(ReviewStatus.InvalidFile);
            var doc = Toml.Parse(text);
            if (doc.HasErrors) return Failed(ReviewStatus.InvalidFile);
            var use = Section(doc.ToModel(), "computer_use");
            if (use.Keys.Any(k => k is not ("windows" or "macos" or "default_app_access")))
                return Failed(ReviewStatus.InvalidFile);
            bool defaultDeny = use.TryGetValue("default_app_access", out var value) && IsDeny(value);
            var windows = Section(use, "windows");
            var actual = ReadWindows(windows);
            var approvals = ReadApprovals(windows);
            var findings = expected.Select(rule => Compare(rule, actual, approvals)).ToArray();
            // A contrary decision is already shown on its own row.
            int extra = strict ? actual.Count(a => !a.Deny && !expected.Any(a.SameTarget)) : 0;
            bool matches = defaultDeny == strict && extra == 0 && findings.All(f => f.Status == RuleStatus.Match);
            return new PolicyReview(matches ? ReviewStatus.Match : ReviewStatus.Differences,
                defaultDeny != strict, extra, findings);
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            // TOML diagnostics may include unrelated values. Never keep or log one.
            return Failed(ReviewStatus.InvalidFile);
        }
    }

    private static PolicyReview Failed(ReviewStatus status) => new(status, false, 0, Array.Empty<RuleFinding>());

    private static RuleFinding Compare(AppRule rule, List<AppRule> actual, HashSet<string> approvals)
    {
        var matching = actual.Where(rule.Overlaps).Take(2).ToArray();
        RuleStatus status = matching.Length == 0 ? RuleStatus.Missing
            : matching.Length != 1 || !rule.SameTarget(matching[0]) ? RuleStatus.Ambiguous
            : rule.Deny == matching[0].Deny ? RuleStatus.Match : RuleStatus.Opposite;
        // A saved approval is a separate user decision. A filename match alone
        // cannot establish identity, and must never obscure an explicit opposite rule.
        if (status != RuleStatus.Opposite && rule.Deny &&
            approvals.Contains(rule.IsPackaged ? rule.Aumid : rule.Binary))
            status = RuleStatus.Ambiguous;
        // Only a local rule is returned, never the rule or source identity taken from the file.
        return new RuleFinding(rule, status);
    }

    private static TomlTable Section(TomlTable table, string name) =>
        !table.TryGetValue(name, out var value) ? new TomlTable() : value as TomlTable ?? throw new FormatException();

    private static bool IsDeny(object value) => value switch
    {
        "deny" => true,
        "allow" => false,
        _ => throw new FormatException()
    };

    private static string Field(TomlTable table, string name, bool optional = false)
    {
        if (!table.TryGetValue(name, out var value) && optional) return "";
        return value is string s && s.Length != 0 ? s : throw new FormatException();
    }

    private static HashSet<string> ReadApprovals(TomlTable windows)
    {
        var approvals = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        if (!windows.TryGetValue("always_allowed_app_ids", out var saved)) return approvals;
        if (saved is not TomlArray ids || ids.Count > MaxFileRules) throw new FormatException();
        foreach (var item in ids)
        {
            if (item is not string id || string.IsNullOrWhiteSpace(id) || id.Length > 256 ||
                id.Any(char.IsControl)) throw new FormatException();
            approvals.Add(id);
        }
        return approvals;
    }

    private static List<AppRule> ReadWindows(TomlTable windows)
    {
        var result = new List<AppRule>();
        void Add(AppRule rule)
        {
            if (result.Count >= MaxFileRules || !rule.Valid) throw new FormatException();
            result.Add(rule);
        }

        if (windows.Keys.Any(k => k is not ("aumids" or "exes" or "always_allowed_app_ids")))
            throw new FormatException();
        foreach (var pair in Section(windows, "aumids")) Add(AppRule.Packaged(pair.Key, IsDeny(pair.Value)));
        if (!windows.TryGetValue("exes", out var exeValue)) return result;

        // Both TOML array-of-tables syntax and an array of inline tables are valid.
        IEnumerable<object?> exes = exeValue switch
        {
            TomlTableArray tables => tables,
            TomlArray entries => entries,
            _ => throw new FormatException()
        };
        foreach (var entry in exes)
        {
            if (entry is not TomlTable table ||
                table.Keys.Any(k => k is not ("publisher_name" or "product_name" or "binary_name" or "access")))
                throw new FormatException();
            Add(AppRule.Executable(Field(table, "publisher_name"), Field(table, "product_name"),
                Field(table, "binary_name", optional: true), IsDeny(Field(table, "access"))));
        }
        return result;
    }

    // Tomlyn 0.20 parses arrays and inline tables recursively. Enforce resource limits
    // before invoking it. The parser alone determines the document's syntax and values.
    private static bool WithinBudget(string text)
    {
        if (text.IndexOf('\0') >= 0) return false;
        int depth = 0, dots = 0, budget = 32768;
        char quote = '\0';
        bool multi = false;
        for (int i = 0; i < text.Length; i++)
        {
            char c = text[i];
            if (quote != '\0')
            {
                if (quote == '"' && c == '\\') { i++; continue; }
                if (c != quote) continue;
                if (multi)
                {
                    int start = i;
                    while (i + 1 < text.Length && text[i + 1] == c) i++;
                    if (i - start < 2) continue;
                    if (i - start > 4) return false;
                }
                quote = '\0';
                continue;
            }

            if (c == '#')
            {
                while (i + 1 < text.Length && text[i + 1] is not ('\n' or '\r')) i++;
                continue;
            }
            if (c is '"' or '\'')
            {
                quote = c;
                multi = i + 2 < text.Length && text[i + 1] == c && text[i + 2] == c;
                if (multi) i += 2;
            }
            if (c is '[' or '{') { if (++depth > 32) return false; }
            if (c is ']' or '}') { if (--depth < 0) return false; }
            if (c == '.' && ++dots > 64) return false;
            if (c is '=' or ',' or '\n') dots = 0;
            if (char.IsLetterOrDigit(c) || c is '_' or '-') continue;
            if (c is ' ' or '\t' or '\r' && i > 0 && char.IsWhiteSpace(text[i - 1])) continue;
            if (--budget < 0) return false;
        }
        return quote == '\0' && depth == 0;
    }
}
