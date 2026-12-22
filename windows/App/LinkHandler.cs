using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using ClaudeSwitcher.Core;
using Microsoft.Win32;

namespace ClaudeSwitcher
{
    /// <summary>
    /// Offers this app to Windows as a program that can open claude:// links, only while an account signs in.
    /// Windows gives such links to the main account otherwise. Windows itself asks the user which app to use; the
    /// existing registration of Claude is never changed, and ours is deleted when the sign-in is done.
    /// </summary>
    internal static class LinkHandler
    {
        private const string ProgId = "ClaudeSwitcher.SignInLink";
        private const string ClassKey = @"Software\Classes\" + ProgId;
        private const string AppKey = @"Software\Shmilovitz\ClaudeSwitcher";

        private const string ChoiceKey = @"Software\Microsoft\Windows\Shell\Associations\UrlAssociations\claude\UserChoice";
        private const string Expires = "SignInExpiresUtc";
        public static readonly TimeSpan Limit = TimeSpan.FromMinutes(10);

        /// <summary>
        /// True while a sign-in is under way. The end time is in the registry, so it also holds when the app was
        /// killed or the PC restarted in between.
        /// </summary>
        public static bool IsActive
        {
            get
            {
                using (var key = Registry.CurrentUser.OpenSubKey(AppKey))
                    return key?.GetValue(Expires) is long ticks
                        && ticks > DateTime.UtcNow.Ticks && ticks <= (DateTime.UtcNow + Limit).Ticks;
            }
        }

        /// <summary>True when the user has set an app for claude:// links, so Windows will not ask.</summary>
        public static bool HasFixedChoice
        {
            get
            {
                using (var key = Registry.CurrentUser.OpenSubKey(ChoiceKey))
                    return key?.GetValue("ProgId") is string id && id != ProgId;
            }
        }

        public static void Register(Account account)
        {
            if (!AccountStore.IsValidId(account.Id)) throw new ArgumentException("Bad id", nameof(account));
            using (var key = Registry.CurrentUser.CreateSubKey(ClassKey))
            {
                key.SetValue("", "Claude sign-in link");
                key.SetValue("URL Protocol", "");
                using (var command = key.CreateSubKey(@"shell\open\command"))
                    command.SetValue("", $"\"{Application.ExecutablePath}\" --link {account.Id} \"%1\"");
            }
            using (var key = Registry.CurrentUser.CreateSubKey(AppKey))
                key.SetValue(Expires, (DateTime.UtcNow + Limit).Ticks, RegistryValueKind.QWord);
            using (var key = Registry.CurrentUser.CreateSubKey(AppKey + @"\Capabilities"))
            {
                key.SetValue("ApplicationName", "Claude Switcher");
                key.SetValue("ApplicationDescription", "Passes a sign-in link to the Claude account you are signing in to.");
                using (var links = key.CreateSubKey("UrlAssociations")) links.SetValue("claude", ProgId);
            }
            using (var key = Registry.CurrentUser.CreateSubKey(@"Software\RegisteredApplications"))
                key.SetValue("Claude Switcher", AppKey + @"\Capabilities");
            NotifyShell();
        }

        public static void Unregister()
        {
            Registry.CurrentUser.DeleteSubKeyTree(ClassKey, false);
            Registry.CurrentUser.DeleteSubKeyTree(AppKey, false);
            using (var key = Registry.CurrentUser.OpenSubKey(@"Software\RegisteredApplications", true))
                key?.DeleteValue("Claude Switcher", false);
            ForgetAlways();
            NotifyShell();
        }

        /// <summary>If the user chose "Always" for this app, that choice would outlive the sign-in: remove it.
        /// Someone else's choice is never touched.</summary>
        private static void ForgetAlways()
        {
            try
            {
                using (var key = Registry.CurrentUser.OpenSubKey(ChoiceKey))
                    if (key?.GetValue("ProgId") as string != ProgId) return;
                Registry.CurrentUser.DeleteSubKeyTree(ChoiceKey, false);
            }
            // Windows can protect the key. The choice then points at nothing, and Windows asks again.
            catch (Exception e) when (e is UnauthorizedAccessException || e is System.Security.SecurityException) { }
        }

        private static void NotifyShell() => SHChangeNotify(0x08000000 /* SHCNE_ASSOCCHANGED */, 0, IntPtr.Zero, IntPtr.Zero);

        [DllImport("shell32.dll")] private static extern void SHChangeNotify(int what, int flags, IntPtr a, IntPtr b);
    }
}
