Unicode true
!include "MUI2.nsh"
Name "Tactra"
OutFile "..\build\Tactra-Setup-x64.exe"
InstallDir "$LOCALAPPDATA\Programs\Tactra"
RequestExecutionLevel user
!define MUI_ICON "Tactra.ico"
!define MUI_UNICON "Tactra.ico"
!define UNKEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\Tactra"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "$INSTDIR\Tactra.exe"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Function CloseTactra
  System::Call 'kernel32::OpenEventW(i 2, i 0, w "Local\Tactra.Install") p.r0'
  StrCmp $0 0 finished
  MessageBox MB_OKCANCEL "Tactra is running. Save any gesture edits, then click OK to close it and continue." /SD IDCANCEL IDOK proceed
  System::Call 'kernel32::CloseHandle(p r0)'
  Abort
  proceed:
  System::Call 'kernel32::SetEvent(p r0)'
  System::Call 'kernel32::CloseHandle(p r0)'
  Sleep 1000
  finished:
FunctionEnd

Section
  Call CloseTactra
  SetOutPath "$INSTDIR"
  File /oname=Tactra.new "..\build\Tactra.exe"
  IfFileExists "$INSTDIR\Tactra.exe" 0 install
  Delete "$INSTDIR\Tactra.old"
  StrCpy $1 20
  retry:
    ClearErrors
    Rename "$INSTDIR\Tactra.exe" "$INSTDIR\Tactra.old"
    IfErrors 0 install
    Sleep 250
    IntOp $1 $1 - 1
    IntCmp $1 0 blocked blocked retry
    blocked:
    MessageBox MB_RETRYCANCEL "Windows cannot replace Tactra.exe. Open the hidden icons beside the clock, right-click Tactra and select Quit Tactra. Then retry." /SD IDCANCEL IDRETRY retry
    Delete "$INSTDIR\Tactra.new"
    Abort
  install:
    ClearErrors
    Rename "$INSTDIR\Tactra.new" "$INSTDIR\Tactra.exe"
    IfErrors 0 done
    Rename "$INSTDIR\Tactra.old" "$INSTDIR\Tactra.exe"
    Abort "Could not install Tactra."
  done:
  Delete "$INSTDIR\Tactra.old"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateShortcut "$SMPROGRAMS\Tactra.lnk" "$INSTDIR\Tactra.exe"
  WriteRegStr HKCU "${UNKEY}" "DisplayName" "Tactra"
  WriteRegStr HKCU "${UNKEY}" "Publisher" "Dharmit Parmar"
  WriteRegStr HKCU "${UNKEY}" "DisplayIcon" "$INSTDIR\Tactra.exe"
  WriteRegStr HKCU "${UNKEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
SectionEnd

Section "Uninstall"
  Delete "$INSTDIR\Tactra.exe"
  IfFileExists "$INSTDIR\Tactra.exe" 0 +2
  Abort "Quit Tactra from the system tray and retry."
  Delete "$SMPROGRAMS\Tactra.lnk"
  DeleteRegKey HKCU "${UNKEY}"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
SectionEnd
