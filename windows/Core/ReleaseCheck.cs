using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.Serialization;
using System.Runtime.Serialization.Json;
using System.Text;

namespace ClaudeSwitcher.Core
{
    /// <summary>
    /// What to ask GitHub about this app's releases, and how to read the answer. The request itself is made by
    /// UpdateChecker in the app, the only network code there is.
    /// </summary>
    public static class ReleaseCheck
    {
        public enum Answer { Unusable, UpToDate, Newer }

        /// <summary>The list and not only the latest one: a release can be for one system only, and then an earlier one counts.</summary>
        public const string Releases = "https://api.github.com/repos/nachum-shmilovitz-66/claude-switcher/releases?per_page=30";

        /// <summary>Built from the version alone, so an answer can never choose which page opens.</summary>
        public static string? PageOf(string version)
        {
            var clean = VersionOf(version);
            return clean == null ? null : "https://github.com/nachum-shmilovitz-66/claude-switcher/releases/tag/v" + clean;
        }

        /// <summary>
        /// Unusable is not the same as up to date. Only releases with a file for this system count.
        /// </summary>
        public static Answer Read(int status, string body, string current, string fileEnding, out string newer)
        {
            newer = "";
            var mine = VersionOf(current);
            var released = (status == 200 ? Parse(body) : null)?.Where(r =>
                r?.Files != null && !r.IsDraft && !r.IsPrerelease && VersionOf(r.Tag) != null).ToList();
            if (mine == null || released == null || released.Count == 0) return Answer.Unusable;
            var newest = released.Where(r => r!.Files!.Any(f => f?.Name?.EndsWith(fileEnding, StringComparison.Ordinal) == true))
                .Select(r => VersionOf(r!.Tag)).Max();
            if (newest == null || newest <= mine) return Answer.UpToDate;
            newer = newest.ToString();
            return Answer.Newer;
        }

        /// <summary>Once a day, counted from the last real answer: a failed check doesn't count.</summary>
        public static bool IsDue(DateTime? lastAnswerUtc, DateTime nowUtc) =>
            lastAnswerUtc == null || nowUtc - lastAnswerUtc >= TimeSpan.FromDays(1) || nowUtc < lastAnswerUtc;   // or the clock was set back

        /// <summary>"v1.2.3" or "1.2.3"; null for anything else.</summary>
        private static Version? VersionOf(string? text)
        {
            if (text == null) return null;
            var parts = (text.StartsWith("v", StringComparison.Ordinal) ? text.Substring(1) : text).Split('.');
            if (parts.Length != 3 || !parts.All(p => p.Length >= 1 && p.Length <= 6 && p.All(c => c >= '0' && c <= '9'))) return null;
            var numbers = parts.Select(p => int.Parse(p, CultureInfo.InvariantCulture)).ToArray();
            return new Version(numbers[0], numbers[1], numbers[2]);
        }

        private static List<Release?>? Parse(string body)
        {
            try
            {
                using (var stream = new MemoryStream(Encoding.UTF8.GetBytes(body)))
                    return new DataContractJsonSerializer(typeof(List<Release>)).ReadObject(stream) as List<Release?>;
            }
            catch (Exception e) when (!(e is OutOfMemoryException)) { return null; }
        }

        [DataContract]
        private sealed class Release
        {
            [DataMember(Name = "tag_name")] public string? Tag { get; set; }
            [DataMember(Name = "draft")] public bool IsDraft { get; set; }
            [DataMember(Name = "prerelease")] public bool IsPrerelease { get; set; }
            [DataMember(Name = "assets")] public List<ReleaseFile>? Files { get; set; }
        }

        [DataContract]
        private sealed class ReleaseFile
        {
            [DataMember(Name = "name")] public string? Name { get; set; }
        }
    }
}
