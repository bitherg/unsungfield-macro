# Helper for unsungfield_macro.ahk: Windows OCR, screenshots and Discord uploads.
# Keep it next to the macro. It stays loaded (loading Windows OCR is slow), takes
# one request at a time from <Dir>\req.txt and answers in <Dir>\out.txt.
# Exits when the macro's process is gone.
#
# Requests (one line, fields separated by TAB):
#   ocr  <x> <y> <w> <h> <mode> [scale] mode: dark = light text on a dark background
#                                           light = dark text on a light background
#                                     scale: upscale before reading (default 2)
#        -> one line per OCR line: text|x|y|w|h   (screen px)
#   shot <x> <y> <w> <h> <path> [gamma] -> OK | ERROR <msg>  (.jpg path = JPEG, else PNG;
#                                      gamma > 1 darkens: Discord shots under Auto HDR)
#   (Discord uploads are done by the macro itself, with curl.exe.)
#   nodes <x> <y> <w> <h>              skill nodes of the tech tree in that rectangle
#        -> one line per node: x|y|w|h|purple|gray   (its dark level box, screen px;
#           purple = 1 for the Ascension node, gray = 1 for a skill not bought yet)
#   px <x> <y> [<x> <y> ...]          colours there, as they look -> "RRGGBB RRGGBB ..."
#   lv <x> <y> <w> <h>                 the game's pixel-font text there ("LV 1/5")
#   big <x> <y> <w> <h>                the deploy screen's big orange spot number there ("5"), or nothing
#   popup <x> <y> <w> <h>              an open skill popup there -> x|y|green or x|y|gray
#                                      (its button's centre, screen px), or nothing
#   counts <x> <y> <w> <h> [scale]     the REBIRTHS / ASCENSIONS panel there
#        -> "REBIRTHS a/b" / "ASCENSIONS a/b" (numbers read with the pixel font),
#           then a line with all the OCR text
#   chart <data txt path> <png path>   the rebirth / ascension rate chart -> OK | ERROR <msg>
#   graph <kind> <png> <w> <h> <scale> <opt> <logs dir> <current log> <history csv> <running 0|1>
#                                      a picture for the Graphs window (asc / days / rebirths / history,
#                                      see UfGraphs) -> "OK dates=yyyy-MM-dd,..." | ERROR <msg>
#   sum <x> <y> <w> <h> [...]          a pixel checksum per rectangle -> "8 hex digits ..."
#                                      (did an area change? without reading it)
#   hotbar <x> <y> <w> <h> <row y>     hotbar slots right of the MENU button, along screen row y
#        -> one line per slot: slot|x|y|state|name   (state 1 = equipped, 0 = not, -1 = unsure)
#   station <x> <y> <w> <h>            an open crafting station's window in that Roblox client area:
#                                      its tabs, recipe cards, the picked recipe's ingredients and
#                                      buttons (the lines are listed at Read-Station), or nothing
#   machine <x> <y> <w> <h>            an open Furnace / Crusher there (lines: Read-Machine), or nothing
#   bag <x> <y> <w> <h>                the open inventory's MATERIALS tab there (lines: Read-Bag), or nothing
#
# One-shot test mode:
#   -ImagePath file.png [-X -Y -W -H crop] -Mode dark|light [-Debug out.png]
#   -ImagePath file.png -Nodes [-X -Y -W -H area]
#   -ImagePath file.png -Pixel -X -Y -W -H          (pixel-font reader)
#   -ImagePath file.png -Big -X -Y -W -H            (the deploy screen's spot number)
#   -ImagePath file.png -Popup -X -Y -W -H          (skill popup finder)
#   -ImagePath file.png -Row <y> [-X -Y -W -H]      (hotbar slots along that row)
#   -ImagePath file.png -Station | -Machine | -Bag  (an open crafting station / Furnace or Crusher / inventory; a full-screen shot)
#   -ImagePath file.png -Counts -X -Y -W -H [-Scale] (rebirths / ascensions panel)
#   -Graph asc|days|rebirths|history -Debug out.png [-Opt 7|30|yyyy-MM-dd] [-W -H] [-Scale]
#                                                    (a Graphs window picture from data\)
#
# Discord bot mode (started by the macro when a bot token is set):
#   -Bot -Dir <work dir> -ParentPid <macro pid> -Channel <channel id> -Owner <user id>[,<user id>...]
#   Stays connected to Discord's gateway and takes the button taps / slash commands
#   (/start /status /screenshot /weapon /newroom /reloadroblox /mark) from the owner only. Each one goes
#   to <Dir>\bot_cmds.txt as "command<TAB>application id<TAB>interaction token<TAB>user<TAB>note"
#   for the macro, which does it and answers (note: what was typed for Mark problem, else empty). The token is read from <Dir>\bot_auth.txt
#   ("Authorization: Bot <token>", the file curl uses too), never from the command line.
#   <Dir>\bot_state.txt says how it's going ("connected as ...", "error: ...").
param(
    [switch]$Bot,
    [string]$Channel = "",
    [string]$Owner = "",
    [switch]$Server,
    [string]$Dir = "",
    [int]$ParentPid = 0,
    [string]$ImagePath = "",
    [int]$X = 0, [int]$Y = 0, [int]$W = 0, [int]$H = 0,
    [string]$Mode = "dark",
    [int]$Scale = 2,
    [string]$Debug = "",
    [switch]$Nodes,
    [switch]$Pixel,
    [switch]$Popup,
    [int]$Row = -1,
    [switch]$Counts,
    [switch]$Station,
    [switch]$Machine,
    [switch]$Bag,
    [switch]$Big,               # -ImagePath shot.png -Big -X -Y -W -H: the deploy screen's big orange spot number
    [switch]$All,               # -ImagePath shot.png -All: every detector on the macro's regions (dev\tests\screens.ps1)
    [string]$Graph = "",        # -Graph <kind> -Debug out.png [-Opt ...]: a Graphs window picture
    [string]$Opt = ""
)
$ErrorActionPreference = "Stop"

# ---------------------------------------------------------------- Discord bot
# (first, before the OCR engine and the C# parts load: the bot needs none of them)
if ($Bot) {
    $ErrorActionPreference = "Continue"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $stateFile = Join-Path $Dir "bot_state.txt"; $cmdFile = Join-Path $Dir "bot_cmds.txt"
    function Set-BotState([string]$s) { try { [IO.File]::WriteAllText($stateFile, (Get-Date -Format "yyyy-MM-dd HH:mm:ss") + " " + $s) } catch { } }
    $parent = $null
    if ($ParentPid) { try { $parent = Get-Process -Id $ParentPid } catch { exit } }
    $token = ""
    try { $token = ([IO.File]::ReadAllText((Join-Path $Dir "bot_auth.txt")) -replace '^\s*Authorization:\s*Bot\s+', '').Trim() } catch { }
    if (-not $token) { Set-BotState "error: no bot token"; exit }
    $api = "https://discord.com/api/v10"
    # Discord refuses some requests from a browser-like User-Agent (PowerShell's: "internal network
    # error", code 40333 / 403, 11/29), so every one says it's a bot, the way Discord asks.
    $ua = "DiscordBot (https://github.com/bitherg/unsungfield-macro, 1.14)"
    $auth = @{ Authorization = "Bot $token" }
    # slash command -> the macro's name for it; the two that leave the game ask "are you sure?" first
    $map = @{ "start" = "start"; "status" = "status"; "screenshot" = "shot"; "weapon" = "attack"; "newroom" = "newroom"; "reloadroblox" = "reload"; "mark" = "mark" }
    $sure = @{ "newroom" = "Make a new room? This leaves the room you're in: MAIN MENU, then the walk into a new room at the start day (only works in the day)."
               "reload"  = "Reload Roblox? This closes Roblox and relaunches it into a new room." }
    $slash = @(
        @{ name = "start";        description = "Start the macro, or carry on if it's paused" },
        @{ name = "status";       description = "Send a status update now (screenshot and chart included)" },
        @{ name = "screenshot";   description = "Send a screenshot of the game now" },
        @{ name = "weapon";       description = "Redo the weapon trick now, then send a screenshot and what it found" },
        @{ name = "newroom";      description = "Leave this room: MAIN MENU, then a new room at the start day" },
        @{ name = "reloadroblox"; description = "Close Roblox and relaunch it into a new room" },
        @{ name = "mark";         description = "Mark a problem: flags this moment in the log, with a screenshot"
           options = @(@{ type = 3; name = "note"; description = "What went wrong (optional)"; required = $false; max_length = 300 }) })
    # the Mark problem button's text box (Discord sends it back as an interaction of type 5)
    $markBox = @{ type = 9; data = @{ custom_id = "uf:mark"; title = "Mark a problem"; components = @(@{ type = 1; components = @(
        @{ type = 4; custom_id = "note"; style = 2; label = "What went wrong? (optional)"; required = $false; max_length = 300 }) }) } }

    # Discord's own reason for a refused request ("Missing Access (code 50001)"), else the HTTP error.
    function Get-DiscordError($err) {
        $msg = $err.Exception.Message
        try { if ($err.ErrorDetails -and $err.ErrorDetails.Message) { $j = $err.ErrorDetails.Message | ConvertFrom-Json; if ($j.message) { $msg = "$($j.message) (code $($j.code))" } } } catch { }
        $msg
    }
    function Send-Gateway($ws, $obj) {
        $b = [Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Depth 6 -Compress))
        [void]$ws.SendAsync([ArraySegment[byte]]::new($b), [Net.WebSockets.WebSocketMessageType]::Text, $true, [Threading.CancellationToken]::None).GetAwaiter().GetResult()
    }
    # The answer to a tap must go out within 3 s: done here, the macro follows up later.
    function Send-Callback($i, $body) {
        $b = [Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json -Depth 8 -Compress))
        try { Invoke-RestMethod -UserAgent $ua -Method Post -Uri "$api/interactions/$($i.id)/$($i.token)/callback" -ContentType "application/json; charset=utf-8" -Body $b | Out-Null }
        catch { Set-BotState ("connected; an answer failed: " + $_.Exception.Message) }
    }
    function Handle-Interaction($i) {
        $user = if ($i.member) { [string]$i.member.user.id } else { [string]$i.user.id }
        $cmd = ""
        if ($i.type -eq 2) { $cmd = $map[[string]$i.data.name] }                                   # slash command
        elseif ($i.type -eq 3 -and ([string]$i.data.custom_id) -like 'uf:*') { $cmd = ([string]$i.data.custom_id).Substring(3) }   # button
        elseif ($i.type -eq 5 -and ([string]$i.data.custom_id) -like 'uf:*') { $cmd = ([string]$i.data.custom_id).Substring(3) }   # a text box sent off
        if (-not $cmd) { return }
        # -Owner: the user IDs it obeys, "id,id" (no owner set = nobody is obeyed)
        $owners = @($Owner -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^\d{15,21}$' })
        if ($owners -notcontains $user) {
            Send-Callback $i @{ type = 4; data = @{ content = "Only the macro's owner can use these."; flags = 64 } }
            return
        }
        $yes = $cmd.EndsWith("!"); $cmd = $cmd.TrimEnd('!')
        if (-not $map.ContainsValue($cmd)) { return }
        if ($sure.ContainsKey($cmd) -and -not $yes) {
            Send-Callback $i @{ type = 4; data = @{ content = $sure[$cmd]; flags = 64
                components = @(@{ type = 1; components = @(@{ type = 2; style = 4; label = "Yes, do it"; custom_id = "uf:$cmd!" }) }) } }
            return
        }
        if ($cmd -eq "mark" -and $i.type -eq 3) { Send-Callback $i $markBox; return }                # the button: ask for a note first
        $note = ""
        if ($cmd -eq "mark") {
            if ($i.type -eq 5) { foreach ($row in @($i.data.components)) { foreach ($c in @($row.components)) { if ($c.custom_id -eq "note") { $note = [string]$c.value } } } }
            else { foreach ($o in @($i.data.options)) { if ($o.name -eq "note") { $note = [string]$o.value } } }
            $note = ($note -replace '[\x00-\x1f\x7f]+', ' ').Trim()                                  # (one line, no tabs: it's a field of the line below)
        }
        Send-Callback $i @{ type = 5; data = @{ flags = 64 } }                                       # "thinking...", only you see it
        try { [IO.File]::AppendAllText($cmdFile, "$cmd`t$($i.application_id)`t$($i.token)`t$user`t$note`n") } catch { }
    }

    $seq = $null
    while ($true) {
        if ($parent -and $parent.HasExited) { exit }
        $ws = New-Object Net.WebSockets.ClientWebSocket
        try { [void]$ws.ConnectAsync([Uri]"wss://gateway.discord.gg/?v=10&encoding=json", [Threading.CancellationToken]::None).GetAwaiter().GetResult() }
        catch { Set-BotState ("error: can't reach Discord (" + $_.Exception.InnerException.Message + ") - trying again in 30 s"); Start-Sleep 30; continue }
        $buf = New-Object byte[] 65536; $msg = New-Object IO.MemoryStream
        $interval = 41250; $nextBeat = [DateTime]::MaxValue; $acked = $true; $recv = $null
        while ($ws.State -eq [Net.WebSockets.WebSocketState]::Open) {
            if ($parent -and $parent.HasExited) { try { [void]$ws.CloseAsync(1000, "", [Threading.CancellationToken]::None).Wait(2000) } catch { }; exit }
            if ([DateTime]::UtcNow -ge $nextBeat) {
                if (-not $acked) { break }                                   # no answer to the last heartbeat: a dead line, reconnect
                Send-Gateway $ws @{ op = 1; d = $seq }; $acked = $false; $nextBeat = [DateTime]::UtcNow.AddMilliseconds($interval)
            }
            if (-not $recv) { $recv = $ws.ReceiveAsync([ArraySegment[byte]]::new($buf), [Threading.CancellationToken]::None) }
            try { if (-not $recv.Wait(250)) { continue } } catch { break }
            $r = $recv.Result; $recv = $null
            if ($r.MessageType -eq [Net.WebSockets.WebSocketMessageType]::Close) {
                $code = [int]$ws.CloseStatus
                if ($code -eq 4004) { Set-BotState "error: Discord says the bot token is wrong - copy it again from the Developer Portal (Bot > Reset Token)"; exit }
                if ($code -ge 4010 -and $code -le 4014) { Set-BotState "error: Discord closed the connection (code $code)"; exit }
                break
            }
            $msg.Write($buf, 0, $r.Count)
            if (-not $r.EndOfMessage) { continue }
            $m = $null
            try { $m = [Text.Encoding]::UTF8.GetString($msg.ToArray()) | ConvertFrom-Json } catch { }
            $msg.SetLength(0)
            if (-not $m) { continue }
            if ($null -ne $m.s) { $seq = $m.s }
            if ($m.op -eq 10) {                                              # hello: start the heartbeat, identify
                $interval = [int]$m.d.heartbeat_interval
                $nextBeat = [DateTime]::UtcNow.AddMilliseconds($interval * (Get-Random -Minimum 0.1 -Maximum 0.9))
                Send-Gateway $ws @{ op = 2; d = @{ token = $token; intents = 0; properties = @{ os = "windows"; browser = "unsungfield-macro"; device = "unsungfield-macro" } } }
            }
            elseif ($m.op -eq 11) { $acked = $true }
            elseif ($m.op -eq 1) { Send-Gateway $ws @{ op = 1; d = $seq } }
            elseif ($m.op -eq 7 -or $m.op -eq 9) { break }                     # reconnect / session gone: start over
            elseif ($m.op -eq 0 -and $m.t -eq "READY") {
                $appId = [string]$m.d.application.id; $name = [string]$m.d.user.username
                $note = ""; $guild = $null
                # Two different 403s (11/29: one message for both hid which): the channel
                # (the bot can't see it, so it can't post either), or the slash commands
                # (invited without that scope: the buttons still work).
                try { $guild = (Invoke-RestMethod -UserAgent $ua -Uri "$api/channels/$Channel" -Headers $auth).guild_id }
                catch { $note = " - but it CAN'T SEE the channel $Channel (" + (Get-DiscordError $_) + "): check the channel ID, and that the bot is in that server and allowed to view and post in that channel" }
                if ($guild) {
                    try {
                        $body = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $slash -Depth 6 -Compress))
                        Invoke-RestMethod -UserAgent $ua -Method Put -Uri "$api/applications/$appId/guilds/$guild/commands" -Headers $auth -ContentType "application/json; charset=utf-8" -Body $body | Out-Null
                    } catch { $note = "; the channel is fine, but the /commands aren't set up (" + (Get-DiscordError $_) + "): open the macro's invite link again (it adds them). The buttons work without them." }
                }
                Set-BotState ("connected as $name" + $note)
            }
            elseif ($m.op -eq 0 -and $m.t -eq "INTERACTION_CREATE") { Handle-Interaction $m.d }
        }
        try { $ws.Dispose() } catch { }
        Set-BotState "reconnecting to Discord"
        Start-Sleep 5
    }
}

Add-Type -TypeDefinition @"
using System.Runtime.InteropServices;
public static class UfDpi {
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(System.IntPtr v);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("winmm.dll")] public static extern uint timeBeginPeriod(uint ms);
}
"@
# (per-monitor v2 first: DXGI's HDR capture needs it; the same physical pixels as
# the plain "DPI aware" below on this machine, which is what older Windows gets)
try { [UfDpi]::SetProcessDpiAwarenessContext([IntPtr](-4)) | Out-Null } catch { }
[UfDpi]::SetProcessDPIAware() | Out-Null
[UfDpi]::timeBeginPeriod(1) | Out-Null
Add-Type -AssemblyName System.Drawing

Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices;

// Screen capture that's right with Windows HDR on. With HDR the desktop is composed
// in linear 16-bit float (scRGB, 1.0 = 80 nits) and SDR content sits at the "SDR
// content brightness" level (e.g. 356 nits = 4.45). A plain GDI capture reads that
// as if 1.0 were white, so it comes out ~4.45x too bright and clips. Here the
// desktop is read with DXGI Desktop Duplication in R16G16B16A16_FLOAT, divided by
// the SDR white level and encoded as sRGB: the colours as they look on screen.
public static class UfHdrGrab {
    [DllImport("d3d11.dll")] static extern int D3D11CreateDevice(IntPtr adapter, int driverType, IntPtr software, uint flags,
        IntPtr levels, uint nLevels, uint sdk, out IntPtr device, out int level, out IntPtr context);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int QIFn(IntPtr self, ref Guid iid, out IntPtr obj);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate uint RelFn(IntPtr self);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int GetAdapterFn(IntPtr self, out IntPtr adapter);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int EnumOutputsFn(IntPtr self, uint i, out IntPtr output);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int GetDescFn(IntPtr self, IntPtr desc);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int DupOut1Fn(IntPtr self, IntPtr device, uint flags, uint n, int[] formats, out IntPtr dup);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int AcquireFn(IntPtr self, uint timeout, IntPtr info, out IntPtr res);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int ReleaseFrameFn(IntPtr self);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int CreateTex2DFn(IntPtr self, ref TexDesc d, IntPtr init, out IntPtr tex);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void TexGetDescFn(IntPtr self, out TexDesc d);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void CopyResFn(IntPtr self, IntPtr dst, IntPtr src);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int MapFn(IntPtr self, IntPtr res, uint sub, int type, uint flags, out Mapped m);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void UnmapFn(IntPtr self, IntPtr res, uint sub);
    [StructLayout(LayoutKind.Sequential)] struct TexDesc { public uint Width, Height, MipLevels, ArraySize, Format, SampleCount, SampleQuality, Usage, BindFlags, CPUAccessFlags, MiscFlags; }
    [StructLayout(LayoutKind.Sequential)] struct Mapped { public IntPtr pData; public uint RowPitch, DepthPitch; }

