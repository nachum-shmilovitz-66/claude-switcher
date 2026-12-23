# Checks a Windows setup on a real Windows PC before it is published. Close nothing; your own Claude is not touched.
#   powershell -ExecutionPolicy Bypass -File smoke-windows.ps1 .\ClaudeSwitcher-0.2.0-Windows-Setup.exe
param([Parameter(Mandatory)][string]$Setup)
$ErrorActionPreference = 'Stop'
$exe = Join-Path $env:LOCALAPPDATA 'Programs\Claude Switcher\ClaudeSwitcher.exe'
function Check($name, $ok) { if ($ok) { "ok    $name" } else { throw "FAILED: $name" } }
function Copies($folder) {
    @(Get-CimInstance Win32_Process -Filter "Name='claude.exe'" |
        Where-Object { $_.CommandLine -like "*--user-data-dir=$folder*" -and $_.CommandLine -notlike '*--type=*' })
}

Start-Process -FilePath (Resolve-Path $Setup) -ArgumentList '/S' -Wait
Check 'setup installed the app' (Test-Path $exe)
Check 'the app finds Claude on this PC' ((Start-Process $exe '--check' -Wait -PassThru).ExitCode -eq 0)
Check 'a link that is not claude:// is refused' ((Start-Process $exe '--link main "https://example.com"' -Wait -PassThru).ExitCode -eq 1)

# What the whole app relies on: Claude starts a separate copy per data folder, and only one per folder.
$package = Get-AppxPackage Claude | Select-Object -First 1
$claude = if ($package) { Join-Path $package.InstallLocation 'app\Claude.exe' } else { Join-Path $env:LOCALAPPDATA 'AnthropicClaude\claude.exe' }
$folder = Join-Path $env:APPDATA ('SwitcherSmoke-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory $folder | Out-Null
try {
    Start-Process $claude "`"--user-data-dir=$folder`""; Start-Sleep 10
    Check 'Claude starts a copy with its own data folder' ((Copies $folder).Count -eq 1)
    Start-Process $claude "`"--user-data-dir=$folder`""; Start-Sleep 6
    Check 'a second start does not add a copy' ((Copies $folder).Count -eq 1)
} finally {
    Copies $folder | ForEach-Object { taskkill /PID $_.ProcessId /T /F | Out-Null }
    Start-Sleep 2
    $packaged = Join-Path $env:LOCALAPPDATA "Packages\Claude_pzs8sxrjxfjjc\LocalCache\Roaming\$(Split-Path $folder -Leaf)"
    Remove-Item $folder, $packaged -Recurse -Force -ErrorAction SilentlyContinue
}

Start-Process $exe; Start-Sleep 3
Check 'the app is running' ([bool](Get-Process ClaudeSwitcher -ErrorAction SilentlyContinue))
$run = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
Check 'it opens when Windows starts (on by default after a first install)' ([bool]$run.ClaudeSwitcher)
@'

Now by hand, with the icon next to the clock:
  1. The menu shows Add account, and no accounts yet.
  2. Add account: a second Claude opens at the sign-in page. Sign in with the browser; when Windows asks, choose
     Claude Switcher. The new account is signed in, and the first one still is.
  3. Main and the new account are now in the menu, with a green dot while open. Clicking them switches between them.
  4. Win+R, claude://claude.ai/new : it opens in the main account, without a question.
  5. Check for updates... answers, and with the network off it says that the check failed, not "up to date".
  6. Remove the added account while its Claude is open: it closes, and your own Claude stays open. The account list is gone again. Then uninstall Claude Switcher in Settings.
'@
