<#
    LazerTune - a toggle/fix/customisation companion for osu!(lazer) on Windows
    Version 1.2

    It only changes osu!lazer's own settings files (framework.ini / game.ini),
    a few per-app Windows graphics settings, and helps import/back up files.
    It does NOT patch or inject into the game, so it is safe to use with your
    online account.

    Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "path\to\LazerTune.ps1"
#>
param([switch]$Install)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName Microsoft.VisualBasic
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.Windows.Forms.Application]::EnableVisualStyles()
try {
    [System.Windows.Forms.Application]::SetUnhandledExceptionMode([System.Windows.Forms.UnhandledExceptionMode]::CatchException)
    [System.Windows.Forms.Application]::add_ThreadException({
        param($sender, $e)
        [void][System.Windows.Forms.MessageBox]::Show("Something went wrong (LazerTune keeps running):`n`n$($e.Exception.Message)", 'LazerTune', 'OK', 'Error')
    })
} catch { }

# ---------------------------------------------------------------------------
# Windows helpers (all built into Windows; compiled on the fly, nothing to install)
# ---------------------------------------------------------------------------
if (-not ('LazerTuneNative' -as [type])) {
    try {
        Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

public static class LazerTuneNative {
    [DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] public static extern int SetWindowTheme(IntPtr hwnd, string app, string idList);
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("kernel32.dll")] public static extern uint GetConsoleProcessList(uint[] list, uint count);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hwnd, int cmd);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);
    [DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
    [DllImport("user32.dll")] static extern IntPtr GetThreadDpiAwarenessContext();
    [DllImport("user32.dll")] static extern int GetAwarenessFromDpiAwarenessContext(IntPtr ctx);
    public static int Awareness() { try { return GetAwarenessFromDpiAwarenessContext(GetThreadDpiAwarenessContext()); } catch { return -1; } }
    [DllImport("shcore.dll")] public static extern int SetProcessDpiAwareness(int value);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
    [DllImport("user32.dll")] static extern IntPtr MonitorFromPoint(POINT pt, uint flags);
    [DllImport("shcore.dll")] static extern int GetDpiForMonitor(IntPtr monitor, int type, out uint dpiX, out uint dpiY);
    public static uint DpiAt(int x, int y) {
        POINT p; p.X = x; p.Y = y;
        uint dx = 96, dy = 96;
        try { GetDpiForMonitor(MonitorFromPoint(p, 2), 0, out dx, out dy); } catch { }
        return dx;
    }

    [ComImport, Guid("00021401-0000-0000-C000-000000000046")] class CShellLink { }

    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("000214F9-0000-0000-C000-000000000046")]
    interface IShellLinkW {
        void GetPath([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder f, int c, IntPtr fd, int fl);
        void GetIDList(out IntPtr p);
        void SetIDList(IntPtr p);
        void GetDescription([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder n, int c);
        void SetDescription([MarshalAs(UnmanagedType.LPWStr)] string n);
        void GetWorkingDirectory([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder d, int c);
        void SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string d);
        void GetArguments([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder a, int c);
        void SetArguments([MarshalAs(UnmanagedType.LPWStr)] string a);
        void GetHotkey(out short h);
        void SetHotkey(short h);
        void GetShowCmd(out int s);
        void SetShowCmd(int s);
        void GetIconLocation([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder p, int c, out int i);
        void SetIconLocation([MarshalAs(UnmanagedType.LPWStr)] string p, int i);
        void SetRelativePath([MarshalAs(UnmanagedType.LPWStr)] string p, int r);
        void Resolve(IntPtr h, int f);
        void SetPath([MarshalAs(UnmanagedType.LPWStr)] string f);
    }

    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    struct PropertyKey { public Guid fmtid; public uint pid; }

    [StructLayout(LayoutKind.Explicit)]
    struct PropVariant {
        [FieldOffset(0)] public ushort vt;
        [FieldOffset(8)] public IntPtr p;
        [FieldOffset(16)] public IntPtr p2;
    }

    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99")]
    interface IPropertyStore {
        void GetCount(out uint c);
        void GetAt(uint i, out PropertyKey k);
        void GetValue(ref PropertyKey k, out PropVariant v);
        void SetValue(ref PropertyKey k, ref PropVariant v);
        void Commit();
    }

    // Creates a .lnk shortcut; appId makes the taskbar group the window with the shortcut (so pinning works)
    public static void CreateShortcut(string lnk, string target, string args, string workDir, string icon, string desc, int showCmd, string appId) {
        IShellLinkW l = (IShellLinkW)new CShellLink();
        l.SetPath(target); l.SetArguments(args); l.SetWorkingDirectory(workDir);
        l.SetIconLocation(icon, 0); l.SetDescription(desc); l.SetShowCmd(showCmd);
        if (!String.IsNullOrEmpty(appId)) {
            IPropertyStore ps = (IPropertyStore)l;
            PropertyKey key = new PropertyKey();
            key.fmtid = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"); key.pid = 5;
            PropVariant v = new PropVariant();
            v.vt = 31; v.p = Marshal.StringToCoTaskMemUni(appId);
            try { ps.SetValue(ref key, ref v); ps.Commit(); } finally { Marshal.FreeCoTaskMem(v.p); }
        }
        ((IPersistFile)l).Save(lnk, true);
        Marshal.ReleaseComObject(l);
    }
}
"@
    } catch { }
}
$Script:HasNative = [bool]('LazerTuneNative' -as [type])
# Draw sharp on every screen instead of letting Windows stretch a blurry picture (must happen before any window exists)
if ($Script:HasNative) {
    try {
        if (-not [LazerTuneNative]::SetProcessDpiAwarenessContext([IntPtr](-4))) {
            try { [void][LazerTuneNative]::SetProcessDpiAwareness(2) } catch { [void][LazerTuneNative]::SetProcessDPIAware() }
        }
    } catch { }
}
$Script:AppId     = 'LazerTune.App'
$Script:SelfPath  = $PSCommandPath

# The app has its own window, so hide the PowerShell console - but only if this process owns it
# (never hide a terminal the user started LazerTune from).
if ($Script:HasNative -and -not $Install) {
    try {
        $cw = [LazerTuneNative]::GetConsoleWindow()
        $procs = New-Object 'uint32[]' 8
        if ($cw -ne [IntPtr]::Zero -and [LazerTuneNative]::GetConsoleProcessList($procs, 8) -le 1) { [void][LazerTuneNative]::ShowWindow($cw, 0) }
    } catch { }
}
if ($Script:HasNative) { try { [void][LazerTuneNative]::SetCurrentProcessExplicitAppUserModelID($Script:AppId) } catch { } }

$Script:AppName   = 'LazerTune'
$Script:ToolDir   = Join-Path $env:APPDATA 'LazerTune'
$Script:BackupDir = Join-Path $Script:ToolDir 'backups'
$Script:ProfileDir= Join-Path $Script:ToolDir 'profiles'
$Script:TempDir   = Join-Path $env:TEMP 'LazerTune-import'
$Script:DxSub     = 'Software\Microsoft\DirectX\UserGpuPreferences'
$Script:LayersSub = 'Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
$Script:Inv       = [System.Globalization.CultureInfo]::InvariantCulture
$Script:ImportExt = @('.osz', '.olz', '.osk', '.osr')
foreach ($d in @($Script:ToolDir, $Script:BackupDir, $Script:ProfileDir)) {
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
}

# ---------------------------------------------------------------------------
# Settings schema (generated from ppy/osu + ppy/osu-framework source)
# ini <TAB> category <TAB> key <TAB> type <TAB> default <TAB> options <TAB> min <TAB> max <TAB> description
# ---------------------------------------------------------------------------
$SchemaText = @'
game	Audio / Menu	AudioOffset	number	0		-500.0	500.0	Universal audio offset in ms (negative = earlier).
game	Audio / Menu	AutomaticallyAdjustBeatmapOffset	bool	False				Let lazer auto-adjust per-beatmap offsets.
game	Audio / Menu	HitsoundVolume	number	0.6		0	1	Hitsound volume.
game	Audio / Menu	MenuBackgroundSource	enum	Skin	Skin|Beatmap|BeatmapWithStoryboard			What shows behind the main menu.
game	Audio / Menu	MenuMusic	bool	True				Theme music in menus.
game	Audio / Menu	MenuParallax	bool	True				Parallax effect in menus.
game	Audio / Menu	MenuParallaxScale	number	1.0		0.0	2.0	
game	Audio / Menu	MenuTips	bool	True				Tips in the main menu.
game	Audio / Menu	MenuVoice	bool	True				"Welcome to osu!" voice.
game	Audio / Menu	VolumeInactive	number	0.25		0	1	Volume when the window is not focused.
game	Editor	EditorAdjustExistingObjectsOnTimingChanges	bool	True				
game	Editor	EditorAutoSeekOnPlacement	bool	True				
game	Editor	EditorContractSidebars	bool	False				
game	Editor	EditorDim	number	0.25		0	1	
game	Editor	EditorLimitedDistanceSnap	bool	False				
game	Editor	EditorRotationOrigin	enum	GridCentre	GridCentre|PlayfieldCentre|SelectionCentre			
game	Editor	EditorScaleOrigin	enum	GridCentre	GridCentre|PlayfieldCentre|SelectionCentre			
game	Editor	EditorShowHitMarkers	bool	True				
game	Editor	EditorShowSpeedChanges	bool	False				
game	Editor	EditorShowStoryboard	bool	True				
game	Editor	EditorSubmissionLoadInBrowserAfterSubmission	bool	True				
game	Editor	EditorSubmissionNotifyOnDiscussionReplies	bool	True				
game	Editor	EditorTimelineShowBreaks	bool	True				
game	Editor	EditorTimelineShowTicks	bool	True				
game	Editor	EditorTimelineShowTimingChanges	bool	True				
game	Editor	EditorWaveformOpacity	number	0.25		0	1	
game	Gameplay	AlwaysPlayFirstComboBreak	bool	True				Always play the combo-break sound on the first break.
game	Gameplay	AlwaysRequireHoldingForPause	bool	False				Require holding Esc/pause to pause (stops accidental pauses).
game	Gameplay	AlwaysShowHoldForMenuButton	bool	False				Always show the hold-for-menu button during gameplay.
game	Gameplay	BlurLevel	number	0		0	1	Background blur in gameplay (0-1).
game	Gameplay	ComboColourNormalisationAmount	number	0.2		0	1	How much combo colours are normalised.
game	Gameplay	DimLevel	number	0.7		0	1	Background dim in gameplay (0-1).
game	Gameplay	FadePlayfieldWhenHealthLow	bool	True				Fade/red playfield when HP is low.
game	Gameplay	FloatingComments	bool	False				Niconico-style replay comments.
game	Gameplay	GameplayDisableWinKey	bool	True				Disable the Windows key during gameplay.
game	Gameplay	GameplayLeaderboard	bool	True				Show the in-game leaderboard during play.
game	Gameplay	HUDVisibilityMode	enum	Always	Never|HideDuringGameplay|Always			When the HUD (score, combo, etc.) is shown.
game	Gameplay	HitLighting	bool	True				Hit lighting glow. Off = cleaner and slightly faster.
game	Gameplay	IncreaseFirstObjectVisibility	bool	True				Make the first object visible with Hidden-type mods.
game	Gameplay	KeyOverlay	bool	False				Show the key press counter overlay.
game	Gameplay	LightenDuringBreaks	bool	True				Lighten the background during breaks.
game	Gameplay	PositionalHitsoundsLevel	number	0.2		0	1	Stereo panning amount for hitsounds.
game	Gameplay	PreferNoVideo	bool	False				Prefer beatmaps without video (smaller downloads, fewer video issues).
game	Gameplay	ReplayPlaybackControlsExpanded	bool	True				
game	Gameplay	ReplaySettingsOverlay	bool	True				Show replay settings overlay.
game	Gameplay	ScoreDisplayMode	enum	Standardised	Standardised|Classic			Standardised (max 1,000,000) or Classic (big stable-style numbers).
game	Gameplay	ShowHealthDisplayWhenCantFail	bool	True				Show HP bar even with No Fail.
game	Gameplay	ShowStoryboard	bool	True				Show storyboards. Off helps on weak PCs.
game	Gameplay	StarFountains	bool	True				Star fountains during kiai.
framework	Graphics / Window / Audio	AudioUseExperimentalWasapi	bool	False				Experimental low-latency WASAPI audio output.
framework	Graphics / Window / Audio	ConfineMouseMode	enum	Fullscreen	Never|Fullscreen|Always			When the cursor is locked inside the window.
framework	Graphics / Window / Audio	ExecutionMode	enum	MultiThreaded	SingleThread|MultiThreaded			MultiThreaded keeps input on its own fast thread (lower latency).
framework	Graphics / Window / Audio	FrameSync	enum	Limit2x	VSync|VSyncVRR|Limit2x|Limit4x|Limit8x|Unlimited			Frame limiter. "Unlimited" is a common cause of stutter; 2x/4x/8x avoid it. VSync adds latency.
framework	Graphics / Window / Audio	HardwareVideoDecoder	enum	Any	None|Any|NVDEC|QuickSyncVideo|DXVA2|D3D11VA			Video decoder for beatmap videos. None = CPU decoding (fixes some video crashes).
framework	Graphics / Window / Audio	MinimiseOnFocusLossInFullscreen	bool	True				Minimise the game when it loses focus in fullscreen (annoying on 2 monitors).
framework	Graphics / Window / Audio	Renderer	enum	Automatic	Automatic|Vulkan|Direct3D11|OpenGL|Deferred_Vulkan|Deferred_Direct3D11|Deferred_OpenGL			Graphics backend. Try Direct3D11 or OpenGL if you get stutters, crashes or black screens.
framework	Graphics / Window / Audio	ShowLogOverlay	bool	False				
framework	Graphics / Window / Audio	ShowUnicode	bool	False				
framework	Graphics / Window / Audio	SizeFullscreen	string					
framework	Graphics / Window / Audio	VolumeEffect	number	1.0		0.0	1.0	
framework	Graphics / Window / Audio	VolumeMusic	number	1.0		0.0	1.0	
framework	Graphics / Window / Audio	VolumeUniversal	number	1.0		0.0	1.0	
framework	Graphics / Window / Audio	WindowMode	enum	Windowed	Windowed|Borderless|Fullscreen			Fullscreen usually has the lowest input latency; Borderless alt-tabs faster.
framework	Graphics / Window / Audio	WindowedSize	string					
framework	Input / Cursor	CursorSensitivity	number	1.0		0.1	6	Mouse sensitivity inside lazer (only used with raw input / high precision mouse).
framework	Input / Cursor	MapAbsoluteInputToWindow	bool	False				Tablets: map the tablet area to the game window instead of the whole screen.
game	Input / Cursor	AutoCursorSize	bool	False				Scale cursor with circle size.
game	Input / Cursor	ConfineMouseMode	enum	DuringGameplay	Never|DuringGameplay|Always			When the cursor is locked inside the window.
game	Input / Cursor	CursorRotation	bool	True				Rotate the cursor.
game	Input / Cursor	GameplayCursorDuringTouch	bool	False				
game	Input / Cursor	GameplayCursorSize	number	1.0		0.1	2	Gameplay cursor size.
game	Input / Cursor	MenuCursorSize	number	1.0		0.5	2	Menu cursor size.
game	Input / Cursor	MouseDisableButtons	bool	False				Disable mouse buttons during gameplay (keyboard-only clicking).
game	Input / Cursor	MouseDisableWheel	bool	False				Disable mouse wheel during gameplay (no accidental volume changes).
game	Input / Cursor	ScreenshotCaptureMenuCursor	bool	False				
game	Input / Cursor	TouchDisableGameplayTaps	bool	False				
game	Interface / Other	IntroSequence	enum	Triangles	Circles|Welcome|Triangles|Random			Intro animation.
game	Interface / Other	Prefer24HourTime	bool	True				24-hour clock. (Lazer's real default follows your Windows clock format.)
game	Interface / Other	ReleaseStream	enum	Lazer	Lazer|Tachyon			Update channel. Tachyon = more frequent, less tested builds.
game	Interface / Other	SafeAreaConsiderations	bool	True				
game	Interface / Other	Scaling	enum	Off	Off|Everything|ExcludeOverlays|Gameplay			Screen scaling mode.
game	Interface / Other	ScalingBackgroundDim	number	0.9		0.5	1	
game	Interface / Other	ScalingPositionX	number	0.5		0	1	
game	Interface / Other	ScalingPositionY	number	0.5		0	1	
game	Interface / Other	ScalingSizeX	number	0.8		0.2	1	
game	Interface / Other	ScalingSizeY	number	0.8		0.2	1	
game	Interface / Other	ScreenshotFormat	enum	Jpg	Jpg|Png			Screenshot file format.
game	Interface / Other	SeasonalBackgroundMode	enum	Sometimes	Always|Sometimes|Never			Seasonal backgrounds.
game	Interface / Other	ShowFpsDisplay	bool	False				Show the FPS counter.
game	Interface / Other	ToolbarClockDisplayMode	enum	Full	Analog|Digital|DigitalWithRuntime|Full			
game	Interface / Other	UIHoldActivationDelay	number	200.0		0.0	500.0	How long to hold buttons that need holding (ms).
game	Interface / Other	UIScale	number	1		0.8	1.6	UI scale.
game	Online / Social	AutomaticallyDownloadMissingBeatmaps	bool	True				Auto-download missing maps (multiplayer/spectate).
game	Online / Social	ChatDisplayHeight	number	0.4		0.2	1	Height of the chat overlay (fraction of the screen).
game	Online / Social	DashboardDisplayStyle	enum	Card	Card|List|Brick			
game	Online / Social	DashboardSortMode	enum	LastVisit	LastVisit|Rank|Username			
game	Online / Social	DiscordRichPresence	enum	Full	Off|Limited|Full			Discord status detail.
game	Online / Social	ExternalLinkWarning	bool	True				Warn before opening external links.
game	Online / Social	HideCountryFlags	bool	False				
game	Online / Social	MultiplayerRoomFilter	enum	All	All|Public|Private			
game	Online / Social	MultiplayerShowFullFilter	bool	False				
game	Online / Social	MultiplayerShowInProgressFilter	bool	True				
game	Online / Social	NotifyOnFriendPresenceChange	bool	True				Notify when friends go online/offline.
game	Online / Social	NotifyOnPrivateMessage	bool	True				Notify on private message.
game	Online / Social	NotifyOnUsernameMentioned	bool	True				Notify when mentioned in chat.
game	Online / Social	PMFriendsOnly	bool	False				
game	Online / Social	ProfileCoverExpanded	bool	True				
game	Online / Social	SavePassword	bool	True				
game	Online / Social	SaveUsername	bool	True				
game	Online / Social	ShowOnlineExplicitContent	bool	False				
game	Online / Social	UserOnlineStatus	enum	Online	Offline|DoNotDisturb|Online			Your online status.
game	Song select	BeatmapColours	bool	True				Use beatmap combo colours.
game	Song select	BeatmapDetailModsFilter	bool	False				
game	Song select	BeatmapDetailTab	enum	Local	Details|Local|Country|Global|Friends|Team			
game	Song select	BeatmapHitsounds	bool	True				Use beatmap custom hitsounds.
game	Song select	BeatmapLeaderboardSortMode	enum	Score	Score|Accuracy|MaxCombo|Misses|Date			
game	Song select	BeatmapListingCardSize	enum	Normal	Nano|Normal|Extra			
game	Song select	BeatmapListingFeaturedArtistFilter	bool	True				
game	Song select	BeatmapSkins	bool	True				Allow beatmap skins to override your skin.
game	Song select	DisplayStarsMaximum	number	10.1		0	10.1	
game	Song select	DisplayStarsMinimum	number	0.0		0	10	
game	Song select	ModSelectHotkeyStyle	enum	Sequential	Sequential|Classic			Classic = stable-like mod hotkeys (Q,W,E...).
game	Song select	ModSelectTextSearchStartsActive	bool	True				Auto-focus search in mod select (turn off for stable-like hotkeys).
game	Song select	RandomSelectAlgorithm	enum	RandomPermutation	RandomPermutation|Random			
game	Song select	ShowConvertedBeatmaps	bool	True				Show converted beatmaps for other rulesets.
game	Song select	SongSelectBackgroundBlur	bool	False				Blur the background at song select.
game	Song select	SongSelectGroupMode	enum	None	None|Artist|Author|BPM|Collections|DateAdded|DateRanked|Difficulty|Favourites|LastPlayed|Length|MyMaps|RankAchieved|RankedStatus|Source|Title|Variant			
game	Song select	SongSelectSortingMode	enum	Title	Artist|Author|BPM|DateAdded|DateRanked|DateSubmitted|Difficulty|LastPlayed|Length|Source|Title			
'@

$Script:Schema = New-Object System.Collections.Generic.List[object]
foreach ($line in ($SchemaText -split "`n")) {
    $p = $line.TrimEnd("`r") -split "`t"
    if ($p.Count -lt 9) { continue }
    $opts = @()
    if ($p[5]) { $opts = @($p[5] -split '\|') }
    $Script:Schema.Add([pscustomobject]@{
        Ini = $p[0]; Cat = $p[1]; Key = $p[2]; Type = $p[3]; Default = $p[4]
        Options = $opts; Min = $p[6]; Max = $p[7]; Desc = $p[8]
    })
}

function Test-Same($ValueA, $ValueB) {
    $s1 = [string]$ValueA; $s2 = [string]$ValueB
    if ($s1 -eq $s2) { return $true }
    $x = 0.0; $y = 0.0
    $st = [System.Globalization.NumberStyles]::Float
    if ([double]::TryParse($s1, $st, $Script:Inv, [ref]$x) -and [double]::TryParse($s2, $st, $Script:Inv, [ref]$y)) {
        return ([math]::Abs($x - $y) -lt 1e-9)
    }
    return $false
}

function Find-Schema([string]$Ini, [string]$Key) {
    foreach ($s in $Script:Schema) { if ($s.Ini -eq $Ini -and $s.Key -eq $Key) { return $s } }
    return $null
}

# ---------------------------------------------------------------------------
# Tool config
# ---------------------------------------------------------------------------
function Load-Cfg {
    $c = [pscustomobject]@{
        ExePath       = ''
        WatchFolder   = (Join-Path $env:USERPROFILE 'Downloads')
        KeepOriginals = $true
        AskedInstall  = $false
    }
    $f = Join-Path $Script:ToolDir 'config.json'
    if (Test-Path -LiteralPath $f) {
        try {
            $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json
            foreach ($n in @('ExePath', 'WatchFolder', 'KeepOriginals', 'AskedInstall')) {
                if ($j.PSObject.Properties[$n]) { $c.$n = $j.$n }
            }
        } catch { }
    }
    return $c
}
function Save-Cfg {
    $Script:Cfg | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $Script:ToolDir 'config.json') -Encoding UTF8
}
$Script:Cfg = Load-Cfg

# ---------------------------------------------------------------------------
# App: icon, Start menu / desktop shortcuts, single window
# ---------------------------------------------------------------------------
function New-AppIconBitmap([int]$S) {
    $bmp = New-Object System.Drawing.Bitmap($S, $S, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'; $g.Clear([System.Drawing.Color]::Transparent)
    $pad = [math]::Max(1, [int]($S * 0.04))
    $pink = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 102, 170))
    $g.FillEllipse($pink, $pad, $pad, ($S - 2 * $pad - 1), ($S - 2 * $pad - 1))
    if ($S -ge 24) {
        $ringW = [single]($S * 0.065); $ri = [single]($S * 0.17)
        $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::White, $ringW)
        $g.DrawEllipse($pen, $ri, $ri, ($S - 2 * $ri), ($S - 2 * $ri)); $pen.Dispose()
        $font = New-Object System.Drawing.Font('Segoe UI', [single]($S * 0.27), [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
        $sf = New-Object System.Drawing.StringFormat; $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'
        $g.DrawString('LT', $font, [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF(0, [single]($S * 0.01), $S, $S)), $sf)
        $font.Dispose()
    } else {
        $dot = [single]($S * 0.34)
        $o = [single](($S - $dot) / 2); $g.FillEllipse([System.Drawing.Brushes]::White, $o, $o, $dot, $dot)
    }
    $pink.Dispose(); $g.Dispose()
    return $bmp
}

# Writes a multi-size .ico (PNG entries, supported since Windows Vista)
function Save-AppIcon([string]$Path) {
    $sizes = @(256, 64, 48, 32, 24, 16)
    $pngs = foreach ($s in $sizes) {
        $b = New-AppIconBitmap $s; $ms = New-Object System.IO.MemoryStream
        $b.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose(); , $ms.ToArray()
    }
    $fs = [System.IO.File]::Create($Path); $w = New-Object System.IO.BinaryWriter($fs)
    try {
        $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
        $offset = 6 + 16 * $sizes.Count
        for ($i = 0; $i -lt $sizes.Count; $i++) {
            $dim = $(if ($sizes[$i] -ge 256) { 0 } else { $sizes[$i] })
            $w.Write([byte]$dim); $w.Write([byte]$dim); $w.Write([byte]0); $w.Write([byte]0)
            $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$pngs[$i].Length); $w.Write([uint32]$offset)
            $offset += $pngs[$i].Length
        }
        foreach ($p in $pngs) { $w.Write([byte[]]$p) }
    } finally { $w.Close() }
}

