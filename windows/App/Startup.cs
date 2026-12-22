using System.IO;
using System.Windows.Forms;
using Microsoft.Win32;

namespace ClaudeSwitcher
{
    /// <summary>"Open at sign-in": a value under the user's own Run key.</summary>
    internal static class Startup
    {
        private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        private const string Name = "ClaudeSwitcher";
        // Not under LinkHandler's key: that one is deleted after every sign-in.
        private const string SettingsKey = @"Software\Shmilovitz\ClaudeSwitcherSettings";
        private const string DefaultApplied = "StartupDefaultApplied";

        public static bool IsOn
        {
            get { using (var key = Registry.CurrentUser.OpenSubKey(RunKey)) return key?.GetValue(Name) != null; }
        }

        /// <summary>Starts out on. Done once, at the first start of an installed copy, so turning it off lasts.</summary>
        public static void ApplyDefault()
        {
            if (!File.Exists(Path.Combine(Application.StartupPath, "Uninstall.exe"))) return;
            using (var key = Registry.CurrentUser.CreateSubKey(SettingsKey))
            {
                if (key.GetValue(DefaultApplied) != null) return;
                key.SetValue(DefaultApplied, 1);
            }
            Set(true);
        }

        /// <summary>For the uninstaller: a later install starts fresh.</summary>
        public static void Forget()
        {
            Set(false);
            Registry.CurrentUser.DeleteSubKeyTree(SettingsKey, false);
        }

        public static void Set(bool on)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(RunKey))
                if (on) key.SetValue(Name, "\"" + Application.ExecutablePath + "\""); else key.DeleteValue(Name, false);
        }
    }
}
