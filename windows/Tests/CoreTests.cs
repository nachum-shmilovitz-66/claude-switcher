using System;
using System.IO;
using System.Linq;
using ClaudeSwitcher.Core;
using Xunit;

public sealed class AccountStoreTests : IDisposable
{
    private readonly string appData = Path.Combine(Path.GetTempPath(), "switcher-" + Guid.NewGuid().ToString("N"));
    private AccountStore Open() => new AccountStore(appData);
    private string ListFile => Path.Combine(appData, "ClaudeSwitcher", "accounts.json");

    public AccountStoreTests() => Directory.CreateDirectory(appData);
    public void Dispose() => Directory.Delete(appData, true);

    [Fact]
    public void Starts_with_the_main_account_in_claudes_own_folder()
    {
        var main = Assert.Single(Open().Accounts);
        Assert.True(main.IsMain);
        Assert.Null(Open().FolderOf(main));
    }

    [Fact]
    public void Added_accounts_get_a_folder_directly_in_app_data_and_are_remembered()
    {
        var store = Open();
        var work = store.Add("  Work Account ");
        Assert.Equal(("work-account", "Work Account"), (work.Id, work.Name));
        Assert.Equal(Path.Combine(appData, "ClaudeSwitcher-work-account"), store.FolderOf(work));
        Assert.True(Directory.Exists(store.FolderOf(work)));
        store.Add("Second");
        Assert.Equal(new[] { "Main", "Work Account", "Second" }, Open().Accounts.Select(a => a.Name));
        Assert.Equal(new[] { "accounts.json" }, Directory.GetFiles(Path.GetDirectoryName(ListFile)!).Select(Path.GetFileName));
    }

    [Theory]
    [InlineData("..\\..\\etc", "etc")]
    [InlineData("../x/../y", "x-y")]
    [InlineData("Émile", "emile")]
    [InlineData("עבודה", "account")]
    [InlineData("main", "main-2")]
    [InlineData("a name that is much longer than twenty", "a-name-that-is-much")]
    public void Folder_names_are_plain(string name, string id)
    {
        var store = Open();
        store.Rename("main", "Home");
        Assert.Equal(id, store.Add(name).Id);
        Assert.True(AccountStore.IsValidId(id));
    }

    [Fact]
    public void Refuses_empty_and_duplicate_names_and_unknown_accounts()
    {
        var store = Open();
        store.Add("Work");
        Assert.Throws<AccountException>(() => store.Add(" \n"));
        Assert.Throws<AccountException>(() => store.Add("WORK"));
        Assert.Throws<AccountException>(() => store.Rename("gone", "x"));
        store.Rename("work", "work");
        Assert.Equal(2, Open().Accounts.Count);
    }

    [Fact]
    public void Main_is_listed_only_while_there_is_another_account()
    {
        var store = Open();
        Assert.Empty(store.Listed);
        store.Add("Work");
        Assert.Equal(new[] { "Main", "Work" }, store.Listed.Select(a => a.Name));
        store.Remove("work", folder => Directory.Delete(folder, true));
        Assert.Empty(store.Listed);
        Assert.Single(store.Accounts);
    }

    [Fact]
    public void Remove_discards_the_folder_first_and_never_touches_main()
    {
        var store = Open();
        var work = store.Add("Work");
        Assert.Throws<IOException>(() => store.Remove(work.Id, _ => throw new IOException()));
        Assert.NotNull(store.Find(work.Id));
        store.Remove(work.Id, f => Directory.Delete(f, true));
        Assert.Single(Open().Accounts);
        Assert.Throws<AccountException>(() => store.Remove("main", _ => Assert.Fail("must not touch Claude's own folder")));
    }

    [Fact]
    public void Knows_the_folder_a_packaged_claude_writes_to()
    {
        var packaged = Path.Combine(appData, "Packages", "Roaming");
        var login = Directory.CreateDirectory(Path.Combine(packaged, "ClaudeSwitcher-work")).FullName;
        var store = new AccountStore(appData, packaged);
        Assert.Equal(new[] { "main", "work" }, store.Accounts.Select(a => a.Id));   // a login without a list entry
        store.Rename("work", "Old");
        Assert.Equal("work-2", store.Add("Work").Id);                                // never lands in an old login
        store.Remove("work", f => Directory.Delete(f, true));
        Assert.False(Directory.Exists(login));
    }

