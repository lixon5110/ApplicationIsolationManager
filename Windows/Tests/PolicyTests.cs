using System;
using System.Linq;
using System.Text;

namespace Guard.Tests;

internal static class PolicyTests
{
    private static readonly AppRule Desktop = AppRule.Executable("CN=Example Publisher, O=Example Ltd, C=US",
        "Guard Test Chat", "TestChat.exe");
    private static readonly AppRule Store = AppRule.Packaged("Example.Chat_123456789abcd!App");
    private static readonly AppRule Editor = AppRule.Packaged("Example.Editor_123456789abcd!Editor", false);

    private static PolicyReview Review(string text, params AppRule[] rules) =>
        WindowsPolicy.Review(rules, false, Encoding.UTF8.GetBytes(text));

    public static void Run()
    {
        ValidateIdentities();
        GenerateAndReview();
        CompareIntent();
        RejectBadFiles();
    }

    private static void ValidateIdentities()
    {
        Check.That(Desktop.Valid && Store.Valid && Editor.Valid && !Desktop.IsPackaged && Store.IsPackaged,
            "Signed desktop and packaged rule shapes");
        Check.That(new[] { "", "Example", "!App", "Example!", "A!Z!Y", "foo bar!x", "A!X*",
            "A!X\n", "A!X\"", new string('A', 127) + "!B" }.All(id => !AppRule.Packaged(id).Valid),
            "Malformed packaged identifiers are rejected");
        Check.That(new[]
        {
            Desktop with { Publisher = "Example Publisher" }, Desktop with { Publisher = "CN=" },
            Desktop with { Publisher = "CN=Example\nfoo" }, Desktop with { Product = "" },
            Desktop with { Product = "Example\u202E" }, Desktop with { Product = "X\ud800" },
            Desktop with { Product = "X\ufffe" },
            Desktop with { Product = new string('x', 257) }, Desktop with { Binary = "not*.exe" },
            Desktop with { Binary = @"C:\Chat\App.exe" }, Desktop with { Binary = "../App.exe" },
            Desktop with { Binary = null! }, Desktop with { Aumid = Store.Aumid }
        }.All(rule => !rule.Valid), "Mixed identities, unsafe metadata and paths are rejected");
        Check.That(WindowsPolicy.Validate(Array.Empty<AppRule>(), false) == PolicyError.Empty &&
                   WindowsPolicy.Validate(new[] { new AppRule() }, false) == PolicyError.InvalidRule,
            "An incomplete policy cannot be exported");
        Check.That(WindowsPolicy.Validate(Enumerable.Repeat(Store, WindowsPolicy.MaxRules + 1), false) ==
                   PolicyError.TooMany, "The local policy has a bounded rule count");
        Check.That(WindowsPolicy.Validate(new[] { Store, Store with { Deny = false } }, false) == PolicyError.Duplicate &&
                   WindowsPolicy.Validate(new[] { Desktop, Desktop with { Binary = "testchat.EXE" } }, false) ==
                   PolicyError.Duplicate, "Duplicate IDs also catch OriginalFilename casing variants");
        Check.That(WindowsPolicy.Validate(new[] { Desktop, Desktop with { Binary = "" } }, false) == PolicyError.Overlap &&
                   WindowsPolicy.Validate(new[] { Store, Store with { Aumid = Store.Aumid.ToLowerInvariant() } }, false) ==
                   PolicyError.Overlap, "Broad and confusing local identities cannot overlap");
        Check.That(WindowsPolicy.Validate(new[] { Desktop, Desktop with { Binary = "Helper.exe" } }, false) ==
                   PolicyError.None, "Two signed binaries of one product can have independent rules");
        Check.That(WindowsPolicy.Validate(new[] { Store }, true) == PolicyError.MissingAllow,
            "Strict mode requires a reviewed allow entry");
        Check.Throws<ArgumentException>(() => WindowsPolicy.Generate(new[] { Store }, true),
            "Invalid rules cannot produce an export");
    }

