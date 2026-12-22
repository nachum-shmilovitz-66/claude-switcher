using System;
using System.Collections.Generic;
using System.Linq;

namespace ClaudeSwitcher.Core
{
    /// <summary>Rules for Claude's command line and for claude:// links.</summary>
    public static class CommandLine
    {
        public const string FolderSwitch = "--user-data-dir=";
        /// <summary>The links Claude itself accepts as the end of a sign-in: host, then first part of the path.</summary>
        private static readonly string[] Endings = { "login/google-auth", "claude.ai/magic-link", "claude.ai/sso-callback" };

        /// <summary>True for Claude's main process; its helpers carry --type=.</summary>
        public static bool IsMainProcess(IEnumerable<string> arguments) =>
            !arguments.Any(a => a.StartsWith("--type=", StringComparison.Ordinal));

        public static string? DataFolder(IEnumerable<string> arguments) =>
            arguments.LastOrDefault(a => a.StartsWith(FolderSwitch, StringComparison.Ordinal))?.Substring(FolderSwitch.Length);

        /// <summary>
        /// The arguments that open an account, optionally with a link. The switch comes first: Electron refuses
        /// switches that follow a URL. Quotes can't occur in a folder path or in a checked link.
        /// </summary>
        public static string For(string? folder, string? link)
        {
            if (folder != null && (folder.IndexOf('"') >= 0 || folder.EndsWith("\\", StringComparison.Ordinal)))
                throw new ArgumentException("Not a usable folder.", nameof(folder));
            if (link != null && !IsSafeLink(link)) throw new ArgumentException("Not a claude:// link.", nameof(link));
            var parts = new List<string>();
            if (folder != null) parts.Add("\"" + FolderSwitch + folder + "\"");
            if (link != null) parts.Add("\"" + link + "\"");
            return string.Join(" ", parts);
        }

        /// <summary>A claude:// link that is safe to pass as one argument: plain ASCII, no quotes, spaces or backslashes.
        /// Any web page can open such a link, so nothing else is accepted.</summary>
        public static bool IsSafeLink(string? link) =>
            link != null && link.Length <= 16384
            && link.StartsWith("claude://", StringComparison.OrdinalIgnoreCase)
            && link.All(c => c > ' ' && c < 127 && c != '"' && c != '\\')
            && Uri.TryCreate(link, UriKind.Absolute, out _);

        /// <summary>True for a link that finishes a sign-in, so the switcher can stop taking links.</summary>
        public static bool FinishesSignIn(string link)
        {
            if (!IsSafeLink(link)) return false;
            var uri = new Uri(link);
            var parts = uri.AbsolutePath.Split('/');
            return parts.Length > 1 && Endings.Contains((uri.Host + "/" + parts[1]).ToLowerInvariant());
        }
    }
}
