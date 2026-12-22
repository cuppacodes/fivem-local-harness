<#
  Drive the local FiveM client (GTA V Enhanced) from a shell: screenshots, keys, mouse, launch / quit.
  OS-level: the screenshot is the real screen (NUI pages included), input goes through SendInput (scancodes) to the
  focused FiveM window. Nobody may use the PC's mouse / keyboard while it runs.

  powershell -NoProfile -File game.ps1 <cmd> [args]
    shot [out.png] [maxWidth=1600]   the game window's picture (downscaled), prints the path
    key <name> [holdMs=60]           a key: F3, Escape, Enter, Y, A-Z, 0-9, Up/Down/Left/Right, Space, Tab, Backspace, LAlt, LCtrl, LShift
    type <text>                      letters / digits / space / . - , as key presses (chat: key T, type /tp 1 2 3, key Enter)
    click <x> <y> [left|right]       x, y in the window's px of a 0-1 fraction (0.5 0.5 = middle) when both <= 1
    move <x> <y>                     the cursor only
    look <dx> [dy=0]                 turn the game camera: relative mouse movement in mickeys (how far depends on the mouse
                                     sensitivity: measure with ctl.sh where; the camera keeps its world heading across teleports)
    focus                            bring the game window to the front (every command does; input refuses otherwise)
    wheel <n>                        mouse wheel notches, + up, - down
    ltext / lclicktext <text>        the launcher's text lines with their centres (OCR) / click the line with that text
    lshot <out.png> / lclick <x> <y> the FiveM launcher window (server browser) instead of the game
    launch                           start FiveM (the server browser; cycle.sh clicks the LAN entry)
    quit / quitall                   end the game only (the launcher stays) / FiveM and the game
    running                          is the game up (prints the window's box)
    pixel <x> <y>                    "r g b" at that point of the game window
#>
param([Parameter(Position = 0)][string]$Cmd = 'shot', [Parameter(Position = 1, ValueFromRemainingArguments = $true)][string[]]$Rest)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
if (-not ('H.W' -as [type])) {
Add-Type -Namespace H -Name W -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
[DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
[DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
[DllImport("user32.dll")] public static extern void mouse_event(uint flags, int dx, int dy, uint data, UIntPtr extra);
[DllImport("user32.dll")] public static extern uint MapVirtualKey(uint code, uint type);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
public delegate bool EnumProc(IntPtr h, IntPtr l);
[DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc p, IntPtr l);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
/// the first visible window of a process with a title
public static IntPtr WindowOf(uint pid) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p != pid || !IsWindowVisible(h)) return true;
        var s = new System.Text.StringBuilder(256); GetWindowText(h, s, 256); if (s.Length == 0) return true; found = h; return false; }, IntPtr.Zero);
    return found;
}
[StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
[StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
'@
}
[void][H.W]::SetProcessDPIAware()   # real pixels: with display scaling, window boxes and the cursor are off otherwise

function Get-GameWindow([switch]$Launcher) {
    # the game's own window ("Grand Theft Auto V", GTA5_Enhanced.exe); the FiveM launcher's window only when asked
    # (or while the game is not up: the server browser)
    if (-not $Launcher) {
        foreach ($p in @(Get-Process GTA5_Enhanced, GTA5 -ErrorAction SilentlyContinue)) { $h = [H.W]::WindowOf([uint32]$p.Id); if ($h -ne [IntPtr]::Zero) { return $h } }
    }
    foreach ($p in @(Get-Process FiveM -ErrorAction SilentlyContinue)) { $h = [H.W]::WindowOf([uint32]$p.Id); if ($h -ne [IntPtr]::Zero) { return $h } }
    throw 'FiveM is not running (no window)'
}
function Get-ClientBox($h) {
    $r = New-Object H.W+RECT; [void][H.W]::GetClientRect($h, [ref]$r)
    $pt = New-Object H.W+POINT; [void][H.W]::ClientToScreen($h, [ref]$pt)
    return @{ X = $pt.X; Y = $pt.Y; W = $r.R - $r.L; H = $r.B - $r.T }
}
function Focus-Game([switch]$Launcher) {
    $h = Get-GameWindow -Launcher:$Launcher
    if ([H.W]::GetForegroundWindow() -ne $h) {
        [H.W]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [H.W]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)   # Alt lets SetForegroundWindow work
        [void][H.W]::ShowWindow($h, 9); [void][H.W]::SetForegroundWindow($h); Start-Sleep -Milliseconds 300
    }
    # never type into another window (the user's editor, a chat box)
    if ([H.W]::GetForegroundWindow() -ne $h) { throw 'could not bring the game to the front: no input sent' }
    return $h
}
$VK = @{ Escape = 0x1B; Enter = 0x0D; Space = 0x20; Tab = 0x09; Backspace = 0x08; Up = 0x26; Down = 0x28; Left = 0x25; Right = 0x27
         LAlt = 0xA4; LCtrl = 0xA2; LShift = 0xA0; Delete = 0x2E; Home = 0x24; End = 0x23; PageUp = 0x21; PageDown = 0x22
         '/' = 0xBF; '.' = 0xBE; '-' = 0xBD; ',' = 0xBC }   # US-layout punctuation, so 'type' can send a chat command like /tp 231.3 362.6 105