    [Fact]
    public void A_damaged_list_is_kept_aside_and_rebuilt_from_the_folders()
    {
        Open().Add("Work");
        File.WriteAllText(ListFile, "{broken");
        Assert.Equal(new[] { "main", "work" }, Open().Accounts.Select(a => a.Id));
        Assert.Contains(Directory.GetFiles(Path.GetDirectoryName(ListFile)!), f => f.Contains("accounts-damaged-"));
    }

    [Fact]
    public void An_edited_list_cannot_point_anywhere_else()
    {
        Open().Add("Work");
        File.WriteAllText(ListFile, """[null,{"id":"..\\x","name":"a"},{"id":"C:\\","name":"b"},{"id":"ok"},{"id":"work","name":"W"},{"id":"work","name":"V"}]""");
        Assert.Equal(new[] { "main", "work" }, Open().Accounts.Select(a => a.Id));
    }

    [Fact]
    public void Finds_the_account_of_a_running_copy()
    {
        var store = Open();
        var work = store.Add("Work");
        Assert.Equal("main", store.FindByFolder(null)!.Id);
        Assert.Equal(work, store.FindByFolder(store.FolderOf(work)!.ToUpperInvariant() + Path.DirectorySeparatorChar));
        Assert.Null(store.FindByFolder(appData));
        Assert.Null(store.FindByFolder("bad\0path"));
    }
}

public sealed class CommandLineTests
{
    [Fact]
    public void Puts_the_folder_switch_before_the_link()
    {
        Assert.Equal("\"--user-data-dir=C:\\Users\\A B\\x\" \"claude://claude.ai/magic-link#a:b\"",
            CommandLine.For(@"C:\Users\A B\x", "claude://claude.ai/magic-link#a:b"));
        Assert.Equal("", CommandLine.For(null, null));
    }

    [Theory]
    [InlineData("https://claude.ai/")]
    [InlineData("claude:x")]
    [InlineData("claude://x\" --inspect \"")]
    [InlineData("claude://x --inspect")]
    [InlineData("claude://x\\")]
    [InlineData("claude://x\n")]
    [InlineData("claude://ש")]
    [InlineData("--inspect")]
    [InlineData("")]
    [InlineData(null)]
    public void Refuses_links_that_could_add_arguments(string? link)
    {
        Assert.False(CommandLine.IsSafeLink(link));
        if (link != null) Assert.Throws<ArgumentException>(() => CommandLine.For(null, link));
    }

    [Theory]
    [InlineData("a\"b")]
    [InlineData("C:\\")]
    public void Refuses_folders_that_would_break_the_quoting(string folder) =>
        Assert.Throws<ArgumentException>(() => CommandLine.For(folder, null));

    [Fact]
    public void Refuses_endless_links() => Assert.False(CommandLine.IsSafeLink("claude://" + new string('a', 20000)));

    [Theory]
    [InlineData("claude://claude.ai/magic-link?x=1#abc", true)]
    [InlineData("claude://claude.ai/sso-callback?code=1", true)]
    [InlineData("claude://login/google-auth?code=1", true)]
    [InlineData("claude://claude.ai/new?q=magic-link", false)]
    [InlineData("claude://login/anything", false)]
    [InlineData("claude://evil/magic-link", false)]
    [InlineData("claude://claude.ai/x/magic-link", false)]
    [InlineData("claude://login", false)]
    [InlineData("https://claude.ai/magic-link", false)]
    public void Knows_which_links_finish_a_sign_in(string link, bool expected) =>
        Assert.Equal(expected, CommandLine.FinishesSignIn(link));

    private const string Setup = "ClaudeSwitcher-x-Windows-Setup.exe", Pkg = "ClaudeSwitcher-x-macOS.pkg";

    private static string Release(string tag, string flags, params string[] files) =>
        "{\"html_url\":\"https://evil.example\",\"tag_name\":\"" + tag + "\"," + flags + "\"assets\":["
            + string.Join(",", files.Select(f => "{\"size\":1,\"name\":\"" + f + "\"}")) + "]}";

    private static ReleaseCheck.Answer ReadAll(out string newer, params string[] releases) =>
        ReleaseCheck.Read(200, "[" + string.Join(",", releases) + "]", "0.1.9", "-Windows-Setup.exe", out newer);

    private static ReleaseCheck.Answer Read(string tag, out string newer, string current = "0.1.9", int status = 200) =>
        ReleaseCheck.Read(status, "[" + Release(tag, "", Setup) + "]", current, "-Windows-Setup.exe", out newer);

