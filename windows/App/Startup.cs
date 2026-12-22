using System.Windows.Forms;
using Microsoft.Win32;

namespace ClaudeSwitcher
{
    /// <summary>"Open at sign-in": a value under the user's own Run key.</summary>
    internal static class Startup
    {
        private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        private const string Name = "ClaudeSwitcher";

        public static bool IsOn
        {
            get { using (var key = Registry.CurrentUser.OpenSubKey(RunKey)) return key?.GetValue(Name) != null; }
        }

        public static void Set(bool on)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(RunKey))
                if (on) key.SetValue(Name, "\"" + Application.ExecutablePath + "\""); else key.DeleteValue(Name, false);
        }
    }
}
