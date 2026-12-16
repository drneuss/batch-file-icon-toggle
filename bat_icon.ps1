param([switch]$Elevated)
$ErrorActionPreference = 'Stop'
$mutex = $null
$locked = $false
$key = $null
$exitCode = 0
try {
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        if ($Elevated) { throw 'Administrator permission was not granted.' }
        $argsLine = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '" -Elevated'
        $proc = Start-Process -FilePath "$PSHOME\powershell.exe" -ArgumentList $argsLine -Verb RunAs -Wait -PassThru
        exit $proc.ExitCode
    }
    $mutex = New-Object System.Threading.Mutex($false, 'Global\BatarangBatIconToggle_v1')
    try { $locked = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $locked = $true }
    if (-not $locked) { throw 'Another instance of the icon toggle is already running.' }
    $root = Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'BatarangBatIconToggle'
    $localRoot = Join-Path $PSScriptRoot 'Backups'
    # Copy an archival file without overwriting; verify byte integrity.
    function Copy-BackupFile($sourceFile, $localFolder) {
        New-Item -ItemType Directory -Path $localFolder -Force | Out-Null
        $targetFile = Join-Path $localFolder ([IO.Path]::GetFileName($sourceFile))
        if (-not (Test-Path -LiteralPath $targetFile)) {
            [IO.File]::Copy($sourceFile, $targetFile, $false)
        }
        if ((Get-FileHash -LiteralPath $sourceFile -Algorithm SHA256).Hash -cne (Get-FileHash -LiteralPath $targetFile -Algorithm SHA256).Hash) {
            throw "Backup copy differs: $targetFile. Existing files were not overwritten."
        }
    }
    $active = Join-Path $root 'active.clixml'
    $regPath = 'SOFTWARE\Classes\batfile\DefaultIcon'
    $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($regPath, $true)
    if ($null -eq $key) { throw 'The standard batfile DefaultIcon key does not exist. No registry change made.' }
    $opts = [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames
    function Refresh-Icons {
        if (-not ('Batarang.Shell' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Batarang {
    public static class Shell {
        [DllImport("shell32.dll")]
        public static extern void SHChangeNotify(uint eventId, uint flags, IntPtr item1, IntPtr item2);
    }
}
'@
        }
        [Batarang.Shell]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
    }
    $exists = $key.GetValueNames() -contains ''
    $current = $key.GetValue('', $null, $opts)
    if (Test-Path -LiteralPath $active) {
        $state = Import-Clixml -LiteralPath $active
        if ($state.Version -ne 1 -or $state.RegistryPath -ne $regPath -or $state.Session -notmatch '^\d{8}_\d{6}_[a-f0-9]{32}$') { throw 'Invalid backup state. Nothing changed.' }
        $backupFolder = Join-Path $root $state.Session
        if (-not (Test-Path -LiteralPath $backupFolder -PathType Container)) { throw 'Backup directory missing. Nothing changed.' }
        $archive = Join-Path $backupFolder 'restored.clixml'
        if (Test-Path -LiteralPath $archive) { throw 'Backup archive already exists. Nothing changed.' }
        $sameOriginal = ($exists -eq [bool]$state.HadValue) -and ((-not $exists) -or (([string]$current -ceq [string]$state.OriginalValue) -and ($key.GetValueKind('').ToString() -eq $state.OriginalKind)))
        $sameInstalled = $exists -and ($current -ceq $state.InstalledValue) -and ($key.GetValueKind('') -eq [Microsoft.Win32.RegistryValueKind]::String)
        if (-not $sameOriginal -and -not $sameInstalled) { throw 'The icon registry value has been changed by another program. The saved backup was retained; no change made.' }
        # Mirror original backup and icon even for an active session made by v1.
        $localFolder = Join-Path $localRoot $state.Session
        Get-ChildItem -LiteralPath $backupFolder -File | ForEach-Object { Copy-BackupFile $_.FullName $localFolder }
        Copy-BackupFile $active $localFolder
        # Save a separate record of the value immediately before restoration.
        $restoreSession = (Get-Date -Format 'yyyyMMdd_HHmmss') + '_' + [Guid]::NewGuid().ToString('N')
        $restoreFolder = Join-Path $root $restoreSession
        New-Item -Path $restoreFolder -ItemType Directory | Out-Null
        $restoreBackup = Join-Path $restoreFolder 'before_restore.clixml'
        [pscustomobject]@{RegistryPath=$regPath; HadValue=$exists; Value=$current; Kind=$(if ($exists) {$key.GetValueKind('').ToString()} else {''}); OriginalSession=$state.Session} | Export-Clixml -LiteralPath $restoreBackup -NoClobber
        Copy-BackupFile $restoreBackup (Join-Path $localRoot $restoreSession)
        if (-not $sameOriginal) {
            if ($state.HadValue) {
                if ($state.OriginalKind -notin @('String','ExpandString')) { throw 'Unsupported original registry value type.' }
                $kind = [Microsoft.Win32.RegistryValueKind]([Enum]::Parse([Microsoft.Win32.RegistryValueKind], [string]$state.OriginalKind))
                $key.SetValue('', [string]$state.OriginalValue, $kind)
            } else { $key.DeleteValue('', $false) }
            $key.Flush()
        }
        Move-Item -LiteralPath $active -Destination $archive
        Copy-BackupFile $archive $localFolder
        Refresh-Icons
        Write-Host 'Original BAT file icon restored.' -ForegroundColor Green
    } else {
        # Refuse nonstandard file associations instead of modifying their commands.
        $ext = [Microsoft.Win32.Registry]::ClassesRoot.OpenSubKey('.bat')
        try { if ($null -eq $ext -or $ext.GetValue('') -ne 'batfile') { throw 'The .bat association is nonstandard. No registry change made.' } } finally { if ($ext) { $ext.Close() } }
        $userChoice = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.bat\UserChoice')
        try { if ($userChoice -and $userChoice.GetValue('ProgId') -and $userChoice.GetValue('ProgId') -ne 'batfile') { throw 'A different per-user BAT handler is active. No registry change made.' } } finally { if ($userChoice) { $userChoice.Close() } }
        $userClass = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Classes\batfile')
        try { if ($userClass) { throw 'A per-user batfile class override exists. No registry change made.' } } finally { if ($userClass) { $userClass.Close() } }
        $extIcon = [Microsoft.Win32.Registry]::ClassesRoot.OpenSubKey('.bat\DefaultIcon')
        try { if ($extIcon) { throw 'An extension-specific BAT icon override exists. No registry change made.' } } finally { if ($extIcon) { $extIcon.Close() } }
        $origKind = if ($exists) { $key.GetValueKind('').ToString() } else { '' }
        if ($exists -and $origKind -notin @('String','ExpandString')) { throw 'Unsupported original registry value type.' }
        Write-Host 'BATCH FILE ICON TOGGLE' -ForegroundColor Cyan
        Write-Host 'Select your own authorised ICO file, or leave blank to cancel.'
        Add-Type -AssemblyName System.Windows.Forms
        $dialog = New-Object System.Windows.Forms.OpenFileDialog
        $dialog.Filter = 'Icon files (*.ico)|*.ico'
        $dialog.CheckFileExists = $true
        try {
            $choice = if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { '1' } else { '0' }
            $source = $dialog.FileName
        } finally { $dialog.Dispose() }
        if ($choice -ne '0') {
            if ([IO.Path]::GetExtension($source) -ine '.ico' -or -not (Test-Path -LiteralPath $source -PathType Leaf)) { throw 'Select a valid ICO file.' }
            $iconName = 'selected.ico'
            $session = (Get-Date -Format 'yyyyMMdd_HHmmss') + '_' + [Guid]::NewGuid().ToString('N')
            $folder = Join-Path $root $session
            New-Item -Path $folder -ItemType Directory -Force | Out-Null
            $dest = Join-Path $folder $iconName
            [IO.File]::Copy($source, $dest, $false)
            $newValue = '"' + $dest + '",0'
            $state = [pscustomobject]@{Version=1; RegistryPath=$regPath; Session=$session; HadValue=$exists; OriginalValue=$current; OriginalKind=$origKind; InstalledValue=$newValue; AppliedAt=(Get-Date).ToString('o')}
            $originalBackup = Join-Path $folder 'original.clixml'
            $state | Export-Clixml -LiteralPath $originalBackup -NoClobber
            $localFolder = Join-Path $localRoot $session
            Copy-BackupFile $originalBackup $localFolder
            Copy-BackupFile $dest $localFolder
            Write-Host "Local backup: $localFolder"
            [IO.File]::Copy($originalBackup, $active, $false)
            $key.SetValue('', $newValue, [Microsoft.Win32.RegistryValueKind]::String)
            $key.Flush()
            Refresh-Icons
            Write-Host 'Selected icon applied. Run the same batch file again to restore.' -ForegroundColor Green
        } else { Write-Host 'Cancelled. Nothing changed.' }
    }
    Start-Sleep -Seconds 2
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    $exitCode = 1
    if ($Elevated) { Read-Host 'Press Enter to close' | Out-Null }
} finally {
    if ($key) { $key.Close() }
    if ($locked) { $mutex.ReleaseMutex() }
    if ($mutex) { $mutex.Dispose() }
}
exit $exitCode