function Get-AppIcon {
    $b = New-AppIconBitmap 32
    try { return [System.Drawing.Icon]::FromHandle($b.GetHicon()) } finally { $b.Dispose() }
}

function Get-AppShortcutPaths {
    return @(
        (Join-Path ([Environment]::GetFolderPath('Programs')) 'LazerTune.lnk'),
        (Join-Path ([Environment]::GetFolderPath('Desktop')) 'LazerTune.lnk')
    )
}
function Test-AppInstalled { return (Test-Path -LiteralPath (Get-AppShortcutPaths)[0]) }

# Start menu + desktop shortcuts that open LazerTune with no console window
function Install-App {
    if (-not $Script:HasNative) { throw 'Windows shortcut support is not available on this PC.' }
    $ico = Join-Path $Script:ToolDir 'LazerTune.ico'
    Save-AppIcon $ico
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arg = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$Script:SelfPath`""
    foreach ($lnk in Get-AppShortcutPaths) {
        $dir = Split-Path -Parent $lnk
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        # show command 7 = start minimised, so not even a flash of the console appears
        [LazerTuneNative]::CreateShortcut($lnk, $ps, $arg, (Split-Path -Parent $Script:SelfPath), $ico, 'Fix and fine-tune osu!lazer', 7, $Script:AppId)
    }
}
function Uninstall-App {
    # only removes the two shortcuts LazerTune made itself
    foreach ($lnk in Get-AppShortcutPaths) { if (Test-Path -LiteralPath $lnk) { Remove-Item -LiteralPath $lnk -Force } }
}

if ($Install) {
    try {
        Install-App
        [void][System.Windows.Forms.MessageBox]::Show("LazerTune is now in your Start menu and on your desktop.`n`nOpen it from there like any other app.", 'LazerTune', 'OK', 'Information')
    } catch { [void][System.Windows.Forms.MessageBox]::Show("Couldn't add the shortcuts: $($_.Exception.Message)", 'LazerTune', 'OK', 'Error') }
    return
}

# Only one LazerTune at a time: a second launch just brings the open window to the front
$Script:Mutex = New-Object System.Threading.Mutex($false, 'Local\LazerTune.SingleInstance')
$owned = $false
try { $owned = $Script:Mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $owned = $true }
if (-not $owned -and -not $env:LT_ALLOW_MULTI) {
    foreach ($p in @(Get-Process -Name powershell, pwsh -ErrorAction SilentlyContinue)) {
        if ($p.Id -ne $PID -and $p.MainWindowTitle -eq 'LazerTune' -and $Script:HasNative) {
            [void][LazerTuneNative]::ShowWindow($p.MainWindowHandle, 9)
            [void][LazerTuneNative]::SetForegroundWindow($p.MainWindowHandle)
        }
    }
    return
}


# ---------------------------------------------------------------------------
# INI helpers (same format lazer uses:  Key = Value)
# ---------------------------------------------------------------------------
function Read-Ini([string]$Path) {
    $d = [ordered]@{}
    if (-not (Test-Path -LiteralPath $Path)) { return $d }
    foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
        if ($line.Length -eq 0 -or $line[0] -eq '#') { continue }
        $i = $line.IndexOf('=')
        if ($i -lt 0) { continue }
        $d[$line.Substring(0, $i).Trim()] = $line.Substring($i + 1).Trim()
    }
    return $d
}

function Write-IniValues([string]$Path, $Values) {
    $lines = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $Path) {
        foreach ($l in [System.IO.File]::ReadAllLines($Path)) { $lines.Add($l) }
    }
    $done = @{}
    for ($n = 0; $n -lt $lines.Count; $n++) {
        $l = $lines[$n]
        $i = $l.IndexOf('=')
        if ($i -gt 0) {
            $k = $l.Substring(0, $i).Trim()
            if ($Values.Contains($k)) { $lines[$n] = "$k = $($Values[$k])"; $done[$k] = $true }
        }
    }
    foreach ($k in @($Values.Keys)) { if (-not $done.ContainsKey($k)) { $lines.Add("$k = $($Values[$k])") } }
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [System.IO.File]::WriteAllLines($Path, $lines.ToArray(), (New-Object System.Text.UTF8Encoding($false)))
}

# ---------------------------------------------------------------------------
# Locating lazer
# ---------------------------------------------------------------------------
function Get-LazerPaths {
    $default = Join-Path $env:APPDATA 'osu'
    $data = $default
    $st = Join-Path $default 'storage.ini'
    if (Test-Path -LiteralPath $st) {
        $s = Read-Ini $st
        if ($s.Contains('FullPath') -and $s['FullPath'] -and (Test-Path -LiteralPath $s['FullPath'])) { $data = $s['FullPath'] }
    }
    return [pscustomobject]@{
        Default   = $default
        Data      = $data
        Framework = (Join-Path $default 'framework.ini')
        Storage   = $st
        Input     = (Join-Path $default 'input.json')
        Game      = (Join-Path $data 'game.ini')
        Realm     = (Join-Path $data 'client.realm')
        Files     = (Join-Path $data 'files')
        Logs      = (Join-Path $data 'logs')
    }
}

function Get-LazerProcess {
    $list = @()
    foreach ($p in @(Get-Process -Name 'osu!' -ErrorAction SilentlyContinue)) {
        $path = $null
        try { $path = $p.Path } catch { }
        if (-not $path) { $list += $p; continue }
        # lazer ships osu.Game.dll next to the exe; stable does not
        if (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $path) 'osu.Game.dll')) { $list += $p }
    }
    return $list
}

function Find-LazerExe {
    if ($Script:Cfg.ExePath -and (Test-Path -LiteralPath $Script:Cfg.ExePath)) { return $Script:Cfg.ExePath }
    foreach ($p in @(Get-LazerProcess)) {
        try { if ($p.Path) { return $p.Path } } catch { }
    }
    $c = Join-Path $env:LOCALAPPDATA 'osulazer\current\osu!.exe'
    if (Test-Path -LiteralPath $c) { return $c }
    return $null
}

function Show-Msg([string]$Text, [string]$Icon = 'Information') {
    [void][System.Windows.Forms.MessageBox]::Show($Text, $Script:AppName, 'OK', $Icon)
}
function Ask-YesNo([string]$Text) {
    return ([System.Windows.Forms.MessageBox]::Show($Text, $Script:AppName, 'YesNo', 'Question') -eq 'Yes')
}

function Ensure-LazerClosed {
    $procs = @(Get-LazerProcess)
    if ($procs.Count -eq 0) { return $true }
    $r = [System.Windows.Forms.MessageBox]::Show(
        "osu!lazer is open right now.`n`nIt saves its own settings when it closes, which would undo these changes - so it needs to close first.`n`nClose osu!lazer now? (Finish your play first!)",
        $Script:AppName, 'YesNo', 'Warning')
    if ($r -ne 'Yes') { return $false }
    foreach ($x in $procs) { try { [void]$x.CloseMainWindow() } catch { } }
    foreach ($x in $procs) {
        try {
            if (-not $x.WaitForExit(15000)) {
                if (Ask-YesNo 'osu!lazer did not close by itself (it may be asking for confirmation). Force-close it?') { $x.Kill(); [void]$x.WaitForExit(5000) }
            }
        } catch { }
    }
    Start-Sleep -Milliseconds 400
    return (@(Get-LazerProcess).Count -eq 0)
}

# ---------------------------------------------------------------------------
# Current values + applying changes
# ---------------------------------------------------------------------------
$Script:IniData = @{}
function Reload-Ini {
    $P = Get-LazerPaths
    $Script:IniData = @{ framework = (Read-Ini $P.Framework); game = (Read-Ini $P.Game) }
}

function Get-Current([string]$Ini, [string]$Key) {
    $d = $Script:IniData[$Ini]
    if ($d -and $d.Contains($Key)) { return [string]$d[$Key] }
    $s = Find-Schema $Ini $Key
    if ($s) { return [string]$s.Default }
    return ''
}

# $Changes: hashtable 'ini:Key' -> value
# ---------------------------------------------------------------------------
# Windows per-app graphics settings (registry, current user only)
# ---------------------------------------------------------------------------
function Get-RegString([string]$Sub, [string]$Name) {
    $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($Sub)
    if (-not $k) { return '' }
    try { return [string]$k.GetValue($Name, '') } finally { $k.Close() }
}
function Set-RegString([string]$Sub, [string]$Name, [string]$Value) {
    $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($Sub)
    try {
        if ([string]::IsNullOrWhiteSpace($Value)) { $k.DeleteValue($Name, $false) }
        else { $k.SetValue($Name, $Value, [Microsoft.Win32.RegistryValueKind]::String) }
    } finally { $k.Close() }
}
function Get-DxTokens([string]$Exe) {
    $h = [ordered]@{}
    foreach ($t in ((Get-RegString $Script:DxSub $Exe) -split ';')) {
        if ($t -match '^\s*([^=]+)=(.*)$') { $h[$Matches[1].Trim()] = $Matches[2].Trim() }
    }
    return $h
}
function Set-DxToken([string]$Exe, [string]$Name, $Value) {
    $h = Get-DxTokens $Exe
    if ($null -eq $Value) { if ($h.Contains($Name)) { $h.Remove($Name) } } else { $h[$Name] = [string]$Value }
    $s = (@($h.Keys) | ForEach-Object { "$_=$($h[$_])" }) -join ';'
    if ($s) { $s += ';' }
    Set-RegString $Script:DxSub $Exe $s
}
function Get-LayerFlags([string]$Exe) {
    return @((Get-RegString $Script:LayersSub $Exe) -split '\s+' | Where-Object { $_ -and $_ -ne '~' })
}
function Set-LayerFlag([string]$Exe, [string]$Flag, [bool]$On) {
    $f = New-Object System.Collections.Generic.List[string]
    foreach ($x in (Get-LayerFlags $Exe)) { if ($x -ne $Flag) { $f.Add($x) } }
    if ($On) { $f.Add($Flag) }
    $v = ''
    if ($f.Count -gt 0) { $v = '~ ' + ($f -join ' ') }
    Set-RegString $Script:LayersSub $Exe $v
}

# ---------------------------------------------------------------------------
# Backups
# ---------------------------------------------------------------------------
function New-Backup([string]$Kind, [switch]$IncludeRealm, [switch]$IncludeFiles) {
    $P = Get-LazerPaths
    # unique name: two changes in the same second must never overwrite an earlier backup
    $dest = Get-UniquePath $Script:BackupDir ((Get-Date -Format 'yyyy-MM-dd_HH-mm-ss') + '_' + $Kind)
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    $items = @(
        @{ Src = $P.Framework; Name = 'framework.ini' },
        @{ Src = $P.Storage;   Name = 'storage.ini' },
        @{ Src = $P.Input;     Name = 'input.json' },
        @{ Src = $P.Game;      Name = 'game.ini' }
    )
    if ($IncludeRealm) { $items += @{ Src = $P.Realm; Name = 'client.realm' } }
    $manifest = New-Object System.Collections.Generic.List[string]
    foreach ($it in $items) {
        if (Test-Path -LiteralPath $it.Src) {
            Copy-Item -LiteralPath $it.Src -Destination (Join-Path $dest $it.Name) -Force
            $manifest.Add("$($it.Name)|$($it.Src)")
        }
    }
    # Windows per-app graphics settings for osu!.exe (exe path, DirectX prefs, compatibility flags)
    $exe = Find-LazerExe
    if ($exe) {
        [System.IO.File]::WriteAllLines((Join-Path $dest 'registry.txt'), [string[]]@($exe, (Get-RegString $Script:DxSub $exe), (Get-RegString $Script:LayersSub $exe)))
        $manifest.Add('registry.txt|REG')
    }
    if ($IncludeFiles -and (Test-Path -LiteralPath $P.Files)) {
        $fd = Join-Path $dest 'files'
        $proc = Start-Process -FilePath 'robocopy.exe' -ArgumentList @("`"$($P.Files)`"", "`"$fd`"", '/E', '/MT:8', '/NFL', '/NDL', '/NJH', '/NJS', '/R:1', '/W:1') -WindowStyle Hidden -PassThru
        while (-not $proc.HasExited) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 200 }
        $manifest.Add("files|$($P.Files)")
    }
    [System.IO.File]::WriteAllLines((Join-Path $dest 'manifest.txt'), $manifest.ToArray())
    # keep the newest 25 automatic backups
    $autos = @(Get-ChildItem -LiteralPath $Script:BackupDir -Directory | Where-Object { $_.Name -match '_auto( \(\d+\))?$' } | Sort-Object Name -Descending)
    if ($autos.Count -gt 25) { $autos[25..($autos.Count - 1)] | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force } }
    return $dest
}

# ---------------------------------------------------------------------------
# Fixes for the most common lazer complaints
# ---------------------------------------------------------------------------
function New-Fix($Id, $Group, $Title, $HelpsIf, $Does, $Kind, $On, $Off, [bool]$Recommended, [string]$Exclusive = '', [string]$ButtonText = '') {
    return [pscustomobject]@{ Id = $Id; Group = $Group; Title = $Title; Problem = $HelpsIf; Change = $Does; Kind = $Kind
        On = $On; Off = $Off; Recommended = $Recommended; Exclusive = $Exclusive; ButtonText = $ButtonText
        CheckBox = $null; Control = $null; WasOn = $false; Pending = $false
        Card = $null; Accent = $null; PendLabel = $null; TitleLabel = $null; DescLabel = $null; Badge = $null }
}

$G1 = 'Smoother and faster'
$G2 = 'Fix a problem'
$G3 = 'Tablet'
$G4 = 'Sound'
$G5 = 'Comfort'
$G6 = 'Look and feel'
$Script:Fixes = @(
    (New-Fix 'framesync' $G1 'Fewer stutters' `
        'the game randomly hitches or stutters in the middle of a map.' `
        'sets the frame limiter to 4x your screen''s refresh rate - smooth and steady. Off = lazer''s normal 2x.' `
        'ini' @{ 'framework:FrameSync' = 'Limit4x' } @{ 'framework:FrameSync' = 'Limit2x' } $true),
    (New-Fix 'multithread' $G1 'Faster input handling' `
        'your clicks or cursor feel slightly behind.' `
        'reads your mouse, tablet and keyboard on their own fast lane. This is lazer''s normal setting - best kept on.' `
        'ini' @{ 'framework:ExecutionMode' = 'MultiThreaded' } @{ 'framework:ExecutionMode' = 'SingleThread' } $true),
    (New-Fix 'gpu' $G1 'Use your strong graphics card' `
        'you''re on a laptop and the game runs slowly. Windows often picks the weaker built-in graphics.' `
        'tells Windows to always run osu!lazer on your best graphics card.' 'reg' 'gpu' $null $true),
    (New-Fix 'fullscreen' $G1 'True fullscreen (lowest delay)' `
        'the game feels laggy in a window or in borderless mode.' `
        'runs the game in real fullscreen, which has the least delay. Off = borderless (quicker alt-tab).' `
        'ini' @{ 'framework:WindowMode' = 'Fullscreen' } @{ 'framework:WindowMode' = 'Borderless' } $false),
    (New-Fix 'swap' $G1 'No lag while streaming or screen-sharing' `
        'your FPS drops when you share your screen on Discord or record with OBS.' `
        'turns off Windows 11''s "Optimizations for windowed games", just for osu!lazer.' 'reg' 'swap' $null $false),
    (New-Fix 'fso' $G1 'Skip Windows fullscreen tweaks' `
        'fullscreen feels delayed, or your FPS seems stuck at a limit.' `
        'ticks Windows'' own "Disable fullscreen optimizations" box for osu!lazer.' 'reg' 'fso' $null $false),
    (New-Fix 'd3d11' $G1 'Use DirectX 11 graphics' `
        'you get stutter or crashes that nothing else fixes.' `
        'switches lazer''s graphics mode to DirectX 11. Off = Automatic (lazer picks).' `
        'ini' @{ 'framework:Renderer' = 'Direct3D11' } @{ 'framework:Renderer' = 'Automatic' } $false 'renderer'),
    (New-Fix 'videodec' $G1 'Safer background videos' `
        'the game freezes or crashes only on maps that have a video.' `
        'plays beatmap videos with your processor instead of your graphics card.' `
        'ini' @{ 'framework:HardwareVideoDecoder' = 'None' } @{ 'framework:HardwareVideoDecoder' = 'Any' } $false),

    (New-Fix 'safemode' $G2 'Black screen or crash when the game opens' `
        'osu!lazer shows a black screen, crashes as soon as it starts, or its window is stuck off-screen.' `
        'puts the graphics back to safe settings: automatic graphics mode, a normal window in the middle of the screen, and the normal frame limiter. Undo it any time in History.' `
        'action' $null $null $false '' 'Reset graphics'),

    (New-Fix 'opengl' $G3 'Smoother tablet cursor (OpenGL)' `
        'your tablet cursor jitters, stutters or lags behind your pen.' `
        'switches lazer''s graphics mode to OpenGL, which tablet players report feels smoother than DirectX 11. Off = Automatic.' `
        'ini' @{ 'framework:Renderer' = 'OpenGL' } @{ 'framework:Renderer' = 'Automatic' } $false 'renderer'),

    (New-Fix 'wasapi' $G4 'Lower sound delay (experimental)' `
        'hitsounds feel late, or the right audio offset keeps changing.' `
        'uses Windows'' low-latency sound mode (WASAPI). The osu! team marks it experimental - switch it off if you hear crackles.' `
        'ini' @{ 'framework:AudioUseExperimentalWasapi' = 'True' } @{ 'framework:AudioUseExperimentalWasapi' = 'False' } $false),
    (New-Fix 'audioreset' $G4 'No sound after changing headphones' `
        'osu!lazer goes silent, or plays through the wrong speakers, after you plug in or switch headphones.' `
        'makes osu!lazer follow whatever sound output Windows is using.' `
        'action' $null $null $false '' 'Reset sound'),

    (New-Fix 'nominimise' $G5 'Stay open when you click your other screen' `
        'you have two monitors and the game hides itself when you click the other one.' `
        'stops osu!lazer minimising when it loses focus in fullscreen.' `
        'ini' @{ 'framework:MinimiseOnFocusLossInFullscreen' = 'False' } @{ 'framework:MinimiseOnFocusLossInFullscreen' = 'True' } $false),
    (New-Fix 'holdpause' $G5 'Hold to pause' `
        'you keep pausing by accident and ruining plays.' `
        'you hold the pause key for a moment instead of just tapping it.' `
        'ini' @{ 'game:AlwaysRequireHoldingForPause' = 'True' } @{ 'game:AlwaysRequireHoldingForPause' = 'False' } $false),
    (New-Fix 'wheel' $G5 'Lock the scroll wheel while playing' `
        'scrolling by accident changes your volume mid-map.' `
        'ignores the mouse wheel during gameplay.' `
        'ini' @{ 'game:MouseDisableWheel' = 'True' } @{ 'game:MouseDisableWheel' = 'False' } $false),
    (New-Fix 'fps' $G5 'Show FPS counter' `
        'you want to know whether "lag" is low FPS or something else.' `
        'shows your FPS and frame time in the corner of the screen.' `
        'ini' @{ 'game:ShowFpsDisplay' = 'True' } @{ 'game:ShowFpsDisplay' = 'False' } $false),

    (New-Fix 'ownskin' $G6 'Always use my own skin' `
        'maps with their own skins or colours look messy, or you just prefer your skin everywhere.' `
        'ignores beatmap skins and beatmap combo colours, so every map uses your skin.' `
        'ini' @{ 'game:BeatmapSkins' = 'False'; 'game:BeatmapColours' = 'False' } @{ 'game:BeatmapSkins' = 'True'; 'game:BeatmapColours' = 'True' } $false),
    (New-Fix 'classicscore' $G6 'Old-style score numbers' `
        'lazer''s scores (max 1,000,000) look strange to you.' `
        'shows big stable-style score numbers. Only the display changes, not your ranking.' `
        'ini' @{ 'game:ScoreDisplayMode' = 'Classic' } @{ 'game:ScoreDisplayMode' = 'Standardised' } $false),
    (New-Fix 'modkeys' $G6 'Stable-style mod shortcuts' `
        'Q, W, E... in mod select don''t work like stable, or the search box steals your keys.' `
        'uses stable''s mod hotkeys and stops the search box grabbing your typing.' `
        'ini' @{ 'game:ModSelectHotkeyStyle' = 'Classic'; 'game:ModSelectTextSearchStartsActive' = 'False' } @{ 'game:ModSelectHotkeyStyle' = 'Sequential'; 'game:ModSelectTextSearchStartsActive' = 'True' } $false)
)