    static T Fn<T>(IntPtr obj, int slot) where T : class {
        IntPtr vt = Marshal.ReadIntPtr(obj);
        return (T)(object)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vt, slot * IntPtr.Size), typeof(T));
    }
    static void Rel(ref IntPtr p) { if (p != IntPtr.Zero) { Fn<RelFn>(p, 2)(p); p = IntPtr.Zero; } }
    static IntPtr QI(IntPtr p, string iid) {
        Guid g = new Guid(iid); IntPtr o;
        return Fn<QIFn>(p, 0)(p, ref g, out o) == 0 ? o : IntPtr.Zero;
    }

    static IntPtr dev, ctx, dup, staging;
    static int outL, outT, outW, outH;
    static bool haveFrame;
    static byte[] lut; static double lutWhite;
    public static string LastError = "";

    static void Reset() { Rel(ref staging); Rel(ref dup); haveFrame = false; }

    // The duplication of the output that holds screen point (px, py).
    static bool Init(int px, int py) {
        if (dup != IntPtr.Zero) return true;
        int lvl; IntPtr adapter = IntPtr.Zero, dxgiDev = IntPtr.Zero;
        if (dev == IntPtr.Zero) {
            int hr = D3D11CreateDevice(IntPtr.Zero, 1, IntPtr.Zero, 0x20, IntPtr.Zero, 0, 7, out dev, out lvl, out ctx);
            if (hr != 0) { LastError = "D3D11CreateDevice " + hr.ToString("X8"); return false; }
        }
        try {
            dxgiDev = QI(dev, "54ec77fa-1377-44e6-8c32-88fd5f44c84c");
            if (dxgiDev == IntPtr.Zero || Fn<GetAdapterFn>(dxgiDev, 7)(dxgiDev, out adapter) != 0) { LastError = "no adapter"; return false; }
            IntPtr desc = Marshal.AllocHGlobal(128);
            try {
                for (uint i = 0; ; i++) {
                    IntPtr output;
                    if (Fn<EnumOutputsFn>(adapter, 7)(adapter, i, out output) != 0) { LastError = "no output at " + px + "," + py; return false; }
                    Fn<GetDescFn>(output, 7)(output, desc);
                    int l = Marshal.ReadInt32(desc, 64), t = Marshal.ReadInt32(desc, 68), r = Marshal.ReadInt32(desc, 72), b = Marshal.ReadInt32(desc, 76);
                    if (px >= l && px < r && py >= t && py < b) {
                        IntPtr o5 = QI(output, "80a07424-ab52-42eb-833c-0c42fd282d98");
                        Rel(ref output);
                        if (o5 == IntPtr.Zero) { LastError = "no IDXGIOutput5"; return false; }
                        int hr = Fn<DupOut1Fn>(o5, 26)(o5, dev, 0, 1, new int[] { 10 }, out dup);   // DXGI_FORMAT_R16G16B16A16_FLOAT
                        Rel(ref o5);
                        // (the device itself may be gone - a driver reset: made afresh next time,
                        // or every later capture would fail and fall back to the plain one for good)
                        if (hr != 0) { LastError = "DuplicateOutput1 " + hr.ToString("X8"); dup = IntPtr.Zero; Rel(ref ctx); Rel(ref dev); return false; }
                        outL = l; outT = t; outW = r - l; outH = b - t;
                        return true;
                    }
                    Rel(ref output);
                }
            } finally { Marshal.FreeHGlobal(desc); }
        } finally { Rel(ref adapter); Rel(ref dxgiDev); }
    }

    // The newest desktop image into the staging texture (kept: the desktop only
    // sends a frame when something changed).
    static bool Frame() {
        IntPtr info = Marshal.AllocHGlobal(64), res;
        try {
            for (int attempt = 0; attempt < 2; attempt++) {
                int hr = Fn<AcquireFn>(dup, 8)(dup, haveFrame ? 0u : 500u, info, out res);
                if (hr == unchecked((int)0x887A0027)) { if (haveFrame) return true; continue; }     // no new frame
                if (hr != 0) { LastError = "AcquireNextFrame " + hr.ToString("X8"); Reset(); return false; }
                try {
                    IntPtr tex = QI(res, "6f15aaf2-d208-4e89-9ab4-489535d34f9c");
                    if (tex == IntPtr.Zero) { LastError = "frame isn't a texture"; return false; }
                    try {
                        if (staging == IntPtr.Zero) {
                            TexDesc d; Fn<TexGetDescFn>(tex, 10)(tex, out d);
                            d.MipLevels = 1; d.ArraySize = 1; d.SampleCount = 1; d.SampleQuality = 0;
                            d.Usage = 3; d.BindFlags = 0; d.CPUAccessFlags = 0x20000; d.MiscFlags = 0;     // staging, CPU read
                            if (Fn<CreateTex2DFn>(dev, 5)(dev, ref d, IntPtr.Zero, out staging) != 0) { LastError = "CreateTexture2D"; staging = IntPtr.Zero; return false; }
                        }
                        Fn<CopyResFn>(ctx, 47)(ctx, staging, tex);
                        haveFrame = true;
                    } finally { Rel(ref tex); }
                } finally { Rel(ref res); Fn<ReleaseFrameFn>(dup, 14)(dup); }
                return true;
            }
            LastError = "no frame"; return false;
        } finally { Marshal.FreeHGlobal(info); }
    }

    static float Half(ushort h) {
        int s = (h >> 15) & 1, e = (h >> 10) & 31, m = h & 1023;
        float v = e == 0 ? m * (1f / 16777216f) : e == 31 ? float.PositiveInfinity : (float)((1024 + m) * Math.Pow(2, e - 25));
        return s == 1 ? -v : v;
    }
    // half-float bits -> sRGB byte, for this SDR white level
    static void BuildLut(double white) {
        lut = new byte[65536]; lutWhite = white;
        for (int h = 0; h < 65536; h++) {
            double v = Half((ushort)h) / white;
            if (double.IsNaN(v) || v <= 0) { lut[h] = 0; continue; }
            if (v >= 1) { lut[h] = 255; continue; }
            double s = v <= 0.0031308 ? 12.92 * v : 1.055 * Math.Pow(v, 1 / 2.4) - 0.055;
            lut[h] = (byte)Math.Round(255 * s);
        }
    }

    // The rectangle (screen px) as it looks, or null (LastError says why).
    public static Bitmap Grab(int x, int y, int w, int h, double sdrWhite) {
        Bitmap bmp = null;
        try {
            if (!Init(x, y) || !Frame()) return null;
            if (lut == null || lutWhite != sdrWhite) BuildLut(sdrWhite);
            int sx = Math.Max(0, x - outL), sy = Math.Max(0, y - outT);
            w = Math.Min(w, outW - sx); h = Math.Min(h, outH - sy);
            if (w <= 0 || h <= 0) { LastError = "outside the screen"; return null; }
            Mapped m;
            if (Fn<MapFn>(ctx, 14)(ctx, staging, 0, 1, 0, out m) != 0) { LastError = "Map"; return null; }
            try {                                // (the texture is unmapped whatever happens)
                bmp = new Bitmap(w, h, PixelFormat.Format32bppArgb);
                var bd = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
                try {
                    var src = new short[w * 4]; var dst = new byte[w * 4];
                    for (int yy = 0; yy < h; yy++) {
                        Marshal.Copy(new IntPtr(m.pData.ToInt64() + (long)(sy + yy) * m.RowPitch + (long)sx * 8), src, 0, w * 4);
                        for (int xx = 0; xx < w; xx++) {
                            dst[xx * 4 + 2] = lut[(ushort)src[xx * 4]];       // R
                            dst[xx * 4 + 1] = lut[(ushort)src[xx * 4 + 1]];   // G
                            dst[xx * 4] = lut[(ushort)src[xx * 4 + 2]];       // B
                            dst[xx * 4 + 3] = 255;
                        }
                        Marshal.Copy(dst, 0, new IntPtr(bd.Scan0.ToInt64() + (long)yy * bd.Stride), w * 4);
                    }
                } finally { bmp.UnlockBits(bd); }
            } finally { Fn<UnmapFn>(ctx, 15)(ctx, staging, 0); }
            return bmp;
        } catch (Exception e) { LastError = e.Message; if (bmp != null) bmp.Dispose(); Reset(); return null; }
    }

    // Colours (0xRRGGBB) at screen points x0,y0,x1,y1,...; -1 where it couldn't read one.
    public static int[] Points(int[] xy, double sdrWhite) {
        var res = new int[xy.Length / 2];
        for (int i = 0; i < res.Length; i++) res[i] = -1;
        if (res.Length == 0) return res;
        try {
            if (!Init(xy[0], xy[1]) || !Frame()) return res;
            if (lut == null || lutWhite != sdrWhite) BuildLut(sdrWhite);
            Mapped m;
            if (Fn<MapFn>(ctx, 14)(ctx, staging, 0, 1, 0, out m) != 0) { LastError = "Map"; return res; }
            try {
                var px = new short[4];
                for (int i = 0; i < res.Length; i++) {
                    int sx = xy[2 * i] - outL, sy = xy[2 * i + 1] - outT;
                    if (sx < 0 || sy < 0 || sx >= outW || sy >= outH) continue;
                    Marshal.Copy(new IntPtr(m.pData.ToInt64() + (long)sy * m.RowPitch + (long)sx * 8), px, 0, 4);
                    res[i] = lut[(ushort)px[0]] << 16 | lut[(ushort)px[1]] << 8 | lut[(ushort)px[2]];
                }
            } finally { Fn<UnmapFn>(ctx, 15)(ctx, staging, 0); }
        } catch (Exception e) { LastError = e.Message; Reset(); }
        return res;
    }

    // ---- Windows' HDR state of the display (DisplayConfig): on / off, SDR white level
    [StructLayout(LayoutKind.Sequential)] struct LUID { public uint Low; public int High; }
    [StructLayout(LayoutKind.Sequential)] struct HEADER { public uint type; public uint size; public LUID adapterId; public uint id; }
    [StructLayout(LayoutKind.Sequential)] struct ADV { public HEADER header; public uint value; public uint enc; public uint bits; }
    [StructLayout(LayoutKind.Sequential)] struct WHITE { public HEADER header; public uint level; }
    [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint flags, out uint np, out uint nm);
    [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint flags, ref uint np, byte[] p, ref uint nm, byte[] m, IntPtr t);
    [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(ref ADV r);
    [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(ref WHITE r);
    // SDR white level (1.0 = 80 nits) of the first display with HDR on, or 0 if none has it on.
    public static double HdrWhite() {
        uint np, nm;
        if (GetDisplayConfigBufferSizes(2, out np, out nm) != 0) return 0;
        var p = new byte[np * 72]; var m = new byte[nm * 64];
        if (QueryDisplayConfig(2, ref np, p, ref nm, m, IntPtr.Zero) != 0) return 0;
        for (int i = 0; i < np; i++) {
            var a = new ADV(); a.header.type = 9; a.header.size = (uint)Marshal.SizeOf(a);
            a.header.adapterId.Low = BitConverter.ToUInt32(p, i * 72 + 20); a.header.adapterId.High = BitConverter.ToInt32(p, i * 72 + 24);
            a.header.id = BitConverter.ToUInt32(p, i * 72 + 28);
            if (DisplayConfigGetDeviceInfo(ref a) != 0 || (a.value & 2) == 0) continue;
            var wl = new WHITE(); wl.header = a.header; wl.header.type = 11; wl.header.size = (uint)Marshal.SizeOf(wl);
            if (DisplayConfigGetDeviceInfo(ref wl) == 0 && wl.level > 0) return wl.level / 1000.0;
            return 1.0;
        }
        return 0;
    }
}
"@
Add-Type -AssemblyName System.Runtime.WindowsRuntime

# Finds the skill nodes of the tech tree. Every node is a cyan (bought), grey
# (not bought) or purple (Ascension) hexagon with a dark level box ("1/5",
# "MAX") near its bottom. The box is the anchor: a small solid dark rectangle
# with node colour (or the node's white name) right above it and beside it.
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Collections.Generic; using System.Drawing; using System.Drawing.Imaging;
public static class UfNodes {
    // With Windows Auto HDR boosting the game, captures come out brighter: the
    // cyan 76DAEF turns 63FFFF, the purple C973EA a pale pink (FFE7FF) and the grey
    // of a skill not bought yet white. Both sets are accepted.
    static bool Purple(int r, int g, int b) {
        if (Math.Abs(r-201) <= 40 && Math.Abs(g-115) <= 40 && Math.Abs(b-234) <= 40) return true;
        return r >= 235 && b >= 235 && g >= 150 && g <= 242 && r - g >= 12 && b - g >= 12;   // (HDR / daylight: FFE7FF, FFA9FF)
    }
    static bool Cyan(int r, int g, int b) {
        if (Math.Abs(r-118) <= 40 && Math.Abs(g-218) <= 35 && Math.Abs(b-239) <= 30) return true;
        if (r >= 60 && r <= 170 && g >= 235 && b >= 235) return true;                           // (HDR, washed out)
        // (HDR read through the HDR capture: Auto HDR's more saturated 4BE9FF)
        return r >= 0x3C && r <= 0xAA && g >= 0xC0 && b >= 0xD8 && b + 8 >= g && g - r >= 0x40;
    }
    static bool Grey(int r, int g, int b) { return Math.Abs(r-201) <= 20 && Math.Abs(g-197) <= 20 && Math.Abs(b-188) <= 20; }
    // Samples 9 columns across the box at each distance above it:
    // {samples, filled, purple, cyan, grey, white}.
    static int[] Above(byte[] fill, int W, int minx, int miny, int bw, int[] dys) {
        var c = new int[6];
        for (int t = 0; t <= 8; t++) {
            int sx = minx + bw * t / 8;
            foreach (int dy in dys) {
                int sy = miny - dy; if (sy < 0) continue; c[0]++;
                byte f = fill[sy*W+sx]; if (f > 0) c[1]++; if (f == 2) c[2]++; if (f == 1) c[3]++; if (f == 4) c[4]++; if (f == 3) c[5]++;
            }
        }
        return c;
    }
    // Returns {x, y, w, h, purple, gray} per level box, in bitmap coordinates.
    public static List<int[]> Find(Bitmap bmp) {
        var res = new List<int[]>();
        int W = bmp.Width, H = bmp.Height;
        var d = bmp.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        int stride = d.Stride; byte[] px = new byte[stride * H];
        System.Runtime.InteropServices.Marshal.Copy(d.Scan0, px, 0, px.Length);
        bmp.UnlockBits(d);
        var dark = new bool[W * H]; var fill = new byte[W * H];   // 1 cyan, 2 purple, 3 white text, 4 grey
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
            int o = y * stride + x * 4; int b = px[o], g = px[o+1], r = px[o+2];
            dark[y*W+x] = Math.Max(r, Math.Max(g, b)) < 70;
            if (Purple(r, g, b)) fill[y*W+x] = 2;
            else if (Cyan(r, g, b)) fill[y*W+x] = 1;
            else if (Grey(r, g, b)) fill[y*W+x] = 4;
            else if (r >= 215 && g >= 215 && b >= 215) fill[y*W+x] = 3;
        }
        var seen = new bool[W * H]; var st = new Stack<int>();
        for (int k = 0; k < W * H; k++) {
            if (!dark[k] || seen[k]) continue;
            int minx = int.MaxValue, miny = int.MaxValue, maxx = 0, maxy = 0, n = 0; bool tooBig = false;
            seen[k] = true; st.Push(k);
            while (st.Count > 0) {
                int c = st.Pop(); int cx = c % W, cy = c / W; n++;
                if (cx < minx) minx = cx; if (cx > maxx) maxx = cx; if (cy < miny) miny = cy; if (cy > maxy) maxy = cy;
                if (maxx - minx > 140 || maxy - miny > 50) tooBig = true;
                if (cx > 0 && dark[c-1] && !seen[c-1]) { seen[c-1] = true; st.Push(c-1); }
                if (cx < W-1 && dark[c+1] && !seen[c+1]) { seen[c+1] = true; st.Push(c+1); }
                if (cy > 0 && dark[c-W] && !seen[c-W]) { seen[c-W] = true; st.Push(c-W); }
                if (cy < H-1 && dark[c+W] && !seen[c+W]) { seen[c+W] = true; st.Push(c+W); }
            }
            if (tooBig) continue;
            int bw = maxx - minx + 1, bh = maxy - miny + 1;
            if (bw < 18 || bh < 7 || bw < bh * 1.8 || bw > 140) continue;
            if (n < bw * bh * 0.6) continue;
            // The hexagon's fill just above the box: 6 / 10 / 14 px up (as it always
            // was), or else at distances that grow with the box (the same at 19 px
            // tall). Zoomed far out, the fixed ones landed in a big dark label
            // ("Midas", "Overclock": missed on 11/29 17:03, boxes 37x12); the scaled
            // ones in a two-line label ("Memory Expansion" at 34x11). Either will do.
            int[] got = Above(fill, W, minx, miny, bw, new[] { 6, 10, 14 });
            if (got[0] == 0 || got[1] < got[0] * 0.5) {
                int[] scaled = Above(fill, W, minx, miny, bw, new[] { Math.Max(2, (int)Math.Round(bh * 0.32)), Math.Max(2, (int)Math.Round(bh * 0.53)), Math.Max(2, (int)Math.Round(bh * 0.74)) });
                if (scaled[0] == 0 || scaled[1] < scaled[0] * 0.5) continue;
                got = scaled;
            }
            int above = got[0], aboveFill = got[1], purple = got[2], cyan = got[3], grey = got[4], white = got[5];
            int sideFill = 0, side = Math.Max(3, (int)Math.Round(bh * 0.21));      // (4 px as always, or grown with the box)
            foreach (int sx in new[] { minx - 4, maxx + 4, minx - side, maxx + side }) {
                if (sx < 0 || sx >= W) continue;
                if (fill[(miny + bh/2)*W + sx] > 0) sideFill++;
            }
            if (sideFill < 1) continue;
            // (not bought: grey - or white, boosted by HDR; a bought skill's white name
            // sits higher up, so white doesn't outweigh its cyan here)
            bool isPurple = purple > aboveFill / 2;     // (the Ascension node: the old rule, its white label not counted)
            // (white = not bought only in a washed-out capture, where neither cyan nor grey is left;
            // otherwise white above the box is the skill's name)
            res.Add(new int[] { minx, miny, bw, bh, isPurple ? 1 : 0, grey > cyan || !isPurple && grey == 0 && cyan == 0 && white > 0 ? 1 : 0 });
        }
        return res;
    }
}
"@

# Finds an open skill popup: a teal title bar with the popup's button ~200 px
# below it. The button can be green ("Upgrade"), or grey ("MAXED" / "Need 1
# rebirth"), darker while the mouse is on it, and every colour shifts a little
# under the game's red rebirth / bleed tint - so colours are judged by family.
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Drawing; using System.Drawing.Imaging;
public static class UfPopup {
    // The title bar's teal 61AFBF; under the red tint it turns 82ABBD (light tint)
    // to 889AAA (strong), fading to grey-blue on the left. Capped on green / blue
    // so the tree's cyan skills (76DAEF) never pass.
    static bool Teal(int r, int g, int b, int v) {
        if (Math.Abs(r-0x61) <= v && Math.Abs(g-0xAF) <= v && Math.Abs(b-0xBF) <= v) return true;
        if (Boosted(r, g, b)) return true;
        return r >= 0x50 && r <= 0x9A && g >= 0x90 && g <= 0xC4 && b >= 0xA4 && b <= 0xD0
            && g - r >= 0x10 && b - r >= 0x20 && b >= g + 4;
    }
    // Brightened by Windows Auto HDR the title comes out 96FFFF-A6FFFF (the tree's
    // cyan skills 63FFFF, with less red); the grey button turns white like the body.
    static bool Boosted(int r, int g, int b) { return r >= 0x80 && r <= 0xB4 && g >= 0xF0 && b >= 0xF0; }
    // A brightened button's bottom bevel: light grey (BBB6AA; F4BFB4 under the red tint).
    static bool Bevel(int r, int g, int b) {
        int mx = Math.Max(r, Math.Max(g, b)), mn = Math.Min(r, Math.Min(g, b));
        return mx >= 0xB0 && mn < 0xE6 && mx - mn <= 0x45 && (r == mx || mx - mn <= 20);
    }
    // 1 = green button, 2 = grey button, 0 = neither (grey C9C5BC; tinted C7AEA6
    // to C5918C: red on top, spread up to 0x40)
    public static int Kind(int r, int g, int b) {
        if (g - Math.Max(r, b) >= 25 && g >= 80) return 1;
        int mx = Math.Max(r, Math.Max(g, b)), mn = Math.Min(r, Math.Min(g, b));
        if ((mx - mn <= 40 || (r == mx && mx - mn <= 0x40 && g >= b - 4)) && r >= 120 && r <= 235) return 2;
        return 0;
    }
    // {x, y, kind} of the button's centre in bitmap coordinates, or null.
    public static int[] Find(Bitmap bmp) {
        int W = bmp.Width, H = bmp.Height;
        var d = bmp.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        int stride = d.Stride; byte[] px = new byte[stride * H];
        System.Runtime.InteropServices.Marshal.Copy(d.Scan0, px, 0, px.Length);
        bmp.UnlockBits(d);
        Func<int, int, int> K = (x, y) => { int o = y * stride + x * 4; return Kind(px[o+2], px[o+1], px[o]); };
        Func<int, int, int, bool> T = (x, y, v) => {
            if (x < 0 || y < 0 || x >= W || y >= H) return false;
            int o = y * stride + x * 4; return Teal(px[o+2], px[o+1], px[o], v); };
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x += 2) {
            if (!T(x, y, 22)) continue;
            // a title bar is a wide band, not a stray pixel
            if (!T(x, y + 12, 45) || !(T(x + 30, y + 6, 45) || T(x - 30, y + 6, 45))) continue;
            // Brightened, the tree's cyan skills can be the title's colour (A9FFFF):
            // a title is a band as wide as the popup (~320 px; a skill is ~130),
            // with the title's white letters as short gaps in it.
            int t0 = y * stride + x * 4;
            if (Boosted(px[t0+2], px[t0+1], px[t0])) {
                int ty = y + 6, tl = x, tr = x;
                for (int g = 1; g <= 12 && tl - g >= 0; g++) if (T(tl - g, ty, 45)) { tl -= g; g = 0; }
                for (int g = 1; g <= 12 && tr + g < W; g++) if (T(tr + g, ty, 45)) { tr += g; g = 0; }
                if (tr - tl < 250 || tr - tl > 440) continue;
            }
            // straight down: the button is a run of >= 25 rows of one button colour
            int kind = 0, run = 0, start = -1, bKind = 0, bStart = -1, bRun = 0;
            for (int yy = y + 120; yy <= Math.Min(H - 1, y + 300); yy++) {
                int k = K(x, yy);
                if (k != 0 && k == kind) run++;
                else { kind = k; run = k != 0 ? 1 : 0; start = yy; }
                if (run >= 25) { bKind = kind; bStart = start; bRun = run; }
                else if (bRun > 0) break;
            }
            if (bRun == 0) {
                // Brightened title: a white (grey) button shows only by its bottom bevel,
                // a light grey line 3 rows thick; the button is the 42 rows above it.
                int to = y * stride + x * 4;
                if (!Boosted(px[to+2], px[to+1], px[to])) continue;
                Func<int, int, bool> B = (xx, yy) => { int o = yy * stride + xx * 4; return Bevel(px[o+2], px[o+1], px[o]); };
                for (int yy = y + 120; yy <= Math.Min(H - 3, y + 300); yy++) {
                    if (!B(x, yy) || !B(x, yy + 1) || !B(x, yy + 2)) continue;
                    int bl = x, br = x;
                    while (bl > 0 && B(bl - 1, yy + 1)) bl--;
                    while (br < W - 1 && B(br + 1, yy + 1)) br++;
                    if (br - bl < 200 || br - bl > 420) continue;
                    int cy = yy - 21;
                    return new int[] { (bl + br) / 2, cy, K((bl + br) / 2, cy) == 1 ? 1 : 2 };
                }
                continue;
            }
            // its width, along a row near its top (above the button's text)
            int ry = bStart + 3, l = x, r = x;
            while (l > 0 && K(l - 1, ry) == bKind) l--;
            while (r < W - 1 && K(r + 1, ry) == bKind) r++;
            if (r - l < 200 || r - l > 420) continue;
            return new int[] { (l + r) / 2, bStart + bRun / 2, bKind };
        }
        return null;
    }
}
"@

