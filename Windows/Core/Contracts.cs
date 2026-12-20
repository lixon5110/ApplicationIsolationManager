using System;
using System.IO;
using System.Linq;

#if NETFRAMEWORK
namespace System.Runtime.CompilerServices
{
    public static class IsExternalInit { }
}
#endif

namespace Guard
{
    public enum AppRole { Chat, Controller }
    public enum GuardMode { Observe, Remind, AutoQuit }

    public static class Names
    {
        private static readonly string[] chats = { "WeChat", "Weixin" };
        private static readonly string[] controllers = { "Skydive", "SkydiveHelper", "Skydive Helper" };
        private static readonly string[] hosts = { "Codex", "ChatGPT" };

        private static bool Is(string value, string[] names) =>
            names.Any(name => string.Equals(value, name, StringComparison.OrdinalIgnoreCase)
                           || string.Equals(value, name + ".exe", StringComparison.OrdinalIgnoreCase));

        public static bool Matches(string fileName, AppRole role) => role switch
        {
            AppRole.Chat => Is(fileName, chats),
            AppRole.Controller => Is(fileName, controllers),
            _ => false
        };

        public static bool IsHost(string fileName) => Is(fileName, hosts);

        // Only local, rooted drive paths. No UNC/device paths, alternate streams,
        // traversal or control characters in fields displayed at confirmation.
        public static bool IsLocalPath(string path)
        {
            if (!Text(path, 32766) || path.Length < 4 || path[1] != ':' || path[2] != '\\' ||
                !(path[0] >= 'A' && path[0] <= 'Z' || path[0] >= 'a' && path[0] <= 'z')) return false;
            var rest = path.Substring(3);
            return rest.IndexOfAny(new[] { ':', '/', '*', '?', '<', '>', '"', '|' }) < 0 &&
                rest.Split('\\').All(s => s.Length > 0 && !s.EndsWith(".", StringComparison.Ordinal)
                                                      && !s.EndsWith(" ", StringComparison.Ordinal));
        }

        internal static bool Text(string value, int limit) =>
            !string.IsNullOrWhiteSpace(value) && value.Length <= limit &&
            !value.Any(c => char.IsControl(c) || char.GetUnicodeCategory(c) == System.Globalization.UnicodeCategory.Format);
    }

    public sealed record AppInstance(int Pid, long StartedUtcTicks, string Name, bool HasWindow);
    public sealed record MonitorSnapshot(bool Available, AppInstance[] Chats, AppInstance[] Controllers, bool HostSeen)
    {
        public static MonitorSnapshot Unknown => new(false, Array.Empty<AppInstance>(), Array.Empty<AppInstance>(), false);
        public bool Overlap => Available && Chats.Length > 0 && Controllers.Length > 0;
    }

    public sealed record VerifiedFile(string Path, string Publisher, string Product, string OriginalName, string Digest)
    {
        public string FileName => string.IsNullOrEmpty(Path) ? "" : Path.Substring(Path.LastIndexOf('\\') + 1);

        public bool ValidFor(AppRole role) =>
            Names.IsLocalPath(Path) && Names.Text(Publisher, 2048) && Names.Text(Product, 256) &&
            Names.Text(OriginalName, 256) && FileName.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) &&
            Names.Matches(FileName, role) && Names.Matches(OriginalName, role) &&
            Digest != null && Digest.Length == 64 && Digest.All(Uri.IsHexDigit);
    }

    public sealed record PairBinding(VerifiedFile Chat, VerifiedFile Controller)
    {
        public bool Valid => Chat != null && Controller != null &&
            Chat.ValidFor(AppRole.Chat) && Controller.ValidFor(AppRole.Controller);
    }
}