    private static void GenerateAndReview()
    {
        var file = new VerifiedFile(@"C:\Users\Example\Private.exe", Desktop.Publisher, Desktop.Product,
            Desktop.Binary, new string('b', 64));
        var local = AppRule.FromFile(file);
        var normal = WindowsPolicy.Generate(new[] { local }, false);
        Check.That(local == Desktop && !normal.Contains(file.Digest) && !normal.Contains("Private.exe") &&
                   normal.Contains("binary_name = \"TestChat.exe\"") && !normal.Contains("default_app_access"),
            "Desktop policy uses only signed fields and leaves the global default unchanged");
        var rules = new[] { Desktop, Store, Editor };
        var strict = WindowsPolicy.Generate(rules, true);
        Check.That(strict == WindowsPolicy.Generate(rules.Reverse(), true) && strict.EndsWith("\n", StringComparison.Ordinal) &&
                   strict.Contains("default_app_access = \"deny\"") && strict.Contains(Editor.Aumid + "\" = \"allow\""),
            "Strict mode sorts deterministically and emits the default and exceptions");
        Check.That(WindowsPolicy.Review(rules, true, Encoding.UTF8.GetBytes(strict)).Matches &&
                   Review(WindowsPolicy.Generate(rules, false), rules).Matches,
            "Both ordinary and strict policies round trip, including explicit allow rules");
        var broad = Desktop with { Binary = "", Publisher = "CN=\"Test, Demo\", O=Research, C=US",
            Product = "测试 \"title\" \\ [demo] #1" };
        var escaped = WindowsPolicy.Generate(new[] { broad }, false);
        Check.That(!escaped.Contains("binary_name") && Review(escaped, broad).Matches,
            "Quotes, backslashes and Unicode round trip without a binary selector");
        var max = Enumerable.Range(1, WindowsPolicy.MaxRules)
            .Select(i => Desktop with { Product = "测试" + i }).ToArray();
        Check.That(Review(WindowsPolicy.Generate(max, false), max).Matches,
            "The maximum supported number of local executable entries round trips");
        var bytes = Encoding.UTF8.GetBytes("\uFEFF" + normal.Replace("\n", "\r\n"));
        var before = (byte[])bytes.Clone();
        Check.That(WindowsPolicy.Review(new[] { Desktop }, false, bytes).Matches && bytes.SequenceEqual(before),
            "Windows line endings and UTF-8 BOM are accepted without mutating file bytes");
        string inline = "[computer_use.windows]\nexes=[{publisher_name='" + Desktop.Publisher +
            "',product_name='" + Desktop.Product + "',binary_name='testchat.EXE',access='deny'}]";
        Check.That(Review(inline, Desktop).Matches, "Inline executable rules use case-insensitive OriginalFilename");
        Check.That(Review("computer_use.windows.aumids.'" + Store.Aumid + "'='deny'", Store).Matches,
            "Dotted TOML with an explicitly quoted packaged ID is accepted");
    }

    private static void CompareIntent()
    {
        var normal = WindowsPolicy.Generate(new[] { Desktop }, false);
        var opposite = normal.Replace("access = \"deny\"", "access = \"allow\"");
        var report = Review(opposite, Store, Desktop);
        Check.That(!report.Matches && report.Status == ReviewStatus.Differences && report.ExtraAllows == 0 &&
                   report.Findings.SequenceEqual(new[] { new RuleFinding(Store, RuleStatus.Missing),
                       new RuleFinding(Desktop, RuleStatus.Opposite) }),
            "Mixed findings retain local order and distinguish missing and opposite decisions");
        Check.That(Review(normal.Replace(Desktop.Product, Desktop.Product.ToLowerInvariant()), Desktop)
                       .Findings.Single().Status == RuleStatus.Ambiguous &&
                   Review(normal.Replace(Desktop.Publisher, Desktop.Publisher.ToUpperInvariant()), Desktop)
                       .Findings.Single().Status == RuleStatus.Ambiguous,
            "Publisher and ProductName require exact spelling");
        var broad = WindowsPolicy.Generate(new[] { Desktop with { Binary = "" } }, false);
        Check.That(new[] { normal + normal, normal + opposite, broad, normal + broad }
                       .All(text => Review(text, Desktop).Findings.Single().Status == RuleStatus.Ambiguous),
            "Duplicate, conflicting and broader executable rules require review");
        Check.That(Review(normal, Desktop with { Binary = "Another.exe" }).Findings.Single().Status == RuleStatus.Missing,
            "An unrelated signed binary does not cover the expected binary");
        var tagged = WindowsPolicy.Generate(new[] { Store }, false);
        Check.That(Review(tagged.ToLowerInvariant(), Store).Findings.Single().Status == RuleStatus.Ambiguous,
            "Packaged IDs must match exact case");
        var mixed = WindowsPolicy.Generate(new[] { Store, Editor, Desktop with { Deny = false } }, true);
        var strict = WindowsPolicy.Review(new[] { Store, Editor }, true, Encoding.UTF8.GetBytes(mixed));
        Check.That(strict.ExtraAllows == 1 && !strict.DefaultMismatch && !strict.Matches &&
                   strict.Findings.All(f => f.Status == RuleStatus.Match) &&
                   !strict.Findings.Any(f => f.Rule.Publisher == Desktop.Publisher),
            "Strict mode flags an extra allow without returning unrelated records");
        var contradictory = WindowsPolicy.Review(new[] { Store, Editor, Desktop }, true, Encoding.UTF8.GetBytes(mixed));
        Check.That(contradictory.ExtraAllows == 0 && !contradictory.Matches &&
                   contradictory.Findings.Last().Status == RuleStatus.Opposite,
            "An opposite decision is not also an additional allow entry");
        Check.That(Review(mixed, Store, Editor).DefaultMismatch &&
                   WindowsPolicy.Review(new[] { Store, Editor }, true, Encoding.UTF8.GetBytes(tagged)).DefaultMismatch,
            "An unexpected or missing global default is reported independently");
        var fake = "message = '''\n" + tagged + "'''\n# " + Store.Aumid + "\n[profiles.test]\nsetting='secret-sample'";
        Check.That(Review(fake, Store).Findings.Single() == new RuleFinding(Store, RuleStatus.Missing),
            "Comments, multiline strings and unrelated settings cannot supply a policy");
        Check.That(Review("[profiles.test.computer_use.windows.aumids]\n'" + Store.Aumid + "'='deny'", Store)
                       .Findings.Single().Status == RuleStatus.Missing,
            "A profile rule does not count as the top-level rule");
        Check.That(Review("[computer_use]\ndefault_app_access='allow'\n[computer_use.macos.bundle_ids]\n" +
                   "'local.example.App'='deny'\n" + tagged, Store).Matches,
            "Explicit ordinary default and independent macOS rules can coexist");
        const string approvals = "[computer_use.windows]\nalways_allowed_app_ids = ";
        Check.That(Review(approvals + "['Other.exe']\n" + normal, Desktop).Matches &&
                   Review(approvals + "['TESTCHAT.EXE']\n" + normal, Desktop).Findings.Single().Status ==
                   RuleStatus.Ambiguous && Review(approvals + "['TestChat.exe']\n" + opposite, Desktop)
                       .Findings.Single().Status == RuleStatus.Opposite &&
                   Review(approvals + "['" + Store.Aumid + "']\n" + tagged, Store)
                       .Findings.Single().Status == RuleStatus.Ambiguous,
            "Saved approvals for a denied filename or package prompt review without inferring access");
        Check.That(Review(approvals + "['" + Editor.Aumid + "']", Editor)
                       .Findings.Single().Status == RuleStatus.Missing,
            "Saved approvals cannot fulfill an explicit allow rule");
    }