function Test-FixOn($Fx) {
    if ($Fx.Kind -eq 'action') { return $false }
    if ($Fx.Kind -eq 'ini') {
        foreach ($k in @($Fx.On.Keys)) {
            $p = $k.Split(':', 2)
            if (-not (Test-Same (Get-Current $p[0] $p[1]) $Fx.On[$k])) { return $false }
        }
        return $true
    }
    $exe = Find-LazerExe
    if (-not $exe) { return $false }
    if ($Fx.On -eq 'gpu')  { return ((Get-DxTokens $exe)['GpuPreference'] -eq '2') }
    if ($Fx.On -eq 'swap') { return ((Get-DxTokens $exe)['SwapEffectUpgradeEnable'] -eq '0') }
    if ($Fx.On -eq 'fso')  { return ((Get-LayerFlags $exe) -contains 'DISABLEDXMAXIMIZEDWINDOWEDMODE') }
    return $false
}

function Set-RegFix($Fx, [bool]$On) {
    $exe = Find-LazerExe
    if (-not $exe) { return }
    if ($Fx.On -eq 'gpu')  { if ($On) { Set-DxToken $exe 'GpuPreference' '2' } else { Set-DxToken $exe 'GpuPreference' $null } }
    if ($Fx.On -eq 'swap') { if ($On) { Set-DxToken $exe 'SwapEffectUpgradeEnable' '0' } else { Set-DxToken $exe 'SwapEffectUpgradeEnable' $null } }
    if ($Fx.On -eq 'fso')  { Set-LayerFlag $exe 'DISABLEDXMAXIMIZEDWINDOWEDMODE' $On }
}

# ---------------------------------------------------------------------------
# Presets / profiles  (hashtable 'ini:Key' -> value)
# ---------------------------------------------------------------------------
function Get-BuiltinPresets {
    $defaults = [ordered]@{}
    foreach ($s in $Script:Schema) {
        if ($s.Type -eq 'string') { continue }
        $defaults["$($s.Ini):$($s.Key)"] = $s.Default
    }
    return [ordered]@{
        '[Built-in] Lowest input delay' = [ordered]@{
            'framework:FrameSync' = 'Limit8x'; 'framework:ExecutionMode' = 'MultiThreaded'; 'framework:WindowMode' = 'Fullscreen'
            'framework:MinimiseOnFocusLossInFullscreen' = 'False'; 'game:ShowFpsDisplay' = 'True' }
        '[Built-in] Potato PC (max performance)' = [ordered]@{
            'framework:FrameSync' = 'Limit2x'; 'game:HitLighting' = 'False'; 'game:StarFountains' = 'False'
            'game:MenuParallax' = 'False'; 'game:ShowStoryboard' = 'False'; 'game:PreferNoVideo' = 'True'
            'game:MenuBackgroundSource' = 'Skin'; 'game:SongSelectBackgroundBlur' = 'False'; 'game:BlurLevel' = '0'
            'game:SeasonalBackgroundMode' = 'Never'; 'game:IntroSequence' = 'Circles' }
        '[Built-in] Feels like stable' = [ordered]@{
            'game:ScoreDisplayMode' = 'Classic'; 'game:ModSelectHotkeyStyle' = 'Classic'; 'game:ModSelectTextSearchStartsActive' = 'False'
            'game:IntroSequence' = 'Circles'; 'game:AlwaysPlayFirstComboBreak' = 'True'; 'framework:WindowMode' = 'Fullscreen' }
        '[Built-in] Streaming / recording' = [ordered]@{
            'framework:WindowMode' = 'Borderless'; 'game:ScreenshotFormat' = 'Png'; 'game:KeyOverlay' = 'True'
            'game:HUDVisibilityMode' = 'Always'; 'game:DiscordRichPresence' = 'Full'; 'game:GameplayLeaderboard' = 'True' }
        '[Built-in] Focus mode (no distractions)' = [ordered]@{
            'game:UserOnlineStatus' = 'DoNotDisturb'; 'game:NotifyOnFriendPresenceChange' = 'False'; 'game:NotifyOnPrivateMessage' = 'False'
            'game:NotifyOnUsernameMentioned' = 'False'; 'game:MenuTips' = 'False'; 'game:GameplayLeaderboard' = 'False'; 'game:StarFountains' = 'False' }
        '[Built-in] Reset everything to lazer defaults' = $defaults
    }
}

function Get-SavedProfiles {
    $r = [ordered]@{}
    foreach ($f in @(Get-ChildItem -LiteralPath $Script:ProfileDir -Filter '*.json' -ErrorAction SilentlyContinue)) {
        try {
            $j = Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json
            $h = [ordered]@{}
            foreach ($pp in $j.Settings.PSObject.Properties) { $h[$pp.Name] = [string]$pp.Value }
            $r[$f.BaseName] = $h
        } catch { }
    }
    return $r
}

function Get-CurrentAsProfile {
    $h = [ordered]@{}
    foreach ($s in $Script:Schema) {
        if ($s.Type -eq 'string') { continue }
        $h["$($s.Ini):$($s.Key)"] = Get-Current $s.Ini $s.Key
    }
    return $h
}

function Save-ProfileFile([string]$Path, [string]$Name, $Settings) {
    $o = [pscustomobject]@{ Name = $Name; Tool = 'LazerTune'; Settings = [pscustomobject]$Settings }
    $o | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $Path -Encoding UTF8
}

# ---------------------------------------------------------------------------
# Importing (lazer has no Songs folder; files must be imported)
# ---------------------------------------------------------------------------
$Script:CancelImport = $false
function Pump([int]$Ms) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $Ms) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 25 }
}

function Get-UniquePath([string]$Dir, [string]$Name) {
    $p = Join-Path $Dir $Name
    $n = 1
    while (Test-Path -LiteralPath $p) {
        $p = Join-Path $Dir ([System.IO.Path]::GetFileNameWithoutExtension($Name) + " ($n)" + [System.IO.Path]::GetExtension($Name)); $n++
    }
    return $p
}

# Walks a folder: archives are collected, loose beatmap/skin folders are zipped
function Collect-Importables([string]$Root, [bool]$PackFolders, $Out) {
    $files = @(Get-ChildItem -LiteralPath $Root -File -ErrorAction SilentlyContinue)
    if ($PackFolders -and ($files | Where-Object { $_.Extension -eq '.osu' })) {
        $Out.Add(@{ Path = $Root; Pack = '.osz' }); return
    }
    if ($PackFolders -and ($files | Where-Object { $_.Name -eq 'skin.ini' })) {
        $Out.Add(@{ Path = $Root; Pack = '.osk' }); return
    }
    foreach ($f in $files) {
        if ($Script:ImportExt -contains $f.Extension.ToLowerInvariant()) { $Out.Add(@{ Path = $f.FullName; Pack = $null }) }
    }
    foreach ($d in @(Get-ChildItem -LiteralPath $Root -Directory -ErrorAction SilentlyContinue)) {
        Collect-Importables $d.FullName $PackFolders $Out
    }
}

function Wait-ForLazerReady([string]$Exe, [string]$FirstFile, $StatusLabel) {
    if (@(Get-LazerProcess).Count -gt 0) { return $true }
    $StatusLabel.Text = 'Starting osu!lazer...'
    $argList = ''
    if ($FirstFile) { $argList = "`"$FirstFile`"" }
    if ($argList) { Start-Process -FilePath $Exe -ArgumentList $argList | Out-Null } else { Start-Process -FilePath $Exe | Out-Null }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt 90) {
        Pump 500
        $ready = @(Get-LazerProcess | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero })
        if ($ready.Count -gt 0) { break }
    }
    $StatusLabel.Text = 'Waiting for osu!lazer to finish loading...'
    Pump 10000
    return (@(Get-LazerProcess).Count -gt 0)
}

# Sends files to the running game one at a time (the game's import pipe times out on big batches)
function Send-ToLazer([string[]]$Files, $StatusLabel) {
    $exe = Find-LazerExe
    if (-not $exe) { Show-Msg 'Could not find osu!lazer. Use Tools > "Set osu!lazer location".' 'Error'; return 0 }
    $Files = @($Files | Where-Object { $_ })
    if ($Files.Count -eq 0) { return 0 }
    $i = 0
    if (@(Get-LazerProcess).Count -eq 0) {
        if (-not (Wait-ForLazerReady $exe $Files[0] $StatusLabel)) { Show-Msg 'osu!lazer did not start.' 'Error'; return 0 }
        $i = 1
    }
    while ($i -lt $Files.Count -and -not $Script:CancelImport) {
        $StatusLabel.Text = "Importing $($i + 1) / $($Files.Count): $([System.IO.Path]::GetFileName($Files[$i]))"
        $pr = Start-Process -FilePath $exe -ArgumentList "`"$($Files[$i])`"" -PassThru -WindowStyle Hidden
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while (-not $pr.HasExited -and $sw.Elapsed.TotalSeconds -lt 60) { Pump 100 }
        $i++
    }
    return $i
}

function Prepare-Imports($Items, [bool]$KeepOriginals, $StatusLabel) {
    if (-not (Test-Path -LiteralPath $Script:TempDir)) { New-Item -ItemType Directory -Path $Script:TempDir -Force | Out-Null }
    $ready = New-Object System.Collections.Generic.List[string]
    $n = 0
    foreach ($it in $Items) {
        if ($Script:CancelImport) { break }
        $n++
        $StatusLabel.Text = "Preparing $n / $($Items.Count)..."
        [System.Windows.Forms.Application]::DoEvents()
        try {
            if ($it.Pack) {
                $zip = Get-UniquePath $Script:TempDir ((Split-Path -Leaf $it.Path) + $it.Pack)
                [System.IO.Compression.ZipFile]::CreateFromDirectory($it.Path, $zip)
                $ready.Add($zip)
            } elseif ($KeepOriginals) {
                # lazer deletes .osz/.olz/.osk files after importing them, so hand it a copy
                $copy = Get-UniquePath $Script:TempDir (Split-Path -Leaf $it.Path)
                Copy-Item -LiteralPath $it.Path -Destination $copy
                $ready.Add($copy)
            } else { $ready.Add($it.Path) }
        } catch { }
    }
    return , $ready.ToArray()
}


# ---------------------------------------------------------------------------
# Change history: every change LazerTune makes is recorded with old/new values,
# so any of them can be undone with one click.
# ---------------------------------------------------------------------------
$Script:LogFile     = Join-Path $Script:ToolDir 'changes.json'
$Script:PrivateKeys = @('Token', 'Username')     # login data never goes into the history
$Script:ChangeLog   = New-Object System.Collections.Generic.List[object]
$Script:LastEntry   = $null

