; if you want to build this, you need to download and install NSIS from https://nsis.sourceforge.io/Download or
; execute this on a CMD or PowerShell window: winget install NSIS.NSIS

Unicode true
RequestExecutionLevel admin

!define AUTHOR "YorVeX"

; Automatically detect the name of the parent directory to use it as the app name
!tempfile MYINCFILE
!system 'for %I in (..\..\.) do echo !define APPNAME "%~nxI" > "${MYINCFILE}"'
!include "${MYINCFILE}"
!delfile "${MYINCFILE}"
!define APPDISPLAYNAME "${APPNAME} OBS Plugin"

; Stage the exact same validated module, codecs and locales as the manual archive.
!system 'release-win-x64.cmd' = 0

; Automatically detect the version of the library in the publish folder to use it as the app version
!define STAGED_PLUGIN "..\release\win-x64\plugins\${APPNAME}"
!getdllversion "${STAGED_PLUGIN}\${APPNAME}.dll" ver
!define VERSION "${ver1}.${ver2}.${ver3}.${ver4}"
!define DISPLAY_VERSION "v${ver1}.${ver2}.${ver3}"
VIProductVersion "${VERSION}"
VIAddVersionKey "ProductName" "${APPNAME}"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "VIProductVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "Copyright (c) 2023-2026 ${AUTHOR}, https://github.com/${AUTHOR}"
VIAddVersionKey "FileDescription" "${APPDISPLAYNAME}"

; Main install settings
Name "${APPDISPLAYNAME} ${DISPLAY_VERSION}"
Caption "Beam plugin for OBS Studio"
Icon "..\..\img\${APPNAME}-Icon.ico"
UninstallIcon "..\..\img\${APPNAME}-Icon.ico"
OutFile "..\release\win-x64\${APPNAME}-${VERSION}-win-x64-installer.exe"
SetCompressor lzma

; Define splash screen
Function .onInit
	InitPluginsDir
	SetOutPath "$PLUGINSDIR"

	File "/oname=$PLUGINSDIR\Splash.jpg" "..\..\img\${APPNAME}-SplashScreen.jpg"
	; Need to download and install this plugin for this to work: https://nsis.sourceforge.io/NewAdvSplash_plug-in (the default plugins can only use BMP files)
	newadvsplash::show 1500 500 500 0x04025C /NOCANCEL "$PLUGINSDIR\Splash.jpg"
	Delete "$PLUGINSDIR\Splash.jpg"
FunctionEnd

; Modern interface settings
!include "MUI.nsh"
!include "LogicLib.nsh"
!include "WordFunc.nsh"
!insertmacro VersionCompare

!define MUI_ABORTWARNING
!define MUI_ICON "..\..\img\${APPNAME}-Icon.ico"
!define MUI_UNICON "..\..\img\${APPNAME}-Icon.ico"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_LICENSE "..\..\LICENSE"
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

; Set languages (first is default language)
!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "French"
!insertmacro MUI_LANGUAGE "German"
!insertmacro MUI_LANGUAGE "Spanish"
!insertmacro MUI_LANGUAGE "Italian"
!insertmacro MUI_LANGUAGE "Dutch"
!insertmacro MUI_LANGUAGE "PortugueseBR"
!insertmacro MUI_RESERVEFILE_LANGDLL

; With the all-users shell context, $APPDATA resolves to ProgramData, even if relocated.
; Portable installations use their own plugins folder and are never managed here.
!define PLUGIN_DIR "$APPDATA\obs-studio\plugins\${APPNAME}"
!define UNINSTALLER "$INSTDIR\uninstall-${APPNAME}-win-x64.exe"

Var OBS_INSTALL_DIR
Var OBS_VERSION