    private static void RejectBadFiles()
    {
        const string section = "[computer_use.windows]\n";
        var invalid = new[]
        {
            "computer_use=1", "[computer_use]\ndefault_app_access=true", "computer_use.windows='bad'",
            "computer_use.default_app_acess='deny'",
            section + "exes=['not a table']", section + "exes={}", section + "exes=[{product_name='Test'}]",
            section + "always_allowed_app_ids=[1]", section + "always_allowed_app_ids=true",
            section + "aumids=9", section + "aumids={'A!B'='other'}", section + "aumids={'A!B'='deny','A!B'='deny'}",
            section + "exe=[]", section + "exes=[{publisher_name='CN=X',product_name='Test',binary_name='',access='allow'}]",
            section + "exes=[{publisher_name='CN=X',product_name='Test',access='deny',unexpected=true}]",
            "[irrelevant]\nkey='secret-sample'\nkey=4", "s='unfinished", "x='\0'",
            "x=" + new string('[', 5000) + "1" + new string(']', 5000),
            string.Concat(Enumerable.Repeat("key.", 10000)) + "x=1"
        };
        Check.That(invalid.All(s => Review(s, Store) is { Status: ReviewStatus.InvalidFile, Findings.Length: 0 }),
            "Invalid TOML, untrusted decisions, excessive nesting and bad table shapes fail without findings");
        Check.That(Review("", Store).Findings.Single().Status == RuleStatus.Missing &&
                   Review("", Array.Empty<AppRule>()).Status == ReviewStatus.InvalidRules,
            "An empty selected file differs from an empty local policy");
        Check.That(WindowsPolicy.Review(new[] { Store }, false, new byte[] { 0xff, 0xfe }).Status ==
                   ReviewStatus.InvalidFile, "Malformed UTF-8 is rejected");
        var max = Encoding.UTF8.GetBytes("#" + new string('x', WindowsPolicy.MaxBytes - 1));
        Check.That(WindowsPolicy.Review(new[] { Store }, false, max).Status == ReviewStatus.Differences &&
                   WindowsPolicy.Review(new[] { Store }, false, new byte[max.Length + 1]).Status == ReviewStatus.TooLarge,
            "Files at the 1 MiB boundary are accepted and oversized files are rejected");
    }
}