function Load-ChangeLog {
    $Script:ChangeLog.Clear()
    if (Test-Path -LiteralPath $Script:LogFile) {
        try {
            $arr = [System.IO.File]::ReadAllText($Script:LogFile) | ConvertFrom-Json
            foreach ($e in $arr) { if ($e) { $Script:ChangeLog.Add($e) } }
        } catch { }
    }
}
function Save-ChangeLog {
    while ($Script:ChangeLog.Count -gt 200) { $Script:ChangeLog.RemoveAt(0) }
    $json = ConvertTo-Json -InputObject @($Script:ChangeLog.ToArray()) -Depth 6
    [System.IO.File]::WriteAllText($Script:LogFile, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Get-Snapshot {
    $P = Get-LazerPaths
    $exe = Find-LazerExe
    $dx = ''; $ly = ''
    if ($exe) { $dx = Get-RegString $Script:DxSub $exe; $ly = Get-RegString $Script:LayersSub $exe }
    return @{ framework = (Read-Ini $P.Framework); game = (Read-Ini $P.Game); dx = $dx; layers = $ly; exe = $exe }
}
function Get-SnapValue($Snap, $Item) {
    if ($Item.Kind -eq 'reg') { return [string]$Snap[$Item.Reg] }
    $d = $Snap[$Item.Ini]
    if ($d.Contains($Item.Key)) { return [string]$d[$Item.Key] }
    return $null
}
function Compare-Snapshot($A, $B) {
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($ini in @('framework', 'game')) {
        $keys = New-Object System.Collections.Generic.List[string]
        foreach ($k in @($A[$ini].Keys) + @($B[$ini].Keys)) { if (-not $keys.Contains($k)) { $keys.Add($k) } }
        foreach ($k in $keys) {
            if ($Script:PrivateKeys -contains $k) { continue }
            $o = $null; $n = $null
            if ($A[$ini].Contains($k)) { $o = [string]$A[$ini][$k] }
            if ($B[$ini].Contains($k)) { $n = [string]$B[$ini][$k] }
            if (($null -eq $o) -ne ($null -eq $n) -or [string]$o -cne [string]$n) {
                $items.Add([pscustomobject]@{ Kind = 'ini'; Ini = $ini; Key = $k; Old = $o; New = $n; Reg = $null; Exe = $null })
            }
        }
    }
    foreach ($r in @('dx', 'layers')) {
        if ([string]$A[$r] -cne [string]$B[$r]) {
            $items.Add([pscustomobject]@{ Kind = 'reg'; Ini = $null; Key = $r; Old = [string]$A[$r]; New = [string]$B[$r]; Reg = $r; Exe = $B.exe })
        }
    }
    return , $items.ToArray()
}

function Add-ChangeLog([string]$Label, $Items, [string]$Backup, $Extra = $null) {
    $Items = @($Items)
    if ($Items.Count -eq 0 -and -not $Extra) { return $null }
    $e = [pscustomobject]@{
        Id = [guid]::NewGuid().ToString('N').Substring(0, 10); Time = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss')
        Label = $Label; Items = $Items; Backup = $Backup; UndoOf = $null; UndoneBy = $null; RealmOld = $null; RealmNew = $null
    }
    if ($Extra) { foreach ($k in @($Extra.Keys)) { $e.$k = $Extra[$k] } }
    $Script:ChangeLog.Add($e)
    Save-ChangeLog
    return $e
}

# $Changes: hashtable 'ini:Key' -> value. $RegTodo: @(fix, on) pairs. $RegRaw: objects with Reg/Exe/Value.
function Apply-IniChanges($Changes, [string]$Label = 'Changed settings', $RegTodo = @(), $RegRaw = @()) {
    $Script:LastEntry = $null
    $hasIni = ($Changes.Count -gt 0)
    if (-not $hasIni -and @($RegTodo).Count -eq 0 -and @($RegRaw).Count -eq 0) { return $true }
    if ($hasIni -and -not (Ensure-LazerClosed)) { Show-Msg 'Nothing was changed, because osu!lazer is still open.' 'Warning'; return $false }
    $bk = New-Backup 'auto'
    $before = Get-Snapshot
    if ($hasIni) {
        $P = Get-LazerPaths
        $byIni = @{ framework = [ordered]@{}; game = [ordered]@{} }
        foreach ($k in @($Changes.Keys)) {
            $parts = $k.Split(':', 2)
            if ($byIni.ContainsKey($parts[0])) { $byIni[$parts[0]][$parts[1]] = $Changes[$k] }
        }
        if ($byIni.framework.Count -gt 0) { Write-IniValues $P.Framework $byIni.framework }
        if ($byIni.game.Count -gt 0) { Write-IniValues $P.Game $byIni.game }
    }
    foreach ($r in @($RegTodo)) { Set-RegFix $r[0] $r[1] }
    foreach ($r in @($RegRaw)) {
        $sub = $(if ($r.Reg -eq 'dx') { $Script:DxSub } else { $Script:LayersSub })
        Set-RegString $sub $r.Exe ([string]$r.Value)
    }
    $Script:LastEntry = Add-ChangeLog $Label (Compare-Snapshot $before (Get-Snapshot)) $bk
    Reload-Ini
    return $true
}

function Restore-Backup([string]$Dir) {
    $mf = Join-Path $Dir 'manifest.txt'
    if (-not (Test-Path -LiteralPath $mf)) { Show-Msg 'That folder isn''t a LazerTune backup (it has no manifest.txt).' 'Error'; return }
    if (-not (Ensure-LazerClosed)) { return }
    $bk = New-Backup 'before-restore'
    $before = Get-Snapshot
    foreach ($line in [System.IO.File]::ReadAllLines($mf)) {
        $parts = $line.Split('|', 2)
        if ($parts.Count -lt 2) { continue }
        $src = Join-Path $Dir $parts[0]
        if ($parts[1] -eq 'REG') {
            if (Test-Path -LiteralPath $src) {
                $r = @([System.IO.File]::ReadAllLines($src))
                while ($r.Count -lt 3) { $r += '' }
                if ($r[0]) { Set-RegString $Script:DxSub $r[0] $r[1]; Set-RegString $Script:LayersSub $r[0] $r[2] }
            }
        } elseif ($parts[0] -eq 'files') {
            if (Test-Path -LiteralPath $src) {
                $proc = Start-Process -FilePath 'robocopy.exe' -ArgumentList @("`"$src`"", "`"$($parts[1])`"", '/E', '/MT:8', '/NFL', '/NDL', '/NJH', '/NJS', '/R:1', '/W:1') -WindowStyle Hidden -PassThru
                while (-not $proc.HasExited) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 200 }
            }
        } elseif (Test-Path -LiteralPath $src) {
            $tdir = Split-Path -Parent $parts[1]
            if (-not (Test-Path -LiteralPath $tdir)) { New-Item -ItemType Directory -Path $tdir -Force | Out-Null }
            Copy-Item -LiteralPath $src -Destination $parts[1] -Force
        }
    }
    $Script:LastEntry = Add-ChangeLog ("Restored the backup from " + (Split-Path -Leaf $Dir)) (Compare-Snapshot $before (Get-Snapshot)) $bk
    Reload-Ini
    Show-Msg "Your settings are back to how they were in this backup:`n$Dir"
}

# ---------------------------------------------------------------------------
# Lost maps: switching osu!lazer back to an older copy of its database
# (never deletes anything: the current database is kept under a new name)
# ---------------------------------------------------------------------------
function Get-RealmCandidates {
    $P = Get-LazerPaths
    if (-not (Test-Path -LiteralPath $P.Data)) { return @() }
    return @(Get-ChildItem -LiteralPath $P.Data -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like 'client*.realm*' -and $_.Name -notlike '*.lock' -and $_.Name -notlike '*.note' } |
        Sort-Object LastWriteTime -Descending)
}
function Switch-Realm([string]$SourcePath, [string]$Label) {
    $P = Get-LazerPaths
    if (-not (Ensure-LazerClosed)) { Show-Msg 'Nothing was changed, because osu!lazer is still open.' 'Warning'; return $false }
    $bk = New-Backup 'before-recovery' -IncludeRealm
    $keep = Get-UniquePath $P.Data ('client_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '_replaced.realm')
    if (Test-Path -LiteralPath $P.Realm) { Move-Item -LiteralPath $P.Realm -Destination $keep }
    Copy-Item -LiteralPath $SourcePath -Destination $P.Realm
    $Script:LastEntry = Add-ChangeLog $Label @() $bk @{ RealmOld = $keep; RealmNew = (Split-Path -Leaf $SourcePath) }
    return $true
}

function Undo-ChangeEntry($Entry) {
    if ($Entry.UndoneBy) { Show-Msg 'This change has already been undone.'; return $false }
    $ok = $false
    if ($Entry.RealmOld) {
        if (-not (Test-Path -LiteralPath $Entry.RealmOld)) { Show-Msg "Can't undo: the old database file is gone:`n$($Entry.RealmOld)" 'Warning'; return $false }
        $ok = Switch-Realm $Entry.RealmOld ('Undo: ' + $Entry.Label)
    } else {
        $items = @($Entry.Items)
        if ($items.Count -eq 0) { Show-Msg 'There''s nothing to undo for this one.'; return $false }
        $cur = Get-Snapshot
        $drift = @(foreach ($it in $items) { if ([string](Get-SnapValue $cur $it) -cne [string]$it.New) { $it } })
        if ($drift.Count -gt 0) {
            $names = (@($drift | ForEach-Object { $(if ($_.Kind -eq 'reg') { 'Windows graphics settings' } else { $_.Key }) }) | Select-Object -First 5) -join ', '
            if (-not (Ask-YesNo "Some of these were changed again later ($names).`n`nUndo anyway? They'll go back to how they were before this change.")) { return $false }
        }
        $changes = @{}; $raw = @()
        foreach ($it in $items) {
            if ($it.Kind -eq 'ini') {
                $v = $it.Old
                if ($null -eq $v) { $s = Find-Schema $it.Ini $it.Key; if ($s) { $v = $s.Default } else { continue } }
                $changes["$($it.Ini):$($it.Key)"] = [string]$v
            } elseif ($it.Kind -eq 'reg' -and $it.Exe) {
                $raw += [pscustomobject]@{ Reg = $it.Reg; Exe = $it.Exe; Value = [string]$it.Old }
            }
        }
        $ok = Apply-IniChanges $changes ('Undo: ' + $Entry.Label) @() $raw
    }
    if ($ok) {
        $newId = 'done'
        if ($Script:LastEntry) { $Script:LastEntry.UndoOf = $Entry.Id; $newId = $Script:LastEntry.Id }
        $Entry.UndoneBy = $newId
        Save-ChangeLog
    }
    return $ok
}

# ---------------------------------------------------------------------------
# Storage
# ---------------------------------------------------------------------------
function Get-FolderSize([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return [long]0 }
    $sum = [long]0; $n = 0
    try {
        foreach ($f in ([System.IO.DirectoryInfo]$Path).EnumerateFiles('*', [System.IO.SearchOption]::AllDirectories)) {
            $sum += $f.Length; $n++
            if ($n % 2000 -eq 0) { [System.Windows.Forms.Application]::DoEvents() }
        }
    } catch { }
    return $sum
}
function Format-Size([double]$Bytes) {
    if ($Bytes -ge 1GB) { return ('{0:0.0} GB' -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ('{0:0} MB' -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ('{0:0} KB' -f ($Bytes / 1KB)) }
    return ('{0:0} bytes' -f $Bytes)
}
function Get-StorageItems {
    $P = Get-LazerPaths
    $realm = [long]0
    foreach ($f in Get-RealmCandidates) { $realm += $f.Length }
    $online = [long]0
    $od = Join-Path $P.Data 'online.db'; if (Test-Path -LiteralPath $od) { $online = (Get-Item -LiteralPath $od).Length }
    return @(
        [pscustomobject]@{ Name = 'Maps, skins and replays'; Bytes = (Get-FolderSize $P.Files); Open = $P.Files }
        [pscustomobject]@{ Name = 'Map and score database'; Bytes = $realm; Open = $null }
        [pscustomobject]@{ Name = 'Online cache'; Bytes = $online; Open = $null }
        [pscustomobject]@{ Name = 'Other cache'; Bytes = (Get-FolderSize (Join-Path $P.Data 'cache')); Open = $null }
        [pscustomobject]@{ Name = 'Screenshots'; Bytes = (Get-FolderSize (Join-Path $P.Data 'screenshots')); Open = (Join-Path $P.Data 'screenshots') }
        [pscustomobject]@{ Name = 'Exports'; Bytes = (Get-FolderSize (Join-Path $P.Data 'exports')); Open = (Join-Path $P.Data 'exports') }
        [pscustomobject]@{ Name = 'Logs'; Bytes = (Get-FolderSize $P.Logs); Open = $P.Logs }
        [pscustomobject]@{ Name = 'LazerTune backups'; Bytes = (Get-FolderSize $Script:BackupDir); Open = $Script:BackupDir }
    )
}

# ---------------------------------------------------------------------------
# Check-up: things LazerTune can look at (and the tips it can only explain)
# ---------------------------------------------------------------------------
function Get-Fx([string]$Id) { return ($Script:Fixes | Where-Object { $_.Id -eq $Id } | Select-Object -First 1) }

function Get-HealthChecks {
    $r = New-Object System.Collections.Generic.List[object]
    function Add-Check($Status, $Title, $Text, $Buttons = @()) { $r.Add([pscustomobject]@{ Status = $Status; Title = $Title; Text = $Text; Buttons = @($Buttons) }) }
    Reload-Ini
    $P = Get-LazerPaths

    $exe = Find-LazerExe
    $ver = (Get-Current game Version) -replace '-lazer$', ''
    if ($exe) { Add-Check 'good' 'osu!lazer found' ($(if ($ver) { "Version $ver.  " } else { '' }) + $exe) }
    else { Add-Check 'warn' 'Couldn''t find osu!lazer' 'LazerTune needs to know where osu!lazer is for the Windows graphics fixes and the Launch button.' @(@{ Text = 'Set location'; Action = { Show-Page $tabTool; $btnSetExe.PerformClick() } }) }

    if ((Get-Current framework ExecutionMode) -eq 'SingleThread') {
        Add-Check 'warn' 'Input is running in single-thread mode' 'This usually adds input delay. osu!lazer''s normal (and best) setting is multithreaded.' @(@{ Text = 'Fix it'; Action = { Start-FixToggle 'multithread' } })
    } else { Add-Check 'good' 'Input runs on its own fast thread' 'Multithreaded mode - the best setting for low input delay.' }

    $fsync = Get-Current framework FrameSync
    switch ($fsync) {
        'Unlimited' { Add-Check 'warn' 'Frame limiter is on "Basically unlimited"' 'The osu! team says this can cause stutters, and it makes your PC work much harder. 2x-8x your refresh rate is smoother.' @(@{ Text = 'Fix it'; Action = { Start-FixToggle 'framesync' } }) }
        'VSync' { Add-Check 'info' 'Frame limiter is on VSync' 'VSync stops screen tearing but adds input delay. Most players use 2x-8x instead.' @(@{ Text = 'Use 4x'; Action = { Start-FixToggle 'framesync' } }) }
        'VSyncVRR' { Add-Check 'info' 'Frame limiter is on VSync (VRR)' 'Fine with G-Sync / FreeSync screens, but some tablet players report cursor lag with it. If your tablet feels laggy, try 4x.' @(@{ Text = 'Use 4x'; Action = { Start-FixToggle 'framesync' } }) }
        default { Add-Check 'good' ("Frame limiter: " + ($fsync -replace 'Limit', '') + ' your refresh rate') 'A steady setting that avoids stutters.' }
    }

    $gpus = @()
    try { $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object { $_.Name -notmatch 'Basic Display|Remote|Virtual|Parsec|Mirage|Meta ' } | ForEach-Object { $_.Name }) } catch { }
    $gpuFx = Get-Fx 'gpu'
    if ($gpus.Count -ge 2) {
        if ($gpuFx -and $gpuFx.WasOn) { Add-Check 'good' 'osu!lazer uses your strong graphics card' ($gpus -join '  +  ') }
        else { Add-Check 'warn' 'Two graphics cards found' ("Your PC has " + ($gpus -join ' and ') + ". Windows may run osu!lazer on the weaker one.") @(@{ Text = 'Fix it'; Action = { Start-FixToggle 'gpu' } }) }
    } elseif ($gpus.Count -eq 1) { Add-Check 'good' 'Graphics card' $gpus[0] }
    if (@($gpus | Where-Object { $_ -match 'NVIDIA' }).Count -gt 0) {
        Add-Check 'info' 'NVIDIA tip: short random freezes' 'If osu!lazer freezes for a split second now and then: NVIDIA Control Panel > Manage 3D settings > Program settings > osu! > set "Threaded optimization" to Off. Tablet feels laggy? Try turning G-Sync off for osu!. (LazerTune can''t change NVIDIA settings for you.)' @(@{ Text = 'Learn more'; Action = { Start-Process 'https://osu.ppy.sh/community/forums/topics/2180646' } })
    }

    $procNames = @(Get-Process -ErrorAction SilentlyContinue | ForEach-Object { $_.ProcessName })
    $drivers = [ordered]@{ 'OpenTabletDriver' = '^OpenTabletDriver'; 'Wacom' = '^(WTabletServicePro|Wacom_Tablet|WacomHost|Wacom_TabletUser|Pen_Tablet)$'
        'XP-Pen' = '^(PenTablet|PentabletService|XPPen)'; 'Huion' = '^Huion'; 'Gaomon' = '^Gaomon' }
    $found = @(foreach ($k in $drivers.Keys) { if (@($procNames -match $drivers[$k]).Count -gt 0) { $k } })
    if ($found.Count -ge 2) { Add-Check 'warn' 'More than one tablet driver is running' ("Found: " + ($found -join ', ') + ". Two drivers fight over your tablet, which causes lag or a jumpy cursor. Keep only one - OpenTabletDriver users should uninstall the brand driver.") }
    elseif ($found.Count -eq 1) { Add-Check 'good' "Tablet driver: $($found[0])" 'Only one tablet driver is running - good.' }

    $overlays = [ordered]@{ 'Discord' = '^Discord$'; 'OBS' = '^obs(64|32)?$'; 'RivaTuner / Afterburner' = '^(RTSS|MSIAfterburner)$'; 'Overwolf' = '^Overwolf'; 'NVIDIA overlay' = '^NVIDIA (Share|Overlay)$'; 'Medal' = '^Medal$' }
    $running = @(foreach ($k in $overlays.Keys) { if (@($procNames -match $overlays[$k]).Count -gt 0) { $k } })
    if ($running.Count -gt 0) {
        $swapFx = Get-Fx 'swap'
        $btns = @(); if ($swapFx -and -not $swapFx.WasOn -and $swapFx.CheckBox.Enabled) { $btns = @(@{ Text = 'Try the fix'; Action = { Start-FixToggle 'swap' } }) }
        Add-Check 'info' ("Overlay or recording apps running: " + ($running -join ', ')) 'These hook into games and are a common cause of stutters. If your FPS drops while streaming or sharing your screen, try "No lag while streaming or screen-sharing".' $btns
    } else { Add-Check 'good' 'No overlay apps running' 'Nothing is hooking into your games right now.' }

    try {
        $root = [System.IO.Path]::GetPathRoot($P.Data)
        $free = (New-Object System.IO.DriveInfo($root)).AvailableFreeSpace
        if ($free -lt 5GB) { Add-Check 'warn' ("Only " + (Format-Size $free) + " free on $root") 'osu!lazer can crash or fail to add maps when the disk is nearly full. See below for what''s using space.' }
        else { Add-Check 'good' ((Format-Size $free) + " free on $root") 'Plenty of room for maps.' }
    } catch { }

    $older = @(Get-RealmCandidates | Where-Object { $_.Name -ne 'client.realm' })
    if (@($older | Where-Object { $_.Name -match 'corrupt' }).Count -gt 0) {
        Add-Check 'warn' 'osu!lazer saved a damaged map database' 'This happens after a crash. If maps or scores went missing, LazerTune can help you switch back to an older copy.' @(@{ Text = 'Find lost maps'; Action = { Show-RecoveryDialog } })
    } elseif ($older.Count -gt 0) {
        Add-Check 'info' "Older map database copies found ($($older.Count))" 'Nothing is wrong - but if your maps ever disappear, these copies can help get them back.' @(@{ Text = 'Find lost maps'; Action = { Show-RecoveryDialog } })
    } else { Add-Check 'good' 'Map database looks normal' 'No crash leftovers found.' }

    $dev = Get-Current framework AudioDevice
    if ($dev) { Add-Check 'info' "Sound is locked to: $dev" 'If you unplug it or switch headphones, osu!lazer can go silent. "Reset sound" makes it follow Windows instead.' @(@{ Text = 'Reset sound'; Action = { Invoke-FixAction (Get-Fx 'audioreset') } }) }
    else { Add-Check 'good' 'Sound follows Windows' 'osu!lazer uses whatever speakers or headphones Windows is using.' }

    Add-Check 'info' 'Tip: using a wireless mouse?' 'Tiny lag spikes can come from the mouse going to sleep between movements. Turn off its power-saving mode in the mouse''s own app, or test with the cable plugged in.' @(@{ Text = 'Learn more'; Action = { Start-Process 'https://osu.ppy.sh/community/forums/topics/2076741' } })
    return , $r.ToArray()
}
# ---------------------------------------------------------------------------
# UI - theme
# ---------------------------------------------------------------------------
function New-Rgb([int]$R, [int]$G, [int]$B) { return [System.Drawing.Color]::FromArgb($R, $G, $B) }
$Theme = @{
    Bg       = (New-Rgb 24 20 23)
    Side     = (New-Rgb 33 27 31)
    Card     = (New-Rgb 43 35 40)
    CardHi   = (New-Rgb 58 47 53)
    Pending  = (New-Rgb 66 38 54)
    Input    = (New-Rgb 56 46 52)
    Line     = (New-Rgb 82 68 76)
    Text     = (New-Rgb 242 236 239)
    Sub      = (New-Rgb 178 165 172)
    Pink     = (New-Rgb 255 102 170)
    PinkHi   = (New-Rgb 255 135 190)
    PinkDown = (New-Rgb 214 78 142)
    PinkTint = (New-Rgb 70 36 54)
    Good     = (New-Rgb 120 214 160)
    Warn     = (New-Rgb 255 190 90)
    WarnTint = (New-Rgb 72 56 28)
    Info     = (New-Rgb 130 175 255)
    Edited   = (New-Rgb 88 70 26)
    EditedHi = (New-Rgb 118 94 36)
    NonDef   = (New-Rgb 50 44 80)
    NonDefHi = (New-Rgb 68 60 108)
    SelRow   = (New-Rgb 72 52 64)
}
$White = [System.Drawing.Color]::White
$fontMain  = New-Object System.Drawing.Font('Segoe UI', 9.75)
$fontSmall = New-Object System.Drawing.Font('Segoe UI', 7.5, [System.Drawing.FontStyle]::Bold)
$fontSect  = New-Object System.Drawing.Font('Segoe UI', 8.5, [System.Drawing.FontStyle]::Bold)
$fontBold  = New-Object System.Drawing.Font('Segoe UI Semibold', 10.5)
$fontBtn   = New-Object System.Drawing.Font('Segoe UI Semibold', 9.75)
$fontPage  = New-Object System.Drawing.Font('Segoe UI Semibold', 16)
$fontTitle = New-Object System.Drawing.Font('Segoe UI Semibold', 17)
$fontChip  = New-Object System.Drawing.Font('Segoe UI', 12, [System.Drawing.FontStyle]::Bold)
$fontMono  = New-Object System.Drawing.Font('Consolas', 10)

# ---------------------------------------------------------------------------
# Sharp text on every screen: the whole window is built for 100% scaling and
# then scaled to the screen it is on (and re-scaled when dragged to another).
# ---------------------------------------------------------------------------
$Script:Scale = 1.0
$Script:FontBase = @{}
$Script:FontCache = @{}
function Px([double]$N) { return [int][math]::Round($N * $Script:Scale) }
function Get-ScaledFont($F) {
    $base = $Script:FontBase[$F]
    if (-not $base) { $base = $F; $Script:FontBase[$F] = $F }
    $size = [single][math]::Round($base.Size * $Script:Scale, 2)
    $key = "$($base.Name)|$size|$([int]$base.Style)|$([int]$base.Unit)"
    $nf = $Script:FontCache[$key]
    if (-not $nf) {
        $nf = New-Object System.Drawing.Font($base.FontFamily, $size, $base.Style, $base.Unit)
        $Script:FontCache[$key] = $nf
        if (-not $Script:FontBase.ContainsKey($nf)) { $Script:FontBase[$nf] = $base }
    }
    return $nf
}
function Update-FontsIn($Root) {
    $Root.Font = Get-ScaledFont $Root.Font
    foreach ($c in @($Root.Controls)) { Update-FontsIn $c }
}
# scale a freshly built control (built at 100%) to the current screen
function Use-Scale($Ctl) {
    if ([math]::Abs($Script:Scale - 1) -gt 0.01) { $Ctl.Scale((New-Object System.Drawing.SizeF([single]$Script:Scale, [single]$Script:Scale))) }
    Update-FontsIn $Ctl
}

function New-Pad([int]$L, [int]$T, [int]$R, [int]$B) { return New-Object System.Windows.Forms.Padding($L, $T, $R, $B) }
function New-Label([string]$Text, $Font = $fontMain, $Color = $null) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text; $l.AutoSize = $true; $l.UseMnemonic = $false
    if ($Font) { $l.Font = $Font }
    if ($Color) { $l.ForeColor = $Color }
    return $l
}
function New-Button([string]$Text, [int]$W = 170, [switch]$Primary) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text; $b.Width = $W; $b.Height = 36; $b.Margin = New-Pad 4 4 4 4
    $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0; $b.Font = $fontBtn; $b.UseMnemonic = $false
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand; $b.UseVisualStyleBackColor = $false
    if ($Primary) {
        $b.BackColor = $Theme.Pink; $b.ForeColor = $White
        $b.FlatAppearance.MouseOverBackColor = $Theme.PinkHi; $b.FlatAppearance.MouseDownBackColor = $Theme.PinkDown
    } else {
        $b.BackColor = $Theme.Input; $b.ForeColor = $Theme.Text
        $b.FlatAppearance.MouseOverBackColor = $Theme.Line; $b.FlatAppearance.MouseDownBackColor = $Theme.CardHi
    }
    return $b
}
function Set-ButtonEnabled($Btn, [bool]$On, [bool]$Primary) {
    $Btn.Enabled = $On
    if ($Primary) { $Btn.BackColor = $(if ($On) { $Theme.Pink } else { $Theme.Input }) }
}
function New-Flow {
    $f = New-Object System.Windows.Forms.FlowLayoutPanel
    $f.Dock = 'Bottom'; $f.AutoSize = $true; $f.AutoSizeMode = 'GrowAndShrink'; $f.Padding = New-Pad 18 10 18 14
    return $f
}
function New-Check([string]$Text) {
    $c = New-Object System.Windows.Forms.CheckBox
    $c.Text = $Text; $c.AutoSize = $true; $c.FlatStyle = 'Flat'; $c.FlatAppearance.BorderColor = $Theme.Line; $c.UseMnemonic = $false
    $c.Cursor = [System.Windows.Forms.Cursors]::Hand
    return $c
}
function New-TextBox([int]$W) {
    $t = New-Object System.Windows.Forms.TextBox
    $t.Width = $W; $t.BackColor = $Theme.Input; $t.ForeColor = $Theme.Text; $t.BorderStyle = 'FixedSingle'
    return $t
}
function New-ScrollList {
    $f = New-Object System.Windows.Forms.FlowLayoutPanel
    $f.Dock = 'Fill'; $f.FlowDirection = 'TopDown'; $f.WrapContents = $false; $f.Padding = New-Pad 22 0 22 12
    # vertical scrolling only (cards always fit the width)
    $f.AutoScroll = $false; $f.HorizontalScroll.Maximum = 0; $f.HorizontalScroll.Enabled = $false; $f.HorizontalScroll.Visible = $false; $f.AutoScroll = $true
    Set-DarkScroll $f
    return $f
}
function Set-DarkScroll($Ctl) {
    if (-not $Script:HasNative) { return }
    $Ctl.Add_HandleCreated({ try { [void][LazerTuneNative]::SetWindowTheme($this.Handle, 'DarkMode_Explorer', [NullString]::Value) } catch { } })
}
function Get-ScrollBarWidth {
    try { return [System.Windows.Forms.SystemInformation]::GetVerticalScrollBarWidthForDpi([int](96 * $Script:Scale)) } catch { return (Px 17) }
}
function Get-ListWidth($Flow) { return $Flow.Width - $Flow.Padding.Horizontal - (Get-ScrollBarWidth) - (Px 4) }
function Clear-Flow($Flow) {
    $old = @($Flow.Controls)
    $Flow.Controls.Clear()
    foreach ($c in $old) { $c.Dispose() }
}

# Info cards (Check-up and History): status mark, title, text and buttons on the right
function New-InfoCard([string]$Status, [string]$Title, [string]$Text, $Buttons) {
    $card = New-Object System.Windows.Forms.Panel
    $card.BackColor = $Theme.Card; $card.Margin = New-Pad 0 0 0 10; $card.Font = $fontMain; $card.Width = 600; $card.Height = 70
    $mark = @{ good = [string][char]0x2713; warn = '!'; info = 'i'; hist = [string][char]0x21BA; undone = [string][char]0x2713 }[$Status]
    $col = @{ good = $Theme.Good; warn = $Theme.Warn; info = $Theme.Info; hist = $Theme.Pink; undone = $Theme.Sub }[$Status]
    $chip = New-Label $mark $fontChip $col; $chip.Location = New-Object System.Drawing.Point(18, 9)
    $acc = New-Object System.Windows.Forms.Panel; $acc.Dock = 'Left'; $acc.Width = 4; $acc.BackColor = $col
    $t = New-Label $Title $fontBold; $t.Location = New-Object System.Drawing.Point(46, 12)
    $d = New-Label $Text $fontMain $Theme.Sub; $d.Location = New-Object System.Drawing.Point(46, 38)
    $card.Controls.AddRange(@($acc, $chip, $t, $d))
    $btns = @()
    foreach ($b in @($Buttons)) {
        if (-not $b) { continue }
        $bt = New-Button $b.Text 120
        $bt.Tag = $b
        if ($b.Disabled) { $bt.Enabled = $false } else { $bt.Add_Click({ $t2 = $this.Tag; & $t2.Action $t2.Arg }) }
        $card.Controls.Add($bt); $btns += $bt
    }
    return [pscustomobject]@{ Card = $card; Title = $t; Desc = $d; Buttons = $btns }
}
function Layout-InfoCard($Ic, [int]$W) {
    $Ic.Card.Width = $W
    $bw = 0; foreach ($b in $Ic.Buttons) { $bw += $b.Width + (Px 8) }
    $right = $(if ($bw -gt 0) { $bw + (Px 18) } else { Px 18 })
    $mw = [math]::Max((Px 200), $W - (Px 46) - $right)
    $Ic.Title.MaximumSize = New-Object System.Drawing.Size($mw, 0)
    $Ic.Desc.MaximumSize = New-Object System.Drawing.Size($mw, 0)
    $th = $Ic.Title.GetPreferredSize((New-Object System.Drawing.Size($mw, 0))).Height
    $Ic.Desc.Top = $Ic.Title.Top + $th + (Px 4)
    $dh = $(if ($Ic.Desc.Text) { $Ic.Desc.GetPreferredSize((New-Object System.Drawing.Size($mw, 0))).Height } else { 0 })
    $Ic.Card.Height = [math]::Max($Ic.Desc.Top + $dh + (Px 14), (Px 64))
    $x = $W - (Px 18)
    foreach ($b in $Ic.Buttons) { $x -= $b.Width; $b.Location = New-Object System.Drawing.Point($x, [int](($Ic.Card.Height - $b.Height) / 2)); $x -= (Px 8) }
}
function Layout-InfoCards($Flow, $Cards) {
    $w = Get-ListWidth $Flow
    if ($w -lt (Px 360)) { return }
    $Flow.SuspendLayout()
    foreach ($ic in $Cards) { Layout-InfoCard $ic $w }
    $Flow.ResumeLayout()
}
function New-Section([string]$Text, [bool]$First) {
    $l = New-Label $Text.ToUpperInvariant() $fontSect $Theme.Pink
    $l.Margin = New-Pad 2 $(if ($First) { 0 } else { 14 }) 0 8
    return $l
}

# ---------------------------------------------------------------------------
# UI - window frame: header, sidebar, status bar, pages
# ---------------------------------------------------------------------------
$form = New-Object System.Windows.Forms.Form
$form.Text = 'LazerTune'
$form.Size = New-Object System.Drawing.Size(1120, 800)
$form.MinimumSize = New-Object System.Drawing.Size(920, 620)
$form.StartPosition = 'Manual'
$form.Font = $fontMain; $form.BackColor = $Theme.Bg; $form.ForeColor = $Theme.Text
try { $form.Icon = Get-AppIcon } catch { }
$form.Add_HandleCreated({
    if ($Script:HasNative) { try { $v = 1; [void][LazerTuneNative]::DwmSetWindowAttribute($this.Handle, 20, [ref]$v, 4) } catch { } }
})

$header = New-Object System.Windows.Forms.Panel
$header.Dock = 'Top'; $header.Height = 66; $header.BackColor = $Theme.Side
$hTitle = New-Label 'LazerTune' $fontTitle $Theme.Pink; $hTitle.Location = New-Object System.Drawing.Point(20, 7)
$hSub = New-Label 'Fix and fine-tune osu!lazer in a few clicks. Nothing changes until you press Apply or Save - and everything can be undone.' $fontMain $Theme.Sub
$hSub.Location = New-Object System.Drawing.Point(23, 40)
$header.Controls.AddRange(@($hTitle, $hSub))
$accentLine = New-Object System.Windows.Forms.Panel
$accentLine.Dock = 'Top'; $accentLine.Height = 2; $accentLine.BackColor = $Theme.Pink

$statusBar = New-Object System.Windows.Forms.Panel
$statusBar.Dock = 'Bottom'; $statusBar.Height = 30; $statusBar.BackColor = $Theme.Side
$statusLabel = New-Object System.Windows.Forms.Label
$statusLabel.Dock = 'Fill'; $statusLabel.TextAlign = 'MiddleLeft'; $statusLabel.Padding = New-Pad 14 0 0 0
$statusLabel.ForeColor = $Theme.Sub; $statusLabel.AutoEllipsis = $true; $statusLabel.UseMnemonic = $false
$statusBar.Controls.Add($statusLabel)

$side = New-Object System.Windows.Forms.Panel
$side.Dock = 'Left'; $side.Width = 212; $side.BackColor = $Theme.Side
$nav = New-Object System.Windows.Forms.FlowLayoutPanel
$nav.Dock = 'Fill'; $nav.FlowDirection = 'TopDown'; $nav.WrapContents = $false; $nav.Padding = New-Pad 0 14 0 0
$sideBottom = New-Object System.Windows.Forms.Panel
$sideBottom.Dock = 'Bottom'; $sideBottom.Height = 96; $sideBottom.Padding = New-Pad 16 6 16 18
$gameLabel = New-Object System.Windows.Forms.Label
$gameLabel.Dock = 'Top'; $gameLabel.Height = 30; $gameLabel.TextAlign = 'MiddleLeft'; $gameLabel.UseMnemonic = $false
$btnLaunch = New-Button 'Launch osu!lazer' 180 -Primary
$btnLaunch.Dock = 'Bottom'; $btnLaunch.Height = 40
$sideBottom.Controls.Add($btnLaunch); $sideBottom.Controls.Add($gameLabel)
$side.Controls.Add($nav); $side.Controls.Add($sideBottom)

$content = New-Object System.Windows.Forms.Panel
$content.Dock = 'Fill'; $content.BackColor = $Theme.Bg

# add order matters for docking: last added is placed first
$form.Controls.Add($content)
$form.Controls.Add($side)
$form.Controls.Add($statusBar)
$form.Controls.Add($accentLine)
$form.Controls.Add($header)

$Script:Pages = New-Object System.Collections.Generic.List[object]
$Script:NavButtons = New-Object System.Collections.Generic.List[object]
$Script:PageShown = @{}
function New-Page([string]$NavText, [string]$Title, [string]$Sub) {
    $p = New-Object System.Windows.Forms.Panel
    $p.Dock = 'Fill'; $p.Visible = $false; $p.Text = $NavText
    $hdr = New-Object System.Windows.Forms.Panel
    $hdr.Dock = 'Top'; $hdr.Height = 88
    $t = New-Label $Title $fontPage; $t.Location = New-Object System.Drawing.Point(22, 14)
    $s = New-Label $Sub $fontMain $Theme.Sub; $s.Location = New-Object System.Drawing.Point(24, 50); $s.MaximumSize = New-Object System.Drawing.Size(840, 0)
    $hdr.Controls.AddRange(@($t, $s))
    $p.Controls.Add($hdr); $p.Tag = $hdr
    $content.Controls.Add($p); $Script:Pages.Add($p)

    $b = New-Object System.Windows.Forms.Button
    $b.Text = $NavText; $b.Width = 212; $b.Height = 46; $b.Margin = New-Pad 0 0 0 2
    $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0; $b.FlatAppearance.MouseOverBackColor = $Theme.Card
    $b.TextAlign = 'MiddleLeft'; $b.Padding = New-Pad 22 0 0 0; $b.Font = $fontBold; $b.UseMnemonic = $false
    $b.ForeColor = $Theme.Sub; $b.BackColor = $Theme.Side; $b.UseVisualStyleBackColor = $false
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand; $b.Tag = $p; $b.TabStop = $false; $b.FlatAppearance.BorderColor = $Theme.Side
    $b.Add_Click({ Show-Page $this.Tag })
    $nav.Controls.Add($b); $Script:NavButtons.Add($b)
    return $p
}
# header docks first, the main area fills whatever is left
function Complete-Page($Page, $Fill) { $Page.Tag.SendToBack(); $Fill.BringToFront() }
function Show-Page($Page) {
    foreach ($p in $Script:Pages) { $p.Visible = [object]::ReferenceEquals($p, $Page) }
    foreach ($b in $Script:NavButtons) {
        if ([object]::ReferenceEquals($b.Tag, $Page)) { $b.BackColor = $Theme.Card; $b.ForeColor = $Theme.Pink }
        else { $b.BackColor = $Theme.Side; $b.ForeColor = $Theme.Sub }
    }
    if ([object]::ReferenceEquals($Page, $tabCheck) -and -not $Script:PageShown['check']) { $Script:PageShown['check'] = $true; Run-Checkup }
    if ([object]::ReferenceEquals($Page, $tabHist)) { Layout-History }
}

$tabFix   = New-Page 'Quick fixes' 'Quick fixes' 'Each card fixes a common osu!lazer problem. Switch on the ones you need, then press Apply. Your settings are backed up first, and every change can be undone in History.'
$tabCheck = New-Page 'Check-up' 'Check-up' 'LazerTune looks over your PC and osu!lazer for common problems, and shows what''s using space. Nothing is changed here unless you press a button.'
$tabProf  = New-Page 'Presets' 'Presets' 'Change lots of settings in one go. Click a preset to see exactly what it would change before you use it.'
$tabHist  = New-Page 'History' 'History' 'Everything LazerTune has changed, newest first. Press Undo on any of them to put things back the way they were.'
$tabTool  = New-Page 'Import & backup' 'Import & backup' 'Add maps, skins and replays, keep your stuff safe, find lost maps, and open osu!lazer''s folders.'
$tabSet   = New-Page 'All settings' 'All settings' 'Every osu!lazer setting in one list, for when you want full control. Click a value to change it, then press Save.'
$tabAbout = New-Page 'About' 'About LazerTune' 'What LazerTune does - and what it never does.'

# ---------------------------------------------------------------------------
# Quick fixes page
# ---------------------------------------------------------------------------
$fixList = New-ScrollList

$toggleCard = { $t = $this.Tag; if ($t -and $t.Enabled) { $t.Checked = -not $t.Checked } }
$lastGroup = ''
foreach ($fx in $Script:Fixes) {
    if ($fx.Group -ne $lastGroup) { $fixList.Controls.Add((New-Section $fx.Group (-not $lastGroup))); $lastGroup = $fx.Group }
    $card = New-Object System.Windows.Forms.Panel
    $card.BackColor = $Theme.Card; $card.Margin = New-Pad 0 0 0 10; $card.Height = 84; $card.Font = $fontMain
    $acc = New-Object System.Windows.Forms.Panel; $acc.Dock = 'Left'; $acc.Width = 4; $acc.BackColor = $Theme.Line
    $title = New-Label $fx.Title $fontBold; $title.Location = New-Object System.Drawing.Point(20, 12)
    $badge = New-Label 'RECOMMENDED' $fontSmall $Theme.Pink; $badge.BackColor = $Theme.PinkTint; $badge.Padding = New-Pad 5 2 5 2
    $badge.Visible = [bool]$fx.Recommended
    $pend = New-Label 'NOT APPLIED YET' $fontSmall $Theme.Warn; $pend.BackColor = $Theme.WarnTint; $pend.Padding = New-Pad 5 2 5 2; $pend.Visible = $false
    $desc = New-Label ("Helps if " + $fx.Problem + "`r`nWhat it does: it " + $fx.Change) $fontMain $Theme.Sub
    $desc.Location = New-Object System.Drawing.Point(20, 40)

    if ($fx.Kind -eq 'action') {
        $ctl = New-Button $fx.ButtonText 130
        $ctl.Tag = $fx
        $ctl.Add_Click({ Invoke-FixAction $this.Tag })
        $card.Controls.AddRange(@($acc, $title, $badge, $pend, $desc, $ctl))
    } else {
        $ctl = New-Object System.Windows.Forms.CheckBox
        $ctl.Appearance = 'Button'; $ctl.FlatStyle = 'Flat'; $ctl.FlatAppearance.BorderSize = 0
        $ctl.Size = New-Object System.Drawing.Size(76, 32); $ctl.TextAlign = 'MiddleCenter'; $ctl.Font = $fontBtn
        $ctl.Cursor = [System.Windows.Forms.Cursors]::Hand; $ctl.UseVisualStyleBackColor = $false; $ctl.Tag = $fx
        $ctl.Add_CheckedChanged({
            $me = $this.Tag
            if ($this.Checked -and $me.Exclusive) {
                foreach ($o in $Script:Fixes) {
                    if (-not [object]::ReferenceEquals($o, $me) -and $o.Exclusive -eq $me.Exclusive -and $o.CheckBox -and $o.CheckBox.Checked) { $o.CheckBox.Checked = $false }
                }
            }
            Update-FixCard $me; Update-FixButtons
        })
        foreach ($c in @($card, $title, $desc, $acc, $badge, $pend)) { $c.Tag = $ctl; $c.Add_Click($toggleCard); $c.Cursor = [System.Windows.Forms.Cursors]::Hand }
        $card.Controls.AddRange(@($acc, $title, $badge, $pend, $desc, $ctl))
        $fx.CheckBox = $ctl
    }
    $fx.Control = $ctl; $fx.Card = $card; $fx.Accent = $acc; $fx.PendLabel = $pend
    $fx.TitleLabel = $title; $fx.DescLabel = $desc; $fx.Badge = $badge
    $fixList.Controls.Add($card)
}

function Layout-FixCard($Fx, [int]$W) {
    $Fx.Card.Width = $W
    $x = (Px 20) + $Fx.TitleLabel.PreferredWidth + (Px 10)
    if ($Fx.Recommended) { $Fx.Badge.Location = New-Object System.Drawing.Point($x, (Px 15)); $x += $Fx.Badge.PreferredWidth + (Px 6) }
    $Fx.PendLabel.Location = New-Object System.Drawing.Point($x, (Px 15))
    $cw = $Fx.Control.Width
    $dw = [math]::Max((Px 200), $W - (Px 20) - $cw - (Px 44))
    $Fx.DescLabel.MaximumSize = New-Object System.Drawing.Size($dw, 0)
    $h = $Fx.DescLabel.GetPreferredSize((New-Object System.Drawing.Size($dw, 0))).Height
    $Fx.Card.Height = (Px 42) + $h + (Px 14)
    $Fx.Control.Location = New-Object System.Drawing.Point(($W - $cw - (Px 20)), [int](($Fx.Card.Height - $Fx.Control.Height) / 2))
}
function Layout-Fixes {
    $w = Get-ListWidth $fixList
    if ($w -lt (Px 360)) { return }
    $fixList.SuspendLayout()
    foreach ($fx in $Script:Fixes) { Layout-FixCard $fx $w }
    $fixList.ResumeLayout()
    # if Windows still shows a sideways bar, shrink the cards by the overflow
    $over = $fixList.DisplayRectangle.Width - $fixList.ClientSize.Width
    if ($over -gt 0 -and $w - $over -ge (Px 360)) { $fixList.SuspendLayout(); foreach ($fx in $Script:Fixes) { Layout-FixCard $fx ($w - $over) }; $fixList.ResumeLayout() }
}
$fixList.Add_Resize({ Layout-Fixes })

function Get-ActionState($Fx) {
    switch ($Fx.Id) {
        'audioreset' {
            $dev = Get-Current framework AudioDevice
            if ($dev) { return @{ Text = "Right now: always uses ""$dev"""; Enabled = $true } }
            return @{ Text = 'Right now: already follows Windows - nothing to fix.'; Enabled = $false }
        }
        'safemode' {
            $txt = "Right now: graphics mode {0}, {1}, frame limiter {2}" -f (Get-Current framework Renderer), (Get-Current framework WindowMode).ToLower(), ((Get-Current framework FrameSync) -replace 'Limit', '')
            return @{ Text = $txt; Enabled = $true }
        }
    }
    return @{ Text = ''; Enabled = $true }
}

function Update-FixCard($Fx) {
    if ($Fx.Kind -eq 'action') {
        $st = Get-ActionState $Fx
        $Fx.DescLabel.Text = "Helps if " + $Fx.Problem + "`r`nWhat it does: it " + $Fx.Change + "`r`n" + $st.Text
        $Fx.Control.Enabled = $st.Enabled
        $Fx.Pending = $false; $Fx.PendLabel.Visible = $false; $Fx.Accent.BackColor = $Theme.Line; $Fx.Card.BackColor = $Theme.Card
        return
    }
    $cb = $Fx.CheckBox
    $on = $cb.Checked
    if (-not $cb.Enabled) {
        $cb.Text = 'N/A'; $cb.BackColor = $Theme.Input; $cb.ForeColor = $Theme.Sub
    } elseif ($on) {
        $cb.Text = 'ON'; $cb.BackColor = $Theme.Pink; $cb.ForeColor = $White
        $cb.FlatAppearance.CheckedBackColor = $Theme.Pink; $cb.FlatAppearance.MouseOverBackColor = $Theme.PinkHi
    } else {
        $cb.Text = 'OFF'; $cb.BackColor = $Theme.Input; $cb.ForeColor = $Theme.Sub
        $cb.FlatAppearance.MouseOverBackColor = $Theme.Line
    }
    $Fx.Accent.BackColor = $(if ($on -and $cb.Enabled) { $Theme.Pink } else { $Theme.Line })
    $Fx.Pending = ($cb.Enabled -and ($on -ne $Fx.WasOn))
    $Fx.Card.BackColor = $(if ($Fx.Pending) { $Theme.Pending } else { $Theme.Card })
    $Fx.PendLabel.Visible = $Fx.Pending
}

$fixButtons = New-Flow
$btnFixApply = New-Button 'Apply changes' 170 -Primary
$btnFixRec   = New-Button 'Turn on recommended' 190
$btnFixUndo  = New-Button 'Undo my edits' 140
$btnFixAllOff = New-Button 'Turn everything off' 180
$fixHint = New-Label '' $fontMain $Theme.Sub; $fixHint.Margin = New-Pad 12 13 3 3
$fixButtons.Controls.AddRange(@($btnFixApply, $btnFixRec, $btnFixUndo, $btnFixAllOff, $fixHint))
$tabFix.Controls.Add($fixList); $tabFix.Controls.Add($fixButtons)
Complete-Page $tabFix $fixList

function Update-FixButtons {
    $n = @($Script:Fixes | Where-Object { $_.Pending }).Count
    if ($n -gt 0) {
        $btnFixApply.Text = "Apply $n change" + $(if ($n -ne 1) { 's' } else { '' })
        $fixHint.Text = 'Nothing is saved until you press Apply.'
        $fixHint.ForeColor = $Theme.Warn
    } else {
        $btnFixApply.Text = 'Apply changes'
        $fixHint.Text = 'All saved. Every change LazerTune makes is listed in History.'
        $fixHint.ForeColor = $Theme.Sub
    }
    Set-ButtonEnabled $btnFixApply ($n -gt 0) $true
    $btnFixUndo.Enabled = ($n -gt 0)
}

function Refresh-Fixes {
    Reload-Ini
    $exe = Find-LazerExe
    foreach ($fx in $Script:Fixes) {
        if ($fx.Kind -eq 'action') { Update-FixCard $fx; continue }
        $fx.WasOn = Test-FixOn $fx
        if ($fx.Kind -eq 'reg') {
            $fx.CheckBox.Enabled = [bool]$exe
            if ($exe) { $fx.TitleLabel.Text = $fx.Title } else { $fx.TitleLabel.Text = $fx.Title + '   (first set the osu!lazer location in Import & backup)' }
        }
        $fx.CheckBox.Checked = $fx.WasOn
        Update-FixCard $fx
    }
    Update-FixButtons
    Layout-Fixes
}

function Start-FixToggle([string]$Id) {
    $fx = Get-Fx $Id
    if (-not $fx -or -not $fx.CheckBox -or -not $fx.CheckBox.Enabled) { return }
    Show-Page $tabFix
    $fx.CheckBox.Checked = $true
    $fixList.ScrollControlIntoView($fx.Card)
    $statusLabel.Text = "Switched on ""$($fx.Title)"" - press Apply to save it."
}

function Invoke-FixAction($Fx) {
    switch ($Fx.Id) {
        'audioreset' {
            if (-not (Get-Current framework AudioDevice)) { Show-Msg 'osu!lazer already follows your Windows sound output.'; return }
            if (Apply-IniChanges @{ 'framework:AudioDevice' = '' } 'Reset sound to follow Windows') {
                Refresh-AllViews
                Show-Msg "Done! osu!lazer will now use the same speakers or headphones as Windows.`n`nTo pick a different output, change it in Windows (the speaker icon on the taskbar)."
            }
        }
        'safemode' {
            if (-not (Ask-YesNo "Reset osu!lazer's graphics to safe settings?`n`nGraphics mode: Automatic`nWindow: normal window in the middle of the screen`nFrame limiter: 2x`n`nYou can undo this any time in History.")) { return }
            $c = @{ 'framework:Renderer' = 'Automatic'; 'framework:WindowMode' = 'Windowed'; 'framework:FrameSync' = 'Limit2x'
                    'framework:ExecutionMode' = 'MultiThreaded'; 'framework:WindowedPositionX' = '0.5'; 'framework:WindowedPositionY' = '0.5' }
            if (Apply-IniChanges $c 'Safe graphics reset') {
                Refresh-AllViews
                Show-Msg "Done! Start osu!lazer - it should open in a normal window now.`n`nOnce it works, you can switch fullscreen back on in Quick fixes."
            }
        }
    }
}

# "Turn everything off": every setting a switch controls goes back to osu!lazer's own default
# (not the switch's "off" value - e.g. input must go back to multithreaded, not single-thread),
# and the Windows graphics tweaks are removed. One History entry, so one Undo brings it all back.
function Get-DisableAllPlan {
    $changes = @{}; $reg = @(); $names = New-Object System.Collections.Generic.List[string]
    foreach ($fx in $Script:Fixes) {
        if ($fx.Kind -eq 'ini') {
            $hit = $false
            foreach ($k in @($fx.On.Keys)) {
                $p = $k.Split(':', 2)
                $s = Find-Schema $p[0] $p[1]
                $def = $(if ($s) { $s.Default } else { $fx.Off[$k] })
                if (-not $changes.ContainsKey($k) -and -not (Test-Same (Get-Current $p[0] $p[1]) $def)) { $changes[$k] = $def; $hit = $true }
            }
            if ($hit -and $fx.WasOn) { $names.Add($fx.Title) }
            elseif ($hit) { $names.Add("$($fx.Title) - back to lazer's normal setting") }
        } elseif ($fx.Kind -eq 'reg' -and $fx.WasOn) {
            $reg += , @($fx, $false); $names.Add($fx.Title)
        }
    }
    return [pscustomobject]@{ Changes = $changes; Reg = $reg; Names = $names.ToArray() }
}
$btnFixAllOff.Add_Click({
    Refresh-Fixes
    $plan = Get-DisableAllPlan
    if ($plan.Changes.Count -eq 0 -and @($plan.Reg).Count -eq 0) {
        if ($chkWatch.Checked) { $chkWatch.Checked = $false; $statusLabel.Text = 'Auto-add turned off. Everything else was already off.' }
        else { Show-Msg 'Everything is already off - osu!lazer is using its normal settings.' }
        return
    }
    $list = (@($plan.Names | Select-Object -First 12 | ForEach-Object { [string][char]0x2022 + "  $_" }) -join "`n")
    if ($plan.Names.Count -gt 12) { $list += "`n...and $($plan.Names.Count - 12) more" }
    $msg = "Turn everything off?`n`nThis puts osu!lazer back to its normal settings and removes LazerTune's Windows tweaks:`n`n$list`n`n" +
        "Your other settings (skin, volume, keys...) stay as they are. Changed your mind? Undo it with one click in History."
    if (-not (Ask-YesNo $msg)) { return }
    if (Apply-IniChanges $plan.Changes 'Turned everything off' $plan.Reg) {
        if ($chkWatch.Checked) { $chkWatch.Checked = $false }
        Refresh-AllViews
        $statusLabel.Text = 'Everything is off - osu!lazer is back to its normal settings. Undo it in History any time.'
        Show-Msg "Done! osu!lazer is back to its normal settings.`n`nTo bring everything back, open History and press Undo on ""Turned everything off""."
    }
})

$btnFixRec.Add_Click({
    foreach ($fx in $Script:Fixes) { if ($fx.Recommended -and $fx.CheckBox -and $fx.CheckBox.Enabled) { $fx.CheckBox.Checked = $true } }
    $statusLabel.Text = 'Recommended fixes switched on. Press Apply to save them.'
})
$btnFixUndo.Add_Click({ Refresh-Fixes; $statusLabel.Text = 'Your unsaved edits were undone.' })
$btnFixApply.Add_Click({
    $changes = @{}
    $regTodo = @()
    $on = @(); $off = @()
    # switches being turned off go first, so a switch being turned on always wins (e.g. two graphics modes)
    foreach ($pass in @('off', 'on')) {
        foreach ($fx in $Script:Fixes) {
            if (-not $fx.CheckBox) { continue }
            $want = $fx.CheckBox.Checked
            if ($want -eq $fx.WasOn) { continue }
            if (($pass -eq 'on') -ne $want) { continue }
            if ($want) { $on += $fx.Title } else { $off += $fx.Title }
            if ($fx.Kind -eq 'ini') {
                $src = $(if ($want) { $fx.On } else { $fx.Off })
                foreach ($k in @($src.Keys)) { $changes[$k] = $src[$k] }
            } else { $regTodo += , @($fx, $want) }
        }
    }
    if ($on.Count + $off.Count -eq 0) { $statusLabel.Text = 'Nothing to change.'; return }
    $label = 'Quick fixes'
    if ($on.Count) { $label += ' - on: ' + ($on -join ', ') }
    if ($off.Count) { $label += $(if ($on.Count) { '; off: ' } else { ' - off: ' }) + ($off -join ', ') }
    if (-not (Apply-IniChanges $changes $label $regTodo)) { Refresh-Fixes; return }
    Refresh-AllViews
    $statusLabel.Text = "Saved $($on.Count + $off.Count) change(s). You can undo them in History."
    $lines = @($on | ForEach-Object { "Turned on:   $_" }) + @($off | ForEach-Object { "Turned off:  $_" })
    Show-Msg ("All done!`n`n" + ($lines -join "`n") + "`n`nStart osu!lazer to try it out.")
})

# ---------------------------------------------------------------------------
# Check-up page
# ---------------------------------------------------------------------------
$checkList = New-ScrollList
$Script:CheckCards = @()
$Script:StorageCard = $null
$checkButtons = New-Flow
$btnCheckRun = New-Button 'Check again' 140 -Primary
$btnStorage  = New-Button 'Measure storage' 160
$checkHint = New-Label 'Checks only look - nothing is changed unless you press a button on a card.' $fontMain $Theme.Sub; $checkHint.Margin = New-Pad 12 13 3 3
$checkButtons.Controls.AddRange(@($btnCheckRun, $btnStorage, $checkHint))
$tabCheck.Controls.Add($checkList); $tabCheck.Controls.Add($checkButtons)
Complete-Page $tabCheck $checkList
$Script:StorageItems = $null

function Run-Checkup {
    $statusLabel.Text = 'Checking...'; [System.Windows.Forms.Application]::DoEvents()
    $checkList.SuspendLayout()
    Clear-Flow $checkList
    $checks = Get-HealthChecks
    $warn = @($checks | Where-Object { $_.Status -eq 'warn' }).Count
    $checkList.Controls.Add((New-Section 'Health check' $true))
    $cards = @()
    foreach ($c in @($checks | Sort-Object @{ Expression = { @{ warn = 0; info = 1; good = 2 }[$_.Status] } })) {
        $ic = New-InfoCard $c.Status $c.Title $c.Text $c.Buttons
        Use-Scale $ic.Card
        $checkList.Controls.Add($ic.Card); $cards += $ic
    }
    $Script:CheckCards = $cards
    $checkList.Controls.Add((New-Section 'Storage' $false))
    $Script:StorageCard = Build-StorageCard
    $checkList.Controls.Add($Script:StorageCard)
    foreach ($l in @($checkList.Controls | Where-Object { $_ -is [System.Windows.Forms.Label] })) { Use-Scale $l }
    $checkList.ResumeLayout()
    Layout-Checkup
    $statusLabel.Text = $(if ($warn) { "Check-up done: $warn thing(s) worth fixing." } else { 'Check-up done: everything looks good!' })
}
function Layout-Checkup {
    Layout-InfoCards $checkList $Script:CheckCards
    if ($Script:StorageCard) { $w = Get-ListWidth $checkList; if ($w -ge (Px 360)) { $Script:StorageCard.Width = $w } }
}
$checkList.Add_Resize({ Layout-Checkup })

function Build-StorageCard {
    $card = New-Object System.Windows.Forms.Panel
    $card.BackColor = $Theme.Card; $card.Margin = New-Pad 0 0 0 10; $card.Font = $fontMain; $card.Width = 700
    if (-not $Script:StorageItems) {
        $l = New-Label 'Press "Measure storage" to see how much space your maps, database, logs and backups use.' $fontMain $Theme.Sub
        $l.Location = New-Object System.Drawing.Point(18, 16)
        $card.Controls.Add($l); $card.Height = 52
        Use-Scale $card
        return $card
    }
    $max = [long](($Script:StorageItems | Measure-Object Bytes -Maximum).Maximum); if ($max -le 0) { $max = 1 }
    $total = [long](($Script:StorageItems | Measure-Object Bytes -Sum).Sum)
    $y = 14
    foreach ($it in $Script:StorageItems) {
        $n = New-Label $it.Name $fontMain; $n.Location = New-Object System.Drawing.Point(18, ($y + 6))
        $bg = New-Object System.Windows.Forms.Panel; $bg.BackColor = $Theme.Input; $bg.Location = New-Object System.Drawing.Point(230, ($y + 11)); $bg.Size = New-Object System.Drawing.Size(300, 10)
        $fill = New-Object System.Windows.Forms.Panel; $fill.BackColor = $Theme.Pink; $fill.Location = New-Object System.Drawing.Point(0, 0)
        $fill.Size = New-Object System.Drawing.Size([math]::Max(2, [int](300 * $it.Bytes / $max)), 10); $bg.Controls.Add($fill)
        $s = New-Label (Format-Size $it.Bytes) $fontBtn; $s.Location = New-Object System.Drawing.Point(546, ($y + 6))
        $card.Controls.AddRange(@($n, $bg, $s))
        if ($it.Open) {
            $ob = New-Button 'Open' 70; $ob.Height = 28; $ob.Location = New-Object System.Drawing.Point(640, ($y + 2)); $ob.Tag = $it.Open
            $ob.Add_Click({ Open-Dir $this.Tag }); $card.Controls.Add($ob)
        }
        $y += 34
    }
    $free = ''
    try { $root = [System.IO.Path]::GetPathRoot((Get-LazerPaths).Data); $free = "   |   " + (Format-Size (New-Object System.IO.DriveInfo($root)).AvailableFreeSpace) + " free on $root" } catch { }
    $t = New-Label ("Total: " + (Format-Size $total) + $free + "   |   Old logs can be deleted under Import & backup.") $fontMain $Theme.Sub
    $t.Location = New-Object System.Drawing.Point(18, ($y + 8))
    $card.Controls.Add($t)
    $card.Height = $y + 40
    Use-Scale $card
    return $card
}
$btnCheckRun.Add_Click({ Run-Checkup })
$btnStorage.Add_Click({
    $btnStorage.Enabled = $false
    $statusLabel.Text = 'Measuring storage... (big map collections can take a little while)'; [System.Windows.Forms.Application]::DoEvents()
    try { $Script:StorageItems = Get-StorageItems } finally { $btnStorage.Enabled = $true }
    Run-Checkup
    $checkList.ScrollControlIntoView($Script:StorageCard)
    $statusLabel.Text = 'Storage measured.'
})

# ---------------------------------------------------------------------------
# History page
# ---------------------------------------------------------------------------
$histList = New-ScrollList
$Script:HistCards = @()
$histButtons = New-Flow
$histHint = New-Label 'Undo puts the settings back the way they were before that change (osu!lazer needs to be closed).' $fontMain $Theme.Sub; $histHint.Margin = New-Pad 12 13 3 3
$btnHistOpen = New-Button 'Open backups folder' 180
$histButtons.Controls.AddRange(@($btnHistOpen, $histHint))
$tabHist.Controls.Add($histList); $tabHist.Controls.Add($histButtons)
Complete-Page $tabHist $histList
$btnHistOpen.Add_Click({ Start-Process explorer.exe $Script:BackupDir })

function Format-When([string]$Iso) {
    try { $d = [datetime]::ParseExact($Iso, 'yyyy-MM-ddTHH:mm:ss', $Script:Inv) } catch { return $Iso }
    if ($d.Date -eq (Get-Date).Date) { return 'Today at ' + $d.ToString('HH:mm') }
    if ($d.Date -eq (Get-Date).Date.AddDays(-1)) { return 'Yesterday at ' + $d.ToString('HH:mm') }
    return $d.ToString('d MMM yyyy, HH:mm', $Script:Inv)
}
function Format-Val($V) { if ($null -eq $V) { return '(not set)' }; if ([string]$V -eq '') { return '(empty)' }; return [string]$V }
$Script:UndoAction = {
    param($Entry)
    if (Undo-ChangeEntry $Entry) {
        Refresh-AllViews
        $statusLabel.Text = 'Undone: ' + $Entry.Label
    } else { Refresh-History }
}
function Refresh-History {
    $histList.SuspendLayout()
    Clear-Flow $histList
    $cards = @()
    $entries = @($Script:ChangeLog.ToArray()); [array]::Reverse($entries)
    if ($entries.Count -eq 0) {
        $l = New-Label "Nothing here yet.`r`n`r`nWhenever LazerTune changes something - a quick fix, a preset, a setting or a restore - it shows up here, and you can undo it with one click." $fontMain $Theme.Sub
        $l.Margin = New-Pad 4 8 4 4; $l.MaximumSize = New-Object System.Drawing.Size(700, 0)
        Use-Scale $l; $histList.Controls.Add($l)
    }
    foreach ($e in ($entries | Select-Object -First 60)) {
        $lines = New-Object System.Collections.Generic.List[string]
        $lines.Add((Format-When $e.Time))
        if ($e.RealmOld) { $lines.Add("Map database: now using $($e.RealmNew) (the previous one was kept as $(Split-Path -Leaf $e.RealmOld))") }
        $its = @($e.Items)
        $shown = 0
        foreach ($it in $its) {
            if ($shown -ge 6) { break }
            if ($it.Kind -eq 'reg') { $lines.Add('Windows graphics settings for osu!lazer') }
            else { $lines.Add(("{0}:  {1}  {2}  {3}" -f $it.Key, (Format-Val $it.Old), [char]0x2192, (Format-Val $it.New))) }
            $shown++
        }
        if ($its.Count -gt $shown) { $lines.Add("...and $($its.Count - $shown) more") }
        if ($e.UndoneBy) {
            $status = 'undone'; $lines.Add('Undone')
            $btn = @{ Text = 'Undone'; Disabled = $true }
        } else {
            $status = 'hist'
            $btn = @{ Text = 'Undo'; Action = $Script:UndoAction; Arg = $e }
        }
        $ic = New-InfoCard $status $e.Label ($lines -join "`r`n") @($btn)
        Use-Scale $ic.Card
        $histList.Controls.Add($ic.Card); $cards += $ic
    }
    $Script:HistCards = $cards
    $histList.ResumeLayout()
    Layout-History
}
function Layout-History { Layout-InfoCards $histList $Script:HistCards }
$histList.Add_Resize({ Layout-History })

# ---------------------------------------------------------------------------
# All settings page
# ---------------------------------------------------------------------------
$setTop = New-Object System.Windows.Forms.FlowLayoutPanel
$setTop.Dock = 'Top'; $setTop.AutoSize = $true; $setTop.Padding = New-Pad 18 0 18 10
$lblSearch = New-Label 'Search' $fontMain $Theme.Sub; $lblSearch.Margin = New-Pad 3 7 6 3
$txtSearch = New-TextBox 240; $txtSearch.Margin = New-Pad 3 4 12 3
$cmbCat = New-Object System.Windows.Forms.ComboBox
$cmbCat.DropDownStyle = 'DropDownList'; $cmbCat.Width = 220; $cmbCat.FlatStyle = 'Flat'
$cmbCat.BackColor = $Theme.Input; $cmbCat.ForeColor = $Theme.Text; $cmbCat.Margin = New-Pad 3 4 12 3
[void]$cmbCat.Items.Add('All sections')
foreach ($c in @($Script:Schema | ForEach-Object { $_.Cat } | Sort-Object -Unique)) { [void]$cmbCat.Items.Add($c) }
[void]$cmbCat.Items.Add('Other (not in list)')
$cmbCat.SelectedIndex = 0
$chkChanged = New-Check 'Only show what''s different from default'; $chkChanged.Margin = New-Pad 6 7 3 3
$setTop.Controls.AddRange(@($lblSearch, $txtSearch, $cmbCat, $chkChanged))

$gridHost = New-Object System.Windows.Forms.Panel
$gridHost.Dock = 'Fill'; $gridHost.Padding = New-Pad 22 0 22 0
$grid = New-Object System.Windows.Forms.DataGridView
$grid.Dock = 'Fill'; $grid.AllowUserToAddRows = $false; $grid.AllowUserToDeleteRows = $false; $grid.AllowUserToResizeRows = $false
$grid.RowHeadersVisible = $false; $grid.SelectionMode = 'FullRowSelect'; $grid.MultiSelect = $true
$grid.EditMode = 'EditOnEnter'; $grid.AutoSizeColumnsMode = 'Fill'
$grid.BackgroundColor = $Theme.Bg; $grid.BorderStyle = 'None'; $grid.GridColor = $Theme.Bg
$grid.CellBorderStyle = 'SingleHorizontal'; $grid.EnableHeadersVisualStyles = $false
$grid.ColumnHeadersBorderStyle = 'None'; $grid.ColumnHeadersHeightSizeMode = 'DisableResizing'; $grid.ColumnHeadersHeight = 36
$grid.ColumnHeadersDefaultCellStyle.BackColor = $Theme.Side; $grid.ColumnHeadersDefaultCellStyle.ForeColor = $Theme.Sub
$grid.ColumnHeadersDefaultCellStyle.SelectionBackColor = $Theme.Side; $grid.ColumnHeadersDefaultCellStyle.Font = $fontBtn
$grid.ColumnHeadersDefaultCellStyle.Padding = New-Pad 6 0 0 0
$grid.DefaultCellStyle.BackColor = $Theme.Card; $grid.DefaultCellStyle.ForeColor = $Theme.Text
$grid.DefaultCellStyle.SelectionBackColor = $Theme.SelRow; $grid.DefaultCellStyle.SelectionForeColor = $Theme.Text
$grid.DefaultCellStyle.Padding = New-Pad 6 0 0 0
$grid.RowTemplate.Height = 32
Set-DarkScroll $grid
foreach ($c in @(@('Cat', 'Section', 14), @('Key', 'Setting', 22), @('Value', 'Your value', 16), @('Default', 'Default', 11), @('File', 'File', 7), @('Desc', 'What it does', 44), @('Orig', 'Orig', 1))) {
    $i = $grid.Columns.Add($c[0], $c[1])
    $grid.Columns[$i].FillWeight = $c[2]
    $grid.Columns[$i].ReadOnly = ($c[0] -ne 'Value')
    $grid.Columns[$i].SortMode = 'NotSortable'
}
$grid.Columns['Orig'].Visible = $false
$grid.Columns['File'].Visible = $false
$grid.Columns['Desc'].DefaultCellStyle.ForeColor = $Theme.Sub
$grid.Columns['Value'].DefaultCellStyle.Font = $fontBtn
$grid.Add_DataError({ $_.ThrowException = $false })
$grid.Add_EditingControlShowing({ $_.Control.BackColor = $Theme.Input; $_.Control.ForeColor = $Theme.Text })
$grid.Add_CurrentCellDirtyStateChanged({ if ($grid.IsCurrentCellDirty) { [void]$grid.CommitEdit('CurrentCellChange') } })
$gridHost.Controls.Add($grid)
$Script:Filling = $false
$grid.Add_CellValueChanged({
    if ($Script:Filling -or $_.RowIndex -lt 0) { return }
    Paint-Row $grid.Rows[$_.RowIndex]
})
function Update-GridScale {
    $grid.ColumnHeadersHeight = Px 36
    $grid.RowTemplate.Height = Px 32
    foreach ($r in $grid.Rows) { $r.Height = Px 32 }
    $grid.ColumnHeadersDefaultCellStyle.Font = Get-ScaledFont $fontBtn
    $grid.Columns['Value'].DefaultCellStyle.Font = Get-ScaledFont $fontBtn
}

function Paint-Row($Row) {
    $v = [string]$Row.Cells['Value'].Value
    $st = $Row.DefaultCellStyle
    if (-not (Test-Same $v $Row.Cells['Orig'].Value)) { $st.BackColor = $Theme.Edited; $st.SelectionBackColor = $Theme.EditedHi }
    elseif ([string]$Row.Cells['Default'].Value -ne '' -and -not (Test-Same $v $Row.Cells['Default'].Value)) { $st.BackColor = $Theme.NonDef; $st.SelectionBackColor = $Theme.NonDefHi }
    else { $st.BackColor = $Theme.Card; $st.SelectionBackColor = $Theme.SelRow }
}

function Add-GridRow($Ini, $Cat, $Key, $Type, $Default, $Options, $Desc, $Value) {
    $idx = $grid.Rows.Add()
    $row = $grid.Rows[$idx]
    $row.Height = Px 32
    if ($Type -eq 'bool') {
        $Options = @('True', 'False')
        if ($Value -eq 'true') { $Value = 'True' } elseif ($Value -eq 'false') { $Value = 'False' }
    }
    if (($Type -eq 'enum' -or $Type -eq 'bool') -and $Options.Count -gt 0) {
        $cc = New-Object System.Windows.Forms.DataGridViewComboBoxCell
        $cc.FlatStyle = 'Flat'; $cc.DisplayStyleForCurrentCellOnly = $true
        foreach ($o in $Options) { [void]$cc.Items.Add([string]$o) }
        if ($Value -and -not ($Options -contains $Value)) { [void]$cc.Items.Add([string]$Value) }
        $row.Cells['Value'] = $cc
    }
    $row.Cells['Cat'].Value = $Cat
    $row.Cells['Key'].Value = $Key
    $row.Cells['Value'].Value = [string]$Value
    $row.Cells['Default'].Value = [string]$Default
    $row.Cells['File'].Value = "$Ini.ini"
    $row.Cells['Desc'].Value = $Desc
    $row.Cells['Orig'].Value = [string]$Value
    $row.Tag = [pscustomobject]@{ Ini = $Ini; Key = $Key; Type = $Type; Min = $null; Max = $null }
    Paint-Row $row
    return $row
}

function Fill-Grid {
    $Script:Filling = $true
    $grid.SuspendLayout()
    $grid.Rows.Clear()
    $known = @{}
    foreach ($s in $Script:Schema) {
        $known["$($s.Ini):$($s.Key)"] = $true
        $row = Add-GridRow $s.Ini $s.Cat $s.Key $s.Type $s.Default $s.Options $s.Desc (Get-Current $s.Ini $s.Key)
        $row.Tag.Min = $s.Min; $row.Tag.Max = $s.Max
    }
    # login data and internal bookkeeping keys: never shown or edited
    $hidden = @('Token', 'Username', 'Version', 'Skin', 'Ruleset', 'LastProcessedMetadataId', 'WasSupporter',
        'LastOnlineTagsPopulation', 'SongSelectCollectionFilter', 'ShowMobileDisclaimer', 'WindowedPositionX',
        'WindowedPositionY', 'LastDisplayDevice', 'IgnoredInputHandlers', 'AudioDevice')
    foreach ($ini in @('framework', 'game')) {
        $d = $Script:IniData[$ini]
        if (-not $d) { continue }
        foreach ($k in @($d.Keys)) {
            if ($known.ContainsKey("${ini}:$k") -or $hidden -contains $k) { continue }
            [void](Add-GridRow $ini 'Other (not in list)' $k 'string' '' @() 'A setting LazerTune doesn''t know yet (newer or older lazer version).' $d[$k])
        }
    }
    $grid.ResumeLayout()
    $Script:Filling = $false
    Filter-Grid
}

function Filter-Grid {
    $q = $txtSearch.Text.Trim()
    $cat = [string]$cmbCat.SelectedItem
    $grid.CurrentCell = $null
    foreach ($row in $grid.Rows) {
        $vis = $true
        if ($q) {
            $hay = "$($row.Cells['Key'].Value) $($row.Cells['Desc'].Value) $($row.Cells['Cat'].Value)"
            $vis = $hay -like "*$q*"
        }
        if ($vis -and $cat -and $cat -ne 'All sections') { $vis = ([string]$row.Cells['Cat'].Value -eq $cat) }
        if ($vis -and $chkChanged.Checked) { $vis = ([string]$row.Cells['Default'].Value -ne '' -and -not (Test-Same $row.Cells['Value'].Value $row.Cells['Default'].Value)) }
        $row.Visible = $vis
    }
}
$txtSearch.Add_TextChanged({ Filter-Grid })
$cmbCat.Add_SelectedIndexChanged({ Filter-Grid })
$chkChanged.Add_CheckedChanged({ Filter-Grid })

$setButtons = New-Flow
$btnSetSave = New-Button 'Save changes' 150 -Primary
$btnSetReset = New-Button 'Reset selected to default' 210
$btnSetReload = New-Button 'Undo unsaved edits' 170
$setHint = New-Label 'Yellow = changed but not saved yet      Purple = different from lazer''s default' $fontMain $Theme.Sub
$setHint.Margin = New-Pad 12 13 3 3
$setButtons.Controls.AddRange(@($btnSetSave, $btnSetReset, $btnSetReload, $setHint))
$tabSet.Controls.Add($gridHost); $tabSet.Controls.Add($setTop); $tabSet.Controls.Add($setButtons)
Complete-Page $tabSet $gridHost

$btnSetReload.Add_Click({ Reload-Ini; Fill-Grid; $statusLabel.Text = 'Unsaved edits undone - showing your saved settings.' })
$btnSetReset.Add_Click({
    [void]$grid.EndEdit()
    foreach ($row in @($grid.SelectedRows)) { if ([string]$row.Cells['Default'].Value -ne '' -or $row.Tag.Type -ne 'string') { $row.Cells['Value'].Value = [string]$row.Cells['Default'].Value } }
    $statusLabel.Text = 'Selected rows set back to default. Press Save to keep it.'
})
$btnSetSave.Add_Click({
    [void]$grid.EndEdit()
    $changes = @{}
    $errors = @()
    foreach ($row in $grid.Rows) {
        $v = [string]$row.Cells['Value'].Value
        if (Test-Same $v $row.Cells['Orig'].Value) { continue }
        $t = $row.Tag
        if ($t.Type -eq 'number') {
            $d = 0.0
            if (-not [double]::TryParse($v.Replace(',', '.'), [System.Globalization.NumberStyles]::Float, $Script:Inv, [ref]$d)) { $errors += "$($t.Key): '$v' isn't a number"; continue }
            $mn = 0.0; $mx = 0.0
            if ($t.Min -and [double]::TryParse($t.Min, [System.Globalization.NumberStyles]::Float, $Script:Inv, [ref]$mn) -and $d -lt $mn) { $d = $mn }
            if ($t.Max -and [double]::TryParse($t.Max, [System.Globalization.NumberStyles]::Float, $Script:Inv, [ref]$mx) -and $d -gt $mx) { $d = $mx }
            $v = $d.ToString($Script:Inv)
        }
        $changes["$($t.Ini):$($t.Key)"] = $v
    }
    if ($errors.Count -gt 0) { Show-Msg ("Please fix these first:`n`n" + ($errors -join "`n")) 'Warning'; return }
    if ($changes.Count -eq 0) { $statusLabel.Text = 'You haven''t changed anything yet.'; return }
    $names = @($changes.Keys | ForEach-Object { $_.Split(':', 2)[1] } | Sort-Object)
    $label = 'All settings - ' + (($names | Select-Object -First 4) -join ', ') + $(if ($names.Count -gt 4) { " and $($names.Count - 4) more" } else { '' })
    if (Apply-IniChanges $changes $label) {
        Refresh-AllViews
        $statusLabel.Text = "Saved $($changes.Count) setting(s). You can undo this in History."
    }
})

# ---------------------------------------------------------------------------
# Presets page
# ---------------------------------------------------------------------------
$profHost = New-Object System.Windows.Forms.Panel
$profHost.Dock = 'Fill'; $profHost.Padding = New-Pad 22 0 22 0
$profListHost = New-Object System.Windows.Forms.Panel
$profListHost.Dock = 'Left'; $profListHost.Width = 320
$profGap = New-Object System.Windows.Forms.Panel
$profGap.Dock = 'Left'; $profGap.Width = 14

$lstProf = New-Object System.Windows.Forms.ListBox
$lstProf.Dock = 'Fill'; $lstProf.IntegralHeight = $false; $lstProf.BorderStyle = 'None'
$lstProf.BackColor = $Theme.Card; $lstProf.ForeColor = $Theme.Text; $lstProf.Font = $fontBold
$lstProf.DrawMode = 'OwnerDrawFixed'; $lstProf.ItemHeight = 40
Set-DarkScroll $lstProf
function Get-PresetDisplayName([string]$Name) {
    if ($Name.StartsWith('[Built-in] ')) { return $Name.Substring(11) } else { return $Name }
}
$lstProf.Add_DrawItem({
    if ($_.Index -lt 0) { return }
    $g = $_.Graphics; $r = $_.Bounds
    $sel = ($_.State -band [System.Windows.Forms.DrawItemState]::Selected) -ne 0
    $br = New-Object System.Drawing.SolidBrush($(if ($sel) { $Theme.Pending } else { $Theme.Card }))
    $g.FillRectangle($br, $r); $br.Dispose()
    if ($sel) { $pb = New-Object System.Drawing.SolidBrush($Theme.Pink); $g.FillRectangle($pb, $r.X, $r.Y, (Px 4), $r.Height); $pb.Dispose() }
    $name = [string]$lstProf.Items[$_.Index]
    $tr = New-Object System.Drawing.Rectangle(($r.X + (Px 16)), $r.Y, ($r.Width - (Px 90)), $r.Height)
    $flags = [System.Windows.Forms.TextFormatFlags]'VerticalCenter, Left, EndEllipsis, NoPrefix'
    [System.Windows.Forms.TextRenderer]::DrawText($g, (Get-PresetDisplayName $name), $lstProf.Font, $tr, $(if ($sel) { $White } else { $Theme.Text }), $flags)
    $tag = $(if ($name.StartsWith('[Built-in]')) { 'built-in' } else { 'yours' })
    $tr2 = New-Object System.Drawing.Rectangle(($r.Right - (Px 80)), $r.Y, (Px 70), $r.Height)
    [System.Windows.Forms.TextRenderer]::DrawText($g, $tag, (Get-ScaledFont $fontMain), $tr2, $Theme.Sub, [System.Windows.Forms.TextFormatFlags]'VerticalCenter, Right')
})

$profPreviewHost = New-Object System.Windows.Forms.Panel
$profPreviewHost.Dock = 'Fill'; $profPreviewHost.BackColor = $Theme.Card; $profPreviewHost.Padding = New-Pad 14 12 6 12
$txtProf = New-Object System.Windows.Forms.TextBox
$txtProf.Dock = 'Fill'; $txtProf.Multiline = $true; $txtProf.ReadOnly = $true; $txtProf.ScrollBars = 'Both'; $txtProf.WordWrap = $false
$txtProf.BorderStyle = 'None'; $txtProf.BackColor = $Theme.Card; $txtProf.ForeColor = $Theme.Text
$txtProf.Font = $fontMono
Set-DarkScroll $txtProf
$profPreviewHost.Controls.Add($txtProf)
$profListHost.Controls.Add($lstProf)
# fill first, then the left-docked list and gap
$profHost.Controls.Add($profPreviewHost); $profHost.Controls.Add($profGap); $profHost.Controls.Add($profListHost)

$profButtons = New-Flow
$btnProfApply  = New-Button 'Use this preset' 160 -Primary
$btnProfSave   = New-Button 'Save my settings as a preset...' 240
$btnProfDelete = New-Button 'Delete' 90
$btnProfExport = New-Button 'Share (export)...' 150
$btnProfImport = New-Button 'Add from file...' 140
$profButtons.Controls.AddRange(@($btnProfApply, $btnProfSave, $btnProfDelete, $btnProfExport, $btnProfImport))
$tabProf.Controls.Add($profHost); $tabProf.Controls.Add($profButtons)
Complete-Page $tabProf $profHost

$Script:AllProfiles = [ordered]@{}
function Refresh-Profiles {
    $keep = [string]$lstProf.SelectedItem
    $Script:AllProfiles = [ordered]@{}
    $b = Get-BuiltinPresets
    foreach ($k in @($b.Keys)) { $Script:AllProfiles[$k] = $b[$k] }
    $s = Get-SavedProfiles
    foreach ($k in @($s.Keys)) { $Script:AllProfiles[$k] = $s[$k] }
    $lstProf.Items.Clear()
    foreach ($k in @($Script:AllProfiles.Keys)) { [void]$lstProf.Items.Add($k) }
    if ($keep -and $lstProf.Items.Contains($keep)) { $lstProf.SelectedItem = $keep }
    elseif ($lstProf.Items.Count -gt 0) { $lstProf.SelectedIndex = 0 }
}
$lstProf.Add_SelectedIndexChanged({
    $lstProf.Invalidate()
    $name = [string]$lstProf.SelectedItem
    if (-not $name) { $txtProf.Text = ''; return }
    $h = $Script:AllProfiles[$name]
    $diff = 0
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($k in @($h.Keys)) {
        $p = $k.Split(':', 2)
        $cur = Get-Current $p[0] $p[1]
        $mark = ' '
        if (-not (Test-Same $cur $h[$k])) { $mark = '*'; $diff++ }
        $lines.Add(('{0} {1,-34} {2,-14} {3}' -f $mark, $p[1], $h[$k], $cur))
    }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine((Get-PresetDisplayName $name))
    [void]$sb.AppendLine('')
    if ($diff -eq 0) { [void]$sb.AppendLine('Your settings already match this preset - nothing would change.') }
    else { [void]$sb.AppendLine("Using it would change $diff of your settings (marked with *).") }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine(('{0} {1,-34} {2,-14} {3}' -f ' ', 'Setting', 'Preset', 'Yours now'))
    [void]$sb.AppendLine(('-' * 64))
    foreach ($l in $lines) { [void]$sb.AppendLine($l) }
    $txtProf.Text = $sb.ToString()
})
$btnProfApply.Add_Click({
    $name = [string]$lstProf.SelectedItem
    if (-not $name) { return }
    $h = $Script:AllProfiles[$name]
    $changes = @{}
    foreach ($k in @($h.Keys)) { $p = $k.Split(':', 2); if (-not (Test-Same (Get-Current $p[0] $p[1]) $h[$k])) { $changes[$k] = $h[$k] } }
    if ($changes.Count -eq 0) { Show-Msg 'Your settings already match this preset.'; return }
    $dn = Get-PresetDisplayName $name
    if (-not (Ask-YesNo "Use '$dn'?`n`n$($changes.Count) setting(s) will change. You can undo it any time in History.")) { return }
    if (Apply-IniChanges $changes "Used the preset '$dn'") {
        Refresh-AllViews
        $statusLabel.Text = "Used '$dn' ($($changes.Count) changes). You can undo this in History."
    }
})
$btnProfSave.Add_Click({
    $n = [Microsoft.VisualBasic.Interaction]::InputBox('Give this preset a name (for example: Tournament, Chill, Stream):', $Script:AppName, 'My preset')
    if (-not $n) { return }
    $safe = ($n -replace '[\\/:*?"<>|]', '_').Trim()
    if (-not $safe) { return }
    Save-ProfileFile (Join-Path $Script:ProfileDir "$safe.json") $safe (Get-CurrentAsProfile)
    Refresh-Profiles
    $lstProf.SelectedItem = $safe
    $statusLabel.Text = "Saved your settings as '$safe'."
})
$btnProfDelete.Add_Click({
    $name = [string]$lstProf.SelectedItem
    if (-not $name -or $name.StartsWith('[Built-in]')) { Show-Msg 'Built-in presets can''t be deleted - only ones you saved yourself.'; return }
    if (Ask-YesNo "Delete your preset '$name'?`n`n(This only deletes the preset, not your settings.)") { Remove-Item -LiteralPath (Join-Path $Script:ProfileDir "$name.json") -Force; Refresh-Profiles }
})
$btnProfExport.Add_Click({
    $name = [string]$lstProf.SelectedItem
    if (-not $name) { return }
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Filter = 'LazerTune preset (*.json)|*.json'
    $dlg.FileName = ((Get-PresetDisplayName $name) -replace '[\\/:*?"<>|]', '_') + '.json'
    if ($dlg.ShowDialog() -eq 'OK') { Save-ProfileFile $dlg.FileName $name $Script:AllProfiles[$name]; $statusLabel.Text = "Saved a copy to $($dlg.FileName) - send it to a friend!" }
})
$btnProfImport.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Filter = 'LazerTune preset (*.json)|*.json'
    if ($dlg.ShowDialog() -ne 'OK') { return }
    try {
        $j = Get-Content -LiteralPath $dlg.FileName -Raw | ConvertFrom-Json
        if (-not $j.Settings) { throw 'it has no settings in it' }
        $name = [System.IO.Path]::GetFileNameWithoutExtension($dlg.FileName)
        Copy-Item -LiteralPath $dlg.FileName -Destination (Join-Path $Script:ProfileDir "$name.json") -Force
        Refresh-Profiles
        $lstProf.SelectedItem = $name
        $statusLabel.Text = "Added preset '$name'. Check what it changes, then press Use this preset."
    } catch { Show-Msg "That file isn't a LazerTune preset ($($_.Exception.Message))." 'Error' }
})