    [Theory]
    [InlineData("v0.1.10", "0.1.10")]
    [InlineData("v1.0.0", "1.0.0")]
    [InlineData("v0.1.9", "")]
    [InlineData("v0.1.2", "")]
    public void Compares_release_versions_as_numbers(string tag, string expected)
    {
        Assert.Equal(expected == "" ? ReleaseCheck.Answer.UpToDate : ReleaseCheck.Answer.Newer, Read(tag, out var newer));
        Assert.Equal(expected, newer);
    }

    [Fact]
    public void Only_releases_with_a_file_for_this_system_count()
    {
        Assert.Equal(ReleaseCheck.Answer.UpToDate, ReadAll(out _, Release("v0.2.0", "", Pkg)));
        Assert.Equal(ReleaseCheck.Answer.Newer, ReadAll(out var newer,
            Release("v0.3.1", "", Pkg), Release("v0.2.0", "", Setup), Release("v0.3.0", "", Pkg, Setup)));
        Assert.Equal("0.3.0", newer);
    }

    [Fact]
    public void Drafts_and_prereleases_do_not_count() => Assert.Equal(ReleaseCheck.Answer.UpToDate, ReadAll(out _,
        Release("v0.3.0", "\"draft\":true,", Setup), Release("v0.2.0", "\"prerelease\":true,", Setup), Release("v0.1.9", "", Setup)));

    [Fact]
    public void A_failed_check_is_not_up_to_date()
    {
        Assert.Equal(ReleaseCheck.Answer.Unusable, Read("v0.1.9", out _, status: 403));
        Assert.Equal(ReleaseCheck.Answer.Unusable, Read("v0.1.9", out _, status: 301));
        Assert.Equal(ReleaseCheck.Answer.Unusable, Read("latest", out _));
        Assert.Equal(ReleaseCheck.Answer.Unusable, Read("v0.1.9", out _, current: ""));
        foreach (var body in new[] { "", "<html>", "[]", "{}", "[null]", "[{\"tag_name\":\"v9.0.0\"}]", "[{\"tag_name\":1,\"assets\":2}]" })
            Assert.Equal(ReleaseCheck.Answer.Unusable, ReleaseCheck.Read(200, body, "0.1.9", ".exe", out _));
    }

    [Fact]
    public void Only_opens_this_projects_release_pages()
    {
        Assert.Equal("https://github.com/nachum-shmilovitz-66/claude-switcher/releases/tag/v0.2.0", ReleaseCheck.PageOf("0.2.0"));
        foreach (var bad in new[] { "", "0.2", "0.2.0/../../x", "0.2.0-beta", "0.2.0.1", "٠.٢.٠", "0..1", "1234567.0.0" })
            Assert.Null(ReleaseCheck.PageOf(bad));
    }

    [Fact]
    public void Checks_once_a_day_counted_from_the_last_answer()
    {
        var now = DateTime.UtcNow;
        Assert.True(ReleaseCheck.IsDue(null, now));
        Assert.False(ReleaseCheck.IsDue(now.AddHours(-23), now));
        Assert.True(ReleaseCheck.IsDue(now.AddHours(-24), now));
        Assert.True(ReleaseCheck.IsDue(now.AddHours(1), now));
    }

    [Fact]
    public void Tells_the_main_process_and_its_folder()
    {
        Assert.True(CommandLine.IsMainProcess(new[] { "claude.exe", @"--user-data-dir=C:\a" }));
        Assert.False(CommandLine.IsMainProcess(new[] { "claude.exe", "--type=renderer", @"--user-data-dir=C:\a" }));
        Assert.Equal(@"C:\a", CommandLine.DataFolder(new[] { "claude.exe", @"--user-data-dir=C:\a" }));
        Assert.Null(CommandLine.DataFolder(new[] { "claude.exe" }));
    }

    [Fact]
    public void Picks_the_newest_genuine_package()
    {
        Assert.Equal(new[] { "Claude_1.10.0.0_x64__pzs8sxrjxfjjc", "Claude_1.9.0.0_x64__pzs8sxrjxfjjc" }, PackageName.NewestFirst(new[]
        {
            "Claude_1.11.0.0_neutral_~_pzs8sxrjxfjjc", "Claude_1.11.0.0_neutral_split.scale-150_pzs8sxrjxfjjc",
            "Claude_1.9.0.0_x64__pzs8sxrjxfjjc", "Claude_1.10.0.0_x64__pzs8sxrjxfjjc", "Claude_9.0.0.0_x64__0000000000000",
            "ClaudeX_9.0.0.0_x64__pzs8sxrjxfjjc", "Claude_bad_x64__pzs8sxrjxfjjc",
        }));
    }
}