; Keep OBS detection for the compatibility checks even after migration support is retired.
Function DetectOBS
	; OBS and its uninstall entry may be in different registry views.
	SetRegView 64
	ReadRegStr $OBS_INSTALL_DIR HKLM "SOFTWARE\OBS Studio" ""
	ReadRegStr $OBS_VERSION HKLM "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\OBS Studio" "DisplayVersion"
	${If} $OBS_INSTALL_DIR == ""
		ReadRegStr $OBS_INSTALL_DIR HKLM "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\OBS Studio" "InstallLocation"
	${EndIf}
	SetRegView 32
	${If} $OBS_INSTALL_DIR == ""
		ReadRegStr $OBS_INSTALL_DIR HKLM "SOFTWARE\OBS Studio" ""
	${EndIf}
	${If} $OBS_INSTALL_DIR == ""
		ReadRegStr $OBS_INSTALL_DIR HKLM "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\OBS Studio" "InstallLocation"
	${EndIf}
	${If} $OBS_VERSION == ""
		ReadRegStr $OBS_VERSION HKLM "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\OBS Studio" "DisplayVersion"
	${EndIf}
	${If} $OBS_INSTALL_DIR == ""
		StrCpy $OBS_INSTALL_DIR "$PROGRAMFILES64\obs-studio"
	${EndIf}
FunctionEnd

; BEGIN OBS_LEGACY_PATHS
; When upgrades from pre-33 layouts are no longer supported, remove all blocks
; marked OBS_LEGACY_PATHS here, in release-win-x64.cmd and in the root README.md.
Var LEGACY_ROOT

Function CleanLegacyFiles
	${If} $LEGACY_ROOT == ""
		Return
	${EndIf}

	; The old 64bit directory is shared. Only remove the old installer's codec
	; payload when both its uninstaller and Beam itself are present.
	${If} ${FileExists} "$LEGACY_ROOT\obs-plugins\64bit\${APPNAME}.dll"
	${AndIf} ${FileExists} "$LEGACY_ROOT\obs-plugins\uninstall-${APPNAME}-win-x64.exe"
		Delete /REBOOTOK "$LEGACY_ROOT\obs-plugins\64bit\density.dll"
		Delete /REBOOTOK "$LEGACY_ROOT\obs-plugins\64bit\density.pdb"
		Delete /REBOOTOK "$LEGACY_ROOT\obs-plugins\64bit\FpngeLib.dll"
		Delete /REBOOTOK "$LEGACY_ROOT\obs-plugins\64bit\FpngeLib.pdb"
		Delete /REBOOTOK "$LEGACY_ROOT\obs-plugins\64bit\QoirLib.dll"
		Delete /REBOOTOK "$LEGACY_ROOT\obs-plugins\64bit\QoirLib.pdb"
		Delete /REBOOTOK "$LEGACY_ROOT\obs-plugins\64bit\turbojpeg.dll"
	${EndIf}
	Delete /REBOOTOK "$LEGACY_ROOT\obs-plugins\64bit\${APPNAME}.dll"
	Delete /REBOOTOK "$LEGACY_ROOT\obs-plugins\64bit\${APPNAME}.pdb"
	Delete /REBOOTOK "$LEGACY_ROOT\obs-plugins\uninstall-${APPNAME}-win-x64.exe"
	RMDir /r /REBOOTOK "$LEGACY_ROOT\data\obs-plugins\${APPNAME}"
FunctionEnd
; END OBS_LEGACY_PATHS