# ---------------------------------------------------------------------------
# Import & backup page
# ---------------------------------------------------------------------------
$toolsFlow = New-ScrollList
$tabTool.Controls.Add($toolsFlow)
Complete-Page $tabTool $toolsFlow

$Script:ToolCards = New-Object System.Collections.Generic.List[object]
function New-Group([string]$Title, [string]$Info) {
    $card = New-Object System.Windows.Forms.Panel
    $card.BackColor = $Theme.Card; $card.AutoSize = $true; $card.AutoSizeMode = 'GrowAndShrink'; $card.Font = $fontMain
    $card.Padding = New-Pad 0 0 18 16; $card.Margin = New-Pad 0 0 0 12
    $inner = New-Object System.Windows.Forms.FlowLayoutPanel
    $inner.Location = New-Object System.Drawing.Point(18, 14); $inner.AutoSize = $true; $inner.AutoSizeMode = 'GrowAndShrink'
    $t = New-Label $Title $fontBold; $t.Margin = New-Pad 3 0 3 4
    $inner.Controls.Add($t); $inner.SetFlowBreak($t, $true)
    $l = $null
    if ($Info) {
        $l = New-Label $Info $fontMain $Theme.Sub; $l.Margin = New-Pad 3 0 3 8
        $inner.Controls.Add($l); $inner.SetFlowBreak($l, $true)
    }
    $card.Controls.Add($inner)
    $toolsFlow.Controls.Add($card)
    $Script:ToolCards.Add([pscustomobject]@{ Card = $card; Inner = $inner; Info = $l })
    return $inner
}
function Layout-Tools {
    $w = Get-ListWidth $toolsFlow
    if ($w -lt (Px 360)) { return }
    $toolsFlow.SuspendLayout()
    foreach ($c in $Script:ToolCards) {
        $c.Card.MinimumSize = New-Object System.Drawing.Size($w, 0); $c.Card.MaximumSize = New-Object System.Drawing.Size($w, 0)
        $c.Inner.MaximumSize = New-Object System.Drawing.Size(($w - (Px 36)), 0)
        if ($c.Info) { $c.Info.MaximumSize = New-Object System.Drawing.Size(($w - (Px 48)), 0) }
    }
    $toolsFlow.ResumeLayout()
}
$toolsFlow.Add_Resize({ Layout-Tools })

