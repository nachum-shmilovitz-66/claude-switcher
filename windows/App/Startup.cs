using System;
using System.IO;
using System.Security;
using System.Windows.Forms;
using Microsoft.Win32;

namespace ClaudeSwitcher
{
    /// <summary>"Open at sign-in": a value under the user's own Run key.</summary>
    internal static class Startup
    {
        private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        private const string Name = "ClaudeSwitcher";
        // Where Windows notes that the user turned an entry off in Task Manager or Settings: an odd first byte.
        private const string ApprovedKey = @"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";
        // Not under LinkHandler's key: that one is deleted after every sign-in.
        internal const string SettingsKey = @"Software\Shmilovitz\ClaudeSwitcherSettings";
        private const string DefaultApplied = "StartupDefaultApplied";

        public static bool IsOn
        {
            get
            {
                using (var key = Registry.CurrentUser.OpenSubKey(RunKey)) if (key?.GetValue(Name) == null) return false;
                using (var key = Registry.CurrentUser.OpenSubKey(ApprovedKey))
                    return !(key?.GetValue(Name) is byte[] state && state.Length > 0 && state[0] % 2 == 1);
            }
        }

        /// <summary>Starts out on. Done once, at the first start of an installed copy, so turning it off lasts.</summary>
        public static void ApplyDefault()
        {
            if (!File.Exists(Path.Combine(Application.StartupPath, "Uninstall.exe"))) return;
            try
            {
                using (var key = Registry.CurrentUser.OpenSubKey(SettingsKey)) if (key?.GetValue(DefaultApplied) != null) return;
                Choose(true);
            }
            // A PC that protects these keys must not stop the app from starting.
            catch (Exception e) when (e is UnauthorizedAccessException || e is SecurityException || e is IOException) { }
        }

        /// <summary>Sets it and remembers that it was decided, so the default never overrides the user.</summary>
        public static void Choose(bool on)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(SettingsKey)) key.SetValue(DefaultApplied, 1);
            Set(on);
        }

        /// <summary>For the uninstaller: a later install starts fresh.</summary>
        public static void Forget()
        {
            Set(false);
            Registry.CurrentUser.DeleteSubKeyTree(SettingsKey, false);
        }

        private static void Set(bool on)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(RunKey))
                if (on) key.SetValue(Name, "\"" + Application.ExecutablePath + "\""); else key.DeleteValue(Name, false);
            using (var key = Registry.CurrentUser.OpenSubKey(ApprovedKey, true)) key?.DeleteValue(Name, false);
        }
    }
}