# Reads the game's small pixel-font labels ("LV 1/5", "2/3", "MAX"). Windows OCR
# can't read that font, so each glyph is matched against templates rendered from
# the font file Roblox ships (PressStart2P-Regular.ttf).
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Collections.Generic; using System.Drawing; using System.Drawing.Drawing2D;
using System.Drawing.Imaging; using System.Drawing.Text; using System.Text;
public static class UfDigits {
    const int GW = 8, GH = 8;
    static Dictionary<char, double[]> T;
    public static void Init(string fontPath) {
        var pfc = new PrivateFontCollection(); pfc.AddFontFile(fontPath);
        var t = new Dictionary<char, double[]>();
        using (var f = new Font(pfc.Families[0], 64, GraphicsUnit.Pixel))
        foreach (char ch in "0123456789/LVMAXSC") {
            using (var bmp = new Bitmap(120, 120)) {
                using (var g = Graphics.FromImage(bmp)) {
                    g.Clear(Color.Black); g.TextRenderingHint = TextRenderingHint.SingleBitPerPixelGridFit;
                    g.DrawString(ch.ToString(), f, Brushes.White, 10, 10);
                }
                var on = new bool[120, 120];
                for (int y = 0; y < 120; y++) for (int x = 0; x < 120; x++) on[x, y] = bmp.GetPixel(x, y).R > 128;
                t[ch] = Norm(on, 0, 0, 120, 120);
            }
        }
        T = t;
    }
    // bounding box of on-pixels inside the rect, resampled to a GW x GH grid of coverage
    static double[] Norm(bool[,] on, int x0, int y0, int w, int h) {
        int minx = int.MaxValue, miny = int.MaxValue, maxx = -1, maxy = -1;
        for (int y = y0; y < y0 + h; y++) for (int x = x0; x < x0 + w; x++) if (on[x, y]) {
            if (x < minx) minx = x; if (x > maxx) maxx = x; if (y < miny) miny = y; if (y > maxy) maxy = y; }
        var r = new double[GW * GH + 1];
        if (maxx < 0) return r;
        int bw = maxx - minx + 1, bh = maxy - miny + 1;
        for (int gy = 0; gy < GH; gy++) for (int gx = 0; gx < GW; gx++) {
            int sx0 = minx + gx * bw / GW, sx1 = Math.Max(sx0 + 1, minx + (gx + 1) * bw / GW);
            int sy0 = miny + gy * bh / GH, sy1 = Math.Max(sy0 + 1, miny + (gy + 1) * bh / GH);
            int n = 0, c = 0;
            for (int y = sy0; y < sy1; y++) for (int x = sx0; x < sx1; x++) { n++; if (on[x, y]) c++; }
            r[gy * GW + gx] = n > 0 ? (double)c / n : 0;
        }
        r[GW * GH] = (double)bw / bh;        // aspect, so "1" and "/" differ
        return r;
    }
    public static string Read(Bitmap bmp, int thr) { return Read(bmp, thr, null); }
    // allow: only these characters can come out (null = any template)
    public static string Read(Bitmap bmp, int thr, string allow) {
        if (T == null) return "";
        int W = bmp.Width, H = bmp.Height;
        var on = new bool[W, H];
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) { var c = bmp.GetPixel(x, y); on[x, y] = Math.Max(c.R, Math.Max(c.G, c.B)) >= thr; }
        return ReadMask(on, W, H, allow);
    }
    // The deploy screen's big orange spot number ("5" over "OF 9"): orange (F0B030-ish,
    // black outline) against the 3D world, read with the same font. allow: as in Read.
    public static string ReadOrange(Bitmap bmp, string allow) {
        if (T == null) return "";
        int W = bmp.Width, H = bmp.Height;
        var on = new bool[W, H];
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
            var c = bmp.GetPixel(x, y);
            on[x, y] = c.R >= 200 && c.G >= 130 && c.G <= 215 && c.B <= 110 && c.R - c.B >= 130;
        }
        // drop orange specks of the scene: only pieces at least an eighth of the area's height count
        // (the macro asks for an area about twice the digit's height)
        var keep = new bool[W, H]; var seen = new bool[W, H]; var st = new Stack<int>(); var pts = new List<int>();
        for (int y0 = 0; y0 < H; y0++) for (int x0 = 0; x0 < W; x0++) {
            if (!on[x0, y0] || seen[x0, y0]) continue;
            int my0 = y0, my1 = y0; pts.Clear(); seen[x0, y0] = true; st.Push(y0 * W + x0);
            while (st.Count > 0) {
                int c = st.Pop(), cx = c % W, cy = c / W; pts.Add(c);
                if (cy < my0) my0 = cy; if (cy > my1) my1 = cy;
                for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
                    int nx = cx + dx, ny = cy + dy;
                    if (nx < 0 || ny < 0 || nx >= W || ny >= H || !on[nx, ny] || seen[nx, ny]) continue;
                    seen[nx, ny] = true; st.Push(ny * W + nx);
                }
            }
            if (my1 - my0 + 1 >= Math.Max(4, H / 8)) foreach (int c in pts) keep[c % W, c / W] = true;
        }
        return ReadMask(keep, W, H, allow);
    }
    static string ReadMask(bool[,] on, int W, int H, string allow) {
        // 8-connected pieces; specks (< 3 px) dropped; pieces overlapping in x merged into one glyph
        var lab = new int[W, H]; var boxes = new List<int[]>();   // minx, maxx, label
        var st = new Stack<int>();
        for (int y0 = 0; y0 < H; y0++) for (int x0 = 0; x0 < W; x0++) {
            if (!on[x0, y0] || lab[x0, y0] != 0) continue;
            int id = boxes.Count + 1, n = 0, mn = x0, mx = x0, my0 = y0, my1 = y0;
            lab[x0, y0] = id; st.Push(y0 * W + x0);
            while (st.Count > 0) {
                int c = st.Pop(), cx = c % W, cy = c / W; n++;
                if (cx < mn) mn = cx; if (cx > mx) mx = cx; if (cy < my0) my0 = cy; if (cy > my1) my1 = cy;
                for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
                    int nx = cx + dx, ny = cy + dy;
                    if (nx < 0 || ny < 0 || nx >= W || ny >= H || !on[nx, ny] || lab[nx, ny] != 0) continue;
                    lab[nx, ny] = id; st.Push(ny * W + nx);
                }
            }
            boxes.Add(new int[] { mn, mx, id, n, my0, my1 });
        }
        var glyphs = new List<int[]>();                         // minx, maxx, then label ids
        boxes.Sort((a, b) => a[0].CompareTo(b[0]));
        var members = new List<List<int>>();
        foreach (var b in boxes) {
            if (b[3] < 3) continue;
            bool merged = false;
            for (int i = 0; i < glyphs.Count && !merged; i++) {
                var g = glyphs[i];
                int ov = Math.Min(g[1], b[1]) - Math.Max(g[0], b[0]) + 1;
                int narrow = Math.Min(g[1] - g[0], b[1] - b[0]) + 1;
                // same column span (a glyph broken across rows), or a diagonal stroke
                // continuing right next to it without sharing any row ("/")
                bool stacked = ov >= Math.Max(1, narrow * 0.4);
                bool diagonal = ov >= -1 && (b[5] < g[2] || b[4] > g[3]);
                if (stacked || diagonal) {
                    g[0] = Math.Min(g[0], b[0]); g[1] = Math.Max(g[1], b[1]);
                    g[2] = Math.Min(g[2], b[4]); g[3] = Math.Max(g[3], b[5]);
                    members[i].Add(b[2]); merged = true;
                }
            }
            if (!merged) { glyphs.Add(new int[] { b[0], b[1], b[4], b[5] }); members.Add(new List<int> { b[2] }); }
        }
        var sb = new StringBuilder(); int prev = -100;
        for (int i = 0; i < glyphs.Count; i++) {
            var g = glyphs[i];
            var mask = new bool[W, H];
            for (int y = 0; y < H; y++) for (int x = g[0]; x <= g[1]; x++) if (lab[x, y] != 0 && members[i].Contains(lab[x, y])) mask[x, y] = true;
            if (sb.Length > 0 && g[0] - prev >= 5) sb.Append(' ');
            sb.Append(Best(Norm(mask, g[0], 0, g[1] - g[0] + 1, H), allow));
            prev = g[1];
        }
        return sb.ToString();
    }
    // One line of text whose glyphs never touch (the counts panel): each run of
    // columns holding text is one glyph. Text = brighter than halfway between the
    // darkest and brightest pixel. allow: the characters that can come out.
    public static string ReadColumns(Bitmap bmp, string allow) {
        if (T == null) return "";
        int W = bmp.Width, H = bmp.Height, lo = 255, hi = 0;
        var v = new int[W, H];
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
            var c = bmp.GetPixel(x, y);
            v[x, y] = Math.Max(c.R, Math.Max(c.G, c.B));
            lo = Math.Min(lo, v[x, y]); hi = Math.Max(hi, v[x, y]);
        }
        if (hi - lo < 60) return "";
        int thr = (lo + hi) / 2;
        var on = new bool[W, H]; var col = new bool[W];
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) if (v[x, y] >= thr) { on[x, y] = true; col[x] = true; }
        // column runs: {start, end, top, bottom}
        var runs = new List<int[]>(); int tall = 0;
        for (int x = 0; x < W; ) {
            if (!col[x]) { x++; continue; }
            int s = x, t = H, b = -1, n = 0;
            for (; x < W && col[x]; x++) for (int y = 0; y < H; y++) if (on[x, y]) { n++; t = Math.Min(t, y); b = Math.Max(b, y); }
            if (n < 3) continue;                                  // a speck
            runs.Add(new int[] { s, x - 1, t, b }); tall = Math.Max(tall, b - t + 1);
        }
        // two glyphs touching make one run about twice as wide as a digit (the font
        // is monospaced): cut it at the emptiest column near each expected edge
        var widths = new List<int>();
        foreach (var r in runs) if (r[3] - r[2] + 1 >= tall * 0.75) widths.Add(r[1] - r[0] + 1);
        widths.Sort();
        int tw = widths.Count > 0 ? widths[widths.Count / 2] : 0;
        if (tw >= 4) {
            var cut = new List<int[]>();
            foreach (var r in runs) {
                int w = r[1] - r[0] + 1, k = (int)Math.Round(w / (tw + 1.5));
                if (w < tw * 1.6 || k < 2) { cut.Add(r); continue; }
                int s = r[0];
                for (int part = 1; part < k; part++) {
                    int want = r[0] + w * part / k, best = want, bn = int.MaxValue;
                    for (int xx = Math.Max(s + 2, want - 2); xx <= Math.Min(r[1] - 2, want + 2); xx++) {
                        int n = 0; for (int y = 0; y < H; y++) if (on[xx, y]) n++;
                        if (n < bn) { bn = n; best = xx; }
                    }
                    cut.Add(new int[] { s, best - 1, r[2], r[3] }); s = best + 1;
                }
                cut.Add(new int[] { s, r[1], r[2], r[3] });
            }
            runs = cut;
            // each part's own top and bottom
            foreach (var r in runs) {
                int t = H, b = -1;
                for (int xx = r[0]; xx <= r[1]; xx++) for (int y = 0; y < H; y++) if (on[xx, y]) { t = Math.Min(t, y); b = Math.Max(b, y); }
                r[2] = t; r[3] = b;
            }
        }
        // every digit fills the text's height; pieces that don't are bits of a "/"
        // that came apart where its diagonal is faint: put them back together
        var glyphs = new List<int[]>();
        foreach (var r in runs) {
            if (r[3] < 0) continue;
            bool piece = r[3] - r[2] + 1 < tall * 0.75;
            var g = glyphs.Count > 0 ? glyphs[glyphs.Count - 1] : null;
            if (piece && g != null && g[4] == 1 && r[0] - g[1] <= 3) { g[1] = r[1]; g[2] = Math.Min(g[2], r[2]); g[3] = Math.Max(g[3], r[3]); g[4] = g[3] - g[2] + 1 < tall * 0.75 ? 1 : 2; }
            else glyphs.Add(new int[] { r[0], r[1], r[2], r[3], piece ? 1 : 0 });
        }
        var sb = new StringBuilder();
        foreach (var g in glyphs) sb.Append(Best(Norm(on, g[0], 0, g[1] - g[0] + 1, H), allow));
        return sb.ToString();
    }
    // A crafting station's "135/4" (white on black, see UfPanel.Count): digits are solid
    // and a column apart; the thin "/" comes out as a few loose dots.
    public static string ReadCount(Bitmap bmp) {
        if (T == null) return "";
        int W = bmp.Width, H = bmp.Height; var on = new bool[W, H]; var n = new int[W + 1];
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) if (bmp.GetPixel(x, y).R > 128) { on[x, y] = true; n[x]++; }
        var sb = new StringBuilder(); int s = -1, sum = 0, dots = 0;
        for (int x = 0; x <= W; x++) {
            if (n[x] > 0) { if (s < 0) { s = x; sum = 0; } sum += n[x]; continue; }
            if (s < 0) continue;
            if (sum >= 11) {
                if (dots >= 2) sb.Append('/');
                dots = 0; sb.Append(Best(Norm(on, s, 0, x - s, H), "0123456789"));
            } else dots += sum;
            s = -1;
        }
        return sb.ToString();
    }
    // The glyphs of a line, column by column: {start, end, top, bottom, pixels}
    static List<int[]> Glyphs(Bitmap bmp, out bool[,] on) {
        int W = bmp.Width, H = bmp.Height; on = new bool[W, H]; var r = new List<int[]>(); int[] g = null;
        for (int x = 0; x <= W; x++) {
            int n = 0, t = H, b = -1;
            if (x < W) for (int y = 0; y < H; y++) if (bmp.GetPixel(x, y).R > 128) { on[x, y] = true; n++; t = Math.Min(t, y); b = Math.Max(b, y); }
            if (n == 0) { if (g != null) r.Add(g); g = null; continue; }
            if (g == null) g = new int[] { x, x, H, -1, 0 };
            g[1] = x; g[2] = Math.Min(g[2], t); g[3] = Math.Max(g[3], b); g[4] += n;
        }
        return r;
    }
    // "x22": the digits after the x (which is lower than a digit)
    public static string ReadTimes(Bitmap bmp) {
        if (T == null) return "";
        bool[,] on; var gs = Glyphs(bmp, out on); int tall = 0;
        foreach (var g in gs) if (g[4] >= 8) tall = Math.Max(tall, g[3] - g[2] + 1);
        var sb = new StringBuilder();
        foreach (var g in gs) {
            if (g[4] < 8 || g[3] - g[2] + 1 < tall - 1) { sb.Length = 0; continue; }
            sb.Append(Best(Norm(on, g[0], 0, g[1] - g[0] + 1, bmp.Height), "0123456789"));
        }
        return sb.ToString();
    }
    // "STORED 1 / 200", "NETWORK  0 / 0": the numbers round the / at the end
    public static string ReadAfterWord(Bitmap bmp) {
        if (T == null) return "";
        bool[,] on; var gs = Glyphs(bmp, out on); var parts = new List<string>(); var sb = new StringBuilder(); int end = -99, wide = 0;
        foreach (var g in gs) if (g[4] >= 11) wide = Math.Max(wide, g[1] - g[0] + 1);
        foreach (var g in gs) {
            if (g[4] < 11) continue;                               // (the thin "/" is a few dots)
            if (end >= 0 && g[0] - end > wide * 0.8) { parts.Add(sb.ToString()); sb.Length = 0; }
            sb.Append(Best(Norm(on, g[0], 0, g[1] - g[0] + 1, bmp.Height), "0123456789")); end = g[1];
        }
        parts.Add(sb.ToString());
        return parts.Count >= 3 ? parts[parts.Count - 2] + "/" + parts[parts.Count - 1] : "";
    }
    static char Best(double[] v, string allow) {
        char best = '?'; double bd = double.MaxValue;
        foreach (var kv in T) {
            if (allow != null && allow.IndexOf(kv.Key) < 0) continue;
            double d = 0;
            for (int i = 0; i < GW * GH; i++) d += Math.Abs(kv.Value[i] - v[i]);
            d += 6 * Math.Abs(kv.Value[GW * GH] - v[GW * GH]);
            if (d < bd) { bd = d; best = kv.Key; }
        }
        return best;
    }
}
"@
$pixelFont = Get-ChildItem (Join-Path $env:LOCALAPPDATA "Roblox\Versions") -Recurse -Filter "PressStart2P-Regular.ttf" -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($pixelFont) { try { [UfDigits]::Init($pixelFont.FullName) } catch { } }

function Find-Nodes($src, [int]$ox, [int]$oy) {
    foreach ($b in [UfNodes]::Find($src)) { "{0}|{1}|{2}|{3}|{4}|{5}" -f ($ox + $b[0]), ($oy + $b[1]), $b[2], $b[3], $b[4], $b[5] }
}

$null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.IRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
$null = [Windows.Globalization.Language, Windows.Globalization, ContentType = WindowsRuntime]

$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
function Await($op, [Type]$type) {
    $t = $asTaskGeneric.MakeGenericMethod($type).Invoke($null, @($op))
    $t.Wait(-1) | Out-Null
    $t.Result
}

$engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage(
    (New-Object Windows.Globalization.Language "en-US"))
if (-not $engine) { $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages() }

function New-Attr([double]$k, [double]$o) {
    # out = o + k * gray on every channel (GDI clamps to 0..1)
    $cm = New-Object System.Drawing.Imaging.ColorMatrix
    $cm.Matrix00 = 0.299 * $k; $cm.Matrix01 = 0.299 * $k; $cm.Matrix02 = 0.299 * $k
    $cm.Matrix10 = 0.587 * $k; $cm.Matrix11 = 0.587 * $k; $cm.Matrix12 = 0.587 * $k
    $cm.Matrix20 = 0.114 * $k; $cm.Matrix21 = 0.114 * $k; $cm.Matrix22 = 0.114 * $k
    $cm.Matrix33 = 1.0
    $cm.Matrix40 = $o; $cm.Matrix41 = $o; $cm.Matrix42 = $o
    $ia = New-Object System.Drawing.Imaging.ImageAttributes
    $ia.SetColorMatrix($cm)
    $ia
}
# out = o + k * (R + G + B) / 3: every hue counts the same, so red / green / purple
# words come out as bright as white ones do (by brightness they sit right on the
# dark mode's threshold: the day panel's "BLITZKRIEG", "EASY", "NIGHTMARE")
function New-AttrEven([double]$k, [double]$o) {
    $cm = New-Object System.Drawing.Imaging.ColorMatrix
    foreach ($i in 0..2) { foreach ($j in 0..2) { $cm.("Matrix$i$j") = $k / 3 } }
    $cm.Matrix33 = 1.0
    $cm.Matrix40 = $o; $cm.Matrix41 = $o; $cm.Matrix42 = $o
    $ia = New-Object System.Drawing.Imaging.ImageAttributes
    $ia.SetColorMatrix($cm)
    $ia
}
# dark:  gray >= 0.42 -> black text, gray <= 0.25 -> white page  (orange/white text on the dark panel)
# light: plain high-contrast grayscale (dark text on the light popup)
# white: only white text -> black, on anything up to the menus' grey
# colour: like dark, by the channels' average: >= 0.31 -> black text, <= 0.19 -> white page
$attrs = @{ dark = (New-Attr -6.0 2.5); light = (New-Attr 2.0 -0.6); colour = (New-AttrEven -8.0 2.0); white = (New-Attr -10.0 9.2) }

function Read-Lines($src, [int]$ox, [int]$oy, [string]$mode, [int]$SCALE, [string]$debugPng, [switch]$Words) {
    if ($SCALE -lt 1) { $SCALE = 1 }
    $ia = $attrs[$mode]; if (-not $ia) { $ia = $attrs["dark"] }
    $dst = New-Object System.Drawing.Bitmap ($src.Width * $SCALE), ($src.Height * $SCALE)
    $g = [System.Drawing.Graphics]::FromImage($dst)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $rect = New-Object System.Drawing.Rectangle 0, 0, $dst.Width, $dst.Height
    $g.DrawImage($src, $rect, 0, 0, $src.Width, $src.Height, [System.Drawing.GraphicsUnit]::Pixel, $ia)
    $g.Dispose()
    if ($debugPng) { $dst.Save($debugPng, [System.Drawing.Imaging.ImageFormat]::Png) }
    # Handed to the OCR in memory as a BMP (no file, no compressing): the same
    # pixels a PNG on disk would give it, only quicker.
    $ms = New-Object System.IO.MemoryStream
    $dst.Save($ms, [System.Drawing.Imaging.ImageFormat]::Bmp)
    $iw = $dst.Width; $ih = $dst.Height
    $dst.Dispose()
    $ms.Position = 0
    $stream  = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($ms)
    try {
        $decoder = Await ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
        $bitmap  = Await ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
        $result  = Await ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])
        $bitmap.Dispose()
    } finally { $stream.Dispose(); $ms.Dispose() }

    # Windows OCR straightens text it thinks is tilted (TextAngle, in degrees) and
    # then gives the boxes in the straightened picture: on a full-screen read with
    # slanted 3D shapes behind the menus that was 7.1 degrees, and the deploy
    # screen's RANDOM came back 80 px off (11/29 15:26). Turn each box's middle back
    # round the picture's centre (checked on that shot at +7.1 and -1.8 degrees).
    $ang = 0.0
    if ($result.TextAngle -ne $null) { $ang = [double]$result.TextAngle }
    $cs = [Math]::Cos($ang * [Math]::PI / 180); $sn = [Math]::Sin($ang * [Math]::PI / 180)
    $hx = $iw / 2.0; $hy = $ih / 2.0
    $unskew = {
        param($r)
        if ($ang -eq 0) { return ,@($r.X, $r.Y, $r.Width, $r.Height) }
        $mx = $r.X + $r.Width / 2 - $hx; $my = $r.Y + $r.Height / 2 - $hy
        ,@(($hx + $mx * $cs - $my * $sn - $r.Width / 2), ($hy + $mx * $sn + $my * $cs - $r.Height / 2), $r.Width, $r.Height)
    }

    if ($Words) {
        foreach ($line in $result.Lines) {
            foreach ($word in $line.Words) {
                $r = & $unskew $word.BoundingRect
                "{0}|{1}|{2}|{3}|{4}" -f ($word.Text -replace '\|', '/'),
                    [int]($ox + $r[0] / $SCALE), [int]($oy + $r[1] / $SCALE), [int]($r[2] / $SCALE), [int]($r[3] / $SCALE)
            }
        }
        return
    }
    foreach ($line in $result.Lines) {
        $x1 = [double]::MaxValue; $y1 = [double]::MaxValue; $x2 = 0.0; $y2 = 0.0
        foreach ($word in $line.Words) {
            $r = & $unskew $word.BoundingRect
            $x1 = [Math]::Min($x1, $r[0]); $y1 = [Math]::Min($y1, $r[1])
            $x2 = [Math]::Max($x2, $r[0] + $r[2]); $y2 = [Math]::Max($y2, $r[1] + $r[3])
        }
        "{0}|{1}|{2}|{3}|{4}" -f ($line.Text -replace '\|', '/'),
            [int]($ox + $x1 / $SCALE), [int]($oy + $y1 / $SCALE),
            [int](($x2 - $x1) / $SCALE), [int](($y2 - $y1) / $SCALE)
    }
}

