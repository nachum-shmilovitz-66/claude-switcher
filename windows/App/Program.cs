using System;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;
using ClaudeSwitcher.Core;

// Load Windows' own DLLs from System32 only, never from the folder the program happens to be in.
[assembly: System.Runtime.InteropServices.DefaultDllImportSearchPaths(System.Runtime.InteropServices.DllImportSearchPath.System32)]

namespace ClaudeSwitcher
{
    internal static class Program
    {
        public const string Title = "Claude Switcher";
        public static string AppData => Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        public static string Version => Assembly.GetExecutingAssembly().GetName().Version.ToString(3);

        [STAThread]
        private static int Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            try { return args.Length > 0 ? RunCommand(args) : RunTray(); }
            catch (Exception e) when (!(e is OutOfMemoryException))
            {
                // A silent uninstall must not wait for a click.
                if (args.Length == 0 || args[0] == "--link") Warn(e.Message);
                return 3;
            }
        }

        private static AccountStore OpenStore() => new AccountStore(AppData, ClaudeApp.PackagedAppData);

        public static void Warn(string text) => MessageBox.Show(text, Title, MessageBoxButtons.OK, MessageBoxIcon.Warning);

        private static int RunTray()
        {
            using (var mutex = new Mutex(true, @"Local\ClaudeSwitcher.Tray", out var first))
            {
                if (!first)
                {
                    MessageBox.Show("Claude Switcher is already running. Click its icon next to the clock.", Title);
                    return 0;
                }
                Startup.ApplyDefault();
                Application.Run(new Tray(OpenStore()));
                GC.KeepAlive(mutex);
            }
            return 0;
        }

        private static int RunCommand(string[] args)
        {
            // Started by Windows for a claude:// link during a sign-in. A web page chooses the link, so anything that
            // doesn't have exactly this shape is refused.
            if (args.Length == 3 && args[0] == "--link" && AccountStore.IsValidId(args[1]) && CommandLine.IsSafeLink(args[2]))
                return PassLink(args[1], args[2]);
            if (args.Length == 1 && args[0] == "--uninstall") { LinkHandler.Unregister(); Startup.Forget(); return 0; }
            if (args.Length == 1 && args[0] == "--check") return ClaudeApp.Find() == null ? 2 : 0;
            return 1;
        }

        private static int PassLink(string id, string link)
        {
            if (!LinkHandler.IsActive)
            {
                LinkHandler.Unregister();
                Warn("This sign-in took too long, so its link was not used. Start it again from Claude Switcher.");
                return 4;
            }
            var store = OpenStore();
            var account = store.Find(id);
            var claude = ClaudeApp.Find();
            if (account == null || claude == null)
            {
                Warn("The sign-in link didn't reach Claude: the account or the Claude app wasn't found.");
                return 2;
            }
            claude.Open(store.FolderOf(account), link);
            if (CommandLine.FinishesSignIn(link)) LinkHandler.Unregister();
            return 0;
        }
    }
}
