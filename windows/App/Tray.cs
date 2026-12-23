using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Windows.Forms;
using ClaudeSwitcher.Core;
using Microsoft.VisualBasic.FileIO;

namespace ClaudeSwitcher
{
    /// <summary>The icon next to the clock and its menu.</summary>
    internal sealed class Tray : ApplicationContext
    {
        private readonly AccountStore store;
        private readonly NotifyIcon icon;
        private readonly ContextMenuStrip menu = new ContextMenuStrip();
        private readonly Timer timer = new Timer { Interval = 2000 };
        private readonly UpdateChecker updates;
        private Account? signingIn;
        private bool offering;
        private static int busy;   // actions under way, which may have a dialog open

        public Tray(AccountStore store)
        {
            this.store = store;
            LinkHandler.Unregister();   // left over if the app was killed during a sign-in
            using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("app.ico"))
                icon = new NotifyIcon { Icon = new Icon(stream, SystemInformation.SmallIconSize), Text = "Switch Claude accounts", ContextMenuStrip = menu, Visible = true };
            // The menu opens on a left click too, like the menu bar icon on a Mac.
            icon.MouseUp += (s, e) =>
            {
                if (e.Button == MouseButtons.Left)
                    typeof(NotifyIcon).GetMethod("ShowContextMenu", BindingFlags.Instance | BindingFlags.NonPublic)?.Invoke(icon, null);
            };
            menu.Opening += (s, e) => { Try(Fill); e.Cancel = false; };
            timer.Tick += (s, e) => { if (!LinkHandler.IsActive) Try(EndSignIn); };
            updates = new UpdateChecker(version =>
            {
                if (signingIn == null && busy == 0) Try(() => Offer(version));   // not over a dialog or a sign-in
            });
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) { EndSignIn(); icon.Visible = false; icon.Dispose(); menu.Dispose(); timer.Dispose(); updates.Dispose(); }
            base.Dispose(disposing);
        }

        private void Fill()
        {
            menu.Items.Clear();
            var claude = ClaudeApp.Find();
            if (claude == null)
                menu.Items.Add(new ToolStripMenuItem("Claude isn't installed") { Enabled = false });
            else
            {
                var running = RunningIds(claude);
                foreach (var account in store.Listed)
                {
                    var isOpen = running.Contains(account.Id);
                    var item = Item(Escape(account.Name), () => claude.Open(store.FolderOf(account), null));
                    item.Image = Dot(isOpen);
                    item.ToolTipText = isOpen ? "Open. Click to switch to it." : "Not open. Click to start it.";
                    menu.Items.Add(item);
                }
                if (store.Listed.Count > 0) menu.Items.Add(new ToolStripSeparator());
                if (signingIn != null)
                {
                    menu.Items.Add(new ToolStripMenuItem($"Waiting for the browser sign-in of \"{Escape(signingIn.Name)}\"") { Enabled = false });
                    menu.Items.Add(Item("Stop waiting", EndSignIn));
                    menu.Items.Add(new ToolStripSeparator());
                }
                menu.Items.Add(Item("Add account...", () => Add(claude)));
                if (store.Listed.Count > 0)
                {
                    var manage = new ToolStripMenuItem("Manage");
                    foreach (var account in store.Listed) manage.DropDownItems.Add(ManageItem(claude, account));
                    menu.Items.Add(manage);
                }
            }
            menu.Items.Add(new ToolStripSeparator());
            var startup = Item("Open when Windows starts", () => Startup.Choose(!Startup.IsOn));
            startup.Checked = Startup.IsOn;
            menu.Items.Add(startup);
            var automatic = Item("Check for updates automatically", () => updates.Choose(!updates.IsOn));
            automatic.Checked = updates.IsOn;
            menu.Items.Add(automatic);
            if (updates.Newer is string newer) menu.Items.Add(Item($"Claude Switcher {newer} is available...", () => Offer(newer)));
            var check = Item(updates.IsChecking ? "Checking for updates..." : "Check for updates...", CheckForUpdates);
            check.Enabled = !updates.IsChecking;
            menu.Items.Add(check);
            menu.Items.Add(Item("About", () => MessageBox.Show(
                $"Claude Switcher {Program.Version}\nBy Shmilovitz\n\nNot made by or affiliated with Anthropic.", Program.Title)));
            menu.Items.Add(Item("Quit Claude Switcher", ExitThread));
        }

        private ToolStripMenuItem ManageItem(ClaudeApp claude, Account account)
        {
            var entry = new ToolStripMenuItem(Escape(account.Name));
            entry.DropDownItems.Add(Item("Rename...", () =>
            {
                var name = NameDialog.Ask("Rename account", "New name:", "Rename", account.Name);
                if (name != null) store.Rename(account.Id, name);
            }));
            if (account.IsMain) return entry;   // Windows already gives sign-in links to the main account
            entry.DropDownItems.Add(Item("Sign in with the browser...", () => SignIn(claude, account)));
            entry.DropDownItems.Add(Item("Show data folder", () => OpenFolder(account)));
            entry.DropDownItems.Add(new ToolStripSeparator());
            entry.DropDownItems.Add(Item("Remove...", () => Remove(claude, account)));
            return entry;
        }

        private HashSet<string> RunningIds(ClaudeApp claude) =>
            new HashSet<string>(claude.RunningFolders().Select(f => store.FindByFolder(f)?.Id).Where(id => id != null).Select(id => id!));

        private void Add(ClaudeApp claude)
        {
            if (!NoOtherSignIn(null)) return;
            var others = store.Listed.Count > 0 ? "Your other accounts stay signed in."
                : $"The Claude you use now is already included, as {store.Accounts[0].Name}: add only your other account.";
            var name = NameDialog.Ask("Add an account", "Name it, for example Work or Private. Claude then opens a new window where "
                + "you sign in once. " + others, "Add", "");
            if (name != null) SignIn(claude, store.Add(name));
        }

        /// <summary>One sign-in at a time: a link doesn't say which account it is for.</summary>
        private bool NoOtherSignIn(Account? account)
        {
            if (signingIn == null || signingIn.Id == account?.Id) return true;
            Program.Warn($"\"{signingIn.Name}\" is still signing in. Finish that first, or choose Stop waiting in the menu.");
            return false;
        }

        private void SignIn(ClaudeApp claude, Account account)
        {
            if (!NoOtherSignIn(account)) return;
            claude.Open(store.FolderOf(account), null);
            LinkHandler.Register(account);
            signingIn = account;
            timer.Start();
            if (LinkHandler.HasFixedChoice)
                Program.Warn("Windows is set to open Claude links with one fixed app, so the browser sign-in would reach your main "
                    + "account. Sign in with the code from Claude's email instead, or choose Claude Switcher for the CLAUDE link type "
                    + "under Settings > Apps > Default apps, and change it back afterwards.");
            else
                icon.ShowBalloonTip(10000, "Sign in to " + account.Name,
                    "After the browser sign-in, Windows asks which app opens the link: choose Claude Switcher, just once.", ToolTipIcon.Info);
        }

        private void EndSignIn()
        {
            timer.Stop();
            if (signingIn == null) return;
            signingIn = null;
            LinkHandler.Unregister();
        }

        private void OpenFolder(Account account)
        {
            var folder = store.ExistingFolders(account).LastOrDefault() ?? throw new DirectoryNotFoundException("The account has no data yet.");
            using (Process.Start(new ProcessStartInfo(folder) { UseShellExecute = true })) { }
        }

        private void Remove(ClaudeApp claude, Account account)
        {
            if (account.IsMain) return;
            var isOpen = IsOpen(claude, account);
            if (MessageBox.Show($"Remove \"{account.Name}\"?\n\n"
                    + (isOpen ? "Its Claude is open and is ended first, which stops anything it is doing. " : "") + "Its data on this PC moves to the Recycle Bin: the sign-in, settings, "
                    + "and local Code and Cowork sessions. If it is too big for the Recycle Bin, Windows asks before deleting it for "
                    + "good. Chats stored on claude.ai stay there.", Program.Title,
                    MessageBoxButtons.OKCancel, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.OK) return;
            if (signingIn?.Id == account.Id) EndSignIn();   // first, so that a late link can't start its Claude again
            if (isOpen) claude.End(folder => store.FindByFolder(folder)?.Id == account.Id);
            // It may also have been opened while the question was up; then the answer didn't cover closing it.
            if (IsOpen(claude, account)) throw new IOException($"\"{account.Name}\" wasn't removed: its Claude is still open.");
            try
            {
                // AllDialogs: without it, Windows deletes a folder that doesn't fit the Recycle Bin and doesn't say so.
                store.Remove(account.Id, folder => FileSystem.DeleteDirectory(
                    folder, UIOption.AllDialogs, RecycleOption.SendToRecycleBin, UICancelOption.ThrowException));
            }
            catch (OperationCanceledException) when (isOpen)
            {
                throw new IOException($"\"{account.Name}\" wasn't removed. Its Claude was closed.");
            }
        }

        private bool IsOpen(ClaudeApp claude, Account account) => RunningIds(claude).Contains(account.Id);

        private async void CheckForUpdates()
        {
            var problem = await updates.Check();
            Try(() =>
            {
                if (problem != null) Program.Warn("Couldn't check for updates.\n\n" + problem);
                else if (updates.Newer is string version) Offer(version);
                else MessageBox.Show($"Claude Switcher is up to date.\n\nThere is no newer version for Windows. You have {Program.Version}.", Program.Title);
            });
        }

        private void Offer(string version)
        {
            if (offering) return;
            offering = true;
            try
            {
                updates.MarkShown(version);
                if (MessageBox.Show($"Claude Switcher {version} is available. You have {Program.Version}.\n\nThe release page says what is new "
                        + "and has the download. Open it?", Program.Title, MessageBoxButtons.YesNo, MessageBoxIcon.Information) != DialogResult.Yes) return;
                if (ReleaseCheck.PageOf(version) is string page)
                    using (Process.Start(new ProcessStartInfo(page) { UseShellExecute = true })) { }
            }
            finally { offering = false; }
        }

        private static ToolStripMenuItem Item(string text, Action action)
        {
            var item = new ToolStripMenuItem(text);
            item.Click += (s, e) => Try(action);
            return item;
        }

        private static void Try(Action action)
        {
            busy++;
            try { action(); }
            catch (OperationCanceledException) { }   // the user said no in a Windows dialog
            catch (Exception error) when (!(error is OutOfMemoryException)) { Program.Warn(error.Message); }
            finally { busy--; }
        }

        /// <summary>In a menu "&amp;" marks a shortcut letter; account names are shown as they are.</summary>
        private static string Escape(string name) => name.Replace("&", "&&");

        private static Bitmap Dot(bool isOpen)
        {
            var image = new Bitmap(16, 16);
            using (var graphics = Graphics.FromImage(image))
            using (var brush = new SolidBrush(Color.FromArgb(0x24, 0x8A, 0x3D)))
            {
                graphics.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
                if (isOpen) graphics.FillEllipse(brush, 4, 4, 8, 8); else graphics.DrawEllipse(Pens.Gray, 4, 4, 8, 8);
            }
            return image;
        }
    }
}