# The counts panel ("REBIRTHS 82/2500  ASCENSIONS 36/100"). Windows OCR reads it
# well except that this pixel font's 8 looks like an S (82 came out "S2" = 52) and
# 5 does too. So each number is also read glyph by glyph against the font, and
# that reading settles the characters OCR saw as S / B / 5 / 8; the rest stay OCR's.
# Output: "REBIRTHS 82/2500" / "ASCENSIONS 36/100" for each number settled that
# way, then all the OCR text (the fallback, and how the macro spots the player list).
function Read-Counts($src, [int]$scale) {
    $words = @(Read-Lines $src 0 0 "dark" $scale "" -Words | ForEach-Object {
        $f = $_ -split '\|'
        [pscustomobject]@{ t = $f[0]; x = [int]$f[1]; y = [int]$f[2]; w = [int]$f[3]; h = [int]$f[4] }
    })
    for ($i = 0; $i -lt $words.Count; $i++) {
        $lbl = $words[$i]
        if ($lbl.t -notmatch '^(?i)(REB|ASC)\w*$') { continue }
        # the number: the next word(s) on the same row
        $x1 = $null; $y1 = 0; $x2 = 0; $y2 = 0; $prevR = $lbl.x + $lbl.w; $ocr = ""
        for ($j = $i + 1; $j -lt $words.Count -and $j -le $i + 3; $j++) {
            $n = $words[$j]
            if ($n.t -notmatch '^[0-9OoIl|SsBZz/\\,.:;'']+$' -or [Math]::Abs($n.y - $lbl.y) -gt $lbl.h -or $n.x - $prevR -gt 3 * $lbl.h) { break }
            if ($null -eq $x1) { $x1 = $n.x; $y1 = $n.y; $x2 = $n.x + $n.w; $y2 = $n.y + $n.h }
            else { $x1 = [Math]::Min($x1, $n.x); $y1 = [Math]::Min($y1, $n.y); $x2 = [Math]::Max($x2, $n.x + $n.w); $y2 = [Math]::Max($y2, $n.y + $n.h) }
            $prevR = $n.x + $n.w; $ocr += $n.t
        }
        $ocrOk = $null -ne $x1 -and $ocr -match '^([^/\\,.:;'']+)[/\\,.:;'']+([^/\\,.:;'']+)$'
        if (-not $ocrOk) {
            # OCR mangled the number ("358,vasoo" under Auto HDR's brightening): read it
            # from the pixel font alone, starting at the first bright column after the label
            # (all of it from the font then: no OCR characters to keep)
            $x1 = $null; $y1 = [Math]::Max(0, $lbl.y - 2); $y2 = [Math]::Min($src.Height, $lbl.y + $lbl.h + 2)
            for ($x = $lbl.x + $lbl.w + 2; $x -lt [Math]::Min($src.Width, $lbl.x + $lbl.w + 4 * $lbl.h) -and $null -eq $x1; $x++) {
                for ($y = $y1; $y -lt $y2; $y++) {
                    $c = $src.GetPixel($x, $y)
                    if ([Math]::Max($c.R, [Math]::Max($c.G, $c.B)) -ge 150) { $x1 = $x; break }
                }
            }
            if ($null -eq $x1) { continue }
            $x2 = $x1 + 1; $j = $i + 1
            # (what OCR did keep of the number isn't "the next word": on 11/30 it read
            # "ASCENSIONS 100" with "75/" dropped, the read below stopped at that "100",
            # and the panel's ASCENSIONS went unread - then misread as 100 from the text)
            while ($j -lt $words.Count -and $words[$j].t -match '^[0-9OoIl|SsBZz/\\,.:;'']+$' -and [Math]::Abs($words[$j].y - $lbl.y) -le $lbl.h) { $j++ }
        }
        # never past the next word on the row ("ASCENSIONS")
        $stopX = $src.Width - 1
        if ($j -lt $words.Count -and [Math]::Abs($words[$j].y - $lbl.y) -le $lbl.h -and $words[$j].x -gt $x2) { $stopX = $words[$j].x - 2 }
        if ($ocrOk) { $oa = $Matches[1]; $ob = $Matches[2] } else { $oa = $null; $ob = $null }
        $x1 = [Math]::Max(0, $x1 - 3); $y1 = [Math]::Max(0, $y1 - 2); $y2 = [Math]::Min($src.Height, $y2 + 2)
        if ($y2 - $y1 -lt 4) { continue }
        # OCR's box can stop short of the last digits (or run past them): from the
        # number's start, take text up to the first gap wider than half its height
        $last = $x1 + 3; $gap = [Math]::Max(3, [int](($y2 - $y1) / 2))
        for ($x = $x1 + 3; $x -le $stopX -and $x - $last -le $gap; $x++) {
            for ($y = $y1; $y -lt $y2; $y++) {
                $c = $src.GetPixel($x, $y)
                if ([Math]::Max($c.R, [Math]::Max($c.G, $c.B)) -ge 150) { $last = $x; break }
            }
        }
        $x2 = [Math]::Min($src.Width, $last + 3)
        if ($x2 - $x1 -lt 6) { continue }
        $num = $src.Clone((New-Object System.Drawing.Rectangle $x1, $y1, ($x2 - $x1), ($y2 - $y1)), $src.PixelFormat)
        try { $read = [UfDigits]::ReadColumns($num, "0123456789/") } finally { $num.Dispose() }
        if ($read -notmatch '^(\d+)/(\d+)$') { continue }
        $pa = $Matches[1]; $pb = $Matches[2]
        if (-not $ocrOk) {
            $(if ($lbl.t -match '^(?i)REB') { "REBIRTHS " } else { "ASCENSIONS " }) + $pa + "/" + $pb
            continue
        }
        if ($pa.Length -ne $oa.Length -or $pb.Length -ne $ob.Length) { continue }
        $fix = {
            param($o, $p)
            -join (0..($o.Length - 1) | ForEach-Object { if ('SsB58'.Contains([string]$o[$_]) -and '58'.Contains([string]$p[$_])) { $p[$_] } else { $o[$_] } })
        }
        $(if ($lbl.t -match '^(?i)REB') { "REBIRTHS " } else { "ASCENSIONS " }) + (& $fix $oa $pa) + "/" + (& $fix $ob $pb)
    }
    ($words | ForEach-Object { $_.t }) -join ' '
}

# Saves a screenshot: JPEG (quality 85) for a .jpg path, which is what Discord
# gets (much smaller than a PNG), else PNG (debug\ shots: the pixel-colour
# checks are tested on those, so they keep every pixel exact).
#   gamma: > 1 darkens (1.6 for Discord shots while Windows Auto HDR boosts the game,
#   which makes plain captures washed out); 1 = as captured.
function Save-Shot($bmp, [string]$path, [double]$gamma = 1.0) {
    if ($gamma -ne 1.0) {
        $dark = New-Object System.Drawing.Bitmap $bmp.Width, $bmp.Height
        $g = [System.Drawing.Graphics]::FromImage($dark)
        $ia = New-Object System.Drawing.Imaging.ImageAttributes
        try {
            $ia.SetGamma($gamma)
            $g.DrawImage($bmp, (New-Object System.Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height), 0, 0, $bmp.Width, $bmp.Height, [System.Drawing.GraphicsUnit]::Pixel, $ia)
        } finally { $g.Dispose(); $ia.Dispose() }
        try { Save-Shot $dark $path } finally { $dark.Dispose() }
        return
    }
    if ($path -match '\.jpe?g$') {
        $codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq "image/jpeg" }
        $ep = New-Object System.Drawing.Imaging.EncoderParameters 1
        $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality), ([long]85)
        try { $bmp.Save($path, $codec, $ep) } finally { $ep.Dispose() }
    } else { $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png) }
}

# Windows HDR: the SDR white level (0 = HDR off), looked up at most every 10 s.
$script:hdrWhite = 0.0; $script:hdrAt = [datetime]::MinValue; $script:lastGrabHdr = $false
function Get-HdrWhite {
    if (((Get-Date) - $script:hdrAt).TotalSeconds -ge 10) {
        try { $script:hdrWhite = [UfHdrGrab]::HdrWhite() } catch { $script:hdrWhite = 0.0 }
        $script:hdrAt = Get-Date
    }
    $script:hdrWhite
}

# The screen rectangle as it looks. With Windows HDR on, a plain capture comes out
# washed out (see UfHdrGrab), so it's read through DXGI instead; plain GDI otherwise
# or if that fails.
function Grab([int]$gx, [int]$gy, [int]$gw, [int]$gh) {
    $script:lastGrabHdr = $false
    $white = Get-HdrWhite
    if ($white -gt 0) {
        $hb = [UfHdrGrab]::Grab($gx, $gy, $gw, $gh, [Math]::Max($white, 1.0))
        if ($hb) { $script:lastGrabHdr = $true; return $hb }
    }
    # (on a failure - the PC locked, a secure desktop - both are let go: left behind on
    # every request, the GDI handles would run out and no capture would work again)
    $bmp = New-Object System.Drawing.Bitmap $gw, $gh
    try {
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        try { $g.CopyFromScreen($gx, $gy, 0, 0, $bmp.Size) } finally { $g.Dispose() }
    } catch { $bmp.Dispose(); throw }
    $bmp
}

# The hotbar: slots are boxes with a 1 px grey line just inside a bevelled frame
# (white top/left, dark bottom/right). The equipped slot's frame is flipped
# (dark left, white right). Walking a row through the slots, two boxes meet
# at a short run of frame pixels with a grey line on its left.
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Collections.Generic; using System.Drawing;
public static class UfHotbar {
    // 1 = light frame, 2 = dark frame, 3 = the grey line, 0 = anything else
    // (loose enough for the pinkish-red tint the game sometimes puts on the screen:
    // the grey line C9C5BC turns C9B8AF there, so allow red above green above blue,
    // but not the slots' purple C09EB7 or red CC9A93 backgrounds)
    public static int Cls(Color c) {
        int mx = Math.Max(c.R, Math.Max(c.G, c.B)), mn = Math.Min(c.R, Math.Min(c.G, c.B));
        if (mn >= 228) return 1;
        if (mx - mn <= 20 && mx >= 0xB0 && mx <= 0xE2) return 3;
        if (c.R == mx && c.R >= 0xB0 && c.R <= 0xE2 && c.R - c.G <= 0x1C && c.R - c.B <= 0x2C && c.G >= c.B - 4) return 3;
        if (mx - mn <= 0x30 && mx >= 0x40 && mx <= 0x9A) return 2;
        return 0;
    }
    // Boxes along row y, left to right: {left, right, top, bottom, state}
    // (inner grey-line edges; state 1 = equipped, 0 = not, -1 = can't tell).
    // The part before the first meeting point (the MENU button) is left out.
    public static List<int[]> Find(Bitmap bmp, int y) {
        int W = bmp.Width, H = bmp.Height;
        var runs = new List<int[]>();                 // {start, end, first class, last class}
        int x = 1;
        while (x < W) {
            int k = Cls(bmp.GetPixel(x, y));
            if ((k == 1 || k == 2) && Cls(bmp.GetPixel(x - 1, y)) == 3) {
                int s = x;
                while (x < W && (Cls(bmp.GetPixel(x, y)) == 1 || Cls(bmp.GetPixel(x, y)) == 2)) x++;
                int len = x - s;
                // two frames side by side, with the next box's grey line right after
                if (len >= 3 && len <= 14 && x < W && Cls(bmp.GetPixel(x, y)) == 3)
                    runs.Add(new int[] { s, x - 1, Cls(bmp.GetPixel(s, y)), Cls(bmp.GetPixel(x - 1, y)) });
            } else x++;
        }
        var boxes = new List<int[]>();
        int w0 = 0;
        for (int i = 0, j = 1; j < runs.Count; j++) {
            int l = runs[i][1] + 1, r = runs[j][0] - 1, w = r - l + 1;
            if (w < 20 || (w0 > 0 && w < w0 * 3 / 4)) continue;   // something drawn inside the slot: look further
            if (w0 == 0) w0 = w;
            else if (w > w0 * 5 / 4) break;                       // not a slot any more: the hotbar ended
            int leftEnd = runs[i][3], rightStart = runs[j][2];
            i = j;
            int state = leftEnd == 2 && rightStart == 1 ? 1 : leftEnd == 1 && rightStart == 2 ? 0 : -1;
            // top and bottom: follow the grey line on the box's left edge
            int t = y, b = y;
            while (t > 0 && Cls(bmp.GetPixel(l, t - 1)) == 3) t--;
            while (b < H - 1 && Cls(bmp.GetPixel(l, b + 1)) == 3) b++;
            boxes.Add(new int[] { l, r, t, b, Agree(state, Bevel(bmp, l, r, t, b, false)) });
        }
        return boxes;
    }
    // The frame's top and bottom edges as a second opinion on "equipped" (the side
    // edges between slots give the first): a slot's frame is light on top and dark at
    // the bottom, flipped when it's in hand (idea from the Unsungrinder macro). Three
    // rows just outside the grey line (t, b = its top and bottom rows), in 3 columns.
    // Boosted (Auto HDR): the light frame and grey line are white, the dark frame grey;
    // b isn't known there, so it comes from the slot's width (78 px tall per 93 wide).
    // 1 = equipped, 0 = not, -1 = can't tell.
    public static int Bevel(Bitmap bmp, int l, int r, int t, int b, bool boosted) {
        int W = bmp.Width, H = bmp.Height, w = r - l + 1;
        if (boosted) b = t + w * 78 / 93 - 1;
        if (t - 3 < 0 || b + 3 >= H) return -1;
        int inHand = 0, notInHand = 0;
        foreach (int pct in new int[] { 30, 50, 70 }) {
            int x = l + w * pct / 100;
            if (x < 0 || x >= W) continue;
            int topDark = 0, topLight = 0, botDark = 0, botLight = 0;
            for (int k = 1; k <= 3; k++) {
                int e = Edge(bmp.GetPixel(x, t - k), boosted), f = Edge(bmp.GetPixel(x, b + k), boosted);
                if (e == 2) topDark++; else if (e == 1) topLight++;
                if (f == 2) botDark++; else if (f == 1) botLight++;
            }
            if (topDark >= 2 && botLight >= 2) inHand++;
            else if (topLight >= 2 && botDark >= 2) notInHand++;
        }
        if (inHand >= 2 && notInHand == 0) return 1;
        if (notInHand >= 2 && inHand == 0) return 0;
        return -1;
    }
    // A frame pixel: 1 = light, 2 = dark, 0 = neither.
    static int Edge(Color c, bool boosted) {
        if (!boosted) { int k = Cls(c); return k == 1 || k == 2 ? k : 0; }
        return Wh(c) ? 1 : Gr(c) ? 2 : 0;
    }
    // The side edges' reading a, checked by the bevel's b: a clash is "can't tell".
    // Only ever more careful: the bevel alone never decides (no SDR shot of an
    // equipped slot to prove it on yet, and a wrong "not equipped" means the macro
    // presses the key and puts the weapon away).
    static int Agree(int a, int b) { return b == -1 || a == b ? a : -1; }
    // Under Windows Auto HDR the game comes out brightened: the grey line and the
    // light frame turn white, the dark frame grey (BBB6AA). A boundary between two
    // slots then reads white | grey 2-4 | white 3-5; the equipped slot's frame is
    // flipped, so its left boundary reads white 1 | grey 5-7 | white 1 and its right
    // one has no grey at all (two slots' width between boundaries: split in two).
    // Used when Find sees no slots. Same output as Find.
    static bool Wh(Color c) { return Math.Min(c.R, Math.Min(c.G, c.B)) >= 228; }
    // the frame line between the whites: light grey BBB6AA (HDR) or darker 837F77
    // (the game's own daytime look, HDR off)
    static bool Gr(Color c) {
        int mx = Math.Max(c.R, Math.Max(c.G, c.B)), mn = Math.Min(c.R, Math.Min(c.G, c.B));
        return mx - mn <= 20 && mx >= 0xB0 && mx <= 0xE2 || mx - mn <= 0x30 && mx >= 0x40 && mx <= 0x9A;
    }
    public static List<int[]> FindBoosted(Bitmap bmp, int y) {
        int W = bmp.Width, H = bmp.Height;
        var bounds = new List<int[]>();               // {grey start, grey end, left white start, right white end}
        int x = 1;
        while (x < W) {
            if (!Gr(bmp.GetPixel(x, y)) || !Wh(bmp.GetPixel(x - 1, y))) { x++; continue; }
            int s = x;
            while (x < W && Gr(bmp.GetPixel(x, y))) x++;
            int e = x - 1;
            if (e - s + 1 > 7 || x >= W || !Wh(bmp.GetPixel(x, y))) continue;
            int lw = s - 1; while (lw > 0 && Wh(bmp.GetPixel(lw - 1, y))) lw--;
            int rw = x; while (rw < W - 1 && Wh(bmp.GetPixel(rw + 1, y))) rw++;
            bounds.Add(new int[] { s, e, lw, rw });
            x = rw + 1;
        }
        // the usual slot width: the median gap between boundaries
        var gaps = new List<int>();
        for (int k = 1; k < bounds.Count; k++) { int g = bounds[k][2] - bounds[k - 1][3] - 1; if (g >= 20) gaps.Add(g); }
        var boxes = new List<int[]>();
        if (gaps.Count == 0) return boxes;
        gaps.Sort(); int w0 = gaps[gaps.Count / 2];
        for (int i = 0, j = 1; j < bounds.Count; j++) {
            int l = bounds[i][3] + 1, r = bounds[j][2] - 1, w = r - l + 1;
            if (w < w0 * 3 / 4) continue;             // something drawn inside the slot: look further
            int[] b = bounds[i];
            int state = b[1] - b[0] + 1 >= 5 && b[3] - b[1] <= 2 ? 1 : 0;
            int gx = b[0] + 1, t = y, bt = y;         // top / bottom: along the grey (dark) frame
            while (t > 0 && Gr(bmp.GetPixel(gx, t - 1))) t--;
            while (bt < H - 1 && Gr(bmp.GetPixel(gx, bt + 1))) bt++;
            if (w > w0 * 7 / 4 && w < w0 * 9 / 4) {   // the equipped slot and the one after it
                int mid = (l + r) / 2;
                boxes.Add(new int[] { l, mid - 5, t, bt, Agree(state, Bevel(bmp, l, mid - 5, t, bt, true)) });
                boxes.Add(new int[] { mid + 5, r, t, bt, Agree(0, Bevel(bmp, mid + 5, r, t, bt, true)) });
            } else if (w > w0 * 5 / 4) break;          // not a slot any more: the hotbar ended
            else boxes.Add(new int[] { l, r, t, bt, Agree(state, Bevel(bmp, l, r, t, bt, true)) });
            i = j;
        }
        return boxes;
    }
    // Brightened (Auto HDR): the names' white letters sit on white, but keep their
    // black outline. The background is what's reachable from the strip's edges
    // without crossing a dark pixel; everything else (outline + the letters' white
    // insides) comes out as solid black letters on white, for OCR.
    public static Bitmap FilledText(Bitmap src, int th) {
        int W = src.Width, H = src.Height;
        var dark = new bool[W, H]; var bg = new bool[W, H]; var st = new Stack<int>();
        for (int yy = 0; yy < H; yy++)
            for (int xx = 0; xx < W; xx++) {
                Color c = src.GetPixel(xx, yy);
                dark[xx, yy] = Math.Max(c.R, Math.Max(c.G, c.B)) < th;
            }
        for (int xx = 0; xx < W; xx++) { st.Push(xx); st.Push((H - 1) * W + xx); }
        for (int yy = 0; yy < H; yy++) { st.Push(yy * W); st.Push(yy * W + W - 1); }
        while (st.Count > 0) {
            int k = st.Pop(), xx = k % W, yy = k / W;
            if (bg[xx, yy] || dark[xx, yy]) continue;
            bg[xx, yy] = true;
            if (xx > 0) st.Push(k - 1); if (xx < W - 1) st.Push(k + 1);
            if (yy > 0) st.Push(k - W); if (yy < H - 1) st.Push(k + W);
        }
        var o = new Bitmap(W, H);
        for (int yy = 0; yy < H; yy++)
            for (int xx = 0; xx < W; xx++)
                o.SetPixel(xx, yy, bg[xx, yy] ? Color.White : Color.Black);
        return o;
    }
    // Keeps only near-white pixels (the slot names' letters) as black on white, for OCR.
    public static Bitmap WhiteText(Bitmap src, int th) {
        var o = new Bitmap(src.Width, src.Height);
        for (int yy = 0; yy < src.Height; yy++)
            for (int xx = 0; xx < src.Width; xx++) {
                Color c = src.GetPixel(xx, yy);
                o.SetPixel(xx, yy, Math.Min(c.R, Math.Min(c.G, c.B)) >= th ? Color.Black : Color.White);
            }
        return o;
    }
}
"@

# Hotbar slots in $src along row $row: "slot|x|y|state|name text" per slot (screen px,
# the slot's centre; state 1 = equipped, 0 = not, -1 = unsure).
function Read-Hotbar($src, [int]$ox, [int]$oy, [int]$row) {
    $boxes = [UfHotbar]::Find($src, $row); $boosted = $false
    if ($boxes.Count -lt 3) {
        # (brightened frames - Auto HDR or the daytime look - or Find stopped after one
        # stray box: whichever sees more slots)
        $b2 = [UfHotbar]::FindBoosted($src, $row)
        if ($b2.Count -gt $boxes.Count) { $boxes = $b2; $boosted = $true }
    }
    if ($boxes.Count -eq 0) { return }
    $top = $boxes[0][2]; $bot = $boxes[0][3]; $h = $bot - $top
    $sx = $boxes[0][0]; $sw = $boxes[$boxes.Count - 1][1] - $sx
    $sy = $top + [int]($h * 0.69); $sh = [Math]::Min($src.Height - $sy, [int]($h * 0.31))
    $words = @()
    if ($h -ge 30 -and $sw -gt 0 -and $sh -gt 4) {
        $strip = $src.Clone((New-Object System.Drawing.Rectangle $sx, $sy, $sw, $sh), $src.PixelFormat)
        $mask = if ($boosted) { [UfHotbar]::FilledText($strip, 90) } else { [UfHotbar]::WhiteText($strip, 190) }
        $strip.Dispose()
        $scale = if ($h -lt 110) { 3 } else { 2 }
        try { $words = @(Read-Lines $mask $sx $sy "light" $scale "" -Words) } finally { $mask.Dispose() }
    }
    for ($i = 0; $i -lt $boxes.Count; $i++) {
        $b = $boxes[$i]
        $text = (@($words | ForEach-Object {
            $f = $_ -split '\|'
            $cx = [int]$f[1] + [int]$f[3] / 2
            if ($cx -ge $b[0] -and $cx -le $b[1]) { $f[0] }
        }) -join ' ')
        "{0}|{1}|{2}|{3}|{4}" -f ($i + 1), ($ox + [int](($b[0] + $b[1]) / 2)), ($oy + $row), $b[4], $text
    }
}

