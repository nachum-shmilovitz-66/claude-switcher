# Claude Switcher

Switch between your Claude desktop accounts, for example work and private, without signing out. Each account keeps its
own window and stays signed in. For macOS (menu bar). A Windows version is in the
code, but not released yet.

> Independent project. Not made by, affiliated with, or endorsed by Anthropic. "Claude" is Anthropic's trademark.

<p align="center">
  <img src="docs/screenshots/menu.png" width="49%" alt="The Claude Switcher menu with two accounts, Work and Private. A green dot shows that Work is open.">
  <img src="docs/screenshots/add-account.png" width="49%" alt="The Add an account window, which asks for a name.">
</p>
<p align="center">
  <img src="docs/screenshots/manage.png" width="99%" alt="The Manage menu of an account: rename, sign in with the browser, show its data folder, remove.">
</p>

## How it works

Claude's desktop app keeps your sign-in in a data folder. Claude Switcher starts the same, unmodified Claude app once
per account, each time with a different data folder (`--user-data-dir`, a standard switch of the Chromium engine Claude
is built on). That is all: no patched app, no copied cookies, no stored passwords.

## Is it safe?

It is built so that you don't have to trust it blindly:

- **It stores no secrets.** It keeps a list of account names and folder names, a note that it has turned on Open at Login
  once, whether to check for updates, and the last new version it told you about. You type your password into
  Claude or your browser, never into this app. It never reads the cookies or tokens in Claude's folders.
- **It makes one network request, and you can turn it off.** At start and once a day it asks GitHub for the
  releases of this project, so it can tell you about a new version. The request says nothing about you or your accounts;
  GitHub sees your internet address, as any website does. Nothing is downloaded or installed. To stop it, untick
  **Check for Updates Automatically** in the menu. There are no analytics and no telemetry. (Versions up to 0.1.2 made no
  network connections at all.)
- **It needs no administrator rights** to run, and it never changes the Claude app.
- **It is small.** Under 1,300 lines of code per platform, with no third-party libraries inside. Read it, then build it
  yourself.

One part does touch your sign-in, and you should know about it: when you sign in through the browser, the browser sends
a one-time `claude://` link back to the app. With several Claudes open, the system may give it to the wrong one. During
that sign-in only, Claude Switcher receives the link and passes it to the right Claude. It never saves or
logs the link. Details, limits and how to check all of this yourself: [SECURITY.md](SECURITY.md).

## Install

**macOS 13 or later:** get the `.pkg` from [Releases](../../releases) (signed and notarized), or build it with Xcode 16
or later:

```bash
git clone https://github.com/nachum-shmilovitz-66/claude-switcher.git
cd claude-switcher
scripts/build-app.sh --install
```

**Windows 10 or 11:** there is no download yet. The Windows version is written and its unit tests pass, but it has not
been tried on a real Windows PC ([#1](../../issues/1)). If you want to try it, build it with the
[.NET SDK](https://dotnet.microsoft.com/download):

```bash
dotnet build windows/App -c Release
```

The result is `windows/App/bin/Release/net48/ClaudeSwitcher.exe`, one small program that runs as it is.

Install the Claude desktop app itself from [claude.com/download](https://claude.com/download).

## Use

1. Click the Claude Switcher icon and choose **Add account**. The account you already use is included as **Main**, so add
   only the other one.
2. Name it, and sign in once in the Claude window that opens.
   - *macOS* asks whether Claude Switcher may control Claude. Click Allow: that is how it passes on the sign-in link.
   - *Windows* asks which app should open the link. Choose Claude Switcher, just once.
   - If Claude offers a code by email, you can type that instead; then no link is needed.
3. From then on, click an account to switch to it. **Main** is the account you already used; nothing about it changes. A
   green dot means an account is open.

Once installed, it opens when you log in. To change that, untick **Open at Login** in its menu (*Open when Windows
starts* on Windows).

On a Mac with a full menu bar, open Claude Switcher again from Spotlight: its menu appears at the pointer.

## Good to know

- Open accounts from Claude Switcher, Main too. Claude's normal icon may show whichever Claude is already open. After a
  Claude update restarts the app, an added account may come back as Main; open it from Claude Switcher again.
- Separate for each account: sign-in, chats, Cowork and Code sessions, extensions, local MCP servers.
- **Shared by all accounts:** Claude Code's folder `~/.claude` (settings, memory, transcripts). Keep that in mind if
  work and private must not mix.
- Each account that uses Cowork downloads its own virtual machine, several gigabytes.
- `--user-data-dir` isn't a documented Claude feature, so a Claude update could break this app.
- Use it for accounts that are yours, and follow your employer's rules and Anthropic's terms for them.

- **This is a first version.** Adding, switching, closing and removing accounts are tested. A complete browser sign-in
  of a second account isn't yet. If something goes wrong there, please [open an issue](../../issues).

## Remove

Remove accounts first: **Manage ▸ account ▸ Remove** closes their Claude (on Windows it is ended) and moves their data,
including the sign-in, to the Trash or Recycle Bin. Uninstalling alone leaves that data on the computer. Then delete the
app from Applications, or uninstall it in Windows Settings. On a Mac, the account list and the preferences file named
in [SECURITY.md](SECURITY.md) stay until you delete them.

## License

[MIT](LICENSE)