Section "${APPDISPLAYNAME}" Section1
	SectionIn RO
	SetShellVarContext all
	StrCpy $INSTDIR "${PLUGIN_DIR}"
	Call DetectOBS
	${IfNot} ${FileExists} "$OBS_INSTALL_DIR\bin\64bit\obs64.exe"
		MessageBox MB_OKCANCEL|MB_ICONEXCLAMATION "OBS Studio was not found in $OBS_INSTALL_DIR. Install Beam to $INSTDIR anyway? Portable OBS installations require the manual archive." /SD IDOK IDOK +2
		Abort
	${ElseIf} $OBS_VERSION != ""
		${VersionCompare} "33.0" "$OBS_VERSION" $R0
		${If} $R0 == 1
			MessageBox MB_OKCANCEL|MB_ICONEXCLAMATION "OBS Studio $OBS_VERSION cannot load this plugin. Installing it replaces the previous version of Beam and requires OBS Studio 33.0 or newer. Continue?" /SD IDCANCEL IDOK +2
			Abort
		${EndIf}
	${EndIf}

	nsExec::ExecToStack '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -Command "if (Get-Process -Name obs64,obs -ErrorAction SilentlyContinue) { exit 1 }; exit 0"'
	Pop $R1
	Pop $R2
	${If} $R1 == 1
		MessageBox MB_OK|MB_ICONSTOP "Please close OBS Studio before installing or updating Beam." /SD IDOK
		Abort
	${EndIf}

	SetOverwrite on
	AllowSkipFiles off
	SetOutPath "$INSTDIR"
	File /r "${STAGED_PLUGIN}\*.*"
	WriteUninstaller "${UNINSTALLER}"

	; BEGIN OBS_LEGACY_PATHS
	; Run after extraction but before replacing the previous InstallDir registry value.
	; Older Beam installers recorded the OBS root, which may no longer be the current one.
	ReadRegStr $LEGACY_ROOT HKLM "Software\${APPNAME}" "InstallDir"
	${If} $LEGACY_ROOT != $INSTDIR
		Call CleanLegacyFiles
	${EndIf}
	StrCpy $LEGACY_ROOT "$OBS_INSTALL_DIR"
	Call CleanLegacyFiles
	StrCpy $LEGACY_ROOT "$PROGRAMFILES64\obs-studio"
	Call CleanLegacyFiles

	; Legacy ProgramData shared the current data directory. Remove only its old binaries.
	RMDir /r /REBOOTOK "$INSTDIR\bin\64bit"
	RMDir "$INSTDIR\bin"

	; Earlier installers created a per-user shortcut.
	SetShellVarContext current
	Delete "$SMPROGRAMS\${APPDISPLAYNAME}\Uninstall ${APPDISPLAYNAME}.lnk"
	RMDir "$SMPROGRAMS\${APPDISPLAYNAME}"
	SetShellVarContext all
	; END OBS_LEGACY_PATHS

	CreateDirectory "$SMPROGRAMS\${APPDISPLAYNAME}"
	CreateShortcut "$SMPROGRAMS\${APPDISPLAYNAME}\Uninstall ${APPDISPLAYNAME}.lnk" "${UNINSTALLER}"

	WriteRegStr HKLM "Software\${APPNAME}" "InstallDir" "$INSTDIR"
	WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}" "DisplayName" "${APPDISPLAYNAME}"
	WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}" "UninstallString" '$\"${UNINSTALLER}$\"'
	WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}" "Publisher" "${AUTHOR}"
	WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}" "HelpLink" "https://github.com/${AUTHOR}/${APPNAME}"
	WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}" "DisplayVersion" "${DISPLAY_VERSION}"
SectionEnd

!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
	!insertmacro MUI_DESCRIPTION_TEXT ${Section1} "Install ${APPDISPLAYNAME} into the shared OBS Studio 33+ plugin folder for all users"
!insertmacro MUI_FUNCTION_DESCRIPTION_END

UninstallText "This will uninstall the ${APPDISPLAYNAME} from your system"

Section Uninstall
	SetShellVarContext all
	DeleteRegKey HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}"
	DeleteRegKey HKLM "Software\${APPNAME}"
	Delete "$SMPROGRAMS\${APPDISPLAYNAME}\Uninstall ${APPDISPLAYNAME}.lnk"
	RMDir "$SMPROGRAMS\${APPDISPLAYNAME}"

	; Never recursively delete an arbitrary $INSTDIR supplied to the uninstaller.
	SetOutPath "$TEMP"
	RMDir /r /REBOOTOK "${PLUGIN_DIR}"
SectionEnd