# Rate chart for the Discord message: rebirths per minute over the run (bars, with
# the ascensions marked) and ascensions so far (a step line).
# Data file lines: "end <sec>", "r <sec> <rebirths earned so far>", "a <sec> <ascensions so far>",
# "d <sec> <D|N|E|?> <day>" (the game's phase from then on: day = no spawns, night,
# eclipse, ? = couldn't read it; drawn as bands behind both panels, day numbers on top).
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Collections.Generic; using System.Drawing; using System.Drawing.Drawing2D;
using System.Drawing.Imaging; using System.Drawing.Text; using System.Globalization; using System.IO;
public static class UfChart {
    static readonly CultureInfo CI = CultureInfo.InvariantCulture;
    static double[] T, V;
    // rebirths earned by time t (s): a straight line between readings
    static double At(double t) {
        if (t <= T[0]) return V[0];
        int n = T.Length;
        if (t >= T[n-1]) return V[n-1];
        int lo = 0, hi = n - 1;
        while (hi - lo > 1) { int m = (lo + hi) / 2; if (T[m] <= t) lo = m; else hi = m; }
        double span = T[hi] - T[lo];
        return span <= 0 ? V[hi] : V[lo] + (V[hi] - V[lo]) * (t - T[lo]) / span;
    }
    static string Num(double v) { return v >= 100 ? v.ToString("0", CI) : v >= 10 ? v.ToString("0.0", CI) : v.ToString("0.##", CI); }
    static string Clock(double min) {
        int m = (int)Math.Round(min);
        if (m < 60) return m + "m";
        return m % 60 == 0 ? (m / 60) + "h" : (m / 60) + "h" + (m % 60).ToString("00");
    }
    static double Pick(double span, int most, double[] steps) {
        foreach (double s in steps) if (span / s <= most) return s;
        return steps[steps.Length - 1];
    }
    // a round number >= v for the top of an axis
    static double NiceTop(double v) {
        if (v <= 0) return 1;
        double p = Math.Pow(10, Math.Floor(Math.Log10(v)));
        foreach (double k in new double[] { 1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10 }) if (k * p >= v) return k * p;
        return 10 * p;
    }
    static Color C(int rgb) { return Color.FromArgb(255, (rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255); }

    public static string Draw(string data, string png) {
        double end = 0;
        var rt = new List<double>(); var rv = new List<double>(); var at = new List<double>(); var av = new List<double>();
        var pt = new List<double>(); var pk = new List<char>(); var pd = new List<string>(); var pn = new List<string>();
        foreach (string line in File.ReadAllLines(data)) {
            string[] f = line.Trim().Split(' ');
            if (f.Length < 2 || f[0] == "start") continue;
            double a = double.Parse(f[1], CI);
            if (f[0] == "end") end = a;
            else if (f.Length >= 3 && f[0] == "r") { rt.Add(a); rv.Add(double.Parse(f[2], CI)); }
            else if (f.Length >= 3 && f[0] == "a") { at.Add(a); av.Add(double.Parse(f[2], CI)); }
            else if (f.Length >= 3 && f[0] == "d" && f[2].Length > 0) {
                pt.Add(a); pk.Add(f[2][0]);
                pd.Add(f.Length >= 4 && f[3] != "-" ? f[3] : "");
                pn.Add(f.Length >= 5 && f[4] != "-" ? f[4].Replace('_', ' ') : "");
            }
        }
        if (end < 60 || rt.Count < 2) return "ERROR not enough data yet";
        T = rt.ToArray(); V = rv.ToArray();
        double mins = end / 60.0, rebs = V[V.Length - 1], ascs = av.Count > 0 ? av[av.Count - 1] : 0;

        // bars: rebirths per minute in each slice of the run
        double slice = Pick(mins, pt.Count > 0 ? 60 : 30, new double[] { 1, 2, 5, 10, 15, 30, 60, 120, 240, 480 });   // (finer with day/night bands to line up with)
        var bars = new List<double[]>();
        for (double s = 0; s < mins - 1e-9; s += slice) {
            double e = Math.Min(mins, s + slice);
            if (e - s < slice * 0.25 && bars.Count > 0) break;     // too short a tail to mean much
            bars.Add(new double[] { s, e, Math.Max(0, (At(e * 60) - At(s * 60)) / (e - s)) });
        }
        double peak = 0; foreach (var b in bars) peak = Math.Max(peak, b[2]);
        double avg = rebs / mins;

        // Phase stretches (merged across day changes) and rebirths/min in each kind:
        // "Day", "Eclipse", or the night's type ("Blitzkrieg", "Brutal"...; "Night" if unread).
        var segs = new List<Tuple<double, double, char, string>>();      // start s, end s, code, label
        for (int i = 0; i < pt.Count; i++) {
            double s = Math.Max(0, pt[i]), e = Math.Min(end, i + 1 < pt.Count ? pt[i + 1] : end);
            if (e <= s || pk[i] == '?') continue;
            string kind = pk[i] == 'D' ? "Day" : pk[i] == 'E' ? "Eclipse" : (pn[i] != "" ? pn[i] : "Night");
            if (segs.Count > 0 && segs[segs.Count - 1].Item4 == kind && Math.Abs(segs[segs.Count - 1].Item2 - s) < 1)
                segs[segs.Count - 1] = Tuple.Create(segs[segs.Count - 1].Item1, e, pk[i], kind);
            else segs.Add(Tuple.Create(s, e, pk[i], kind));
        }
        var kinds = new List<string>(); var kReb = new Dictionary<string, double>(); var kMin = new Dictionary<string, double>();
        foreach (var sg in segs) {
            if (!kReb.ContainsKey(sg.Item4)) { kinds.Add(sg.Item4); kReb[sg.Item4] = 0; kMin[sg.Item4] = 0; }
            kReb[sg.Item4] += Math.Max(0, At(sg.Item2) - At(sg.Item1)); kMin[sg.Item4] += (sg.Item2 - sg.Item1) / 60.0;
        }

        int W = 1000, H = segs.Count > 0 ? 572 : 540, L = 64, R = 24;
        Color bg = C(0x2B2D31), grid = C(0x3F4147), text = C(0xDBDEE1), dim = C(0x949BA4);
        Color green = C(0x57F287), purple = C(0xB57BFF);
        using (var bmp = new Bitmap(W, H))
        using (var g = Graphics.FromImage(bmp))
        using (var fBig = new Font("Segoe UI Semibold", 17f, GraphicsUnit.Pixel))
        using (var fMid = new Font("Segoe UI Semibold", 13f, GraphicsUnit.Pixel))
        using (var fSmall = new Font("Segoe UI", 12f, GraphicsUnit.Pixel))
        using (var bText = new SolidBrush(text)) using (var bDim = new SolidBrush(dim))
        using (var bGreen = new SolidBrush(green)) using (var bPurple = new SolidBrush(purple))
        using (var pGrid = new Pen(grid, 1f)) using (var pAvg = new Pen(Color.FromArgb(200, text), 1.5f))
        using (var pAsc = new Pen(Color.FromArgb(150, purple), 1.5f)) using (var pLine = new Pen(purple, 2.5f)) {
            g.Clear(bg);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            pAvg.DashStyle = DashStyle.Dash; pAsc.DashStyle = DashStyle.Dot;
            float x0 = L, x1 = W - R;
            Func<double, float> X = m => (float)(x0 + (x1 - x0) * m / mins);
            var right = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center };
            var centre = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Near };
            float t1 = 96, b1 = 348, t2 = 398, b2 = 498;     // panel 1 (rebirths/min), panel 2 (ascensions)

            // day / night bands behind both panels (Blitzkrieg nights in their own red),
            // the night type written in each band, the day number where a new day starts
            if (pt.Count > 0) {
                Color cDay = C(0x4A4630), cNight = C(0x1A1C2A), cEclipse = C(0x4A2A5E), cBlitz = C(0x4A1E28);
                g.SmoothingMode = SmoothingMode.None;
                foreach (var sg in segs) {
                    Color c = sg.Item3 == 'D' ? cDay : sg.Item3 == 'E' ? cEclipse : sg.Item4 == "Blitzkrieg" ? cBlitz : cNight;
                    float bx0 = X(sg.Item1 / 60), bx1 = Math.Min(x1, X(sg.Item2 / 60));
                    if (bx1 <= bx0) continue;
                    using (var b = new SolidBrush(c)) {
                        g.FillRectangle(b, bx0, t1, bx1 - bx0, b1 - t1);
                        g.FillRectangle(b, bx0, t2, bx1 - bx0, b2 - t2);
                    }
                }
                foreach (var sg in segs) {                   // the type, at the top of the lower panel
                    if (sg.Item3 == 'D') continue;
                    float bx0 = X(sg.Item1 / 60), bx1 = Math.Min(x1, X(sg.Item2 / 60));
                    string tl = sg.Item4;
                    if (g.MeasureString(tl, fSmall).Width > bx1 - bx0 - 4) tl = tl.Length > 3 ? tl.Substring(0, 3) : tl;
                    if (g.MeasureString(tl, fSmall).Width > bx1 - bx0 - 4) continue;
                    g.DrawString(tl, fSmall, sg.Item4 == "Blitzkrieg" ? bText : bDim, bx0 + 2, t2 + 2);
                }
                float lastLbl = -1000; string lastDay = "";
                for (int i = 0; i < pt.Count; i++) {
                    if (pd[i] == "" || pd[i] == lastDay) continue;
                    float x = X(Math.Max(0, pt[i]) / 60);
                    lastDay = pd[i];
                    if (x - lastLbl < 34 || x > x1 - 20) continue;
                    g.DrawString("D" + pd[i], fSmall, bDim, x + 2, t1 + 2);
                    lastLbl = x;
                }
                // legend, right of the "+N rebirths" line
                float lx = x1;
                foreach (var it in new[] { Tuple.Create("eclipse", cEclipse), Tuple.Create("blitzkrieg", cBlitz), Tuple.Create("night (spawns)", cNight), Tuple.Create("day (no spawns)", cDay) }) {
                    SizeF ls = g.MeasureString(it.Item1, fSmall);
                    lx -= ls.Width;
                    g.DrawString(it.Item1, fSmall, bDim, lx, 42);
                    lx -= 16;
                    using (var b = new SolidBrush(it.Item2)) g.FillRectangle(b, lx, 45, 12, 12);
                    using (var p = new Pen(dim, 1f)) g.DrawRectangle(p, lx, 45, 12, 12);
                    lx -= 14;
                }
                g.SmoothingMode = SmoothingMode.AntiAlias;
            }

            // headline
            g.DrawString("Rebirths  " + Num(avg) + "/min  ·  " + Num(avg * 60) + "/h", fBig, bGreen, L - 4, 14);
            g.DrawString("Ascensions  " + Num(ascs / mins) + "/min  ·  " + Num(ascs / mins * 60) + "/h", fBig, bPurple, 500, 14);
            g.DrawString("+" + rebs.ToString("0", CI) + " rebirths and +" + ascs.ToString("0", CI) + " ascensions in " + Clock(mins), fSmall, bDim, L - 2, 42);

            // panel 1: rebirths per minute
            g.DrawString("REBIRTHS PER MINUTE  (each bar = " + Clock(slice) + ")", fMid, bDim, L - 2, 70);
            double top1 = NiceTop(Math.Max(peak, avg) * 1.1);
            for (int i = 0; i <= 4; i++) {
                float y = b1 - (b1 - t1) * i / 4f;
                g.DrawLine(pGrid, x0, y, x1, y);
                g.DrawString((top1 * i / 4).ToString("0.##", CI), fSmall, bDim, new RectangleF(0, y - 9, L - 8, 18), right);
            }
            g.SmoothingMode = SmoothingMode.None;
            using (var bBar = new SolidBrush(pt.Count > 0 ? Color.FromArgb(185, green) : green))   // (see-through over the day/night bands)
            foreach (var b in bars) {
                float bx0 = X(b[0]) + 2, bx1 = X(b[1]) - 2, h = (float)((b1 - t1) * b[2] / top1);
                if (bx1 - bx0 < 1) bx1 = bx0 + 1;
                if (h > 0) g.FillRectangle(bBar, bx0, b1 - h, bx1 - bx0, h);
            }
            g.SmoothingMode = SmoothingMode.AntiAlias;
            foreach (double s in at) g.DrawLine(pAsc, X(s / 60), t1, X(s / 60), b1);
            float ya = (float)(b1 - (b1 - t1) * avg / top1);
            g.DrawLine(pAvg, x0, ya, x1, ya);
            string lbl = "avg " + Num(avg) + "/min";
            SizeF sz = g.MeasureString(lbl, fSmall);
            using (var bBg = new SolidBrush(bg)) g.FillRectangle(bBg, x1 - sz.Width - 8, ya - sz.Height / 2 - 1, sz.Width + 8, sz.Height + 2);
            g.DrawString(lbl, fSmall, bText, x1 - sz.Width - 4, ya - sz.Height / 2);

            // panel 2: ascensions so far
            g.DrawString("ASCENSIONS THIS RUN", fMid, bDim, L - 2, 372);
            double step2 = Math.Max(1, Math.Ceiling(ascs / 4.0));     // whole ascensions per grid line
            int rows = (int)Math.Max(1, Math.Ceiling(ascs / step2));
            double top2 = rows * step2;
            for (int i = 0; i <= rows; i++) {
                float y = b2 - (b2 - t2) * i / rows;
                g.DrawLine(pGrid, x0, y, x1, y);
                g.DrawString((step2 * i).ToString("0", CI), fSmall, bDim, new RectangleF(0, y - 9, L - 8, 18), right);
            }
            var pts = new List<PointF> { new PointF(x0, b2) };
            double prev = 0;
            for (int i = 0; i < at.Count; i++) {
                float x = X(at[i] / 60);
                pts.Add(new PointF(x, (float)(b2 - (b2 - t2) * prev / top2)));
                prev = av[i];
                pts.Add(new PointF(x, (float)(b2 - (b2 - t2) * prev / top2)));
            }
            pts.Add(new PointF(x1, (float)(b2 - (b2 - t2) * prev / top2)));
            g.DrawLines(pLine, pts.ToArray());
            for (int i = 0; i < at.Count; i++) {
                float x = X(at[i] / 60), y = (float)(b2 - (b2 - t2) * av[i] / top2);
                g.FillEllipse(bPurple, x - 4, y - 4, 8, 8);
            }
            if (at.Count == 0) g.DrawString("no ascensions yet", fSmall, bDim, x0 + 8, b2 - 22);

            // time axis
            double tick = Pick(mins, 8, new double[] { 1, 2, 5, 10, 15, 30, 60, 120, 180, 240, 360, 480, 720 });
            for (double m = 0; m <= mins + 1e-9; m += tick) {
                float x = X(m);
                g.DrawLine(pGrid, x, b2, x, b2 + 5);
                g.DrawString(Clock(m), fSmall, bDim, new RectangleF(x - 40, b2 + 8, 80, 18), centre);
            }

            // rebirths per minute in each kind of phase (best first), with the time spent in it
            if (kinds.Count > 0) {
                kinds.Sort((p, q) => (kReb[q] / Math.Max(kMin[q], 1e-9)).CompareTo(kReb[p] / Math.Max(kMin[p], 1e-9)));
                float tx = L - 2, ty = 540;
                g.DrawString("REBIRTHS/MIN BY PHASE", fMid, bDim, tx, ty);
                tx += g.MeasureString("REBIRTHS/MIN BY PHASE", fMid).Width + 12;
                foreach (string k in kinds) {
                    if (kMin[k] < 0.5) continue;                     // (a few seconds say nothing)
                    string v = Num(kReb[k] / kMin[k]), t = " (" + Clock(kMin[k]) + ")";
                    float wk = g.MeasureString(k + " ", fMid).Width, wv = g.MeasureString(v, fMid).Width, wt = g.MeasureString(t, fSmall).Width;
                    if (tx + wk + wv + wt > x1) break;
                    g.DrawString(k + " ", fMid, k == "Blitzkrieg" ? bText : bDim, tx, ty);
                    g.DrawString(v, fMid, bGreen, tx + wk, ty);
                    g.DrawString(t, fSmall, bDim, tx + wk + wv, ty + 1);
                    tx += wk + wv + wt + 18;
                }
            }
            bmp.Save(png, ImageFormat.Png);
        }
        return "OK";
    }
}
"@

