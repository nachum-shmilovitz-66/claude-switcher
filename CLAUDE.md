# Claude Switcher

Runs one copy of the Claude desktop app per account, each with its own `--user-data-dir`. Two native apps with the same
behaviour, no dependencies: macOS menu bar (Swift, AppKit, SwiftPM) and Windows tray (C#, WinForms, .NET Framework 4.8,
cross-compiled on macOS). Version is in `VERSION`. This repository is public: no personal data, names of internal
systems, or private paths in files or commits.

## Rules
- **Never start a second copy on a data folder in use (macOS).** Claude on macOS does not prevent it (it releases
  Electron's single-instance lock), and it could damage the account's data. A running copy is activated or sent a
  reopen event. On Windows Claude keeps the lock, so starting it again just shows the window.
- Never modify, re-sign or copy the Claude app. Never read cookies or tokens from a data folder.
- Never log or store `claude://` links: they can sign someone in. On macOS send them only to a process signed by
  Anthropic; on Windows only to the installed Claude, after `CommandLine.IsSafeLink`.
- Outside a sign-in, Claude is the `claude://` handler (`SignInRouter.applyHandler`, `LinkHandler.Unregister`).
- Main is Claude's own folder: never moved, removed or started with a switch.
- One network request only: the update check (`UpdateChecker` on both platforms, answers read in `ReleaseCheck`). It
  can be turned off, sends nothing about the user or the accounts, and never downloads anything. Add no other network
  code. Keep `README.md` and `SECURITY.md` true when behaviour changes.
- Testing: don't quit a Claude the user is working in. Add a throwaway account, then remove it.

## Commands
- macOS: `swift test` · `scripts/build-app.sh [--install]` · `NOTARY_PROFILE=… scripts/build-pkg.sh` · `scripts/make-icon.sh`
- Release files: `NOTARY_PROFILE=… scripts/build-release.sh` (tests, both installers, SHA256SUMS).
- Windows: `dotnet run --project windows/Tests` · `scripts/build-windows-setup.sh`; before publishing, run
  `scripts/smoke-windows.ps1` on a real Windows PC.

## Layout
- `Sources/SwitcherCore`: account list and folders, reading process arguments, link rules (unit tested).
- `Sources/ClaudeSwitcher`: `AppDelegate` (menu, dialogs), `ClaudeCopies` (start, focus, Apple events), `SignInRouter`.
- `windows/Core` (unit tested, compiled into the app), `windows/App` (`Tray`, `ClaudeApp`, `LinkHandler`, `Program`),
  `windows/installer`.

## Gotchas
- Signed Claude builds ignore `CLAUDE_USER_DATA_DIR`; only the `--user-data-dir=` switch works.
- macOS delivers URL links to the copy that started first, not the front one.
- Apple events to a chosen pid need the Automation permission (`NSAppleEventsUsageDescription` + the
  `automation.apple-events` entitlement). `AEDeterminePermissionToAutomateTarget` blocks while macOS asks: call it off
  the main thread. Changing the signing identity makes macOS ask again.
- Windows: Claude's Cowork service looks for its files at `%APPDATA%\<folder name>`, so account folders sit directly in
  `%APPDATA%`. A packaged Claude may write to its `LocalCache\Roaming` copy of that folder instead.
