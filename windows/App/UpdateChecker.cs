using System;
using System.IO;
using System.Net.Http;
using System.Security;
using System.Threading.Tasks;
using System.Windows.Forms;
using ClaudeSwitcher.Core;
using Microsoft.Win32;

namespace ClaudeSwitcher
{
    /// <summary>
    /// Asks GitHub which releases of Claude Switcher there are, at start and once a day unless it is turned off. This
    /// is the app's only network code. The request carries nothing about the user, the accounts or this copy of the app,
    /// and nothing is downloaded or installed. Everything here runs on the menu's thread.
    /// </summary>
    internal sealed class UpdateChecker : IDisposable
    {
        private const string On = "CheckForUpdates";   // DWORD, 0 is off
        private const string Shown = "UpdateNoticeShown";

        // Often enough to try again soon when there was no connection, for example right after Windows starts.
        private readonly Timer timer = new Timer { Interval = 5000 };
        private readonly HttpClient client;
        /// <summary>Shows the notice, unless this isn't a good moment; then it is asked again later.</summary>
        private readonly Action<string> notify;
        private DateTime? lastAnswer;
        private Task<string?>? running;
        private string? shown;   // also kept here, in case the registry is protected

        public string? Newer { get; private set; }
        public bool IsChecking => running != null && !running.IsCompleted;

        public UpdateChecker(Action<string> notify)
        {
            this.notify = notify;
            // No redirects: the request goes to GitHub's address and nowhere else.
            client = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false })
            {
                Timeout = TimeSpan.FromSeconds(30), MaxResponseContentBufferSize = 1 << 20,
            };
            client.DefaultRequestHeaders.Add("User-Agent", "ClaudeSwitcher");   // GitHub wants a name
            client.DefaultRequestHeaders.Add("Accept", "application/vnd.github+json");
            timer.Tick += async (s, e) => { timer.Interval = 15 * 60 * 1000; await Tick(); };
            timer.Start();
        }

        public void Dispose() { timer.Dispose(); client.Dispose(); }

        /// <summary>On unless it was turned off. When the choice can't be read, it counts as off.</summary>
        public bool IsOn
        {
            get
            {
                try { return !(Setting(On) is int value && value == 0); }
                catch (Exception e) when (IsProtected(e)) { return false; }
            }
        }

        public void Choose(bool on)
        {
            Save(On, on ? 1 : 0);
            if (on) { timer.Stop(); timer.Interval = 1000; timer.Start(); }
        }

        public void MarkShown(string version)
        {
            shown = version;
            try { Save(Shown, version); }
            catch (Exception e) when (IsProtected(e)) { }
        }

        private async Task Tick()
        {
            if (!IsOn || IsChecking) return;
            if (ReleaseCheck.IsDue(lastAnswer, DateTime.UtcNow))
            {
                await Check();
                await Task.Yield();   // the user's own check goes first, and then there is nothing left to say here
            }
            // Once per version. The menu keeps showing it after that.
            if (IsOn && Newer is string version && shown != version && Setting(Shown) as string != version) notify(version);
        }

        /// <summary>Null when it worked, otherwise why it didn't. See Newer for the result. A call while a check is under way
        /// gets the result of that one.</summary>
        public Task<string?> Check() => IsChecking ? running! : running = Ask();

        private async Task<string?> Ask()
        {
            try
            {
                using (var response = await client.GetAsync(ReleaseCheck.Releases))
                {
                    var answer = ReleaseCheck.Read((int)response.StatusCode, await response.Content.ReadAsStringAsync(),
                        Program.Version, "-Windows-Setup.exe", out var newer);
                    if (answer == ReleaseCheck.Answer.Unusable) return $"GitHub's answer couldn't be used (code {(int)response.StatusCode}).";
                    lastAnswer = DateTime.UtcNow;
                    Newer = answer == ReleaseCheck.Answer.Newer ? newer : null;
                    return null;
                }
            }
            catch (TaskCanceledException) { return "GitHub didn't answer in time."; }
            catch (Exception e) when (!(e is OutOfMemoryException)) { return (e.InnerException ?? e).Message; }
        }

        private static object? Setting(string name)
        {
            using (var key = Registry.CurrentUser.OpenSubKey(Startup.SettingsKey)) return key?.GetValue(name);
        }

        private static void Save(string name, object value)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(Startup.SettingsKey)) key.SetValue(name, value);
        }

        private static bool IsProtected(Exception e) => e is UnauthorizedAccessException || e is SecurityException || e is IOException;
    }
}