# The macro's Graphs window (picture graphs, drawn to the size asked for), from its
# daily logs (data\logs\*.log + data\unsungfield_macro.log) and the run history:
#   asc       time per ascension (each one from the ascension before, in the same run)
#   days      the in-game day over one date (opt = yyyy-MM-dd, "" = the latest), with
#             the resets to day 1, deaths, rejoins and ascensions marked
#   rebirths  rebirths per day and per hour of each run (from the history csv)
#   history   per day: ascensions, hours run, resets / rejoins / deaths
# opt for asc / rebirths / history: "7" / "30" = the last N days, else everything.
# Answer: "OK dates=<yyyy-MM-dd,...>" (the dates with day readings, newest first).
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Collections.Generic; using System.Drawing; using System.Drawing.Drawing2D;
using System.Drawing.Imaging; using System.Drawing.Text; using System.Globalization; using System.IO;
using System.Text; using System.Text.RegularExpressions;
public static class UfGraphs {
    static readonly CultureInfo CI = CultureInfo.InvariantCulture;
    class Ev { public DateTime T; public char K; public int N; public char P; }
    // K: S started, X stopped, A ascended (N = count), P day panel (N = day, P = D/N/E),
    // D died (N = day), L low-day restart (N = the low day), J rejoin, . anything else
    static List<Ev> ev = new List<Ev>();
    static List<DateTime[]> runs = new List<DateTime[]>();     // [start, end] while the macro ran
    static float u = 1;
    static Font fT, fM, fS;
    static Color C(int rgb) { return Color.FromArgb(255, (rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255); }
    static readonly Color Bg = C(0x2B2D31), GridC = C(0x3F4147), TextC = C(0xDBDEE1), DimC = C(0x949BA4),
        GreenC = C(0x57F287), PurpleC = C(0xB57BFF), AmberC = C(0xF0B232), RedC = C(0xF23F43), BlueC = C(0x7A8CFF),
        TealC = C(0x4FB3CC), DayC = C(0x4A4630), NightC = C(0x1A1C2A), EclipseC = C(0x4A2A5E);

    static readonly Regex RLine = new Regex(@"^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)  (.*)");
    static readonly Regex RAsc = new Regex(@"^ascended -> (\d+)/");
    static readonly Regex RDay = new Regex(@"^day panel: Day (\d+)\s+\S\s+(Day|Night|Eclipse)");
    static readonly Regex RDied = new Regex(@"^died on Day (\d+)");
    static readonly Regex RLow = new Regex(@"^low day: day (\d+) is below .*MAIN MENU");
    static readonly Regex RRejoin = new Regex(@"^rejoin: (.+?) - going through");

    static void Add(DateTime t, char k, int n, char p) { var e = new Ev(); e.T = t; e.K = k; e.N = n; e.P = p; ev.Add(e); }

    static void Load(string logDir, string curLog, bool running) {
        ev = new List<Ev>(); runs = new List<DateTime[]>();
        var files = new List<string>();
        if (Directory.Exists(logDir)) { var a = Directory.GetFiles(logDir, "unsungfield_*.log"); Array.Sort(a, StringComparer.OrdinalIgnoreCase); files.AddRange(a); }
        if (File.Exists(curLog)) files.Add(curLog);
        foreach (string f in files) {
            string[] lines;
            try { lines = File.ReadAllLines(f, Encoding.UTF8); } catch { continue; }
            foreach (string raw in lines) {
                Match m = RLine.Match(raw.TrimStart('\uFEFF')), x;
                DateTime t;
                if (!m.Success || !DateTime.TryParseExact(m.Groups[1].Value, "yyyy-MM-dd HH:mm:ss", CI, DateTimeStyles.None, out t)) continue;
                string s = m.Groups[2].Value;
                if (s.StartsWith("started")) Add(t, 'S', 0, ' ');
                else if (s.StartsWith("stopped after")) Add(t, 'X', 0, ' ');
                else if ((x = RAsc.Match(s)).Success) Add(t, 'A', int.Parse(x.Groups[1].Value), ' ');
                else if ((x = RDay.Match(s)).Success) Add(t, 'P', int.Parse(x.Groups[1].Value), x.Groups[2].Value[0]);
                else if ((x = RDied.Match(s)).Success) Add(t, 'D', int.Parse(x.Groups[1].Value), ' ');
                else if ((x = RLow.Match(s)).Success) Add(t, 'L', int.Parse(x.Groups[1].Value), ' ');
                else if ((x = RRejoin.Match(s)).Success && !x.Groups[1].Value.StartsWith("low-day")) Add(t, 'J', 0, ' ');
                else Add(t, '.', 0, ' ');
            }
        }
        // (files in date order, lines in time order: a stable sort only tidies any overlap)
        var idx = new Dictionary<Ev, int>();
        for (int i = 0; i < ev.Count; i++) idx[ev[i]] = i;
        ev.Sort((a, b) => { int c = a.T.CompareTo(b.T); return c != 0 ? c : idx[a].CompareTo(idx[b]); });
        // runs: "started" to "stopped" (a start without a stop - closed, crashed - ends at its last line)
        bool open = false; DateTime from = DateTime.MinValue, last = DateTime.MinValue;
        foreach (var e in ev) {
            if (e.K == 'S') { if (open) runs.Add(new[] { from, last }); open = true; from = e.T; }
            else if (e.K == 'X' && open) { runs.Add(new[] { from, e.T }); open = false; }
            last = e.T;
        }
        if (open) runs.Add(new[] { from, running ? DateTime.Now : last });
    }

    static int RunOf(DateTime t) { for (int i = 0; i < runs.Count; i++) if (t >= runs[i][0] && t <= runs[i][1]) return i; return -1; }
    static double RunSeconds(DateTime a, DateTime b) {
        double s = 0;
        foreach (var r in runs) { DateTime x = r[0] > a ? r[0] : a, y = r[1] < b ? r[1] : b; if (y > x) s += (y - x).TotalSeconds; }
        return s;
    }
    static int Count(char k, DateTime a, DateTime b) { int n = 0; foreach (var e in ev) if (e.K == k && e.T > a && e.T <= b) n++; return n; }
    static DateTime From(string opt) { int n; return int.TryParse(opt, out n) && n > 0 ? DateTime.Today.AddDays(1 - n) : DateTime.MinValue; }
    static string RangeNote(string opt) { int n; return int.TryParse(opt, out n) && n > 0 ? "  ·  last " + n + " days" : ""; }

    // ---- text and numbers
    static string Dur(double sec) {
        long s = (long)Math.Round(Math.Max(0, sec)), m = s / 60;
        if (s >= 3600) { long mm = (long)Math.Round(s / 60.0); return (mm / 60) + "h " + (mm % 60).ToString("00") + "m"; }
        return m > 0 ? m + "m " + (s % 60).ToString("00") + "s" : s + "s";
    }
    static string Short(double sec) {
        long m = (long)Math.Round(Math.Max(0, sec) / 60);
        return m >= 60 ? (m / 60) + "h" + (m % 60).ToString("00") : m + "m";
    }
    static string Num(double v) { return v >= 100 ? v.ToString("#,0", CI) : v >= 10 ? v.ToString("0.0", CI) : v.ToString("0.##", CI); }
    static double NiceTop(double v) {
        if (v <= 0) return 1;
        double p = Math.Pow(10, Math.Floor(Math.Log10(v)));
        foreach (double k in new double[] { 1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10 }) if (k * p >= v) return k * p;
        return 10 * p;
    }
    static double Pick(double span, int most, double[] steps) { foreach (double s in steps) if (span / s <= most) return s; return steps[steps.Length - 1]; }
    // a round step for an axis of `rows` steps that reaches `max` (whole numbers only: no 2.5)
    static double Step(double max, int rows, bool whole) {
        double raw = Math.Max(max, 1e-9) / rows, p = Math.Pow(10, Math.Floor(Math.Log10(raw)));
        foreach (double k in whole ? new double[] { 1, 2, 5, 10 } : new double[] { 1, 2, 2.5, 5, 10 }) if (k * p >= raw) return whole ? Math.Max(1, Math.Ceiling(k * p)) : k * p;
        return 10 * p;
    }
    static float Wd(Graphics g, string s, Font f) { return g.MeasureString(s, f).Width; }
    static void Str(Graphics g, string s, Font f, Color c, float x, float y) { using (var b = new SolidBrush(c)) g.DrawString(s, f, b, x, y); }
    static void StrC(Graphics g, string s, Font f, Color c, float cx, float y) { Str(g, s, f, c, cx - Wd(g, s, f) / 2, y); }
    static void StrR(Graphics g, string s, Font f, Color c, float rx, float cy) { Str(g, s, f, c, rx - Wd(g, s, f), cy - f.Height / 2f); }
    static void Title(Graphics g, string title, string sub) {
        Str(g, title, fT, TextC, 20 * u, 12 * u);
        if (sub != "") Str(g, sub, fS, DimC, 21 * u, 40 * u);
    }
    static void Message(Graphics g, int W, int H, string msg) { StrC(g, msg, fM, DimC, W / 2f, H / 2f - 10 * u); }
    // the legend, right-aligned on one row: [colour, label, shape] (shape: b box, l line, d dashes, x cross, v triangle, o dot)
    static void Legend(Graphics g, float right, float y, object[][] items) {
        float x = right;
        for (int i = items.Length - 1; i >= 0; i--) {
            Color c = (Color)items[i][0]; string lbl = (string)items[i][1], sh = (string)items[i][2];
            x -= Wd(g, lbl, fS); Str(g, lbl, fS, DimC, x, y); x -= 18 * u;
            float cx = x + 6 * u, cy = y + fS.Height / 2f;
            Mark(g, sh, c, cx, cy);
            x -= 14 * u;
        }
    }
    static void Mark(Graphics g, string sh, Color c, float cx, float cy) {
        float r = 6 * u;
        using (var b = new SolidBrush(c)) using (var p = new Pen(c, 2.5f * u)) {
            if (sh == "b") { g.FillRectangle(b, cx - r, cy - r, 2 * r, 2 * r); using (var pd = new Pen(DimC, 1f)) g.DrawRectangle(pd, cx - r, cy - r, 2 * r, 2 * r); }
            else if (sh == "l") g.DrawLine(p, cx - r, cy, cx + r, cy);
            else if (sh == "d") { p.Width = 1.5f * u; p.DashStyle = DashStyle.Dot; g.DrawLine(p, cx, cy - r, cx, cy + r); }
            else if (sh == "x") { p.Width = 2f * u; g.DrawLine(p, cx - r * .7f, cy - r * .7f, cx + r * .7f, cy + r * .7f); g.DrawLine(p, cx - r * .7f, cy + r * .7f, cx + r * .7f, cy - r * .7f); }
            else if (sh == "v") g.FillPolygon(b, new[] { new PointF(cx - r, cy - r * .7f), new PointF(cx + r, cy - r * .7f), new PointF(cx, cy + r * .8f) });
            else if (sh == "a") { p.Width = 1.5f * u; p.DashStyle = DashStyle.Dash; g.DrawLine(p, cx - r - 2 * u, cy, cx + r + 2 * u, cy); }
            else if (sh == "o") g.FillEllipse(b, cx - r * .7f, cy - r * .7f, r * 1.4f, r * 1.4f);
        }
    }
    // horizontal grid lines with their values on the left
    static void YGrid(Graphics g, float x0, float x1, float top, float bot, double max, int rows, Func<double, string> fmt) {
        using (var p = new Pen(GridC, 1f))
        for (int i = 0; i <= rows; i++) {
            float y = bot - (bot - top) * i / rows;
            g.DrawLine(p, x0, y, x1, y);
            StrR(g, fmt(max * i / rows), fS, DimC, x0 - 6 * u, y);
        }
    }
    // bars across [x0, x1]: one per value, a label above each that fits; returns each bar's centre
    static float[] Bars(Graphics g, float x0, float x1, float top, float bot, double[] v, double max, Color[] cols, string[] labels) {
        int n = v.Length; float slot = (x1 - x0) / Math.Max(1, n), bw = Math.Max(1f, Math.Min(slot * 0.7f, 64 * u));
        var cx = new float[n];
        for (int i = 0; i < n; i++) {
            cx[i] = x0 + slot * (i + 0.5f);
            float h = (float)((bot - top) * Math.Min(1, v[i] / max));
            using (var b = new SolidBrush(cols[i])) if (h > 0) g.FillRectangle(b, cx[i] - bw / 2, bot - h, bw, h);
            if (labels != null && labels[i] != "" && Wd(g, labels[i], fS) <= slot - 2 * u) {
                float lw = Wd(g, labels[i], fS), ly = bot - h - fS.Height - 1 * u;
                using (var bb = new SolidBrush(Bg)) g.FillRectangle(bb, cx[i] - lw / 2, ly + 2 * u, lw, fS.Height - 3 * u);   // (an average line can't run through it)
                StrC(g, labels[i], fS, TextC, cx[i], ly);
            }
        }
        return cx;
    }
    // labels under bars, every k-th so they don't run into each other; a second dimmer row too
    static void XLabels(Graphics g, float[] cx, float y, string[] top, string[] second) {
        float lastR = -1e9f, last2 = -1e9f; string prev2 = null;
        for (int i = 0; i < cx.Length; i++) {
            float w = Wd(g, top[i], fS);
            if (cx[i] - w / 2 > lastR + 6 * u) { StrC(g, top[i], fS, DimC, cx[i], y); lastR = cx[i] + w / 2; }
            if (second != null && second[i] != "" && second[i] != prev2) {
                float w2 = Wd(g, second[i], fS);
                if (cx[i] - w2 / 2 > last2 + 6 * u) { StrC(g, second[i], fS, TextC, cx[i], y + fS.Height + 2 * u); last2 = cx[i] + w2 / 2; prev2 = second[i]; }
            }
        }
    }
    static void AvgLine(Graphics g, float x0, float x1, float y) {
        using (var p = new Pen(Color.FromArgb(200, TextC), 1.5f * u)) { p.DashStyle = DashStyle.Dash; g.DrawLine(p, x0, y, x1, y); }
    }

    public static string Draw(string kind, string png, int W, int H, double scale, string opt, string logDir, string curLog, string hist, bool running) {
        u = (float)Math.Max(0.5, scale);
        Load(logDir, curLog, running);
        var dates = new List<string>();
        foreach (var e in ev) if (e.K == 'P') { string d = e.T.ToString("yyyy-MM-dd", CI); if (dates.Count == 0 || dates[dates.Count - 1] != d) dates.Add(d); }
        dates.Reverse();
        using (var bmp = new Bitmap(W, H))
        using (var g = Graphics.FromImage(bmp)) {
            g.Clear(Bg);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            fT = new Font("Segoe UI Semibold", 17f * u, GraphicsUnit.Pixel);
            fM = new Font("Segoe UI Semibold", 13f * u, GraphicsUnit.Pixel);
            fS = new Font("Segoe UI", 12f * u, GraphicsUnit.Pixel);
            try {
                if (kind == "asc") DrawAsc(g, W, H, opt);
                else if (kind == "days") DrawDays(g, W, H, opt);
                else if (kind == "rebirths") DrawRebirths(g, W, H, opt, hist);
                else if (kind == "history") DrawHistory(g, W, H, opt);
                else return "ERROR unknown graph '" + kind + "'";
            } finally { fT.Dispose(); fM.Dispose(); fS.Dispose(); }
            bmp.Save(png, ImageFormat.Png);
        }
        return "OK dates=" + string.Join(",", dates.ToArray());
    }

    // ---- time per ascension: each one from the ascension before it, when both were in
    // the same run (across a stop the game kept going on its own, so that time says nothing)
    static void DrawAsc(Graphics g, int W, int H, string opt) {
        DateTime from = From(opt);
        var t = new List<DateTime>(); var gap = new List<double>(); var reset = new List<int>();
        Ev prev = null;
        foreach (var e in ev) {
            if (e.K != 'A') continue;
            int r = RunOf(e.T);
            if (prev != null && e.T >= from && r >= 0 && r == RunOf(prev.T)) {
                t.Add(e.T); gap.Add((e.T - prev.T).TotalSeconds); reset.Add(Count('L', prev.T, e.T));
            }
            prev = e;
        }
        int n = t.Count;
        if (n == 0) {
            Title(g, "TIME PER ASCENSION", "");
            Message(g, W, H, "No ascensions to time" + (from > DateTime.MinValue ? " in this range" : "") + " yet: it takes two in one run.");
            return;
        }
        double sum = 0, mn = 1e18, mx = 0; int withReset = 0;
        for (int i = 0; i < n; i++) { sum += gap[i]; mn = Math.Min(mn, gap[i]); mx = Math.Max(mx, gap[i]); if (reset[i] > 0) withReset++; }
        double avg = sum / n;
        Title(g, "TIME PER ASCENSION", n + " timed  ·  average " + Dur(avg) + "  ·  fastest " + Dur(mn) + "  ·  slowest " + Dur(mx)
            + (withReset > 0 ? "  ·  " + withReset + " with a reset to day 1 in between" : "") + RangeNote(opt));
        Legend(g, W - 24 * u, 66 * u, new[] { new object[] { PurpleC, "no reset in between", "b" }, new object[] { AmberC, "a reset to day 1 in between", "b" },
            new object[] { TextC, "average " + Short(avg), "a" } });
        float x0 = 70 * u, x1 = W - 24 * u, top = 100 * u, bot = H - 50 * u;
        double stepMin = 180;
        foreach (double s in new double[] { 5, 10, 15, 20, 30, 45, 60, 90, 120, 180 }) if (s * 4 >= mx / 60 * 1.1) { stepMin = s; break; }
        double topMin = stepMin * 4;
        YGrid(g, x0, x1, top, bot, topMin * 60, 4, s => Short(s));
        var v = new double[n]; var cols = new Color[n]; var lbl = new string[n]; var l1 = new string[n]; var l2 = new string[n];
        for (int i = 0; i < n; i++) {
            v[i] = gap[i] / 60; cols[i] = reset[i] > 0 ? AmberC : PurpleC; lbl[i] = Short(gap[i]);
            l1[i] = t[i].ToString("HH:mm", CI); l2[i] = t[i].ToString("MMM d", CI);
        }
        AvgLine(g, x0, x1, (float)(bot - (bot - top) * avg / 60 / topMin));     // (under the bars: their labels stay clear)
        var cx = Bars(g, x0, x1, top, bot, v, topMin, cols, lbl);
        XLabels(g, cx, bot + 4 * u, l1, l2);
    }

    // ---- the in-game day through one date
    static void DrawDays(Graphics g, int W, int H, string opt) {
        DateTime d0;
        if (!DateTime.TryParseExact(opt, "yyyy-MM-dd", CI, DateTimeStyles.None, out d0)) {
            d0 = DateTime.MinValue;
            foreach (var e in ev) if (e.K == 'P') d0 = e.T.Date;
        }
        DateTime d1 = d0.AddDays(1);
        var P = new List<Ev>();
        foreach (var e in ev) if (e.K == 'P' && e.T >= d0 && e.T < d1) P.Add(e);
        if (P.Count == 0) {
            Title(g, "DAY PROGRESS", "");
            Message(g, W, H, d0 == DateTime.MinValue ? "No day readings in the logs yet." : "No day readings on " + d0.ToString("ddd d MMM", CI) + ".");
            return;
        }
        // not drawn: misreads put right by the next look (11:56 "Day 7" for 70), and the
        // low day that started a restart (it's marked as the reset instead)
        var keep = new List<Ev>();
        for (int i = 0; i < P.Count; i++) {
            Ev e = P[i];
            if (i > 0 && i + 1 < P.Count && (P[i + 1].T - e.T).TotalSeconds <= 20 && P[i + 1].N == P[i - 1].N && e.N != P[i - 1].N) continue;
            bool low = false;
            foreach (var l in ev) if (l.K == 'L' && l.T >= e.T && (l.T - e.T).TotalSeconds <= 60 && l.N == e.N) { low = true; break; }
            if (!low) keep.Add(e);
        }
        if (keep.Count == 0) keep.Add(P[P.Count - 1]);
        // the time shown: while the macro ran that date
        DateTime xs = keep[0].T, xe = keep[keep.Count - 1].T;
        foreach (var r in runs) {
            if (r[1] <= d0 || r[0] >= d1 || RunSeconds(r[0], r[1]) < 1) continue;
            DateTime a = r[0] < d0 ? d0 : r[0], b = r[1] > d1 ? d1 : r[1];
            bool any = false; foreach (var e in keep) if (e.T >= a && e.T <= b) { any = true; break; }
            if (!any) continue;                     // (a run with no readings: the macro before day reading came in)
            if (a < xs) xs = a; if (b > xe) xe = b;
        }
        if ((xe - xs).TotalMinutes < 10) xe = xs.AddMinutes(10);
        double span = (xe - xs).TotalSeconds;
        int lo = int.MaxValue, hi = int.MinValue, resets = 0, deaths = 0, rejoins = 0, ascs = 0;
        foreach (var e in keep) { lo = Math.Min(lo, e.N); hi = Math.Max(hi, e.N); }
        foreach (var e in ev) {
            if (e.T < xs || e.T > xe) continue;
            if (e.K == 'L') resets++; else if (e.K == 'J') rejoins++; else if (e.K == 'A') ascs++;
            else if (e.K == 'D') { deaths++; lo = Math.Min(lo, e.N); hi = Math.Max(hi, e.N); }
        }
        Title(g, "DAY PROGRESS  ·  " + d0.ToString("ddd d MMM", CI), "Highest day " + hi + "  ·  " + resets + " reset" + (resets == 1 ? "" : "s") + " to day 1  ·  "
            + deaths + " death" + (deaths == 1 ? "" : "s") + " logged  ·  " + ascs + " ascension" + (ascs == 1 ? "" : "s") + "  ·  " + rejoins + " rejoin" + (rejoins == 1 ? "" : "s"));
        Legend(g, W - 24 * u, 66 * u, new[] { new object[] { DayC, "day", "b" }, new object[] { NightC, "night", "b" }, new object[] { EclipseC, "eclipse", "b" },
            new object[] { TextC, "in-game day", "l" }, new object[] { AmberC, "reset to day 1", "v" }, new object[] { RedC, "died", "x" },
            new object[] { BlueC, "rejoin", "o" }, new object[] { PurpleC, "ascension", "d" } });
        float x0 = 64 * u, x1 = W - 24 * u, top = 100 * u, bot = H - 34 * u;
        double step = Pick(Math.Max(1, hi - lo + 2), 7, new double[] { 1, 2, 5, 10, 20, 25, 50, 100 });
        double ylo = Math.Floor((lo - 1) / step) * step, yhi = Math.Ceiling((hi + 1) / step) * step;
        if (ylo < 0) ylo = 0;
        Func<DateTime, float> X = tt => (float)(x0 + (x1 - x0) * (tt - xs).TotalSeconds / span);
        Func<double, float> Y = nn => (float)(bot - (bot - top) * (nn - ylo) / (yhi - ylo));
        // where each reading's stretch ends: the next reading, a reset, or the run's end
        Func<int, DateTime> EndOf = i => {
            DateTime a = keep[i].T, b = i + 1 < keep.Count ? keep[i + 1].T : xe;
            foreach (var e in ev) if (e.K == 'L' && e.T > a && e.T < b) { b = e.T; break; }
            int r = RunOf(a);
            if (r >= 0 && runs[r][1] < b) b = runs[r][1];
            return b > xe ? xe : b;
        };
        // bands: day / night / eclipse
        g.SmoothingMode = SmoothingMode.None;
        for (int i = 0; i < keep.Count; i++) {
            float a = X(keep[i].T < xs ? xs : keep[i].T), b = X(EndOf(i));
            if (b <= a) continue;
            using (var br = new SolidBrush(keep[i].P == 'D' ? DayC : keep[i].P == 'E' ? EclipseC : NightC)) g.FillRectangle(br, a, top, b - a, bot - top);
        }
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using (var p = new Pen(GridC, 1f))
        for (double n = ylo; n <= yhi + 1e-9; n += step) g.DrawLine(p, x0, Y(n), x1, Y(n));
        for (double n = ylo; n <= yhi + 1e-9; n += step) StrR(g, n.ToString("0", CI), fS, DimC, x0 - 6 * u, Y(n));
        // the time axis
        double tick = Pick(span / 60, 10, new double[] { 5, 10, 15, 30, 60, 120, 180, 240 }) * 60;
        DateTime t0 = xs.Date.AddSeconds(Math.Ceiling((xs - xs.Date).TotalSeconds / tick) * tick);
        using (var p = new Pen(GridC, 1f))
        for (DateTime tt = t0; tt <= xe; tt = tt.AddSeconds(tick)) {
            float x = X(tt);
            g.DrawLine(p, x, bot, x, bot + 5 * u);
            StrC(g, tt.ToString("HH:mm", CI), fS, DimC, x, bot + 8 * u);
        }
        // ascensions: dotted lines, their count on top
        float lastA = -1e9f;
        using (var p = new Pen(Color.FromArgb(210, PurpleC), 1.5f * u)) {
            p.DashStyle = DashStyle.Dot;
            foreach (var e in ev) {
                if (e.K != 'A' || e.T < xs || e.T > xe) continue;
                float x = X(e.T);
                g.DrawLine(p, x, top, x, bot);
                string s = "A" + e.N;
                if (x - Wd(g, s, fS) / 2 > lastA + 4 * u) { StrC(g, s, fS, PurpleC, x, top - fS.Height - 1 * u); lastA = x + Wd(g, s, fS) / 2; }
            }
        }
        // the day, a step line (broken at resets and where the macro wasn't running)
        using (var p = new Pen(TextC, 2.5f * u)) {
            p.LineJoin = LineJoin.Round;
            for (int i = 0; i < keep.Count; i++) {
                DateTime a = keep[i].T < xs ? xs : keep[i].T, b = EndOf(i);
                float y = Y(keep[i].N);
                g.DrawLine(p, X(a), y, X(b), y);
                if (i + 1 < keep.Count && b == keep[i + 1].T) g.DrawLine(p, X(b), y, X(b), Y(keep[i + 1].N));
            }
        }
        // resets, deaths, rejoins
        foreach (var e in ev) {
            if (e.T < xs || e.T > xe) continue;
            float x = X(e.T);
            if (e.K == 'L') {
                using (var p = new Pen(Color.FromArgb(170, AmberC), 1.5f * u)) { p.DashStyle = DashStyle.Dash; g.DrawLine(p, x, top, x, bot); }
                Mark(g, "v", AmberC, x, bot - 8 * u);
            } else if (e.K == 'D') Mark(g, "x", RedC, x, Y(e.N));
            else if (e.K == 'J') Mark(g, "o", BlueC, x, bot - 8 * u);
        }
    }

    // ---- rebirths: per day, and per hour of each run (the macro's history of ended runs)
    static void DrawRebirths(Graphics g, int W, int H, string opt, string hist) {
        DateTime from = From(opt);
        var end = new List<DateTime>(); var rt = new List<double>(); var reb = new List<double>();
        if (File.Exists(hist)) {
            var re = new Regex(@"^(\d{14}),(\d+),(\d+),(\d+),");
            foreach (string line in File.ReadAllLines(hist)) {
                Match m = re.Match(line.TrimStart('\uFEFF'));
                DateTime t;
                if (!m.Success || !DateTime.TryParseExact(m.Groups[1].Value, "yyyyMMddHHmmss", CI, DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out t)) continue;
                t = t.ToLocalTime();
                if (t < from) continue;
                end.Add(t); rt.Add(double.Parse(m.Groups[2].Value, CI)); reb.Add(double.Parse(m.Groups[4].Value, CI));
            }
        }
        if (end.Count == 0) {
            Title(g, "REBIRTHS", "");
            Message(g, W, H, "No finished runs" + (from > DateTime.MinValue ? " in this range" : "") + " yet: a run is added when it's stopped.");
            return;
        }
        double tr = 0, tt = 0; foreach (double v in reb) tr += v; foreach (double v in rt) tt += v;
        Title(g, "REBIRTHS", end.Count + " finished run" + (end.Count == 1 ? "" : "s") + "  ·  +" + tr.ToString("#,0", CI) + " rebirths in " + Dur(tt)
            + "  ·  " + Num(tr / Math.Max(1, tt) * 3600) + " per hour" + RangeNote(opt) + "  (the run going now is added when it stops)");
        float x0 = 70 * u, x1 = W - 24 * u, top1 = 100 * u, bot2 = H - 50 * u;
        float bot1 = top1 + (bot2 - top1 - 60 * u) * 0.45f, top2 = bot1 + 60 * u;
        // per day (by the day each run ended)
        var days = new List<DateTime>(); var per = new List<double>();
        for (DateTime d = end[0].Date; d <= end[end.Count - 1].Date; d = d.AddDays(1)) { days.Add(d); per.Add(0); }
        for (int i = 0; i < end.Count; i++) per[(int)(end[i].Date - days[0]).TotalDays] += reb[i];
        double mx1 = 0; foreach (double v in per) mx1 = Math.Max(mx1, v);
        double top1v = Step(mx1 * 1.15, 3, true) * 3;
        Str(g, "REBIRTHS EACH DAY  (by the day the run ended)", fM, DimC, x0 - 4 * u, top1 - 26 * u);
        YGrid(g, x0, x1, top1, bot1, top1v, 3, v => Num(v));
        var c1 = new Color[days.Count]; var l1 = new string[days.Count]; var x1l = new string[days.Count];
        for (int i = 0; i < days.Count; i++) { c1[i] = GreenC; l1[i] = per[i] > 0 ? per[i].ToString("#,0", CI) : ""; x1l[i] = days[i].ToString("ddd d MMM", CI); }
        var cx1 = Bars(g, x0, x1, top1, bot1, per.ToArray(), top1v, c1, l1);
        XLabels(g, cx1, bot1 + 4 * u, x1l, null);
        // per run (10 minutes or more: shorter ones swing too much to say anything)
        var rx = new List<double>(); var rl = new List<string>(); var r1 = new List<string>(); var r2 = new List<string>();
        for (int i = 0; i < end.Count; i++) {
            if (rt[i] < 600) continue;
            double v = reb[i] / rt[i] * 3600;
            rx.Add(v); rl.Add(Num(v)); r1.Add(Short(rt[i])); r2.Add(end[i].ToString("MMM d", CI));
        }
        Str(g, "REBIRTHS PER HOUR, EACH RUN  (runs of 10 minutes or more; under each: how long it ran)", fM, DimC, x0 - 4 * u, top2 - 26 * u);
        if (rx.Count == 0) { StrC(g, "no runs of 10 minutes or more", fS, DimC, (x0 + x1) / 2, (top2 + bot2) / 2); return; }
        double mx2 = 0, s2 = 0; foreach (double v in rx) { mx2 = Math.Max(mx2, v); s2 += v; }
        double top2v = Step(mx2 * 1.15, 3, true) * 3;
        YGrid(g, x0, x1, top2, bot2, top2v, 3, v => Num(v));
        var c2 = new Color[rx.Count]; for (int i = 0; i < c2.Length; i++) c2[i] = C(0x4CC77A);     // (opaque: the average line goes under)
        AvgLine(g, x0, x1, (float)(bot2 - (bot2 - top2) * (tr / Math.Max(1, tt) * 3600) / top2v));
        var cx2 = Bars(g, x0, x1, top2, bot2, rx.ToArray(), top2v, c2, rl.ToArray());
        XLabels(g, cx2, bot2 + 4 * u, r1.ToArray(), r2.ToArray());
        Legend(g, x1, top2 - 24 * u, new[] { new object[] { TextC, "overall " + Num(tr / Math.Max(1, tt) * 3600) + "/h", "a" } });
    }

    // ---- per day, from the logs: ascensions, hours run, and what went wrong
    static void DrawHistory(Graphics g, int W, int H, string opt) {
        DateTime from = From(opt);
        DateTime first = DateTime.MaxValue, lastD = DateTime.MinValue;
        foreach (var r in runs) { if (r[1] < from) continue; DateTime a = r[0] < from ? from : r[0]; if (a.Date < first) first = a.Date; if (r[1].Date > lastD) lastD = r[1].Date; }
        if (first == DateTime.MaxValue) {
            Title(g, "HISTORY", "");
            Message(g, W, H, "No runs in the logs" + (from > DateTime.MinValue ? " in this range" : "") + " yet.");
            return;
        }
        var days = new List<DateTime>(); var hrs = new List<double>(); var asc = new List<double>();
        var notes = new List<string>(); var lbl = new List<string>();
        double th = 0, ta = 0; int tl = 0, tj = 0, td = 0;
        for (DateTime d = first; d <= lastD; d = d.AddDays(1)) {
            double h = RunSeconds(d, d.AddDays(1)) / 3600;
            int a = Count('A', d, d.AddDays(1)), l = Count('L', d, d.AddDays(1)), j = Count('J', d, d.AddDays(1)), dd = Count('D', d, d.AddDays(1));
            days.Add(d); hrs.Add(h); asc.Add(a); th += h; ta += a; tl += l; tj += j; td += dd;
            var bits = new List<string>();
            if (l > 0) bits.Add(l + " reset" + (l == 1 ? "" : "s"));
            if (dd > 0) bits.Add(dd + " died");
            if (j > 0) bits.Add(j + " rejoin" + (j == 1 ? "" : "s"));
            notes.Add(string.Join(" · ", bits.ToArray()));
            lbl.Add(d.ToString("ddd d MMM", CI));
        }
        Title(g, "HISTORY", days.Count + " day" + (days.Count == 1 ? "" : "s") + "  ·  +" + ta + " ascensions in " + Dur(th * 3600) + " of running  ·  "
            + (th > 0 ? Num(ta / th) : "0") + " per hour  ·  " + tl + " resets to day 1  ·  " + tj + " rejoins" + (td > 0 ? "  ·  " + td + " deaths logged" : "") + RangeNote(opt));
        float x0 = 70 * u, x1 = W - 24 * u, top1 = 100 * u, bot2 = H - 64 * u;
        float bot1 = top1 + (bot2 - top1 - 60 * u) * 0.5f, top2 = bot1 + 60 * u;
        int n = days.Count;
        double mx1 = 1; foreach (double v in asc) mx1 = Math.Max(mx1, v);
        double t1 = Step(mx1 * 1.15, 4, true) * 4;
        Str(g, "ASCENSIONS EACH DAY  (and per hour run)", fM, DimC, x0 - 4 * u, top1 - 26 * u);
        YGrid(g, x0, x1, top1, bot1, t1, 4, v => v.ToString("0", CI));
        var c1 = new Color[n]; var l1 = new string[n];
        for (int i = 0; i < n; i++) { c1[i] = PurpleC; l1[i] = asc[i] > 0 ? asc[i] + (hrs[i] > 0.05 ? "  (" + Num(asc[i] / hrs[i]) + "/h)" : "") : ""; }
        var cx = Bars(g, x0, x1, top1, bot1, asc.ToArray(), t1, c1, l1);
        // (short labels where the long ones don't fit)
        float slot = (x1 - x0) / Math.Max(1, n);
        for (int i = 0; i < n; i++) if (l1[i] != "" && Wd(g, l1[i], fS) > slot - 2 * u) {
            string s = asc[i].ToString("0", CI); float h = (float)((bot1 - top1) * asc[i] / t1);
            if (Wd(g, s, fS) <= slot - 2 * u) StrC(g, s, fS, TextC, cx[i], bot1 - h - fS.Height - 1 * u);
        }
        double mx2 = 1; foreach (double v in hrs) mx2 = Math.Max(mx2, v);
        double t2 = Step(mx2 * 1.15, 4, false) * 4;
        Str(g, "HOURS RUN EACH DAY  (under each: resets to day 1, deaths, rejoins)", fM, DimC, x0 - 4 * u, top2 - 26 * u);
        YGrid(g, x0, x1, top2, bot2, t2, 4, v => v.ToString("0.#", CI) + "h");
        var c2 = new Color[n]; var l2 = new string[n];
        for (int i = 0; i < n; i++) { c2[i] = TealC; l2[i] = hrs[i] > 0 ? Short(hrs[i] * 3600) : ""; }
        Bars(g, x0, x1, top2, bot2, hrs.ToArray(), t2, c2, l2);
        XLabels(g, cx, bot2 + 4 * u, lbl.ToArray(), null);
        float ny = bot2 + 6 * u + fS.Height;
        for (int i = 0; i < n; i++) if (notes[i] != "" && Wd(g, notes[i], fS) <= slot - 4 * u) StrC(g, notes[i], fS, AmberC, cx[i], ny);
    }
}
'@

# "x|y|green" / "x|y|gray" (screen px) for UfPopup's answer, or nothing.
function Format-Popup($r, [int]$ox, [int]$oy) {
    if ($r) { "{0}|{1}|{2}" -f ($ox + $r[0]), ($oy + $r[1]), $(if ($r[2] -eq 1) { "green" } else { "gray" }) }
}

# Checksum of a captured picture's pixels (FNV-1a over its 32-bit pixels): tells
# whether an area changed without reading it (idea from the Unsungrinder macro).
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices;
public static class UfSum {
    public static uint Of(Bitmap bmp) {
        var d = bmp.LockBits(new Rectangle(0, 0, bmp.Width, bmp.Height), ImageLockMode.ReadOnly, PixelFormat.Format32bppRgb);
        try {
            uint h = 2166136261;
            var row = new int[bmp.Width];
            for (int y = 0; y < bmp.Height; y++) {
                Marshal.Copy(d.Scan0 + y * d.Stride, row, 0, bmp.Width);
                foreach (int v in row) { h ^= (uint)(v & 0xFFFFFF); h *= 16777619; }
            }
            return h;
        } finally { bmp.UnlockBits(d); }
    }
}
"@

# A crafting station's open window (G next to a Crafting Station or a workbench): the
# recipe list on the left, the picked recipe on the right. Everything is placed from the
# window's own flat colours (page FBFAF6, cards C9C5BC, picture boxes 3A3840, the picked
# tab EAA51F, CRAFT 2F9E4F), the names are OCR'd, and the "10/3" counts (have / need,
# exactly green or red) are read with the game's pixel font.
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Collections.Generic; using System.Drawing; using System.Drawing.Imaging;
public class UfPanel {
    public int W, H; int[] px;
    public UfPanel(Bitmap b) {
        W = b.Width; H = b.Height; px = new int[W * H];
        var d = b.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        System.Runtime.InteropServices.Marshal.Copy(d.Scan0, px, 0, px.Length); b.UnlockBits(d);
    }
    public bool Is(int x, int y, int rgb, int tol) {
        if (x < 0 || y < 0 || x >= W || y >= H) return false;
        int c = px[y * W + x];
        return Math.Abs((c >> 16 & 255) - (rgb >> 16 & 255)) <= tol && Math.Abs((c >> 8 & 255) - (rgb >> 8 & 255)) <= tol && Math.Abs((c & 255) - (rgb & 255)) <= tol;
    }
    bool Light(int x, int y) { int c = px[y * W + x]; return (c >> 16 & 255) >= 0xF2 && (c >> 8 & 255) >= 0xF2 && (c & 255) >= 0xEC; }
    // runs of one colour along a row, at least min long: {start, end}
    public List<int[]> Runs(int y, int x0, int x1, int rgb, int tol, int min) {
        var r = new List<int[]>(); int s = -1;
        for (int x = x0; x <= x1; x++) {
            bool on = x < x1 && Is(x, y, rgb, tol);
            if (on && s < 0) s = x;
            if (!on && s >= 0) { if (x - s >= min) r.Add(new int[] { s, x - 1 }); s = -1; }
        }
        return r;
    }
    // what lies between the light gaps of a column: {top, bottom}
    public List<int[]> Cards(int x, int y0, int y1, int gap) {
        var r = new List<int[]>(); int s = -1, light = gap;
        for (int y = y0; y <= y1; y++) {
            if (y < y1 && !Light(x, y)) { if (s < 0) s = y; light = 0; continue; }
            light++;
            if (s >= 0 && (light >= gap || y == y1)) { r.Add(new int[] { s, y - light }); s = -1; }
        }
        return r;
    }
    // the ingredients' picture boxes: {left, top, width, height}, left to right, top to bottom
    public List<int[]> Boxes(int x0, int y0, int x1, int y1, int min) {
        var r = new List<int[]>();
        for (int y = y0; y < y1; y++) foreach (var run in Runs(y, x0, x1, 0x3A3840, 6, min)) {
            bool known = false;
            foreach (var b in r) if (run[0] <= b[0] + b[2] && run[1] >= b[0] && y < b[1] + b[3] + 4) known = true;
            if (known) continue;
            int w = run[1] - run[0] + 1, h = 0;
            // (its left edge down to the white frame: the picture can cover parts of it)
            for (int yy = y; yy < y1; yy++) { if (Light(run[0] + 1, yy)) break; h = yy - y + 1; }
            if (h >= w * 3 / 4) r.Add(new int[] { run[0], y, w, Math.Min(h, w + 3) });
        }
        return r;
    }
    // the pixels of a count: exactly its green or its red (edges blend a little), as a picture for UfDigits
    public Bitmap Count(int x0, int y0, int w, int h, out int green, out int red) {
        green = 0; red = 0;
        var b = new Bitmap(w, h, PixelFormat.Format24bppRgb);
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            int px0 = x0 + x, py0 = y0 + y; bool g = Is(px0, py0, 0x5AFF78, 70) && G(px0, py0) >= 165, r = Is(px0, py0, 0xFF5A5A, 60) && R(px0, py0) >= 190;
            if (g) green++; if (r) red++;
            if (g || r) b.SetPixel(x, y, Color.White);
        }
        return b;
    }
    // white text as a picture for UfDigits; edge = only pieces with a black edge round them (it's drawn over a picture)
    public Bitmap White(int x0, int y0, int w, int h, bool edge) {
        var b = new Bitmap(w, h, PixelFormat.Format24bppRgb);
        var on = new bool[w, h]; var seen = new bool[w, h];
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) on[x, y] = Is(x0 + x, y0 + y, 0xFFFFFF, edge ? 60 : 90);
        var st = new Stack<int>(); var pts = new List<int>();
        for (int sy = 0; sy < h; sy++) for (int sx = 0; sx < w; sx++) {
            if (!on[sx, sy] || seen[sx, sy]) continue;
            pts.Clear(); seen[sx, sy] = true; st.Push(sy * w + sx); int ring = 0, dark = 0;
            while (st.Count > 0) {
                int c = st.Pop(), cx = c % w, cy = c / w; pts.Add(c);
                for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
                    int nx = cx + dx, ny = cy + dy;
                    if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
                    if (!on[nx, ny]) { if (dx == 0 || dy == 0) { ring++; if (Is(x0 + nx, y0 + ny, 0, 110)) dark++; } continue; }
                    if (!seen[nx, ny]) { seen[nx, ny] = true; st.Push(ny * w + nx); }
                }
            }
            if (!edge || dark * 10 >= ring * 6) foreach (int c in pts) b.SetPixel(c % w, c / w, Color.White);
        }
        return b;
    }
    // White letters with a black edge on a card, as black on white: the letters (soft edges
    // too) are neutral grey, the card C9C5BC a little yellow.
    public void Letters(Bitmap to, int tx, int ty, int x0, int y0, int w, int h) {
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            if (x0 + x >= W || y0 + y >= H) continue;
            int c = px[(y0 + y) * W + x0 + x], r = c >> 16 & 255, g = c >> 8 & 255, b = c & 255;
            int v = Math.Abs(r - b) <= 4 ? Math.Max(0, Math.Min(255, ((r + g + b) / 3 - 110) * 2)) : 0;
            to.SetPixel(tx + x, ty + y, Color.FromArgb(255 - v, 255 - v, 255 - v));
        }
    }
    // is there a picture in a slot, or only its flat background?
    public bool Filled(int x0, int y0, int w, int h) {
        int n = 0;
        for (int y = y0 + h / 8; y < y0 + h * 7 / 8; y++) for (int x = x0 + w / 8; x < x0 + w * 7 / 8; x++) if (!Is(x, y, 0x3A3840, 10)) n++;
        return n * 12 > w * h;
    }
    // how many pixels are plain white (a button's text when it can be pressed; dimmed otherwise)
    public int Bright(int x0, int y0, int w, int h) {
        int n = 0;
        for (int y = y0; y < y0 + h; y++) for (int x = x0; x < x0 + w; x++) if (Is(x, y, 0xFFFFFF, 12)) n++;
        return n;
    }
    int G(int x, int y) { return px[y * W + x] >> 8 & 255; }
    int R(int x, int y) { return px[y * W + x] >> 16 & 255; }
}
"@

