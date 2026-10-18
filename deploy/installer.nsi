Unicode True
!include "MUI2.nsh"
!define APP "EastwindAcademy"
!define VERSION "0.1.0"
!ifndef DIST_DIR
!define DIST_DIR "../artifacts/windows"
!endif
!ifndef OUTPUT_FILE
!define OUTPUT_FILE "../artifacts/EastwindAcademy-0.1.0-setup.exe"
!endif
Name "东风学园 ${VERSION} (开发版 · 未签名)"
OutFile "${OUTPUT_FILE}"
InstallDir "$LOCALAPPDATA\Programs\EastwindAcademy"
InstallDirRegKey HKCU "Software\EastwindAcademy" "InstallDir"
RequestExecutionLevel user
SetCompressor /SOLID lzma
!define MUI_ABORTWARNING
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"
Section "游戏"
 SetOutPath "$INSTDIR"
 File "${DIST_DIR}/EastwindAcademy.exe"
 File /nonfatal "${DIST_DIR}/README.txt"
 File /nonfatal "${DIST_DIR}/THIRD-PARTY.txt"
 SetOutPath "$INSTDIR\audio-tools"
 File /r "${DIST_DIR}/audio-tools/*"
 SetOutPath "$INSTDIR"
 CreateDirectory "$SMPROGRAMS\EastwindAcademy"
 CreateShortcut "$SMPROGRAMS\EastwindAcademy\东风学园.lnk" "$INSTDIR\EastwindAcademy.exe"
 CreateShortcut "$SMPROGRAMS\EastwindAcademy\卸载.lnk" "$INSTDIR\Uninstall.exe"
 WriteRegStr HKCU "Software\EastwindAcademy" "InstallDir" "$INSTDIR"
 WriteUninstaller "$INSTDIR\Uninstall.exe"
 WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\EastwindAcademy" "DisplayName" "东风学园（开发版）"
 WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\EastwindAcademy" "DisplayVersion" "${VERSION}"
 WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\EastwindAcademy" "UninstallString" '"$INSTDIR\Uninstall.exe"'
 WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\EastwindAcademy" "InstallLocation" "$INSTDIR"
SectionEnd
Section "Uninstall"
 Delete "$INSTDIR\EastwindAcademy.exe"
 Delete "$INSTDIR\README.txt"
 Delete "$INSTDIR\THIRD-PARTY.txt"
 RMDir /r "$INSTDIR\audio-tools"
 Delete "$INSTDIR\Uninstall.exe"
 RMDir "$INSTDIR"
 RMDir /r "$SMPROGRAMS\EastwindAcademy"
 DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\EastwindAcademy"
 DeleteRegKey HKCU "Software\EastwindAcademy"
 MessageBox MB_YESNO|MB_DEFBUTTON2 "是否删除本机客户端设置、缓存和录音？服务器账号存档不会被删除。" /SD IDNO IDNO keep_data
 RMDir /r "$APPDATA\Godot\app_userdata\东风学园 Eastwind Academy"
 keep_data:
SectionEnd