# Import
$gImp = New-Group 'Add maps, skins and replays' ("Pick a folder and LazerTune sends every map (.osz), skin (.osk), replay (.osr) and collection (.olz) inside it to osu!lazer - subfolders too. " +
    "It even handles unzipped map and skin folders, like an old stable Songs folder.`r`n" +
    "Moving everything over from stable? osu!lazer's own Settings > Maintenance > ""Import from stable"" is quicker for that.")
$chkPack = New-Check 'Also add unzipped folders'; $chkPack.Checked = $true; $chkPack.Margin = New-Pad 10 11 8 4
$chkKeep = New-Check 'Keep my original files (osu!lazer normally deletes them)'; $chkKeep.Checked = [bool]$Script:Cfg.KeepOriginals; $chkKeep.Margin = New-Pad 4 11 8 4
$btnImpFolder = New-Button 'Add a folder...' 150 -Primary
$btnImpFiles  = New-Button 'Add files...' 130
$btnImpCancel = New-Button 'Stop' 90; $btnImpCancel.Enabled = $false
$gImp.Controls.AddRange(@($btnImpFolder, $btnImpFiles, $btnImpCancel, $chkPack, $chkKeep))
$chkKeep.Add_CheckedChanged({ $Script:Cfg.KeepOriginals = $chkKeep.Checked; Save-Cfg })

