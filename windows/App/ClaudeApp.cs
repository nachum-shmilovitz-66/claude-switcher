using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Xml;
using ClaudeSwitcher.Core;
using Microsoft.Win32;

namespace ClaudeSwitcher
{
    /// <summary>
    /// The installed Claude app and its running copies. Claude itself is never changed: a copy is the same program,
    /// started with --user-data-dir. On Windows Claude allows one copy per data folder, so starting an account that
    /// is already open just brings its window to the front.
    /// </summary>
    internal sealed class ClaudeApp
    {
        private const string PackagesKey =
            @"Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages";

        private readonly string exe;
        /// <summary>Set for the packaged (MSIX) Claude: what Explorer starts when you open Claude normally.</summary>
        private readonly string? appId;

        private ClaudeApp(string exe, string? appId) { this.exe = exe; this.appId = appId; }

        // Only administrators can write below WindowsApps.
        private static readonly string PackagesFolder = Path.Combine(Environment.GetEnvironmentVariable("ProgramW6432")
            ?? Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "WindowsApps") + "\\";
        private static readonly string ClassicFolder = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AnthropicClaude") + "\\";

        /// <summary>%APPDATA% as the packaged Claude sees it: Windows can redirect what it writes there to this folder.</summary>
        public static string PackagedAppData => Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Packages", PackageName.Family, "LocalCache", "Roaming");

        public static ClaudeApp? Find() => FindPackage() ?? FindClassic();

        private static ClaudeApp? FindPackage()
        {
            using (var packages = Registry.CurrentUser.OpenSubKey(PackagesKey))
                foreach (var name in PackageName.NewestFirst(packages?.GetSubKeyNames() ?? new string[0]))
                    using (var package = packages!.OpenSubKey(name))
                    {
                        if (!(package?.GetValue("PackageRootFolder") is string folder)) continue;
                        folder = Path.GetFullPath(folder);
                        var exe = Path.Combine(folder, "app", "Claude.exe");
                        if (IsClaudes(exe) && File.Exists(exe)) return new ClaudeApp(exe, ApplicationId(folder));
                    }
            return null;
        }

        private static ClaudeApp? FindClassic()
        {
            var exe = Path.Combine(ClassicFolder, "claude.exe");
            return File.Exists(exe) ? new ClaudeApp(exe, null) : null;
        }

        /// <summary>True for a program of the desktop app, in any installed version: an older one can still be running
        /// after an update. Claude Code's claude.exe is elsewhere.</summary>
        private static bool IsClaudes(string path)
        {
            if (path.StartsWith(ClassicFolder, StringComparison.OrdinalIgnoreCase)) return true;
            return path.StartsWith(PackagesFolder, StringComparison.OrdinalIgnoreCase)
                && PackageName.VersionOf(path.Substring(PackagesFolder.Length).Split('\\')[0]) != null;
        }

        private static string ApplicationId(string folder)
        {
            try
            {
                var settings = new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null };
                using (var reader = XmlReader.Create(Path.Combine(folder, "AppxManifest.xml"), settings))
                    while (reader.Read())
                        if (reader.NodeType == XmlNodeType.Element && reader.LocalName == "Application"
                            && reader.GetAttribute("Id") is string id && id.All(c => char.IsLetterOrDigit(c) || c == '.'))
                            return PackageName.Family + "!" + id;
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is XmlException) { }
            return PackageName.Family + "!Claude";
        }

