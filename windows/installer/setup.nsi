; Per-user installer: no administrator rights, nothing outside the user's own profile.
; Built by scripts/build-windows-setup.sh, which passes VERSION, EXE_DIR and OUT.
Unicode true
!include "MUI2.nsh"
Name "Claude Switcher"
OutFile "${OUT}"
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\Programs\Claude Switcher"
SetCompressor /SOLID lzma
VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "Claude Switcher"
VIAddVersionKey "FileDescription" "Claude Switcher Setup"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "By Shmilovitz"
!define MUI_ICON "../App/app.ico"
!define MUI_UNICON "../App/app.ico"
!define MUI_FINISHPAGE_RUN "$INSTDIR\ClaudeSwitcher.exe"
!define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\ClaudeSwitcher"
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

!macro CloseApp
  nsExec::Exec '"$SYSDIR\taskkill.exe" /F /IM ClaudeSwitcher.exe'
  Pop $0
  Sleep 500
!macroend

Section
  !insertmacro CloseApp
  SetOutPath "$INSTDIR"
  File "${EXE_DIR}/ClaudeSwitcher.exe"
  File "${EXE_DIR}/ClaudeSwitcher.exe.config"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateShortcut "$SMPROGRAMS\Claude Switcher.lnk" "$INSTDIR\ClaudeSwitcher.exe"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayName" "Claude Switcher"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "Publisher" "Shmilovitz"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayIcon" "$INSTDIR\ClaudeSwitcher.exe"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKCU "${UNINSTALL_KEY}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoRepair" 1
SectionEnd

Section "Uninstall"
  !insertmacro CloseApp
  ExecWait '"$INSTDIR\ClaudeSwitcher.exe" --uninstall'
  ; Again here, in case the app could not run.
  DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "ClaudeSwitcher"
  DeleteRegKey HKCU "Software\Shmilovitz\ClaudeSwitcherSettings"
  Delete "$INSTDIR\ClaudeSwitcher.exe"
  Delete "$INSTDIR\ClaudeSwitcher.exe.config"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\Claude Switcher.lnk"
  DeleteRegKey HKCU "${UNINSTALL_KEY}"
  ; The accounts' data folders stay: they belong to Claude and hold sign-ins and sessions.
  MessageBox MB_OK|MB_ICONINFORMATION "Accounts you did not remove first keep their data, including the sign-in, in folders named ClaudeSwitcher... in:$\r$\n$\r$\n%APPDATA%$\r$\n%LOCALAPPDATA%\Packages\Claude_pzs8sxrjxfjjc\LocalCache\Roaming$\r$\n$\r$\nDelete them if you no longer need those accounts." /SD IDOK
SectionEnd