function Run-Import($Items) {
    if ($Items.Count -eq 0) { Show-Msg 'No maps, skins or replays were found there.'; return }
    if (-not (Ask-YesNo "Found $($Items.Count) thing(s) to add to osu!lazer.`n`nAdd them now? (osu!lazer will open if it isn't running.)")) { return }
    $Script:CancelImport = $false
    $btnImpCancel.Enabled = $true; $btnImpFolder.Enabled = $false; $btnImpFiles.Enabled = $false
    try {
        if (Test-Path -LiteralPath $Script:TempDir) { Get-ChildItem -LiteralPath $Script:TempDir -File | Remove-Item -Force -ErrorAction SilentlyContinue }
        $ready = Prepare-Imports $Items $chkKeep.Checked $statusLabel
        $sent = Send-ToLazer $ready $statusLabel
        if ($Script:CancelImport) { $statusLabel.Text = "Stopped after $sent item(s)." }
        else { $statusLabel.Text = "Sent $sent item(s) to osu!lazer. It finishes adding them in the background - watch its notifications." }
    } finally {
        $btnImpCancel.Enabled = $false; $btnImpFolder.Enabled = $true; $btnImpFiles.Enabled = $true
    }
}
$btnImpCancel.Add_Click({ $Script:CancelImport = $true })
$btnImpFolder.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Choose a folder with maps, skins or replays (subfolders are included)'
    if ($dlg.ShowDialog() -ne 'OK') { return }
    $statusLabel.Text = 'Looking through the folder...'; [System.Windows.Forms.Application]::DoEvents()
    $items = New-Object System.Collections.Generic.List[object]
    Collect-Importables $dlg.SelectedPath $chkPack.Checked $items
    Run-Import $items
})
$btnImpFiles.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Multiselect = $true
    $dlg.Filter = 'osu! files (*.osz;*.osk;*.osr;*.olz)|*.osz;*.osk;*.osr;*.olz'
    if ($dlg.ShowDialog() -ne 'OK') { return }
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($f in $dlg.FileNames) { $items.Add(@{ Path = $f; Pack = $null }) }
    Run-Import $items
})

# Watch folder
$gWatch = New-Group 'Auto-add downloads' 'While LazerTune is open, any map, skin or replay that lands in this folder (like your Downloads) is added to osu!lazer by itself - just like stable used to do.'
$txtWatch = New-TextBox 480; $txtWatch.Text = $Script:Cfg.WatchFolder; $txtWatch.Margin = New-Pad 4 9 4 4
$btnWatchBrowse = New-Button 'Change...' 100
$chkWatch = New-Check 'Turn on auto-add'; $chkWatch.Margin = New-Pad 10 11 4 4
$gWatch.Controls.AddRange(@($txtWatch, $btnWatchBrowse, $chkWatch))

$Script:Watcher = $null
$Script:WatchQueue = New-Object System.Collections.Generic.List[string]
$watchTimer = New-Object System.Windows.Forms.Timer
$watchTimer.Interval = 2000
$btnWatchBrowse.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.SelectedPath = $txtWatch.Text
    if ($dlg.ShowDialog() -eq 'OK') { $txtWatch.Text = $dlg.SelectedPath; $Script:Cfg.WatchFolder = $dlg.SelectedPath; Save-Cfg }
})
function Queue-WatchFile([string]$Path) {
    if ($Script:ImportExt -contains ([System.IO.Path]::GetExtension($Path)).ToLowerInvariant()) {
        if (-not $Script:WatchQueue.Contains($Path)) { $Script:WatchQueue.Add($Path) }
    }
}
$chkWatch.Add_CheckedChanged({
    if ($Script:Watcher) { $Script:Watcher.EnableRaisingEvents = $false; $Script:Watcher.Dispose(); $Script:Watcher = $null }
    $watchTimer.Stop()
    if ($chkWatch.Checked) {
        if (-not (Test-Path -LiteralPath $txtWatch.Text)) { Show-Msg 'That folder doesn''t exist.' 'Warning'; $chkWatch.Checked = $false; return }
        $Script:Cfg.WatchFolder = $txtWatch.Text; Save-Cfg
        $w = New-Object System.IO.FileSystemWatcher
        $w.Path = $txtWatch.Text; $w.IncludeSubdirectories = $false
        $w.NotifyFilter = [System.IO.NotifyFilters]'FileName, LastWrite'
        $w.SynchronizingObject = $form
        $w.Add_Created({ Queue-WatchFile $_.FullPath })
        $w.Add_Renamed({ Queue-WatchFile $_.FullPath })
        $w.EnableRaisingEvents = $true
        $Script:Watcher = $w
        $watchTimer.Start()
        $statusLabel.Text = "Auto-add is on - watching $($txtWatch.Text)"
    } else { $statusLabel.Text = 'Auto-add is off.' }
})
$watchTimer.Add_Tick({
    if ($Script:WatchQueue.Count -eq 0) { return }
    $watchTimer.Stop()
    try {
        $todo = @()
        foreach ($p in @($Script:WatchQueue)) {
            if (-not (Test-Path -LiteralPath $p)) { [void]$Script:WatchQueue.Remove($p); continue }
            try { $fs = [System.IO.File]::Open($p, 'Open', 'Read', 'None'); $fs.Close(); $todo += $p; [void]$Script:WatchQueue.Remove($p) } catch { } # still downloading
        }
        if ($todo.Count -gt 0) {
            $items = New-Object System.Collections.Generic.List[object]
            foreach ($p in $todo) { $items.Add(@{ Path = $p; Pack = $null }) }
            $ready = Prepare-Imports $items $chkKeep.Checked $statusLabel
            $n = Send-ToLazer $ready $statusLabel
            $statusLabel.Text = "Auto-added $n new file(s) to osu!lazer."
        }
    } finally { if ($chkWatch.Checked) { $watchTimer.Start() } }
})