$EXT = @('Up', 'Down', 'Left', 'Right', 'Delete', 'Home', 'End', 'PageUp', 'PageDown')
function Send-Key([string]$name, [int]$hold = 60) {
    $vk = if ($VK.ContainsKey($name)) { $VK[$name] } elseif ($name -match '^F(\d{1,2})$') { 0x6F + [int]$Matches[1] } elseif ($name.Length -eq 1) { [int][char]$name.ToUpper() } else { throw "unknown key $name" }
    $sc = [byte][H.W]::MapVirtualKey($vk, 0)
    $f = 0x8; if ($EXT -contains $name) { $f = $f -bor 1 }   # KEYEVENTF_SCANCODE (games read scancodes), EXTENDEDKEY
    [H.W]::keybd_event([byte]$vk, $sc, $f, [UIntPtr]::Zero); Start-Sleep -Milliseconds $hold
    [H.W]::keybd_event([byte]$vk, $sc, $f -bor 2, [UIntPtr]::Zero); Start-Sleep -Milliseconds 40
}
function To-Screen($h, [double]$x, [double]$y) {
    $b = Get-ClientBox $h
    if ($x -le 1 -and $y -le 1) { $x = $x * $b.W; $y = $y * $b.H }
    return @([int]($b.X + $x), [int]($b.Y + $y))
}