# $src = the window (916 x 562 at 2560x1440), $k = its size compared with that. Lines:
#   title|text   tab|name|x|y|picked   card|name|x|y|ready / missing / locked / ?|whole (1 = not cut off by the list's edge)
#   list|x|y     (the middle of the list, for the wheel)
#   pick|name    ing|name~name|have|need|ok|big  (the name read two ways; have / need -1 = not read;
#                                              ok = 1 green, 0 red; big = 1: a name the game doesn't cut off)
#   qty|n|minus x|y|plus x|y|max x|y          (only recipes you can make many of at once)
#   btn|text|x|y|green
# Nothing when no station's window is there.
function Read-Station($src, [int]$ox, [int]$oy, [double]$k) {
    $S = { param($v) [int][Math]::Round($v * $k) }
    $p = New-Object UfPanel $src
    $ocr = { param($x, $y, $w, $h, $mode, $sc, [switch]$Words)
        $w = [Math]::Min($w, $src.Width - $x); $h = [Math]::Min($h, $src.Height - $y)
        $c = $src.Clone((New-Object System.Drawing.Rectangle $x, $y, $w, $h), $src.PixelFormat)
        try { @(Read-Lines $c $x $y $mode $sc "" -Words:$Words | ForEach-Object { $f = $_ -split '\|'; [pscustomobject]@{ t = $f[0]; x = [int]$f[1]; y = [int]$f[2]; w = [int]$f[3]; h = [int]$f[4] } }) }
        finally { $c.Dispose() } }
    $join = { param($ls) (@($ls | Sort-Object y, x | ForEach-Object { $_.t }) -join " ").Trim() }
    # its frame: the recipe page's and the list's white, and the grey round them
    $ok = 0
    foreach ($q in @(@(340, 450, 0xFBFAF6), @(890, 450, 0xFBFAF6), @(300, 480, 0xFBFAF6), @(310, 300, 0xC9C5BC), @(500, 554, 0xC9C5BC), @(6, 300, 0xC9C5BC))) {
        if ($p.Is((& $S $q[0]), (& $S $q[1]), $q[2], 14)) { $ok++ } }
    if ($ok -lt 5) { return }
    "title|" + (& $join (& $ocr (& $S 8) (& $S 6) (& $S 500) (& $S 30) "light" 2))

    # tabs: the boxes along their top edge, the picked one orange
    $words = & $ocr (& $S 10) (& $S 62) (& $S 298) (& $S 28) "light" 2 -Words
    $ty = & $S 67
    $tabs = @($p.Runs($ty, (& $S 8), (& $S 310), 0xC9C5BC, 12, (& $S 30)) | ForEach-Object { , @($_[0], $_[1], 0) }) +
            @($p.Runs($ty, (& $S 8), (& $S 310), 0xEAA51F, 24, (& $S 30)) | ForEach-Object { , @($_[0], $_[1], 1) })
    foreach ($t in ($tabs | Sort-Object { $_[0] })) {
        $name = & $join ($words | Where-Object { $m = $_.x + $_.w / 2; $m -ge $t[0] -and $m -le $t[1] })
        "tab|{0}|{1}|{2}|{3}" -f $name, ($ox + [int](($t[0] + $t[1]) / 2)), ($oy + (& $S 77)), $t[2]
    }

    # the list's cards
    $lt = & $S 96; $lb = & $S 547; $cx = & $S 278
    $text = & $ocr (& $S 104) $lt (& $S 170) ($lb - $lt) "light" 2
    foreach ($c in $p.Cards($cx, $lt, $lb, (& $S 6))) {
        $h = $c[1] - $c[0] + 1
        if ($h -lt (& $S 14) -or $p.Is($cx, $c[0] + 2 + [int]($h / 3), 0xFF6432, 40)) { continue }     # a sliver, or a heading (DEAL BREAKER)
        $in = @($text | Where-Object { $m = $_.y + $_.h / 2; $m -ge $c[0] -and $m -le $c[1] })
        $name = & $join ($in | Where-Object { $_.y -lt $c[0] + (& $S 47) -and $_.t -notmatch '^\W*(LOCKED|READY|M.SS.NG)' })
        $all = & $join $in
        $locked = $p.Is($cx, $c[0] + 2, 0x807D78, 20) -or $p.Is($cx, $c[1] - 2, 0x807D78, 20) -or $all -match 'LOCKED'
        $state = if ($locked) { "locked" } elseif ($all -match 'READY') { "ready" } elseif ($all -match 'M.?.?SS?.?.?NG') { "missing" } else { "?" }
        "card|{0}|{1}|{2}|{3}|{4}" -f $name, ($ox + (& $S 190)), ($oy + [int](($c[0] + $c[1]) / 2)), $state, [int]($h -ge (& $S 78))
    }
    "list|{0}|{1}" -f ($ox + (& $S 160)), ($oy + (& $S 330))

    # the picked recipe
    "pick|" + ((& $join (& $ocr (& $S 564) (& $S 58) (& $S 336) (& $S 26) "light" 2)) -replace '\s*[\[\(\|].*$', '')
    $boxes = @($p.Boxes((& $S 326), (& $S 304), (& $S 896), (& $S 447), (& $S 40)))
    if ($boxes.Count) {
        # the names under the pictures, one above the other in one picture, so they can't run together
        $step = & $S 40
        $strip = New-Object System.Drawing.Bitmap (& $S 260), ($step * $boxes.Count + $step)
        $g = [System.Drawing.Graphics]::FromImage($strip); $g.Clear([System.Drawing.Color]::FromArgb(0xFB, 0xFA, 0xF6))
        $same = @($boxes | Where-Object { $_[1] -eq $boxes[0][1] })
        $pitch = if ($same.Count -gt 1) { $same[1][0] - $same[0][0] } else { [int]($boxes[0][2] * 1.75) }
        for ($i = 0; $i -lt $boxes.Count; $i++) {
            $b = $boxes[$i]
            $nx = [Math]::Max(0, $b[0] + [int]($b[2] / 2) - [int]($pitch / 2) + 1); $ny = $b[1] + $b[2] + (& $S 4); $nh = & $S 8
            while ($nh -lt (& $S 24) -and -not ($p.Is(($b[0] + 3), ($ny + $nh), 0x5A5751, 6) -and $p.Is(($b[0] + 9), ($ny + $nh), 0x5A5751, 6) -and $p.Is(($b[0] + 15), ($ny + $nh), 0x5A5751, 6))) { $nh++ }   # (down to the bar's frame)
            $r = New-Object System.Drawing.Rectangle $nx, $ny, ([Math]::Min($pitch - 2, $src.Width - $nx)), ([Math]::Min($nh, (& $S 447) - $ny))
            $g.DrawImage($src, (& $S 20), ($step * $i + (& $S 16)), $r, [System.Drawing.GraphicsUnit]::Pixel)
        }
        $g.Dispose()
        # (read twice: the game cuts off the bottom of small names, and the macro takes the reading nearest to an item it knows)
        try { $reads = @("light", "dark" | ForEach-Object { $mode = $_; , @(Read-Lines $strip 0 0 $mode 3 "" | ForEach-Object { $f = $_ -split '\|'; [pscustomobject]@{ t = $f[0]; x = [int]$f[1]; y = [int]$f[2] + [int]$f[4] / 2 } }) }) } finally { $strip.Dispose() }
        for ($i = 0; $i -lt $boxes.Count; $i++) {
            $b = $boxes[$i]; $gr = 0; $rd = 0; $have = -1; $need = -1
            $n = @($reads | ForEach-Object { & $join ($_ | Where-Object { [int][Math]::Floor(($_.y - (& $S 4)) / $step) -eq $i }) }) -join "~"
            $cw = $b[2] + (& $S 10)
            $num = $p.Count(($b[0] - (& $S 6)), ($b[1] + $b[2] - (& $S 13)), $cw, (& $S 11), [ref]$gr, [ref]$rd)
            try { $read = [UfDigits]::ReadCount($num) } finally { $num.Dispose() }
            if ($read -match '^(\d+)/(\d+)$') { $have = [int]$matches[1]; $need = [int]$matches[2] }
            $good = [int]($gr -gt $rd)
            if ($have -ge 0 -and ($have -ge $need) -ne [bool]$good) { $have = -1; $need = -1 }           # (its colour says otherwise)
            "ing|{0}|{1}|{2}|{3}|{4}" -f ($n -replace '\|', '/'), $have, $need, $good, [int]($b[2] -ge (& $S 66))
        }
    }

    # the buttons along the bottom
    $by = & $S 463; $mid = & $S 482
    $dark = @($p.Runs($by, (& $S 326), (& $S 600), 0x1E1E22, 10, (& $S 40)))
    if ($dark.Count) {
        $gr = 0; $rd = 0
        $num = $p.Count($dark[0][0], (& $S 465), ($dark[0][1] - $dark[0][0]), (& $S 38), [ref]$gr, [ref]$rd)
        try { $read = [UfDigits]::ReadCount($num) -replace '/', '' } finally { $num.Dispose() }
        $keys = @($p.Runs($by, (& $S 326), (& $S 566), 0xC9C5BC, 12, (& $S 30)))
        if ($keys.Count -ge 3) {
            $m = @($keys | ForEach-Object { $ox + [int](($_[0] + $_[1]) / 2) })
            "qty|{0}|{1}|{4}|{2}|{4}|{3}|{4}" -f $(if ($read) { $read } else { -1 }), $m[0], $m[1], $m[2], ($oy + $mid)
        }
    }
    $green = @($p.Runs($by, (& $S 326), (& $S 896), 0x2F9E4F, 24, (& $S 120)))
    $grey = @($p.Runs($by, (& $S 326), (& $S 896), 0xC9C5BC, 14, (& $S 120)))
    $b = if ($green.Count) { $green[0] } elseif ($grey.Count) { $grey[0] } else { $null }
    if ($b) { "btn|{0}|{1}|{2}|{3}" -f (& $join (& $ocr $b[0] (& $S 464) ($b[1] - $b[0]) (& $S 40) "light" 2)), ($ox + [int](($b[0] + $b[1]) / 2)), ($oy + $mid), [int]($green.Count -gt 0) }
}

# Where a station's window is in the Roblox client area $x $y $w $h (it's in the middle).
function Get-StationRect([int]$x, [int]$y, [int]$w, [int]$h) {
    $k = $h / 1440.0
    $pw = [int](916 * $k); $ph = [int](562 * $k)
    , @(($x + [int]($w / 2 - 458 * $k)), ($y + [int]($h / 2 - 281 * $k)), $pw, $ph, $k)
}

# The counts drawn over pictures ("x22": white pixel-font with a black edge) in a rectangle.
# -1 = none there.
function Read-Times($p, [int]$x, [int]$y, [int]$w, [int]$h, [bool]$edge = $true) {
    $num = $p.White($x, $y, $w, $h, $edge)
    try { $t = [UfDigits]::ReadTimes($num) } finally { $num.Dispose() }
    if ($t -match '^\d{1,7}$') { [int]$t } else { -1 }
}