# Lost maps
$gLost = New-Group 'Maps or scores disappeared?' 'If osu!lazer crashed and your maps or scores are gone, they''re usually still on your PC: osu!lazer keeps the actual files separately, and sometimes keeps an older copy of its map database. LazerTune can look for those copies and switch back to one safely - it makes a full backup first and never deletes anything.'
$btnLost = New-Button 'Find lost maps...' 170 -Primary
$gLost.Controls.Add($btnLost)
$btnLost.Add_Click({ Show-RecoveryDialog })

function Show-RecoveryDialog {
    $files = @(Get-RealmCandidates)
    $others = @($files | Where-Object { $_.Name -ne 'client.realm' })
    if ($others.Count -eq 0) {
        Show-Msg ("LazerTune only found the map database osu!lazer is using right now, so there's no older copy to switch to.`n`n" +
            "If you made a LazerTune full backup before your maps disappeared, use ""Restore a backup"" instead.`n`n" +
            "Good to know: your actual map files live separately in the ""files"" folder, so they're usually still there.")
        return
    }
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = 'Find lost maps'; $dlg.Size = New-Object System.Drawing.Size(780, 470); $dlg.StartPosition = 'CenterParent'
    $dlg.BackColor = $Theme.Bg; $dlg.ForeColor = $Theme.Text; $dlg.Font = $fontMain; $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false; $dlg.ShowInTaskbar = $false
    try { $dlg.Icon = $form.Icon } catch { }
    $dlg.Add_HandleCreated({ if ($Script:HasNative) { try { $v = 1; [void][LazerTuneNative]::DwmSetWindowAttribute($this.Handle, 20, [ref]$v, 4) } catch { } } })
    $lbl = New-Label ("osu!lazer keeps your map list, scores and collections in a database file. LazerTune found these copies. " +
        "Pick the one to switch back to - usually a big one from before your maps disappeared.") $fontMain $Theme.Sub
    $lbl.Location = New-Object System.Drawing.Point(18, 14); $lbl.MaximumSize = New-Object System.Drawing.Size(730, 0)
    $lv = New-Object System.Windows.Forms.ListView
    $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.MultiSelect = $false; $lv.HideSelection = $false
    $lv.BackColor = $Theme.Card; $lv.ForeColor = $Theme.Text; $lv.BorderStyle = 'None'
    $lv.Location = New-Object System.Drawing.Point(18, 64); $lv.Size = New-Object System.Drawing.Size(728, 290)
    foreach ($col in @(@('File', 270), @('Size', 90), @('Last changed', 150), @('What it is', 200))) { [void]$lv.Columns.Add($col[0], $col[1]) }
    foreach ($f in $files) {
        $note = 'Older copy'
        if ($f.Name -eq 'client.realm') { $note = 'In use right now' }
        elseif ($f.Name -match 'corrupt') { $note = 'Saved after a crash' }
        elseif ($f.Name -match '_replaced') { $note = 'Set aside by LazerTune' }
        $it = New-Object System.Windows.Forms.ListViewItem($f.Name)
        [void]$it.SubItems.Add((Format-Size $f.Length)); [void]$it.SubItems.Add($f.LastWriteTime.ToString('d MMM yyyy, HH:mm', $Script:Inv)); [void]$it.SubItems.Add($note)
        $it.Tag = $f.FullName
        [void]$lv.Items.Add($it)
    }
    Set-DarkScroll $lv
    $ok = New-Button 'Switch to this one' 190 -Primary; $ok.Location = New-Object System.Drawing.Point(18, 370)
    $cancel = New-Button 'Cancel' 110; $cancel.Location = New-Object System.Drawing.Point(216, 370)
    $cancel.DialogResult = 'Cancel'
    $dlg.Controls.AddRange(@($lbl, $lv, $ok, $cancel)); $dlg.CancelButton = $cancel
    $Script:RecDlg = $dlg; $Script:RecList = $lv
    $ok.Add_Click({
        $sel = @($Script:RecList.SelectedItems)
        if ($sel.Count -eq 0) { Show-Msg 'Pick one of the files in the list first.'; return }
        $path = [string]$sel[0].Tag; $nm = Split-Path -Leaf $path
        if ($nm -eq 'client.realm') { Show-Msg 'That''s the one osu!lazer is already using - pick an older copy.'; return }
        if (Ask-YesNo "Switch osu!lazer's map database to '$nm'?`n`nLazerTune makes a full backup first and keeps your current database as a separate file - nothing gets deleted. You can undo this in History.") {
            if (Switch-Realm $path "Switched the map database to $nm") { $Script:RecDlg.DialogResult = 'OK'; $Script:RecDlg.Close() }
        }
    })
    if ([math]::Abs($Script:Scale - 1) -gt 0.01) {
        $dlg.Scale((New-Object System.Drawing.SizeF([single]$Script:Scale, [single]$Script:Scale)))
        foreach ($i in 0..3) { $lv.Columns[$i].Width = Px (@(270, 90, 150, 200)[$i]) }
    }
    Update-FontsIn $dlg
    $res = $dlg.ShowDialog($form)
    if ($res -eq 'OK') {
        Refresh-AllViews
        Show-Msg "Done! Start osu!lazer and check your maps.`n`nNot right? Go to History and press Undo."
    }
    $dlg.Dispose()
}

# Backup
$gBak = New-Group 'Backups' 'LazerTune already backs up your settings before every change. Before anything big, make a full backup too: it also saves your map list, scores and collections, which protects you if a crash ever "loses" your maps. (Close osu!lazer first.)'
$chkBakFiles = New-Check 'Also copy all map and skin files (can be many GB)'; $chkBakFiles.Margin = New-Pad 10 11 4 4
$btnBakFull  = New-Button 'Full backup' 130 -Primary
$btnBakQuick = New-Button 'Back up settings only' 180
$btnBakRestore = New-Button 'Restore a backup...' 160
$btnBakOpen  = New-Button 'Open backups folder' 170
$gBak.Controls.AddRange(@($btnBakFull, $btnBakQuick, $btnBakRestore, $btnBakOpen, $chkBakFiles))
$btnBakQuick.Add_Click({ $d = New-Backup 'manual'; $statusLabel.Text = "Settings backed up to $d" })
$btnBakFull.Add_Click({
    if (-not (Ensure-LazerClosed)) { return }
    $statusLabel.Text = 'Backing up... (copying map files can take a while)'; [System.Windows.Forms.Application]::DoEvents()
    if ($chkBakFiles.Checked) { $d = New-Backup 'full' -IncludeRealm -IncludeFiles } else { $d = New-Backup 'full' -IncludeRealm }
    $statusLabel.Text = "Full backup saved to $d"
    Show-Msg "Full backup saved!`n`n$d"
})
$btnBakRestore.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Pick a backup to go back to (they''re named by date and time)'
    $dlg.SelectedPath = $Script:BackupDir
    if ($dlg.ShowDialog() -eq 'OK') { Restore-Backup $dlg.SelectedPath; Refresh-AllViews }
})
$btnBakOpen.Add_Click({ Start-Process explorer.exe $Script:BackupDir })

# App shortcuts
$gApp = New-Group 'LazerTune as an app' 'Put LazerTune in your Start menu and on your desktop, so you can open it like any other app. You can also pin it to your taskbar once it''s open (right-click its icon > Pin to taskbar).'
$btnAppInstall = New-Button 'Add to Start menu & desktop' 240 -Primary
$btnAppRemove  = New-Button 'Remove shortcuts' 160
$lblApp = New-Label '' $fontMain $Theme.Sub; $lblApp.Margin = New-Pad 10 13 3 3
$gApp.Controls.AddRange(@($btnAppInstall, $btnAppRemove, $lblApp))
function Update-AppCard {
    if (Test-AppInstalled) {
        $btnAppInstall.Text = 'Update shortcuts'; $btnAppRemove.Enabled = $true
        $lblApp.Text = [string][char]0x2713 + '  LazerTune is in your Start menu'; $lblApp.ForeColor = $Theme.Good
    } else {
        $btnAppInstall.Text = 'Add to Start menu & desktop'; $btnAppRemove.Enabled = $false
        $lblApp.Text = 'Not added yet'; $lblApp.ForeColor = $Theme.Sub
    }
}
$btnAppInstall.Add_Click({
    try { Install-App; Update-AppCard; $statusLabel.Text = 'LazerTune is now in your Start menu and on your desktop.' }
    catch { Show-Msg "Couldn't add the shortcuts: $($_.Exception.Message)" 'Error' }
})
$btnAppRemove.Add_Click({
    if (Ask-YesNo "Remove the LazerTune shortcuts from your Start menu and desktop?`n`n(LazerTune itself, your settings and backups stay where they are.)") {
        Uninstall-App; Update-AppCard; $statusLabel.Text = 'Shortcuts removed.'
    }
})

# Folders
$gMisc = New-Group 'Folders and shortcuts' ''
$btnSetExe = New-Button 'Set osu!lazer location...' 200
$btnOpenData = New-Button 'Open game folder' 150
$btnOpenLogs = New-Button 'Open logs' 110
$btnOpenShots = New-Button 'Open screenshots' 150
$btnOpenExports = New-Button 'Open exports' 130
$btnCleanLogs = New-Button 'Delete logs older than 7 days' 230
$lblPaths = New-Label '' $fontMain $Theme.Sub; $lblPaths.Margin = New-Pad 3 10 3 3
$gMisc.Controls.AddRange(@($btnSetExe, $btnOpenData, $btnOpenLogs, $btnOpenShots, $btnOpenExports, $btnCleanLogs))
$gMisc.SetFlowBreak($btnCleanLogs, $true)
$gMisc.Controls.Add($lblPaths)

function Update-PathsLabel {
    $P = Get-LazerPaths
    $exe = Find-LazerExe
    if (-not $exe) { $exe = '(not found - press "Set osu!lazer location")' }
    $lblPaths.Text = "osu!lazer:   $exe`r`nSettings:     $($P.Framework)`r`nGame data:  $($P.Data)"
}
function Open-Dir([string]$Path) {
    if (Test-Path -LiteralPath $Path) { Start-Process explorer.exe "`"$Path`"" } else { Show-Msg "That folder doesn't exist yet:`n$Path" 'Warning' }
}
$btnLaunch.Add_Click({
    $exe = Find-LazerExe
    if ($exe) { Start-Process -FilePath $exe; $statusLabel.Text = 'Starting osu!lazer... have fun!' }
    else { Show-Msg 'LazerTune couldn''t find osu!lazer. Go to Import & backup and press "Set osu!lazer location".' 'Warning' }
})
$btnSetExe.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Filter = 'osu!.exe|osu!.exe|Programs (*.exe)|*.exe'
    $dlg.InitialDirectory = Join-Path $env:LOCALAPPDATA 'osulazer'
    if ($dlg.ShowDialog() -eq 'OK') { $Script:Cfg.ExePath = $dlg.FileName; Save-Cfg; Update-PathsLabel; Refresh-Fixes }
})
$btnOpenData.Add_Click({ Open-Dir (Get-LazerPaths).Data })
$btnOpenLogs.Add_Click({ Open-Dir (Get-LazerPaths).Logs })
$btnOpenShots.Add_Click({ Open-Dir (Join-Path (Get-LazerPaths).Data 'screenshots') })
$btnOpenExports.Add_Click({ Open-Dir (Join-Path (Get-LazerPaths).Data 'exports') })
$btnCleanLogs.Add_Click({
    $L = (Get-LazerPaths).Logs
    if (-not (Test-Path -LiteralPath $L)) { return }
    $old = @(Get-ChildItem -LiteralPath $L -File | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-7) })
    $mb = [math]::Round((($old | Measure-Object Length -Sum).Sum) / 1MB, 1)
    if ($old.Count -eq 0) { Show-Msg 'There are no old log files to delete.'; return }
    if (Ask-YesNo "Delete $($old.Count) old log file(s) ($mb MB)?`n`nLogs are only used for reporting bugs - your maps, scores and settings aren't touched.") { $old | Remove-Item -Force -ErrorAction SilentlyContinue; $statusLabel.Text = "Deleted $($old.Count) old log files." }
})

# ---------------------------------------------------------------------------
# About page
# ---------------------------------------------------------------------------
$aboutHost = New-Object System.Windows.Forms.Panel
$aboutHost.Dock = 'Fill'; $aboutHost.Padding = New-Pad 22 0 22 18
$aboutCard = New-Object System.Windows.Forms.Panel
$aboutCard.Dock = 'Fill'; $aboutCard.BackColor = $Theme.Card; $aboutCard.Padding = New-Pad 20 16 8 12
$about = New-Object System.Windows.Forms.TextBox
$about.Dock = 'Fill'; $about.Multiline = $true; $about.ReadOnly = $true; $about.ScrollBars = 'Vertical'
$about.BorderStyle = 'None'; $about.BackColor = $Theme.Card; $about.ForeColor = $Theme.Text
$about.Font = New-Object System.Drawing.Font('Segoe UI', 10.5)
Set-DarkScroll $about
$about.Text = @'
LazerTune 1.2  -  a friendly helper for osu!lazer

WHAT IT DOES
It fixes common osu!lazer problems (stutters, input delay, laptops using the wrong graphics card, black screens, lost sound, tablet lag, accidental pauses...), checks your PC for common trouble, helps you get lost maps back, and lets you add maps in bulk and keep backups.

IS IT SAFE?
LazerTune only changes the same settings you could change in osu!lazer's own Settings screen, plus a few normal Windows settings for osu!lazer. It never changes the game's files, never touches the game while it's running, and won't save anything while osu!lazer is open.

HOW DO I UNDO SOMETHING?
Open History and press Undo next to the change. LazerTune also backs up your settings before every single change (Import & backup > Restore a backup).

WHAT IT CAN'T FIX
Some things live inside the game itself - how sliders or scoring work, skins looking different from stable, or login problems. Those need an update from the osu! team. NVIDIA and tablet-driver settings belong to those programs, so Check-up explains what to change there.

WHERE THINGS ARE KEPT
Your osu!lazer settings:            %APPDATA%\osu
LazerTune backups and history:   %APPDATA%\LazerTune
'@
$aboutCard.Controls.Add($about)
$aboutHost.Controls.Add($aboutCard)
$tabAbout.Controls.Add($aboutHost)
Complete-Page $tabAbout $aboutHost

# ---------------------------------------------------------------------------
# Refresh, DPI scaling, game status, startup
# ---------------------------------------------------------------------------
function Refresh-AllViews {
    Reload-Ini
    Refresh-Fixes
    Fill-Grid
    Refresh-Profiles
    Refresh-History
    if ($Script:PageShown['check'] -and $tabCheck.Visible) { Run-Checkup } else { $Script:PageShown['check'] = $false }
}

function Set-UiDpi([int]$NewDpi) {
    if ($NewDpi -le 0) { return }
    $newScale = $NewDpi / 96.0
    $f = $newScale / $Script:Scale
    if ([math]::Abs($f - 1) -lt 0.01) { return }
    $form.SuspendLayout()
    $Script:Scale = $newScale
    $sf = New-Object System.Drawing.SizeF([single]$f, [single]$f)
    foreach ($c in @($form.Controls)) { $c.Scale($sf) }
    Update-FontsIn $form
    $txtProf.Font = Get-ScaledFont $fontMono
    $form.MinimumSize = New-Object System.Drawing.Size((Px 920), (Px 620))
    Update-GridScale
    $lstProf.ItemHeight = Px 40
    $form.ResumeLayout($true)
    if ($Script:HasNative) {
        foreach ($c in @($fixList, $checkList, $histList, $toolsFlow, $grid, $lstProf, $txtProf, $about)) {
            if ($c.IsHandleCreated) { try { [void][LazerTuneNative]::SetWindowTheme($c.Handle, 'DarkMode_Explorer', [NullString]::Value) } catch { } }
        }
    }
    Layout-Fixes; Layout-Tools; Layout-Checkup; Layout-History
}
try {
    $form.Add_DpiChanged({
        # already drawn for this screen (e.g. it opened there): keep the size as it is
        if ([math]::Abs($_.DeviceDpiNew / 96.0 - $Script:Scale) -lt 0.01) { $_.Cancel = $true } else { Set-UiDpi $_.DeviceDpiNew }
    })
} catch { }
# Windows Forms doesn't always pass the "screen changed" message on, so also check whenever the window moves
$Script:DpiBusy = $false
function Sync-WindowDpi {
    if ($Script:DpiBusy -or -not $Script:HasNative -or $form.WindowState -eq 'Minimized') { return }
    $dpi = 0
    try { $dpi = [int][LazerTuneNative]::DpiAt(($form.Left + [int]($form.Width / 2)), ($form.Top + [int]($form.Height / 2))) } catch { return }
    if ($dpi -le 0 -or [math]::Abs($dpi / 96.0 - $Script:Scale) -lt 0.01) { return }
    $Script:DpiBusy = $true
    try {
        $f = ($dpi / 96.0) / $Script:Scale
        $nw = [int]($form.Width * $f); $nh = [int]($form.Height * $f)
        Set-UiDpi $dpi
        if ($form.WindowState -eq 'Normal') { $form.Size = New-Object System.Drawing.Size($nw, $nh) }
    } finally { $Script:DpiBusy = $false }
}
$form.Add_LocationChanged({ Sync-WindowDpi })

$gameTimer = New-Object System.Windows.Forms.Timer
$gameTimer.Interval = 3000
function Update-GameLabel {
    if (@(Get-LazerProcess).Count -gt 0) { $gameLabel.Text = [string][char]0x25CF + '  osu!lazer is running'; $gameLabel.ForeColor = $Theme.Warn }
    else { $gameLabel.Text = [string][char]0x25CF + '  osu!lazer is closed'; $gameLabel.ForeColor = $Theme.Good }
}
$gameTimer.Add_Tick({ Update-GameLabel })

# open on the screen under the mouse (the window is created there, so it starts at that screen's scale)
$Script:StartArea = [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Control]::MousePosition).WorkingArea
$form.Location = New-Object System.Drawing.Point(($Script:StartArea.X + 20), ($Script:StartArea.Y + 20))
$form.Add_Load({
    $wa = $Script:StartArea
    $dpi = 96
    if ($Script:HasNative) { try { $dpi = [int][LazerTuneNative]::DpiAt(($wa.X + [int]($wa.Width / 2)), ($wa.Y + [int]($wa.Height / 2))) } catch { } }
    if ($dpi -le 0) { try { $dpi = $form.DeviceDpi } catch { $dpi = 96 } }
    if ($dpi -ne 96) { Set-UiDpi $dpi }
    $w = [math]::Min((Px 1120), $wa.Width - (Px 40)); $h = [math]::Min((Px 800), $wa.Height - (Px 40))
    $form.Size = New-Object System.Drawing.Size($w, $h)
    $form.Location = New-Object System.Drawing.Point(($wa.X + [int](($wa.Width - $w) / 2)), ($wa.Y + [int](($wa.Height - $h) / 2)))
})

$form.Add_Shown({
    try {
        Load-ChangeLog
        Show-Page $tabFix
        Reload-Ini
        Refresh-Fixes
        Fill-Grid
        Refresh-Profiles
        Refresh-History
        Update-PathsLabel
        Layout-Tools
        Update-GameLabel
        Update-AppCard
        $gameTimer.Start()
        $P = Get-LazerPaths
        if (-not (Test-Path -LiteralPath $P.Framework) -and -not (Test-Path -LiteralPath $P.Game)) {
            $statusLabel.Text = 'No osu!lazer settings found yet - start osu!lazer once, then come back.'
        } else { $statusLabel.Text = 'Ready. Pick a fix, or try Check-up to see if anything needs attention.' }
        if (-not $Script:Cfg.AskedInstall -and -not (Test-AppInstalled) -and $Script:HasNative) {
            $Script:Cfg.AskedInstall = $true; Save-Cfg
            if (Ask-YesNo "Welcome to LazerTune!`n`nWant it in your Start menu and on your desktop, so you can open it like any other app?`n`n(You can change this any time under Import & backup.)") {
                try { Install-App; Update-AppCard } catch { Show-Msg "Couldn't add the shortcuts: $($_.Exception.Message)" 'Error' }
            }
        }
    } catch { Show-Msg "Something went wrong while starting: $($_.Exception.Message)" 'Error' }
})
$form.Add_FormClosing({
    $gameTimer.Stop(); $watchTimer.Stop()
    if ($Script:Watcher) { $Script:Watcher.Dispose() }
    try { $Script:Mutex.ReleaseMutex() } catch { }
})

try {
    [void]$form.ShowDialog()
} catch {
    [void][System.Windows.Forms.MessageBox]::Show("LazerTune crashed:`n$($_.Exception.Message)`n`n$($_.ScriptStackTrace)", 'LazerTune', 'OK', 'Error')
}