        /// <summary>Opens the account's Claude or brings it to the front, and hands it a link if there is one.</summary>
        public void Open(string? dataFolder, string? link)
        {
            ProcessStartInfo start;
            if (dataFolder == null && link == null && appId != null)
                // The main account must start exactly as Windows starts it, so it finds its usual data folder.
                start = new ProcessStartInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe"),
                    "shell:AppsFolder\\" + appId);
            else
                start = new ProcessStartInfo(exe, CommandLine.For(dataFolder, link));
            start.UseShellExecute = false;
            start.WorkingDirectory = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
            using (Process.Start(start)) { }
        }

        /// <summary>The data folder of every running copy; null for the one that was started normally.</summary>
        public List<string?> RunningFolders()
        {
            var folders = new List<string?>();
            foreach (var process in Process.GetProcessesByName("claude"))
                using (process)
                {
                    var arguments = ArgumentsOf(process.Id);
                    if (arguments != null && CommandLine.IsMainProcess(arguments)) folders.Add(CommandLine.DataFolder(arguments));
                }
            return folders;
        }

        /// <summary>
        /// Ends the copies whose data folder matches. Only for an account that is being removed: closing the window
        /// would leave Claude running next to the clock, and there is no way to ask it to quit.
        /// </summary>
        public void End(Func<string?, bool> matches)
        {
            foreach (var process in Process.GetProcessesByName("claude"))
                using (process)
                {
                    var arguments = ArgumentsOf(process.Id);
                    if (arguments == null || !CommandLine.IsMainProcess(arguments) || !matches(CommandLine.DataFolder(arguments))) continue;
                    try
                    {
                        _ = process.Handle;   // from here on the id can't pass to another process, so look once more
                        arguments = ArgumentsOf(process.Id);
                        if (arguments == null || !matches(CommandLine.DataFolder(arguments))) continue;
                        process.Kill();
                        process.WaitForExit(10000);
                    }
                    catch (Exception e) when ((e is InvalidOperationException || e is System.ComponentModel.Win32Exception) && HasEnded(process)) { }
                }
            // Its helper processes end a little later, and can still have files open in the folder.
            for (var tries = 0; IsInUse(matches); tries++)
            {
                if (tries == 40) throw new IOException("Its Claude is still closing. Try again in a moment.");
                System.Threading.Thread.Sleep(250);
            }
        }

        private static bool HasEnded(Process process)
        {
            try { return process.HasExited; }
            catch (InvalidOperationException) { return true; }
            catch (System.ComponentModel.Win32Exception) { return false; }
        }

        /// <summary>True while any process of Claude, helpers included, was started for a matching data folder.</summary>
        private static bool IsInUse(Func<string?, bool> matches)
        {
            foreach (var process in Process.GetProcessesByName("claude"))
                using (process)
                {
                    var arguments = ArgumentsOf(process.Id);
                    if (arguments != null && matches(CommandLine.DataFolder(arguments))) return true;
                }
            return false;
        }

        /// <summary>The arguments of a process of this Claude, or null for anything else.</summary>
        private static string[]? ArgumentsOf(int id)
        {
            var handle = OpenProcess(0x1000 /* PROCESS_QUERY_LIMITED_INFORMATION */, false, id);
            if (handle == IntPtr.Zero) return null;
            try
            {
                var path = new StringBuilder(1024);
                var length = path.Capacity;
                if (!QueryFullProcessImageName(handle, 0, path, ref length)
                    || !IsClaudes(path.ToString())) return null;

                const int processCommandLineInformation = 60;
                NtQueryInformationProcess(handle, processCommandLineInformation, IntPtr.Zero, 0, out var size);
                if (size <= 0 || size > 1 << 20) return null;
                var buffer = Marshal.AllocHGlobal(size);
                try
                {
                    if (NtQueryInformationProcess(handle, processCommandLineInformation, buffer, size, out _) != 0) return null;
                    // UNICODE_STRING: length in bytes, capacity, pointer to the text (inside this buffer).
                    var bytes = (ushort)Marshal.ReadInt16(buffer);
                    var text = Marshal.PtrToStringUni(Marshal.ReadIntPtr(buffer, IntPtr.Size), bytes / 2);
                    return Split(text);
                }
                finally { Marshal.FreeHGlobal(buffer); }
            }
            finally { CloseHandle(handle); }
        }

        private static string[]? Split(string text)
        {
            if (text.Length == 0) return null;
            var list = CommandLineToArgvW(text, out var count);
            if (list == IntPtr.Zero) return null;
            try
            {
                return Enumerable.Range(0, count)
                    .Select(i => Marshal.PtrToStringUni(Marshal.ReadIntPtr(list, i * IntPtr.Size)) ?? "").ToArray();
            }
            finally { LocalFree(list); }
        }

        [DllImport("kernel32.dll")] private static extern IntPtr OpenProcess(int access, bool inherit, int id);
        [DllImport("kernel32.dll")] private static extern bool CloseHandle(IntPtr handle);
        [DllImport("kernel32.dll")] private static extern IntPtr LocalFree(IntPtr memory);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, EntryPoint = "QueryFullProcessImageNameW")]
        private static extern bool QueryFullProcessImageName(IntPtr process, int flags, StringBuilder path, ref int length);
        [DllImport("ntdll.dll")]
        private static extern int NtQueryInformationProcess(IntPtr process, int kind, IntPtr buffer, int length, out int needed);
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr CommandLineToArgvW(string text, out int count);
    }
}