# An open Furnace / Crusher. $src = the middle of the Roblox window (1040 x 1140 at 2560x1440),
# $k = its size compared with that. Lines:
#   mach|title|close x|close y      auto|text          job|text      state|busy / idle
#   in|count|...  out|count|...     (4 and 3 slots: 0 = empty, -1 = something, its number not read)
#   fuel|coal|wood|which tab is picked: coal / wood|coal tab x|y|+1 x|y|+10 x|y      (pieces in the machine)
#   coal|n                          "IN BAG: Coal x5" (only with the coal tab picked; -1 = not read)
#   stored|n|most                   collect|x|y|on
#   mode|crush / flatten|crush x|y|flatten x|y|energy|most       (a Crusher)
#   item|name|description|count|+1 x|y|+10 x|y   (YOUR BAG's cards)      list|x|y
# Nothing when no such window is there.
function Read-Machine($src, [int]$ox, [int]$oy, [double]$k) {
    $S = { param($v) [int][Math]::Round($v * $k) }
    $p = New-Object UfPanel $src
    # (numbers below: pixels in a 2560x1440 window, minus this picture's corner 760,150)
    $atX = { param($v) [int][Math]::Round(($v - 760) * $k) }
    $top = -1
    for ($y = 0; $y -lt (& $S 300); $y++) {
        if ($p.Is((& $atX 1090), $y, 0x25316F, 30) -and $p.Is((& $atX 1090), ($y + (& $S 5)), 0x25316F, 30) -and $p.Is((& $atX 1090), ($y - (& $S 4)), 0xC9C5BC, 30)) { $top = $y; break }
    }
    if ($top -lt 0) { return }
    $atY = { param($v) $top + [int][Math]::Round($v * $k) }            # (from the title bar's top)
    if (-not ($p.Is((& $atX 1090), (& $atY 45), 0xFBFAF6, 14) -and $p.Is((& $atX 1766), (& $atY 60), 0xFBFAF6, 14) -and $p.Is((& $atX 1690), (& $atY 160), 0x2F9E4F, 30))) { return }
    $ocr = { param($x, $y, $w, $h, $mode, $sc, [switch]$Words)
        $w = [Math]::Min($w, $src.Width - $x); $h = [Math]::Min($h, $src.Height - $y)
        $c = $src.Clone((New-Object System.Drawing.Rectangle $x, $y, $w, $h), $src.PixelFormat)
        try { @(Read-Lines $c $x $y $mode $sc "" -Words:$Words | ForEach-Object { $f = $_ -split '\|'; [pscustomobject]@{ t = $f[0]; x = [int]$f[1]; y = [int]$f[2]; w = [int]$f[3]; h = [int]$f[4] } }) }
        finally { $c.Dispose() } }
    $join = { param($ls) (@($ls | Sort-Object y, x | ForEach-Object { $_.t }) -join " ").Trim() }
    $sx = { param($v) $ox + (& $atX $v) }; $sy = { param($v) $oy + (& $atY $v) }       # screen positions

    "mach|{0}|{1}|{2}" -f (& $join (& $ocr (& $atX 1080) (& $atY 0) (& $S 320) (& $S 30) "white" 2)), (& $sx 1766), (& $sy 15)
    "auto|" + (& $join (& $ocr (& $atX 785) (& $atY 37) (& $S 196) (& $S 26) "dark" 3))
    "job|" + (& $join (& $ocr (& $atX 1380) (& $atY 70) (& $S 162) (& $S 24) "white" 3))
    $g = 0; $r = 0
    $p.Count((& $atX 1380), (& $atY 98), (& $S 162), (& $S 24), [ref]$g, [ref]$r).Dispose()
    "state|" + $(if ($g -gt $r) { "busy" } elseif ($r -gt $g) { "idle" } else { "?" })
    $slot = { param($x, $y)                                                       # a slot's picture box: 63 x 63
        if (-not $p.Filled((& $atX $x), (& $atY $y), (& $S 63), (& $S 63))) { 0 }
        else { Read-Times $p (& $atX ($x + 6)) (& $atY ($y + 48)) (& $S 57) (& $S 14) } }
    "in|" + (@(1098, 1166, 1234, 1303 | ForEach-Object { & $slot $_ 66 }) -join "|")
    "out|" + (@(1554, 1622, 1690 | ForEach-Object { & $slot $_ 66 }) -join "|")
    # (an empty fuel slot shows the piece dark, without a number)
    $fuel = @(1098, 1166 | ForEach-Object { [Math]::Max(0, (Read-Times $p (& $atX ($_ + 6)) (& $atY 210) (& $S 57) (& $S 14))) })
    $coal = $p.Is((& $atX 1152), (& $atY 142), 0xEAA51F, 24)
    "fuel|{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}|{6}" -f $fuel[0], $fuel[1], $(if ($coal) { "coal" } elseif ($p.Is((& $atX 1265), (& $atY 142), 0xEAA51F, 24)) { "wood" } else { "?" }),
        (& $sx 1202), (& $sy 142), (& $sx 1259), (& $sy 205), (& $sx 1304)
    $bag = & $join (& $ocr (& $atX 1378) (& $atY 138) (& $S 230) (& $S 28) "light" 3)
    "coal|" + $(if ($bag -match 'C.{1,3}[l1I]\W*[xX]\s*([\dOoIlSB,]+)\s*$') { $matches[1] -replace '[Oo]', '0' -replace '[Il]', '1' -replace 'S', '5' -replace 'B', '8' -replace ',', '' } else { -1 })
    $st = $p.White((& $atX 1382), (& $atY 172), (& $S 222), (& $S 18), $false)
    try { $t = [UfDigits]::ReadAfterWord($st) } finally { $st.Dispose() }
    "stored|" + $(if ($t -match '^(\d+)/(\d+)$') { $matches[1] + "|" + $matches[2] } else { "-1|-1" })
    "collect|{0}|{1}|{2}" -f (& $sx 1690), (& $sy 181), [int]($p.Bright((& $atX 1640), (& $atY 165), (& $S 100), (& $S 34)) -gt 20)

    # a Crusher has a row more: MODE, and its cable network
    $bt = 270
    if ($p.Is((& $atX 1380), (& $atY 268), 0xFBFAF6, 14) -and $p.Is((& $atX 1090), (& $atY 250), 0xFBFAF6, 14)) {
        $bt = 330
        $mode = if ($p.Is((& $atX 1153), (& $atY 237), 0xEAA51F, 30)) { "crush" } elseif ($p.Is((& $atX 1264), (& $atY 237), 0xEAA51F, 30)) { "flatten" } else { "?" }
        $nw = $p.White((& $atX 1384), (& $atY 232), (& $S 372), (& $S 15), $false)
        try { $t = [UfDigits]::ReadAfterWord($nw) } finally { $nw.Dispose() }
        "mode|{0}|{1}|{2}|{3}|{2}|{4}" -f $mode, (& $sx 1202), (& $sy 244), (& $sx 1315), $(if ($t -match '^(\d+)/(\d+)$') { $matches[1] + "|" + $matches[2] } else { "-1|-1" })
    }

    # YOUR BAG: a card per item, found by its picture box
    $b0 = & $atY $bt; $b1 = [int]((1440 - 150 - 10) * $k) - ($top + [int](150 * $k)) ; if ($b1 -gt $src.Height) { $b1 = $src.Height }
    $words = & $ocr (& $atX 1088) $b0 (& $S 668) ($b1 - $b0) "light" 2 -Words
    $words = @($words | Sort-Object x); $half = & $S 82; $line1 = & $S 20; $line2 = & $S 52
    foreach ($b in $p.Boxes((& $atX 1088), $b0, (& $atX 1756), $b1, (& $S 45))) {
        if ($b[1] + (& $S 134) -gt $b1) { continue }                              # (its buttons are cut off)
        $mid = $b[0] + $b[2] / 2; $bot = $b[1] + $b[2]
        $name = ""; $desc = ""                                                   # (one plain loop: a pipeline per card took half a second)
        foreach ($w in $words) {
            $wx = $w.x + $w.w / 2; $wy = $w.y + $w.h / 2
            if ($wx -le $mid - $half -or $wx -ge $mid + $half -or $wy -lt $bot -or $wy -ge $bot + $line2) { continue }
            if ($wy -lt $bot + $line1) { $name += " " + $w.t } else { $desc += " " + $w.t }
        }
        $name = $name.Trim(); $desc = $desc.Trim()
        $n = Read-Times $p ($b[0] + (& $S 2)) ($bot - (& $S 14)) ($b[2] - (& $S 2)) (& $S 13)
        "item|{0}|{1}|{2}|{3}|{4}|{5}|{4}" -f $name, $desc, $n, ($ox + [int]($mid - 52 * $k)), ($oy + $b[1] + (& $S 121)), ($ox + [int]($mid - 4 * $k))
    }
    "list|{0}|{1}" -f (& $sx 1420), ($oy + [int](($b0 + $b1) / 2))
}

# The inventory (F) on its MATERIALS tab. $src = the same middle of the window. Lines:
#   bag|on MATERIALS 1 / 0|tab x|y      item|name~name|count|y      list|x|y      Nothing = it isn't open.
function Read-Bag($src, [int]$ox, [int]$oy, [double]$k) {
    $S = { param($v) [int][Math]::Round($v * $k) }
    $atX = { param($v) [int][Math]::Round(($v - 760) * $k) }; $atY = { param($v) [int][Math]::Round(($v - 150) * $k) }
    $p = New-Object UfPanel $src
    $ok = 0
    foreach ($q in @(@(866, 559, 0xFBFAF6), @(1000, 559, 0xFBFAF6), @(1390, 530, 0xC9C5BC), @(858, 600, 0xC9C5BC), @(1696, 700, 0xFBFAF6))) {
        if ($p.Is((& $atX $q[0]), (& $atY $q[1]), $q[2], 14)) { $ok++ } }
    if ($ok -lt 4) { return }
    $on = [int]$p.Is((& $atX 1076), (& $atY 530), 0x23306E, 20)
    "bag|{0}|{1}|{2}" -f $on, ($ox + (& $atX 1124)), ($oy + (& $atY 540))
    "list|{0}|{1}" -f ($ox + (& $atX 1280)), ($oy + (& $atY 700))
    if (-not $on) { return }
    $rows = @($p.Cards((& $atX 875), (& $atY 557), (& $atY 845), (& $S 4)))
    foreach ($row in $rows) {
        if ($row[1] - $row[0] + 1 -lt (& $S 120)) { continue }                    # (cut off by the list's edge)
        $step = & $S 60
        $strip = New-Object System.Drawing.Bitmap (& $S 170), ($step * 7)
        $g = [System.Drawing.Graphics]::FromImage($strip); $g.Clear([System.Drawing.Color]::White); $g.Dispose()
        for ($i = 0; $i -lt 6; $i++) {
            $p.Letters($strip, (& $S 20), ($step * $i + (& $S 10)), (& $atX (872 + 136 * $i)), ($row[0] + (& $S 82)), (& $S 124), (& $S 42))
        }
        try { $reads = @("light 3", "dark 2" | ForEach-Object { $how = $_ -split ' '; , @(Read-Lines $strip 0 0 $how[0] ([int]$how[1]) "" | ForEach-Object { $f = $_ -split '\|'; [pscustomobject]@{ t = $f[0]; x = [int]$f[1]; y = [int]$f[2] + [int]$f[4] / 2 } }) }) } finally { $strip.Dispose() }
        for ($i = 0; $i -lt 6; $i++) {
            $x0 = & $atX (872 + 136 * $i)
            $n = @($reads | ForEach-Object { (@($_ | Where-Object { [int][Math]::Floor($_.y / $step) -eq $i } | Sort-Object y, x | ForEach-Object { $_.t }) -join " ").Trim() }) -join "~"
            if ($n -eq "~") { continue }                                           # (an empty place)
            # its number, white on a black label in the corner; no label = one
            $lab = $p.Is(($x0 + (& $S 118)), ($row[0] + (& $S 6)), 0x161513, 24)
            $c = if ($lab) { Read-Times $p ($x0 + (& $S 50)) ($row[0] + (& $S 7)) (& $S 73) (& $S 13) } else { 1 }
            "item|{0}|{1}|{2}" -f $n, $c, ($oy + $row[0])
        }
    }
}

# The middle of the Roblox client area $x $y $w $h: 1040 x 1140 pixels of a 2560x1440 window.
function Get-MiddleRect([int]$x, [int]$y, [int]$w, [int]$h) {
    $k = $h / 1440.0
    , @(($x + [int]($w / 2 - 520 * $k)), ($y + [int]($h / 2 - 570 * $k)), [int](1040 * $k), [int](1140 * $k), $k)
}

function Handle([string]$text) {
    $p = $text.Trim() -split "`t"
    switch ($p[0]) {
        "ocr" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            $sc = if ($p.Count -gt 6) { [int]$p[6] } else { 2 }
            try { @(Read-Lines $src ([int]$p[1]) ([int]$p[2]) $p[5] $sc "") } finally { $src.Dispose() }
        }
        "shot" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            $gamma = if ($p.Count -gt 6) { [double]::Parse($p[6], [Globalization.CultureInfo]::InvariantCulture) } else { 1.0 }
            if ($script:lastGrabHdr) { $gamma = 1.0 }       # (already as it looks: nothing to darken)
            try { Save-Shot $src $p[5] $gamma; "OK" } finally { $src.Dispose() }
        }
        "px" {
            # colours at points (x y x y ...), as they look: "RRGGBB ..." (-1 = couldn't read)
            $xy = [int[]]@($p[1..($p.Count - 1)] | ForEach-Object { [int]$_ })
            $white = Get-HdrWhite
            if ($white -gt 0) { $cs = [UfHdrGrab]::Points($xy, [Math]::Max($white, 1.0)) }
            else {
                $cs = for ($i = 0; $i + 1 -lt $xy.Count; $i += 2) {
                    $b1 = Grab $xy[$i] $xy[$i + 1] 1 1
                    try { $c = $b1.GetPixel(0, 0); ([int]$c.R -shl 16) -bor ([int]$c.G -shl 8) -bor [int]$c.B } finally { $b1.Dispose() }
                }
            }
            (@($cs) | ForEach-Object { if ($_ -lt 0) { "-1" } else { "{0:X6}" -f $_ } }) -join " "
        }
        "nodes" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            try { @(Find-Nodes $src ([int]$p[1]) ([int]$p[2])) } finally { $src.Dispose() }
        }
        "lv" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            try { [UfDigits]::Read($src, 110) } finally { $src.Dispose() }
        }
        "big" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            try { [UfDigits]::ReadOrange($src, "0123456789") } finally { $src.Dispose() }
        }
        "popup" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            try { Format-Popup ([UfPopup]::Find($src)) ([int]$p[1]) ([int]$p[2]) } finally { $src.Dispose() }
        }
        "counts" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            $sc = if ($p.Count -gt 5) { [int]$p[5] } else { 2 }
            try { @(Read-Counts $src $sc) } finally { $src.Dispose() }
        }
        "chart" {
            [UfChart]::Draw($p[1], $p[2])
        }
        "graph" {
            [UfGraphs]::Draw($p[1], $p[2], [int]$p[3], [int]$p[4], [double]::Parse($p[5], [Globalization.CultureInfo]::InvariantCulture),
                $p[6], $p[7], $p[8], $p[9], ($p[10] -eq "1"))
        }
        "sum" {
            # a checksum per rectangle (x y w h x y w h ...): "8 hex digits ..."
            $out = for ($i = 1; $i + 3 -lt $p.Count; $i += 4) {
                $src = Grab ([int]$p[$i]) ([int]$p[$i + 1]) ([int]$p[$i + 2]) ([int]$p[$i + 3])
                try { "{0:X8}" -f [UfSum]::Of($src) } finally { $src.Dispose() }
            }
            @($out) -join " "
        }
        "hotbar" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            try { @(Read-Hotbar $src ([int]$p[1]) ([int]$p[2]) ([int]$p[5] - [int]$p[2])) } finally { $src.Dispose() }
        }
        "machine" {
            $r = Get-MiddleRect ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            $src = Grab $r[0] $r[1] $r[2] $r[3]
            try { @(Read-Machine $src $r[0] $r[1] $r[4]) } finally { $src.Dispose() }
        }
        "bag" {
            $r = Get-MiddleRect ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            $src = Grab $r[0] $r[1] $r[2] $r[3]
            try { @(Read-Bag $src $r[0] $r[1] $r[4]) } finally { $src.Dispose() }
        }
        "station" {
            $r = Get-StationRect ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            $src = Grab $r[0] $r[1] $r[2] $r[3]
            try { @(Read-Station $src $r[0] $r[1] $r[4]) } finally { $src.Dispose() }
        }
        default { "ERROR unknown request" }
    }
}

if ($Server) {
    $req = Join-Path $Dir "req.txt"
    $outFile = Join-Path $Dir "out.txt"
    $outTmp = Join-Path $Dir "out.tmp"
    $parent = $null
    if ($ParentPid) { try { $parent = Get-Process -Id $ParentPid } catch { exit } }
    $n = 0
    while ($true) {
        if ([System.IO.File]::Exists($req)) {
            $text = $null
            try { $text = [System.IO.File]::ReadAllText($req); [System.IO.File]::Delete($req) } catch { }
            if ($text) {
                # "<id>`t<request>": the answer starts with "#<id>" so the macro
                # never mistakes a late answer to an old request for a new one.
                $id = ""
                $cut = $text.IndexOf("`t")
                if ($cut -gt 0 -and $text.Substring(0, $cut) -match '^\d+$') { $id = $text.Substring(0, $cut); $text = $text.Substring($cut + 1) }
                $lines = @()
                try { $lines = @(Handle $text) } catch { $lines = @("ERROR " + $_.Exception.Message) }
                $lines = @("#" + $id) + $lines
                # (retried: out.txt can be locked for a moment - the macro reading an
                # old one, a virus scan - and an error here would end the helper)
                for ($try = 0; $try -lt 50; $try++) {
                    try {
                        [System.IO.File]::WriteAllLines($outTmp, [string[]]$lines)
                        if ([System.IO.File]::Exists($outFile)) { [System.IO.File]::Delete($outFile) }
                        [System.IO.File]::Move($outTmp, $outFile)
                        break
                    } catch { [System.Threading.Thread]::Sleep(10) }
                }
            }
            continue
        }
        [System.Threading.Thread]::Sleep(5)
        if ((++$n % 200) -eq 0 -and $parent -and $parent.HasExited) { break }
    }
    exit
}

# Every detector on one 2560x1440 screenshot, on the regions the macro uses, as
# "[section]" blocks: what dev\tests\screens.ps1 compares with the last good run.
function Test-AllDetectors($full) {
    if ($full.Width -ne 2560 -or $full.Height -ne 1440) { "[skipped: $($full.Width)x$($full.Height), not 2560x1440]"; return }
    $cut = { param($x, $y, $w, $h) $full.Clone((New-Object System.Drawing.Rectangle $x, $y, $w, $h), $full.PixelFormat) }
    $run = { param($name, $x, $y, $w, $h, $sb)
        "[$name]"
        $c = & $cut $x $y $w $h
        try { & $sb $c } catch { "ERROR " + $_.Exception.Message } finally { $c.Dispose() } }
    & $run "tree skills" 256 86 1997 1238 { param($c) Find-Nodes $c 256 86 }
    & $run "skill popup" 410 115 1690 1123 { param($c) Format-Popup ([UfPopup]::Find($c)) 410 115 }
    & $run "hotbar" 738 1315 1822 125 { param($c) Read-Hotbar $c 738 1315 (1387 - 1315) }
    & $run "counts" 1408 0 1152 230 { param($c) Read-Counts $c 2 }
    & $run "tree tabs (light)" 768 1296 1024 144 { param($c) Read-Lines $c 768 1296 "light" 2 "" }
    & $run "day panel (dark)" 20 469 389 259 { param($c) Read-Lines $c 20 469 "dark" 2 "" }
    & $run "day panel (colour)" 20 469 389 259 { param($c) Read-Lines $c 20 469 "colour" 2 "" }
    & $run "main menu (light)" 0 0 384 173 { param($c) Read-Lines $c 0 0 "light" 2 "" }
    & $run "main menu (dark)" 0 0 384 173 { param($c) Read-Lines $c 0 0 "dark" 2 "" }
    & $run "screen (light)" 0 0 2560 1440 { param($c) Read-Lines $c 0 0 "light" 1 "" }
    & $run "screen (dark)" 0 0 2560 1440 { param($c) Read-Lines $c 0 0 "dark" 1 "" }
}

if ($Graph) {
    $data = Join-Path $PSScriptRoot "data"
    $gw = if ($W -gt 0) { $W } else { 1200 }; $gh = if ($H -gt 0) { $H } else { 650 }
    [UfGraphs]::Draw($Graph, [IO.Path]::GetFullPath($Debug), $gw, $gh, $(if ($PSBoundParameters.ContainsKey('Scale')) { $Scale } else { 1.25 }), $Opt,
        (Join-Path $data "logs"), (Join-Path $data "unsungfield_macro.log"), (Join-Path $data "unsungfield_history.csv"), $false)
    exit
}

if ($ImagePath -and $All) {
    $full = [System.Drawing.Bitmap]::FromFile((Resolve-Path $ImagePath))
    try { Test-AllDetectors $full } finally { $full.Dispose() }
    exit
}

if ($ImagePath) {
    $full = [System.Drawing.Bitmap]::FromFile((Resolve-Path $ImagePath))
    if ($W -gt 0) {
        $src = $full.Clone((New-Object System.Drawing.Rectangle $X, $Y, $W, $H), $full.PixelFormat)
        $full.Dispose()
    } else { $src = $full; $X = 0; $Y = 0 }
    if ($Nodes) { Find-Nodes $src $X $Y }
    elseif ($Machine -or $Bag) {
        $r = Get-MiddleRect $X $Y $src.Width $src.Height
        $c = $src.Clone((New-Object System.Drawing.Rectangle ($r[0] - $X), ($r[1] - $Y), $r[2], $r[3]), $src.PixelFormat)
        try { if ($Machine) { Read-Machine $c $r[0] $r[1] $r[4] } else { Read-Bag $c $r[0] $r[1] $r[4] } } finally { $c.Dispose() }
    }
    elseif ($Station) {
        $r = Get-StationRect $X $Y $src.Width $src.Height
        $c = $src.Clone((New-Object System.Drawing.Rectangle ($r[0] - $X), ($r[1] - $Y), $r[2], $r[3]), $src.PixelFormat)
        try { Read-Station $c $r[0] $r[1] $r[4] } finally { $c.Dispose() }
    }
    elseif ($Pixel) { [UfDigits]::Read($src, 110) }
    elseif ($Big) { [UfDigits]::ReadOrange($src, "0123456789") }
    elseif ($Popup) { Format-Popup ([UfPopup]::Find($src)) $X $Y }
    elseif ($Row -ge 0) { Read-Hotbar $src $X $Y ($Row - $Y) }
    elseif ($Counts) { Read-Counts $src $Scale }
    else { Read-Lines $src $X $Y $Mode $Scale $Debug }
    $src.Dispose()
}
