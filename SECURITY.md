# Security

## What Claude Switcher stores

| | macOS | Windows |
|---|---|---|
| Account names and folder names | `~/Library/Application Support/ClaudeSwitcher/accounts.json` | `%APPDATA%\ClaudeSwitcher\accounts.json` |
| Claude's data, one folder per added account | `~/Library/Application Support/ClaudeSwitcher/<name>/` | `%APPDATA%\ClaudeSwitcher-<name>\` and, for the packaged Claude, `%LOCALAPPDATA%\Packages\Claude_pzs8sxrjxfjjc\LocalCache\Roaming\ClaudeSwitcher-<name>\` |
| A note that Open at Login has been decided | `~/Library/Preferences/com.shmilovitz.claudeswitcher.plist` | Registry: `HKCU\Software\Shmilovitz\ClaudeSwitcherSettings` |
| Whether to check for updates, once you change it, and the newest version you were told about | the same `.plist` | the same registry key |
| Open at Login itself | macOS' own list of login items | Registry: `ClaudeSwitcher` under `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` |
| Only during a sign-in | macOS' own setting for which app opens `claude://` | Registry, under `HKCU\Software`: `Classes\ClaudeSwitcher.SignInLink`, `Shmilovitz\ClaudeSwitcher`, and a value in `RegisteredApplications` |

The app writes all of these except the content of the account folders. That is written by Claude and is what Claude
always stores: its sign-in, encrypted by Claude with a key in the macOS Keychain or Windows' own data protection, and
local sessions. The switcher creates the folder, passes its path to Claude, and moves it to the Trash or Recycle Bin when you remove the account.
On macOS the folders are readable by your user only; on Windows they have the normal protection of your user profile.

There is no password, token, cookie or API key in this repository, in the app, or in anything it writes.

An installed copy turns on Open at Login once, at its first start (0.1.1 or later), and never again after that. You can
turn it off in its menu, or in System Settings (macOS) or Task Manager (Windows).

## The sign-in link

A browser sign-in ends with a one-time `claude://` link. With several copies of Claude running, the system may hand it
to the wrong one. So from the moment you choose *Add account* or *Sign in with the browser* until the link arrives, at
most 10 minutes, Claude Switcher takes `claude://` links:

- **macOS:** it becomes the handler for `claude://`, then gives that back to Claude (also at its next start, if it was
  killed in between). It accepts only `claude://` links and passes them by Apple event, only to a process that is signed
  by Anthropic.
- **Windows:** it registers as one more app that can open `claude://`, and Windows asks you which to use. It
  refuses anything but a plain `claude://` link, starts the installed Claude with it, and deletes its registration.
  Claude's own registration is never changed. The 10 minutes also hold if the app was killed or the PC restarted.

The app never writes links to disk and never logs them. On Windows the link is part of a command line
for a moment, as it is for every app that Windows opens a link with, so other programs of the same user could see it.

## The update check

This is the only network request the app makes. At start and once a day, or when you choose *Check for updates*, it asks
`https://api.github.com/repos/nachum-shmilovitz-66/claude-switcher/releases?per_page=30` for the releases of this project.
If there was no usable answer, it tries again about every 15 minutes.

- **What it sends:** the request itself and the name `ClaudeSwitcher`. No version, account names, identifiers or cookies.
  GitHub sees your internet address and the time, as with any request.
- **What it does with the answer:** it compares version numbers and, when there is a newer one, offers to open that
  release's page in your browser. Only the version number in that page's address comes from the answer, and only digits
  and dots are accepted. The app never downloads or installs anything, and it doesn't follow redirects.
- **Turn it off:** untick *Check for updates automatically* in the menu. To turn it off before the first start, run
  `defaults write com.shmilovitz.claudeswitcher CheckForUpdates -bool NO` (macOS), or set the DWORD `CheckForUpdates` to
  0 under `HKCU\Software\Shmilovitz\ClaudeSwitcherSettings` (Windows).

Versions up to 0.1.2 made no network requests.

## What it does not protect against

- Malware running as your user can read Claude's folders, with or without this app.
- Accounts are separated by folder, not by a security boundary. They share your system user and `~/.claude`.
- A web page can open a `claude://` link during a sign-in, and it goes to the account you are signing in to. That is
  also true for Claude without this app. Start a sign-in only when you mean to, and check the account in Claude after.
- Uninstalling does not delete the accounts' data. Remove the accounts in the app first.
- The Windows version is not released and has not been tried on a real Windows PC. What this page says about it
  describes the code.

## Check it yourself

- The only network code is in the two `UpdateChecker` files:
  `grep -rlE "URLSession|Network|HttpClient|WebClient|WebRequest|Socket" Sources windows/App windows/Core --include="*.swift" --include="*.cs"`
- Where links go: `Sources/ClaudeSwitcher/SignInRouter.swift`, `windows/App/LinkHandler.cs`
- What is stored: `Sources/SwitcherCore/AccountStore.swift`, `Sources/ClaudeSwitcher/AppDelegate.swift`,
  `Sources/ClaudeSwitcher/UpdateChecker.swift`, `windows/Core/AccountStore.cs`, `windows/App/Startup.cs`,
  `windows/App/UpdateChecker.cs`
- Tests: `swift test` and `dotnet run --project windows/Tests`

## Report a problem

Please use **Security ▸ Report a vulnerability** on GitHub, not a public issue.
