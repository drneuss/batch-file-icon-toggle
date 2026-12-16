BATCH FILE ICON TOGGLE

1. Extract all files into one folder. Double-click bat_icon.bat.
2. Accept the Windows administrator prompt and select an ICO file you have permission to use.
3. Double-click bat_icon.bat again and accept the prompt to restore the exact previous setting.
4. Run again to choose another icon.

The script changes only the default value of HKLM\SOFTWARE\Classes\batfile\DefaultIcon.
It is a machine-wide icon change for accounts using the standard BAT association.
It does not change how batch files run, file contents, or .cmd file icons.
The original setting and icon are retained in %ProgramData%\BatarangBatIconToggle
and in Backups\<timestamp_GUID> beside this script. SHA-256 verifies each copy.
The local copy must succeed before applying or restoring the icon. Use a writable folder.
Restoration also archives a separate before_restore snapshot in both locations.
The live toggle marker remains in ProgramData; local backups are archival copies,
not automatic recovery markers. Existing v1 active sessions are mirrored on restoration.
The local active.clixml copy (when present) is historical and is never used as a live marker.
It will refuse to apply if it detects a nonstandard BAT association or an icon override.
It also refuses to overwrite a subsequent third-party icon change during restoration.
Explorer receives a standard shell refresh notification. If cached icons remain, sign out and back in.
No downloads or dependencies. Intended for Windows 10/11, Windows PowerShell 5.1.
The launcher's execution policy override applies to that PowerShell process only.
This package has not been executed on Windows in the build environment.
No artwork is included. Legacy backup names are retained for restoration compatibility.
