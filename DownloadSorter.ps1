param(
    [switch]$SortNow,   # -SortNow: run one sorting pass and exit (no tray)
    [switch]$UndoNow    # -UndoNow: undo the last sort batch and exit (no tray)
)

# ============================================================
#  DownloadSorter — auto-organize your Downloads folder
#  Files are moved into subfolders named after their extension
#  (ZIP, EXE, TORRENT, PDF, ...; no extension -> OTHER).
#  Tray app, WinForms, no dependencies, no install.
# ============================================================

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# ---------- Paths & settings ----------
# Robust folder detection for both .ps1 and compiled .exe (ps2exe)
$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot }
    elseif ($MyInvocation.MyCommand.Path) { Split-Path -Parent $MyInvocation.MyCommand.Path }
    else { Split-Path -Parent ([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) }
$SettingsPath = Join-Path $ScriptDir 'settings.json'
$LogPath      = Join-Path $ScriptDir 'movelog.json'

# Files belonging to the app itself — never move these
$OwnFiles = @('settings.json','movelog.json','reminder.txt',
              'DownloadSorter.ps1','DownloadSorter.exe','DownloadSorter.vbs',
              'DownloadSorter-TEST.bat','DownloadSorter.ico')

$DefaultSettings = [ordered]@{
    WatchFolder       = (Join-Path $env:USERPROFILE 'Downloads')
    Auto              = $true                 # background auto-sort on/off
    SweepSeconds      = 15                     # how often to sweep in auto mode
    MinAgeSeconds     = 5                      # skip files newer than this (still downloading)
    IgnoredExtensions = @()                    # extensions to leave untouched (no dot)
    TempExtensions    = @('crdownload','part','download','opdownload','tmp')
    Autostart         = $false
    Paused            = $false
    EnableUndo        = $true
}

function Copy-Defaults {
    $c = [ordered]@{}
    foreach ($k in $DefaultSettings.Keys) { $c[$k] = $DefaultSettings[$k] }
    return $c
}

function Load-Settings {
    if (Test-Path $SettingsPath) {
        try {
            $j = Get-Content $SettingsPath -Raw | ConvertFrom-Json
            $s = [ordered]@{}
            foreach ($k in $DefaultSettings.Keys) {
                if ($null -ne $j.$k) { $s[$k] = $j.$k } else { $s[$k] = $DefaultSettings[$k] }
            }
            $s.IgnoredExtensions = @($s.IgnoredExtensions)
            $s.TempExtensions    = @($s.TempExtensions)
            return $s
        } catch { return Copy-Defaults }
    }
    return Copy-Defaults
}

function Save-Settings {
    $script:Settings | ConvertTo-Json | Set-Content $SettingsPath -Encoding UTF8
}

$script:Settings = Load-Settings

# ---------- Palette ----------
$clrBg      = [System.Drawing.Color]::FromArgb(24, 24, 37)
$clrPanel   = [System.Drawing.Color]::FromArgb(34, 34, 52)
$clrPanel2  = [System.Drawing.Color]::FromArgb(44, 44, 66)
$clrAccent  = [System.Drawing.Color]::FromArgb(86, 156, 255)
$clrAccent2 = [System.Drawing.Color]::FromArgb(120, 220, 170)
$clrText    = [System.Drawing.Color]::FromArgb(232, 232, 245)
$clrMuted   = [System.Drawing.Color]::FromArgb(150, 150, 175)
$clrDanger  = [System.Drawing.Color]::FromArgb(230, 90, 110)

function Font([single]$size, [string]$style = 'Regular') {
    New-Object System.Drawing.Font('Segoe UI', $size, [System.Drawing.FontStyle]::$style)
}

# ---------- UI helpers ----------
function New-FlatButton {
    param([string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H,
          [System.Drawing.Color]$Back, [System.Drawing.Color]$Fore, [single]$FontSize = 10)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text
    $b.SetBounds($X, $Y, $W, $H)
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderSize = 0
    $b.BackColor = $Back
    $b.ForeColor = $Fore
    $b.Font = Font $FontSize 'Bold'
    $b.Cursor = 'Hand'
    $hover = [System.Drawing.Color]::FromArgb(
        [Math]::Min(255, $Back.R + 28), [Math]::Min(255, $Back.G + 28), [Math]::Min(255, $Back.B + 28))
    $b.Add_MouseEnter({ $this.BackColor = $hover }.GetNewClosure())
    $b.Add_MouseLeave({ $this.BackColor = $Back }.GetNewClosure())
    return $b
}

function Set-RoundedRegion {
    param($Control, [int]$Radius)
    $d = $Radius * 2
    $w = $Control.Width; $h = $Control.Height
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $p.AddArc(0, 0, $d, $d, 180, 90)
    $p.AddArc($w - $d, 0, $d, $d, 270, 90)
    $p.AddArc($w - $d, $h - $d, $d, $d, 0, 90)
    $p.AddArc(0, $h - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    $Control.Region = New-Object System.Drawing.Region($p)
}

# Shared stepper handler: reads everything from $this.Tag, writes to real $script:Settings
$script:StepHandler = {
    $d = $this.Tag
    $new = [int]$script:Settings[$d.Key] + ($d.Dir * $d.Step)
    $new = [Math]::Max($d.Min, [Math]::Min($d.Max, $new))
    $script:Settings[$d.Key] = $new
    $d.Val.Text = "$new $($d.Suffix)"
}

# Custom stepper: - [value] +  ; writes straight into $Settings[$Key]
function New-Stepper {
    param($Parent, [int]$X, [int]$Y, [string]$Title, [string]$Key,
          [int]$Min, [int]$Max, [int]$Step, [string]$Suffix)

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $Title; $lbl.ForeColor = $clrText; $lbl.Font = Font 11
    $lbl.SetBounds($X, $Y + 6, 280, 24)
    $Parent.Controls.Add($lbl)

    $bx = $X + 360
    $minus = New-FlatButton '-' $bx $Y 38 38 $clrPanel2 $clrText 14
    $plus  = New-FlatButton '+' ($bx + 168) $Y 38 38 $clrPanel2 $clrText 14

    $val = New-Object System.Windows.Forms.Label
    $val.TextAlign = 'MiddleCenter'; $val.ForeColor = $clrAccent2
    $val.Font = Font 12 'Bold'; $val.BackColor = $clrPanel
    $val.SetBounds($bx + 42, $Y, 122, 38)
    $val.Text = "$([int]$script:Settings[$Key]) $Suffix"

    $minus.Tag = @{ Key=$Key; Min=$Min; Max=$Max; Step=$Step; Suffix=$Suffix; Val=$val; Dir=-1 }
    $plus.Tag  = @{ Key=$Key; Min=$Min; Max=$Max; Step=$Step; Suffix=$Suffix; Val=$val; Dir= 1 }
    $minus.Add_Click($script:StepHandler)
    $plus.Add_Click($script:StepHandler)

    $Parent.Controls.AddRange(@($minus, $val, $plus))
}

# ---------- App icon ----------
function New-AppIcon {
    $bmp = New-Object System.Drawing.Bitmap(32, 32)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear([System.Drawing.Color]::Transparent)
    # folder-ish glyph
    $g.FillRectangle((New-Object System.Drawing.SolidBrush($clrAccent)), 3, 9, 26, 19)
    $g.FillRectangle((New-Object System.Drawing.SolidBrush($clrAccent)), 3, 6, 12, 5)
    $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::White, 2.5)
    $g.DrawLine($pen, 16, 14, 16, 23)   # down arrow
    $g.DrawLine($pen, 11, 18, 16, 23)
    $g.DrawLine($pen, 21, 18, 16, 23)
    $g.Dispose()
    return [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
}
$AppIcon = New-AppIcon

# ============================================================
#  Core sorting logic
# ============================================================
function Test-FileLocked {
    param([string]$Path)
    try {
        $fs = [System.IO.File]::Open($Path, 'Open', 'Read', 'None')
        $fs.Close(); $fs.Dispose()
        return $false
    } catch { return $true }
}

# Returns a unique target path inside $DestDir for a file named $Name (adds " (n)" on conflict)
function Resolve-UniqueTarget {
    param([string]$DestDir, [string]$Name)
    $target = Join-Path $DestDir $Name
    if (-not (Test-Path -LiteralPath $target)) { return $target }
    $base = [System.IO.Path]::GetFileNameWithoutExtension($Name)
    $ext  = [System.IO.Path]::GetExtension($Name)
    $n = 1
    do {
        $target = Join-Path $DestDir ("{0} ({1}){2}" -f $base, $n, $ext)
        $n++
    } while (Test-Path -LiteralPath $target)
    return $target
}

function Append-Log {
    param([array]$Entries)
    if (-not $script:Settings.EnableUndo -or $Entries.Count -eq 0) { return }
    # JSON Lines: one compact JSON object per line — robust append, no array re-serialization.
    $lines = $Entries | ForEach-Object { $_ | ConvertTo-Json -Compress }
    Add-Content -LiteralPath $LogPath -Value $lines -Encoding UTF8
}

# Sort the watch folder once. Returns @{ Moved=<int>; Error=<string|null> }
function Invoke-Sort {
    $folder = $script:Settings.WatchFolder
    if ([string]::IsNullOrWhiteSpace($folder) -or -not (Test-Path -LiteralPath $folder)) {
        return @{ Moved = 0; Error = "Watch folder not found" }
    }

    $batch = [guid]::NewGuid().ToString()
    $moved = 0
    $entries = @()

    foreach ($f in (Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue)) {
        if ($OwnFiles -contains $f.Name) { continue }
        $ext = $f.Extension.TrimStart('.').ToLower()
        if ($script:Settings.TempExtensions    -contains $ext) { continue }
        if ($script:Settings.IgnoredExtensions -contains $ext) { continue }
        if (((Get-Date) - $f.LastWriteTime).TotalSeconds -lt [int]$script:Settings.MinAgeSeconds) { continue }
        if (Test-FileLocked $f.FullName) { continue }

        $folderName = if ($ext) { $ext.ToUpper() } else { 'OTHER' }
        $destDir = Join-Path $folder $folderName
        New-Item -ItemType Directory -Force -Path $destDir | Out-Null
        $target = Resolve-UniqueTarget $destDir $f.Name

        try {
            Move-Item -LiteralPath $f.FullName -Destination $target -ErrorAction Stop
            $moved++
            $entries += [pscustomobject]@{
                Batch = $batch
                Time  = (Get-Date).ToString('o')
                Src   = $f.FullName
                Dest  = $target
            }
        } catch { } # file vanished or got locked mid-move — skip silently
    }

    Append-Log $entries
    return @{ Moved = $moved; Error = $null }
}

# Reverse the most recent sort batch. Returns number of restored files.
function Undo-LastBatch {
    if (-not (Test-Path $LogPath)) { return 0 }
    $lines = @(Get-Content -LiteralPath $LogPath | Where-Object { $_.Trim().Length -gt 0 })
    if ($lines.Count -eq 0) { return 0 }
    $entries = @($lines | ForEach-Object { $_ | ConvertFrom-Json })

    $lastBatch = $entries[-1].Batch
    $items = $entries | Where-Object { $_.Batch -eq $lastBatch }
    $restored = 0

    $destDirs = @{}
    foreach ($it in $items) {
        if (Test-Path -LiteralPath $it.Dest) {
            $srcDir = Split-Path -Parent $it.Src
            if (-not (Test-Path -LiteralPath $srcDir)) { New-Item -ItemType Directory -Force -Path $srcDir | Out-Null }
            $restoreTarget = Resolve-UniqueTarget $srcDir (Split-Path -Leaf $it.Src)
            try {
                Move-Item -LiteralPath $it.Dest -Destination $restoreTarget -ErrorAction Stop
                $restored++
                $destDirs[(Split-Path -Parent $it.Dest)] = $true
            } catch { }
        }
    }
    # Remove now-empty category folders we emptied during undo
    foreach ($d in $destDirs.Keys) {
        if ((Test-Path -LiteralPath $d) -and @(Get-ChildItem -LiteralPath $d -Force).Count -eq 0) {
            Remove-Item -LiteralPath $d -Force -ErrorAction SilentlyContinue
        }
    }

    $remaining = @($entries | Where-Object { $_.Batch -ne $lastBatch })
    if ($remaining.Count -eq 0) { Remove-Item $LogPath -ErrorAction SilentlyContinue }
    else { ($remaining | ForEach-Object { $_ | ConvertTo-Json -Compress }) | Set-Content -LiteralPath $LogPath -Encoding UTF8 }
    return $restored
}

# ---------- Autostart ----------
function Set-Autostart {
    param([bool]$Enable)
    $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    $name = 'DownloadSorter'
    $vbs = Join-Path $ScriptDir 'DownloadSorter.vbs'
    if ($Enable) { Set-ItemProperty -Path $runKey -Name $name -Value ("wscript.exe `"$vbs`"") }
    else { Remove-ItemProperty -Path $runKey -Name $name -ErrorAction SilentlyContinue }
}

# ============================================================
#  -SortNow mode (one pass, no tray)
# ============================================================
if ($SortNow) {
    $r = Invoke-Sort
    if ($r.Error) { Write-Host "Error: $($r.Error)" } else { Write-Host "Sorted $($r.Moved) file(s)." }
    exit
}
if ($UndoNow) {
    $n = Undo-LastBatch
    Write-Host "Restored $n file(s)."
    exit
}

# --- Single instance ---
$mutex = New-Object System.Threading.Mutex($false, 'Global\DownloadSorterSingleInstance')
if (-not $mutex.WaitOne(0)) { exit }

# ============================================================
#  Settings window
# ============================================================
$form = New-Object System.Windows.Forms.Form
$form.Text = 'DownloadSorter'
$form.FormBorderStyle = 'None'
$form.StartPosition = 'CenterScreen'
$form.Size = New-Object System.Drawing.Size(680, 600)
$form.BackColor = $clrBg
$form.Icon = $AppIcon
$form.Add_Shown({ Set-RoundedRegion $form 16 })

# Title bar
$titleBar = New-Object System.Windows.Forms.Panel
$titleBar.SetBounds(0, 0, 680, 48); $titleBar.BackColor = $clrPanel
$form.Controls.Add($titleBar)

$appTitle = New-Object System.Windows.Forms.Label
$appTitle.Text = "  DownloadSorter"
$appTitle.ForeColor = $clrText; $appTitle.Font = Font 13 'Bold'
$appTitle.SetBounds(14, 10, 360, 28); $appTitle.BackColor = $clrPanel
$titleBar.Controls.Add($appTitle)

$btnClose = New-FlatButton 'X' 632 8 36 32 $clrPanel $clrMuted 11
$btnClose.Add_MouseEnter({ $this.BackColor = $clrDanger; $this.ForeColor = 'White' })
$btnClose.Add_MouseLeave({ $this.BackColor = $clrPanel; $this.ForeColor = $clrMuted })
$btnClose.Add_Click({ $form.Hide() })
$titleBar.Controls.Add($btnClose)

$btnMin = New-FlatButton '_' 592 8 36 32 $clrPanel $clrMuted 11
$btnMin.Add_Click({ $form.WindowState = 'Minimized' })
$titleBar.Controls.Add($btnMin)

# Drag window by title bar
$script:drag = $false
$onDown = { $script:drag = $true; $script:dragPt = [System.Windows.Forms.Cursor]::Position; $script:formPt = $form.Location }
$onMove = {
    if ($script:drag) {
        $cur = [System.Windows.Forms.Cursor]::Position
        $form.Location = New-Object System.Drawing.Point(
            ($script:formPt.X + $cur.X - $script:dragPt.X),
            ($script:formPt.Y + $cur.Y - $script:dragPt.Y))
    }
}
$onUp = { $script:drag = $false }
$titleBar.Add_MouseDown($onDown); $titleBar.Add_MouseMove($onMove); $titleBar.Add_MouseUp($onUp)
$appTitle.Add_MouseDown($onDown); $appTitle.Add_MouseMove($onMove); $appTitle.Add_MouseUp($onUp)

# Watch folder
$wfLbl = New-Object System.Windows.Forms.Label
$wfLbl.Text = "Watch folder:"; $wfLbl.ForeColor = $clrText; $wfLbl.Font = Font 11
$wfLbl.SetBounds(24, 64, 200, 22); $form.Controls.Add($wfLbl)

$wfBox = New-Object System.Windows.Forms.TextBox
$wfBox.SetBounds(24, 90, 520, 28)
$wfBox.BackColor = $clrPanel; $wfBox.ForeColor = $clrText
$wfBox.BorderStyle = 'FixedSingle'; $wfBox.Font = Font 10
$wfBox.Text = [string]$script:Settings.WatchFolder
$form.Controls.Add($wfBox)

$wfBrowse = New-FlatButton 'Browse' 556 90 96 28 $clrPanel2 $clrText 10
$wfBrowse.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.SelectedPath = $wfBox.Text
    if ($dlg.ShowDialog() -eq 'OK') { $wfBox.Text = $dlg.SelectedPath }
})
$form.Controls.Add($wfBrowse)

# Auto-sort checkbox + sweep stepper
function New-Check {
    param($Text, $X, $Y, [bool]$Checked, [int]$W = 220)
    $c = New-Object System.Windows.Forms.CheckBox
    $c.Text = $Text; $c.Checked = $Checked
    $c.ForeColor = $clrText; $c.Font = Font 10
    $c.SetBounds($X, $Y, $W, 26); $c.FlatStyle = 'Flat'
    $form.Controls.Add($c); return $c
}
$chkAuto = New-Check "Auto-sort in background" 24 134 ([bool]$script:Settings.Auto) 260
New-Stepper $form 24 168 "Sweep interval" 'SweepSeconds' 5 600 5 "sec"
New-Stepper $form 24 214 "Ignore files newer than" 'MinAgeSeconds' 0 120 1 "sec"

# Ignored extensions
$exLbl = New-Object System.Windows.Forms.Label
$exLbl.Text = "Ignored extensions (left untouched):"
$exLbl.ForeColor = $clrText; $exLbl.Font = Font 11
$exLbl.SetBounds(24, 268, 460, 24); $form.Controls.Add($exLbl)

$exList = New-Object System.Windows.Forms.ListBox
$exList.SetBounds(24, 298, 360, 120)
$exList.BackColor = $clrPanel; $exList.ForeColor = $clrText
$exList.BorderStyle = 'None'; $exList.Font = Font 10
$exList.Items.AddRange([object[]]$script:Settings.IgnoredExtensions)
$form.Controls.Add($exList)

$exBox = New-Object System.Windows.Forms.TextBox
$exBox.SetBounds(400, 298, 252, 28)
$exBox.BackColor = $clrPanel; $exBox.ForeColor = $clrText
$exBox.BorderStyle = 'FixedSingle'; $exBox.Font = Font 10
$form.Controls.Add($exBox)

$exAdd = New-FlatButton 'Add' 400 334 252 32 $clrAccent 'White' 10
$exAdd.Add_Click({
    $v = $exBox.Text.Trim().TrimStart('.').ToLower()
    if ($v -and -not $exList.Items.Contains($v)) { [void]$exList.Items.Add($v); $exBox.Clear() }
})
$form.Controls.Add($exAdd)

$exDel = New-FlatButton 'Remove selected' 400 372 252 32 $clrPanel2 $clrText 10
$exDel.Add_Click({ if ($exList.SelectedIndex -ge 0) { $exList.Items.RemoveAt($exList.SelectedIndex) } })
$form.Controls.Add($exDel)

# Checkboxes row
$chkAutostart = New-Check "Start with Windows" 24 430 ([bool]$script:Settings.Autostart) 200
$chkUndo      = New-Check "Keep undo log"      230 430 ([bool]$script:Settings.EnableUndo) 160
$chkPause     = New-Check "Pause"              400 430 ([bool]$script:Settings.Paused) 120

# Action buttons
$status = New-Object System.Windows.Forms.Label
$status.ForeColor = $clrAccent2; $status.Font = Font 9.5
$status.SetBounds(24, 552, 640, 24); $form.Controls.Add($status)

$btnSortNow = New-FlatButton 'Sort now'   24 478 150 40 $clrAccent 'White' 11
$btnUndo    = New-FlatButton 'Undo last'  184 478 150 40 $clrPanel2 $clrText 11
$btnOpen    = New-FlatButton 'Open folder' 344 478 150 40 $clrPanel2 $clrText 11
$btnSave    = New-FlatButton 'Save'        504 478 148 40 $clrAccent 'White' 11
$form.Controls.AddRange(@($btnSortNow, $btnUndo, $btnOpen, $btnSave))

$btnOpen.Add_Click({ if (Test-Path -LiteralPath $script:Settings.WatchFolder) { Start-Process explorer.exe $script:Settings.WatchFolder } })
$btnSortNow.Add_Click({
    $r = Invoke-Sort
    if ($r.Error) { $status.Text = "Error: $($r.Error)" }
    else { $status.Text = "Sorted $($r.Moved) file(s) at $(Get-Date -Format 'HH:mm:ss')" }
})
$btnUndo.Add_Click({
    $n = Undo-LastBatch
    $status.Text = "Restored $n file(s) at $(Get-Date -Format 'HH:mm:ss')"
})

$btnSave.Add_Click({
    $script:Settings.WatchFolder       = $wfBox.Text.Trim()
    $script:Settings.Auto              = [bool]$chkAuto.Checked
    $script:Settings.IgnoredExtensions = @($exList.Items)
    $script:Settings.Autostart         = [bool]$chkAutostart.Checked
    $script:Settings.EnableUndo        = [bool]$chkUndo.Checked
    $script:Settings.Paused            = [bool]$chkPause.Checked
    Save-Settings
    Set-Autostart -Enable ([bool]$chkAutostart.Checked)
    Restart-SweepTimer
    $status.Text = "Saved at $(Get-Date -Format 'HH:mm:ss')"
})

# Close button -> hide to tray
$form.Add_FormClosing({
    if ($_.CloseReason -eq [System.Windows.Forms.CloseReason]::UserClosing) {
        $_.Cancel = $true; $form.Hide()
    }
})

# ============================================================
#  Tray
# ============================================================
$script:Tray = New-Object System.Windows.Forms.NotifyIcon
$script:Tray.Icon = $AppIcon
$script:Tray.Text = "DownloadSorter"
$script:Tray.Visible = $true

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$miOpen  = $menu.Items.Add("Settings")
$miSort  = $menu.Items.Add("Sort now")
$miPause = $menu.Items.Add("Pause")
$menu.Items.Add("-") | Out-Null
$miExit  = $menu.Items.Add("Exit")
$script:Tray.ContextMenuStrip = $menu

function Show-Window { $form.Show(); $form.WindowState = 'Normal'; $form.Activate(); $form.BringToFront() }
$miOpen.Add_Click({ Show-Window })
$script:Tray.Add_DoubleClick({ Show-Window })
$miSort.Add_Click({ $r = Invoke-Sort; if (-not $r.Error) { $status.Text = "Sorted $($r.Moved) file(s)" } })
$miPause.Add_Click({
    $script:Settings.Paused = -not $script:Settings.Paused
    $chkPause.Checked = $script:Settings.Paused
    Save-Settings; Restart-SweepTimer
})
$miExit.Add_Click({
    $script:SweepTimer.Stop()
    $script:Tray.Visible = $false; $script:Tray.Dispose()
    $form.Dispose()
    [System.Windows.Forms.Application]::Exit()
})
$menu.Add_Opening({ $miPause.Text = if ($script:Settings.Paused) { "Resume" } else { "Pause" } })

# ============================================================
#  Sweep timer (background auto-sort)
# ============================================================
$script:SweepTimer = New-Object System.Windows.Forms.Timer
$script:SweepTimer.Add_Tick({
    if ($script:Settings.Auto -and -not $script:Settings.Paused) { [void](Invoke-Sort) }
})

function Restart-SweepTimer {
    $script:SweepTimer.Stop()
    $ms = [int]$script:Settings.SweepSeconds * 1000
    if ($ms -lt 2000) { $ms = 2000 }
    $script:SweepTimer.Interval = $ms
    if ($script:Settings.Auto -and -not $script:Settings.Paused) { $script:SweepTimer.Start() }
}
Restart-SweepTimer

# Start: show settings window immediately; hides to tray on close (Exit via tray menu).
[System.Windows.Forms.Application]::Run($form)