function Read-Launcher($h) {
    # Windows' own OCR (Windows.Media.Ocr) over the launcher window: [{Text, X, Y}] with X, Y the line's centre as
    # window fractions, so clicks find buttons by their words instead of a layout that changes between FiveM builds
    $b = Get-ClientBox $h; $png = Join-Path $env:TEMP 'fivem_launcher_ocr.png'
    $bmp = New-Object System.Drawing.Bitmap $b.W, $b.H; $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size); $g.Dispose()
    $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
    $null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
    $asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
    function Wait-Op($op, [type]$t) { $task = $asTask.MakeGenericMethod($t).Invoke($null, @($op)); [void]$task.Wait(-1); $task.Result }
    $file = Wait-Op ([Windows.Storage.StorageFile]::GetFileFromPathAsync($png)) ([Windows.Storage.StorageFile])
    $stream = Wait-Op ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
    $dec = Wait-Op ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
    $sb = Wait-Op ($dec.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
    $ocr = Wait-Op ([Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages().RecognizeAsync($sb)) ([Windows.Media.Ocr.OcrResult])
    $stream.Dispose()
    foreach ($l in $ocr.Lines) {
        $r = $l.Words | ForEach-Object BoundingRect
        $x0 = ($r | Measure-Object X -Minimum).Minimum; $y0 = ($r | Measure-Object Y -Minimum).Minimum
        $x1 = ($r | ForEach-Object { $_.X + $_.Width } | Measure-Object -Maximum).Maximum; $y1 = ($r | ForEach-Object { $_.Y + $_.Height } | Measure-Object -Maximum).Maximum
        [pscustomobject]@{ Text = $l.Text; X = ($x0 + $x1) / 2 / $b.W; Y = ($y0 + $y1) / 2 / $b.H }
    }
}

# lock.sh: input to the game (and launch / quit) only for whoever holds the harness lock, or anyone while it is free
if (@('key', 'type', 'click', 'move', 'look', 'wheel', 'lclick', 'lclicktext', 'launch', 'quit', 'quitall') -contains $Cmd) {
    $lf = Join-Path $env:USERPROFILE '.claude\fivem-harness.lock'
    if (Test-Path $lf) {
        $l = @(Get-Content $lf)
        if ($l.Count -ge 2 -and [int64]$l[1] -gt [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() -and $l[0] -ne $env:HARNESS_OWNER) {
            throw "game busy: the harness lock is held by $($l[0]) (lock.sh status); set HARNESS_OWNER to your lock name"
        }
    }
}

switch ($Cmd) {
    'shot' {
        $h = Focus-Game; $b = Get-ClientBox $h   # a screen grab: the game must be in front
        $out = if ($Rest -and $Rest[0]) { $Rest[0] } else { Join-Path $env:TEMP ('fivem_shot_{0:HHmmss}.png' -f (Get-Date)) }
        $max = if ($Rest -and $Rest.Count -gt 1) { [int]$Rest[1] } else { 1600 }
        $bmp = New-Object System.Drawing.Bitmap $b.W, $b.H
        $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size); $g.Dispose()
        if ($b.W -gt $max) {
            $s = New-Object System.Drawing.Bitmap $max, ([int]($b.H * $max / $b.W))
            $g = [System.Drawing.Graphics]::FromImage($s); $g.InterpolationMode = 'HighQualityBicubic'; $g.DrawImage($bmp, 0, 0, $s.Width, $s.Height); $g.Dispose()
            $bmp.Dispose(); $bmp = $s
        }
        $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
        "$out ($($b.W)x$($b.H) window)"
    }
    'key' { [void](Focus-Game); Send-Key $Rest[0] $(if ($Rest.Count -gt 1) { [int]$Rest[1] } else { 60 }); "key $($Rest[0])" }
    'type' { [void](Focus-Game); foreach ($c in (($Rest -join ' ').ToCharArray())) { Send-Key $(if ($c -eq ' ') { 'Space' } else { [string]$c }) 30 }; 'typed' }
    'move' { $h = Focus-Game; $p = To-Screen $h ([double]$Rest[0]) ([double]$Rest[1]); [void][H.W]::SetCursorPos($p[0], $p[1]); "cursor $($p -join ',')" }
    'look' {   # raw relative moves in small steps: the game reads deltas, not cursor positions
        [void](Focus-Game); $dx = [int]$Rest[0]; $dy = if ($Rest.Count -gt 1) { [int]$Rest[1] } else { 0 }; $n = 40
        for ($i = 0; $i -lt $n; $i++) { [H.W]::mouse_event(1, [int]($dx / $n), [int]($dy / $n), 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 10 }
        "look $dx $dy"
    }
    'wheel' { [void](Focus-Game); [H.W]::mouse_event(0x800, 0, 0, [BitConverter]::ToUInt32([BitConverter]::GetBytes([int](120 * [int]$Rest[0])), 0), [UIntPtr]::Zero); "wheel $($Rest[0])" }   # + = up (notches)
    'click' {
        $h = Focus-Game; $p = To-Screen $h ([double]$Rest[0]) ([double]$Rest[1]); [void][H.W]::SetCursorPos($p[0], $p[1]); Start-Sleep -Milliseconds 80
        $right = $Rest.Count -gt 2 -and $Rest[2] -eq 'right'; $d = if ($right) { 0x8 } else { 0x2 }
        [H.W]::mouse_event($d, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 60; [H.W]::mouse_event($d * 2, 0, 0, 0, [UIntPtr]::Zero)
        "clicked $($p -join ',')"
    }
    'lclick' {   # a click on the FiveM launcher's window (the server browser: 'Connect to localhost on LAN')
        $h = Focus-Game -Launcher; $p = To-Screen $h ([double]$Rest[0]) ([double]$Rest[1]); [void][H.W]::SetCursorPos($p[0], $p[1]); Start-Sleep -Milliseconds 80
        [H.W]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 60; [H.W]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero); "clicked $($p -join ',')"
    }
    'lshot' {
        $h = Focus-Game -Launcher; $b = Get-ClientBox $h; $out = $Rest[0]
        $bmp = New-Object System.Drawing.Bitmap $b.W, $b.H; $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size); $g.Dispose()
        $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose(); "$out ($($b.W)x$($b.H) launcher)"
    }
    'ltext' { $h = Focus-Game -Launcher; foreach ($l in (Read-Launcher $h)) { '{0:0.000} {1:0.000}  {2}' -f $l.X, $l.Y, $l.Text } }
    'lclicktext' {   # click the launcher line reading <text> (exact line first, else containing it); throws if it is not there
        $want = ($Rest -join ' ').Trim(); $h = Focus-Game -Launcher; $lines = Read-Launcher $h
        $hit = @($lines | Where-Object { $_.Text.Trim() -ieq $want }) + @($lines | Where-Object { $_.Text -ilike "*$want*" }) | Select-Object -First 1
        if (-not $hit) { throw "no '$want' on the launcher (read: $(($lines | ForEach-Object Text) -join ' | '))" }
        $p = To-Screen $h $hit.X $hit.Y; [void][H.W]::SetCursorPos($p[0], $p[1]); Start-Sleep -Milliseconds 80
        [H.W]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 60; [H.W]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
        "clicked '$($hit.Text)' at $($p -join ',')"
    }
    'focus' { [void](Focus-Game); 'focused' }
    'pixel' {   # "r g b" of the game window at x y (fractions when <= 1): tells screens apart without reading a shot
        $h = Focus-Game; $p = To-Screen $h ([double]$Rest[0]) ([double]$Rest[1])
        $bmp = New-Object System.Drawing.Bitmap 1, 1; $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($p[0], $p[1], 0, 0, $bmp.Size); $g.Dispose()
        $c = $bmp.GetPixel(0, 0); $bmp.Dispose(); "$($c.R) $($c.G) $($c.B)"
    }
    'launch' {
        $target = if ($Rest -and $Rest[0]) { $Rest[0] } else { '127.0.0.1:30120' }
        # GTA V Enhanced has its own FiveM install ("FiveM for GTAV Enhanced"); LocalAppData\FiveM is the legacy game
        $exe = if ($env:FIVEM_EXE) { $env:FIVEM_EXE } else { "$env:LOCALAPPDATA\FiveM for GTAV Enhanced\FiveM.exe" }
        # no arguments: since Dec 2026 the launcher exits (code 2, "Failed to parse arguments") on fivem://connect/...,
        # which it ignored anyway; cycle.sh joins through the server browser's LAN entry
        Start-Process $exe; "launching $exe (join $target from the server browser)"
    }
    'quit' { Get-Process GTA5_Enhanced -ErrorAction SilentlyContinue | Stop-Process -Force; 'quit (the launcher stays: join again from it)' }
    'quitall' { Get-Process GTA5_Enhanced, FiveM -ErrorAction SilentlyContinue | Stop-Process -Force; Get-Process fivem-cef-subprocess -ErrorAction SilentlyContinue | Stop-Process -Force; 'quit all' }
    'running' { try { $b = Get-ClientBox (Get-GameWindow); "up: $($b.W)x$($b.H) at $($b.X),$($b.Y)" } catch { 'down' } }
    default { throw "unknown command $Cmd" }
}
