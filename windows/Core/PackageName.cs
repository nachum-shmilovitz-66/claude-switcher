using System;
using System.Collections.Generic;
using System.Linq;

namespace ClaudeSwitcher.Core
{
    /// <summary>Full names of the Claude Store-style package, for example Claude_1.2.3.0_x64__pzs8sxrjxfjjc.</summary>
    public static class PackageName
    {
        /// <summary>The last part is a hash of Anthropic's signing identity, so another publisher can't have it.</summary>
        public const string Family = "Claude_pzs8sxrjxfjjc";

        public static Version? VersionOf(string fullName)
        {
            var parts = fullName.Split('_');
            // The fourth part names a resource package, which holds no program.
            return parts.Length == 5 && parts[0] == "Claude" && parts[3] == "" && parts[4] == "pzs8sxrjxfjjc"
                && Version.TryParse(parts[1], out var version) ? version : null;
        }

        public static IEnumerable<string> NewestFirst(IEnumerable<string> fullNames) =>
            fullNames.Where(n => VersionOf(n) != null).OrderByDescending(VersionOf);
    }
}
