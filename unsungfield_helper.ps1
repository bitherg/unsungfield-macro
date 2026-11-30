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
#   sum <x> <y> <w> <h> [...]          a pixel checksum per rectangle -> "8 hex digits ..."
#                                      (did an area change? without reading it)
#   hotbar <x> <y> <w> <h> <row y>     hotbar slots right of the MENU button, along screen row y
#        -> one line per slot: slot|x|y|state|name   (state 1 = equipped, 0 = not, -1 = unsure)
#
# One-shot test mode:
#   -ImagePath file.png [-X -Y -W -H crop] -Mode dark|light [-Debug out.png]
#   -ImagePath file.png -Nodes [-X -Y -W -H area]
#   -ImagePath file.png -Pixel -X -Y -W -H          (pixel-font reader)
#   -ImagePath file.png -Big -X -Y -W -H            (the deploy screen's spot number)
#   -ImagePath file.png -Popup -X -Y -W -H          (skill popup finder)
#   -ImagePath file.png -Row <y> [-X -Y -W -H]      (hotbar slots along that row)
#   -ImagePath file.png -Counts -X -Y -W -H [-Scale] (rebirths / ascensions panel)
#
# Discord bot mode (started by the macro when a bot token is set):
#   -Bot -Dir <work dir> -ParentPid <macro pid> -Channel <channel id> -Owner <user id>[,<user id>...]
#   Stays connected to Discord's gateway and takes the button taps / slash commands
#   (/start /status /screenshot /weapon /newroom /reloadroblox) from the owner only. Each one goes
#   to <Dir>\bot_cmds.txt as "command<TAB>application id<TAB>interaction token<TAB>user"
#   for the macro, which does it and answers. The token is read from <Dir>\bot_auth.txt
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
    [switch]$Big,               # -ImagePath shot.png -Big -X -Y -W -H: the deploy screen's big orange spot number
    [switch]$All                # -ImagePath shot.png -All: every detector on the macro's regions (dev\tests\screens.ps1)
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
    $ua = "DiscordBot (https://github.com/bitherg/unsungfield-macro, 1.13)"
    $auth = @{ Authorization = "Bot $token" }
    # slash command -> the macro's name for it; the two that leave the game ask "are you sure?" first
    $map = @{ "start" = "start"; "status" = "status"; "screenshot" = "shot"; "weapon" = "attack"; "newroom" = "newroom"; "reloadroblox" = "reload" }
    $sure = @{ "newroom" = "Make a new room? This leaves the room you're in: MAIN MENU, then the walk into a new room at the start day (only works in the day)."
               "reload"  = "Reload Roblox? This closes Roblox and relaunches it into a new room." }
    $slash = @(
        @{ name = "start";        description = "Start the macro, or carry on if it's paused" },
        @{ name = "status";       description = "Send a status update now (screenshot and chart included)" },
        @{ name = "screenshot";   description = "Send a screenshot of the game now" },
        @{ name = "weapon";       description = "Redo the weapon trick now, then send a screenshot and what it found" },
        @{ name = "newroom";      description = "Leave this room: MAIN MENU, then a new room at the start day" },
        @{ name = "reloadroblox"; description = "Close Roblox and relaunch it into a new room" })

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
        Send-Callback $i @{ type = 5; data = @{ flags = 64 } }                                       # "thinking...", only you see it
        try { [IO.File]::AppendAllText($cmdFile, "$cmd`t$($i.application_id)`t$($i.token)`t$user`n") } catch { }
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
                        $body = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $slash -Depth 4 -Compress))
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
# colour: like dark, by the channels' average: >= 0.31 -> black text, <= 0.19 -> white page
$attrs = @{ dark = (New-Attr -6.0 2.5); light = (New-Attr 2.0 -0.6); colour = (New-AttrEven -8.0 2.0) }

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

# The interactive copy of the rate chart, attached to Discord status updates as
# chart.html: one self-contained page (no internet needed) with the run's data in
# it. Hover for the numbers at any moment, drag to zoom into a stretch, pick the bar
# width, switch the day / night bands and ascension lines off, and a table of
# rebirths per minute in each kind of phase. Same data file as UfChart.
function Write-ChartHtml([string]$data, [string]$html) {
    $r = New-Object System.Text.StringBuilder; $a = New-Object System.Text.StringBuilder; $d = New-Object System.Text.StringBuilder
    $end = "0"; $start = ""; $hist = ""
    foreach ($line in [IO.File]::ReadAllLines($data)) {
        $f = $line.Trim() -split ' '
        if ($f.Count -lt 2) { continue }
        switch ($f[0]) {
            'end'   { $end = $f[1] }
            'start' { $start = $f[1] }
            'hist'  { $hist = $line.Trim().Substring(5) }
            'r'     { if ($f.Count -ge 3) { [void]$r.Append("[$($f[1]),$($f[2])],") } }
            'a'     { if ($f.Count -ge 3) { [void]$a.Append("[$($f[1]),$($f[2])],") } }
            'd'     {
                if ($f.Count -ge 3) {
                    $day = if ($f.Count -ge 4 -and $f[3] -match '^\d+$') { $f[3] } else { '' }
                    $type = if ($f.Count -ge 5 -and $f[4] -ne '-') { ($f[4] -replace '_', ' ') -replace '[^A-Za-z0-9 ]', '' } else { '' }
                    [void]$d.Append("[$($f[1]),`"$($f[2] -replace '[^DNE?]', '?')`",`"$day`",`"$type`"],")
                }
            }
        }
    }
    # past runs, from the macro's history file (ended_utc,runtime_s,ascensions,rebirths,gap_s,gaps,"order")
    $h = New-Object System.Text.StringBuilder
    if ($hist -and (Test-Path -LiteralPath $hist)) {
        foreach ($hl in [IO.File]::ReadAllLines($hist)) {
            if ($hl -match '^(\d{14}),(\d+),(\d+),(\d+),(\d+),(\d+),"(.*)"$') {
                $ord = ($Matches[7] -replace '[^A-Za-z0-9 :|''.+-]', '') -replace "'", "\u0027"
                [void]$h.Append("[`"$($Matches[1])`",$($Matches[2]),$($Matches[3]),$($Matches[4]),$($Matches[5]),$($Matches[6]),`"$ord`"],")
            }
        }
    }
    $json = "const D={end:$end,start:`"$($start -replace '[^0-9T:-]', '')`",r:[$($r.ToString().TrimEnd(','))],a:[$($a.ToString().TrimEnd(','))],d:[$($d.ToString().TrimEnd(','))],h:[$($h.ToString().TrimEnd(','))]};"
    [IO.File]::WriteAllText($html, $script:chartHtml.Replace('/*DATA*/', $json), (New-Object System.Text.UTF8Encoding $false))
}

$script:chartHtml = @'
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Unsungfield run</title>
<style>
:root{--bg:#2b2d31;--panel:#313338;--panel2:#26282c;--grid:#3f4147;--text:#dbdee1;--dim:#949ba4;--purple:#b57bff;
  --day:#4a4630;--night:#1a1c2a;--blitz:#4a1e28;--eclipse:#4a2a5e;--tipbg:#111214;--bar:#57f287}
:root[data-theme=light]{--bg:#f2f3f5;--panel:#ffffff;--panel2:#e9eaee;--grid:#d4d7dc;--text:#1e1f22;--dim:#5c6068;--purple:#7a3fe0;
  --day:#f3e8bd;--night:#d8dcef;--blitz:#f4cad2;--eclipse:#e4d0f3;--tipbg:#ffffff}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--text);font:14px/1.45 "Segoe UI",system-ui,sans-serif}
main{max-width:1280px;margin:0 auto;padding:16px}
h1{font-size:20px;margin:0 0 2px}
.sub{color:var(--dim);margin:0 0 14px}
.stats{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:8px;margin-bottom:14px}
.stat{background:var(--panel);border-radius:8px;padding:8px 12px}
.stat b{display:block;font-size:19px;font-variant-numeric:tabular-nums}
.stat span{color:var(--dim);font-size:12px}
details.adjust{background:var(--panel);border-radius:8px;padding:8px 12px;margin-bottom:12px;position:sticky;top:0;z-index:5;box-shadow:0 2px 10px #0004}
details.adjust summary{cursor:pointer;font-weight:600;color:var(--dim);font-size:12px;letter-spacing:.05em}
.row{display:flex;flex-wrap:wrap;gap:8px 18px;align-items:center;margin:8px 0 2px;color:var(--dim);font-size:13px}
.row b{color:var(--text);font-weight:600;min-width:62px;font-size:12px}
.row label{display:flex;gap:6px;align-items:center;cursor:pointer}
select,button,input[type=number]{background:var(--panel2);color:var(--text);border:1px solid var(--grid);border-radius:6px;padding:3px 8px;font:inherit;cursor:pointer}
input[type=number]{width:74px;cursor:text}
input[type=color]{width:34px;height:24px;border:1px solid var(--grid);border-radius:4px;background:none;padding:0;cursor:pointer}
input[type=range]{width:110px}
button:hover,select:hover{border-color:var(--dim)}
.legend{display:flex;flex-wrap:wrap;gap:6px 16px;color:var(--dim);font-size:12px;margin-bottom:8px}
.sw{display:inline-block;width:12px;height:12px;border:1px solid var(--dim);vertical-align:-2px;margin-right:5px}
.card{background:var(--panel);border-radius:8px;padding:10px 8px 6px;margin-bottom:12px}
.card h2{font-size:12px;letter-spacing:.05em;color:var(--dim);margin:0 6px 6px;font-weight:600}
.card h2 small{font-weight:400;letter-spacing:0}
svg{display:block;width:100%;touch-action:none;user-select:none;-webkit-user-select:none}
svg text{font:12px "Segoe UI",system-ui,sans-serif}
.tip{position:fixed;pointer-events:none;background:var(--tipbg);border:1px solid var(--grid);border-radius:6px;padding:7px 9px;
  font-size:12px;display:none;z-index:9;white-space:nowrap;box-shadow:0 4px 14px #0006}
.tip b{color:var(--bar)}
.wrap{overflow-x:auto}
table{border-collapse:collapse;width:100%}
th,td{text-align:left;padding:6px 8px;border-bottom:1px solid var(--grid)}
th{color:var(--dim);font-weight:600;font-size:12px;white-space:nowrap}
th.sort{cursor:pointer}th.sort:hover{color:var(--text)}
td.n,th.n{text-align:right;font-variant-numeric:tabular-nums}
tr.click{cursor:pointer}tr.click:hover td{background:var(--panel2)}
tr.out td{opacity:.45}
td.order{max-width:340px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;color:var(--dim)}
.rate{display:flex;align-items:center;gap:8px;justify-content:flex-end}
.rate i{display:inline-block;height:8px;background:var(--bar);border-radius:4px;opacity:.75}
.hint{color:var(--dim);font-size:12px}
@media (max-width:640px){main{padding:10px}.hide-s{display:none}}
</style></head><body><main>
<h1>Unsungfield run</h1><p class="sub" id="sub"></p>
<div class="stats" id="stats"></div>
<details class="adjust" open><summary>ADJUST</summary>
  <div class="row"><b>Range</b>
    <label><select data-k="range"><option value="all">Whole run</option><option value="15">Last 15 min</option><option value="30">Last 30 min</option><option value="60">Last hour</option><option value="180">Last 3 hours</option></select></label>
    <button id="left" title="Back (left arrow)">&#9664;</button><button id="right" title="Forward (right arrow)">&#9654;</button>
    <button id="zin" title="Zoom in (+)">Zoom in</button><button id="zout" title="Zoom out (-)">Zoom out</button>
    <button id="reset" title="The whole run (0)">Whole run</button>
    <span class="hint hide-s">Drag across a chart to zoom to it, or use the mouse wheel over it.</span>
  </div>
  <div class="row"><b>Chart</b>
    <label>Show <select data-k="metric"><option value="min">Rebirths / min</option><option value="hour">Rebirths / hour</option><option value="total">Rebirths earned (total)</option></select></label>
    <label>As <select data-k="style"><option value="bars">Bars</option><option value="line">Line</option><option value="both">Bars + line</option></select></label>
    <label>Bar width <select id="bucket" data-k="bucket"></select></label>
    <label>Smoothing <select data-k="smooth"><option value="0">Off</option><option value="3">3 bars</option><option value="5">5 bars</option><option value="9">9 bars</option><option value="15">15 bars</option></select></label>
    <label>Top of the scale <input type="number" min="0" step="any" data-k="ymax" placeholder="auto"></label>
  </div>
  <div class="row"><b>Layers</b>
    <label><input type="checkbox" data-k="bands"> Day / night bands</label>
    <label><input type="checkbox" data-k="labels"> Night names</label>
    <label><input type="checkbox" data-k="days"> Day numbers</label>
    <label><input type="checkbox" data-k="asc"> Ascensions</label>
    <label><input type="checkbox" data-k="avg"> Average line</label>
    <label><input type="checkbox" data-k="grid"> Grid</label>
  </div>
  <div class="row"><b>Look</b>
    <label>Time as <select data-k="axis"><option value="clock">Clock time</option><option value="since">Time since the start</option></select></label>
    <label>Chart height <input type="range" min="160" max="640" step="20" data-k="h1"></label>
    <label>Ascension chart <input type="range" min="80" max="360" step="10" data-k="h2"></label>
    <label>Bar colour <input type="color" data-k="color"></label>
    <label>Theme <select data-k="theme"><option value="dark">Dark</option><option value="light">Light</option></select></label>
    <button id="csv">Save the bars as CSV</button>
    <button id="defaults">Reset these settings</button>
  </div>
</details>
<div class="legend" id="legend"></div>
<div class="card"><h2 id="h1t">REBIRTHS PER MINUTE</h2><svg id="c1"></svg></div>
<div class="card"><h2>ASCENSIONS THIS RUN</h2><svg id="c2"></svg></div>
<div class="card"><h2>BY PHASE <small id="phaseNote"></small></h2><div class="wrap"><table id="tbl"></table></div></div>
<div class="card"><h2>EACH ASCENSION <small>(click one to zoom to it)</small></h2><div class="wrap"><table id="asclist"></table></div></div>
<div class="card"><h2>PAST RUNS <small>(from the macro's history; click a heading to sort)</small></h2><div class="wrap"><table id="hist"></table></div></div>
<p class="hint" id="made"></p>
</main><div class="tip" id="tip"></div>
<script>
/*DATA*/
const NS = "http://www.w3.org/2000/svg", $ = id => document.getElementById(id);
const R = D.r, A = D.a, P = D.d, HIST = D.h || [], END = Math.max(D.end, 1);
const START = /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d$/.test(D.start) ? new Date(D.start) : null;

// ---- settings (remembered in this browser)
const DEF = { range: "all", metric: "min", style: "bars", bucket: "0", smooth: "0", ymax: "", bands: true, labels: true, days: true,
  asc: true, avg: true, grid: true, axis: "clock", h1: 300, h2: 130, color: "#57f287", theme: "dark" };
let S = Object.assign({}, DEF);
try { Object.assign(S, JSON.parse(localStorage.getItem("ufChart") || "{}")); } catch (_) {}
const save = () => { try { localStorage.setItem("ufChart", JSON.stringify(S)); } catch (_) {} };

// ---- numbers
function at(t) {                       // rebirths earned by second t: straight lines between readings
  if (!R.length) return 0;
  const n = R.length;
  if (t <= R[0][0]) return R[0][1];
  if (t >= R[n - 1][0]) return R[n - 1][1];
  let lo = 0, hi = n - 1;
  while (hi - lo > 1) { const m = (lo + hi) >> 1; if (R[m][0] <= t) lo = m; else hi = m; }
  const s = R[hi][0] - R[lo][0];
  return s <= 0 ? R[hi][1] : R[lo][1] + (R[hi][1] - R[lo][1]) * (t - R[lo][0]) / s;
}
const pad = v => String(v).padStart(2, "0");
function dur(sec) {
  sec = Math.max(0, Math.round(sec));
  const h = Math.floor(sec / 3600), m = Math.floor(sec % 3600 / 60), s = sec % 60;
  return h ? h + "h " + pad(m) + "m" : m + "m " + pad(s) + "s";
}
function clockOf(sec) { const d = new Date(START.getTime() + sec * 1000); return pad(d.getHours()) + ":" + pad(d.getMinutes()); }
const tick = sec => S.axis === "clock" && START ? clockOf(sec) : dur(sec).replace(/ 00s$/, "m").replace(/m 00m$/, "m");
const when = sec => START ? clockOf(sec) + "  \u00b7  " + dur(sec) + " in" : dur(sec) + " in";
const num = v => v >= 100 ? Math.round(v).toLocaleString() : v >= 10 ? v.toFixed(1) : String(Math.round(v * 100) / 100);

// ---- phases: stretches (merged across day changes) and where each day starts
const segs = [], dayMarks = [];
for (let i = 0; i < P.length; i++) {
  const s = Math.max(0, P[i][0]), e = Math.min(END, i + 1 < P.length ? P[i + 1][0] : END);
  if (P[i][2] !== "" && (!dayMarks.length || dayMarks[dayMarks.length - 1][1] !== P[i][2])) dayMarks.push([s, P[i][2]]);
  if (e <= s || P[i][1] === "?") continue;
  const kind = P[i][1] === "D" ? "Day" : P[i][1] === "E" ? "Eclipse" : (P[i][3] || "Night");
  const last = segs[segs.length - 1];
  if (last && last.kind === kind && Math.abs(last.e - s) < 1) last.e = e;
  else segs.push({ s, e, code: P[i][1], kind });
}
const segAt = t => segs.find(g => t >= g.s && t < g.e) || null;
function dayAt(t) { let d = null; for (const m of dayMarks) { if (m[0] <= t) d = m[1]; else break; } return d; }
const ascAt = t => { let n = 0; for (const p of A) if (p[0] <= t) n = p[1]; return n; };
const bandColor = g => g.code === "D" ? "var(--day)" : g.code === "E" ? "var(--eclipse)" : g.kind === "Blitzkrieg" ? "var(--blitz)" : "var(--night)";
const kindLabel = g => g.code === "D" ? "Day (no spawns)" : g.code === "E" ? "Eclipse" : g.kind === "Night" || /night$/i.test(g.kind) ? g.kind : g.kind + " night";

// ---- header
const mins = END / 60, rebs = at(END), ascs = A.length ? A[A.length - 1][1] : 0;
$("sub").textContent = (START ? "Started " + START.toLocaleString([], { dateStyle: "medium", timeStyle: "short" }) + "  \u00b7  " : "") + dur(END) + " of running";
$("made").textContent = "Made " + new Date().toLocaleString([], { dateStyle: "medium", timeStyle: "short" }) + " from the macro's data. Open it again from the macro for newer numbers.";
const blitz = segs.filter(g => g.kind === "Blitzkrieg").reduce((s, g) => s + g.e - g.s, 0);
const last15 = END >= 1200 ? (at(END) - at(END - 900)) / 15 : null;
const stats = [["Rebirths / min", num(rebs / mins)], ["Last 15 min", last15 === null ? "-" : num(last15) + "/min"], ["Rebirths / hour", num(rebs / mins * 60)],
  ["Rebirths earned", "+" + Math.round(rebs).toLocaleString()], ["Ascensions", "+" + ascs], ["Time per ascension", ascs ? dur(END / ascs) : "-"],
  ["Time in Blitzkrieg", segs.length ? Math.round(100 * blitz / END) + "%" : "-"]];
$("stats").innerHTML = stats.map(s => "<div class=stat><b>" + s[1] + "</b><span>" + s[0] + "</span></div>").join("");
function legend() {
  $("legend").innerHTML = (segs.length && S.bands ? [["var(--day)", "Day (no spawns)"], ["var(--night)", "Night"], ["var(--blitz)", "Blitzkrieg night"], ["var(--eclipse)", "Eclipse"]]
    .map(l => "<span><i class=sw style='background:" + l[0] + "'></i>" + l[1] + "</span>").join("") : "")
    + "<span><i class=sw style='background:var(--bar);border-color:var(--bar)'></i>" + metricName() + "</span>"
    + (S.asc ? "<span><i class=sw style='background:var(--purple);border-color:var(--purple)'></i>Ascension</span>" : "");
}
const metricName = () => S.metric === "hour" ? "Rebirths / hour" : S.metric === "total" ? "Rebirths earned" : "Rebirths / min";

// ---- the view (what part of the run is shown)
let view = [0, END];
function rangeView() { const n = { "15": 900, "30": 1800, "60": 3600, "180": 10800 }[S.range]; view = n ? [Math.max(0, END - n), END] : [0, END]; }
function setView(a, b) {
  let span = Math.max(60, Math.min(END, b - a));
  a = Math.max(0, Math.min(a, END - span)); view = [a, a + span]; render();
}
const pan = f => { const span = view[1] - view[0]; setView(view[0] + span * f, view[1] + span * f); };
const zoom = (f, c) => { const span = view[1] - view[0], m = c === undefined ? (view[0] + view[1]) / 2 : c, n = span * f; setView(m - (m - view[0]) * n / span, m + (view[1] - m) * n / span); };

function bucketChoices(span) {
  const m = span / 60, c = [1, 2, 5, 10, 15, 30, 60, 120].filter(b => m / b <= 400 && (m / b >= 3 || b === 1));
  return c.length ? c : [1];
}
function bucketMin() {
  const span = view[1] - view[0], c = bucketChoices(span), want = +S.bucket;
  const auto = c.find(b => span / 60 / b <= 80) || c[c.length - 1];
  const sel = $("bucket");
  sel.innerHTML = "<option value=0>Auto (" + lbl(auto) + ")</option>" + c.map(b => "<option value=" + b + ">" + lbl(b) + "</option>").join("");
  sel.value = c.includes(want) ? String(want) : "0";
  return c.includes(want) ? want : auto;
}
const lbl = b => b < 60 ? b + " min" : b / 60 + " h";

// ---- drawing
const el = (tag, attrs, parent) => { const e = document.createElementNS(NS, tag); for (const k in attrs) e.setAttribute(k, attrs[k]); if (parent) parent.appendChild(e); return e; };
function niceTop(v) { if (v <= 0) return 1; const p = Math.pow(10, Math.floor(Math.log10(v))); for (const k of [1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10]) if (k * p >= v) return k * p; return 10 * p; }
function tickStep(spanMin) { for (const s of [1, 2, 5, 10, 15, 30, 60, 120, 180, 240, 360, 480, 720]) if (spanMin / s <= 8) return s; return 1440; }

let geo = null, bars = [];
function render() {
  document.documentElement.dataset.theme = S.theme;
  document.documentElement.style.setProperty("--bar", S.color);
  legend();
  $("h1t").textContent = metricName().toUpperCase();
  const W = Math.max(320, $("c1").clientWidth), L = 54, Rm = 10, x0 = L, x1 = W - Rm;
  const [v0, v1] = view, X = t => x0 + (x1 - x0) * (t - v0) / (v1 - v0);
  const bs = bucketMin() * 60, showBands = S.bands && segs.length, total = S.metric === "total", k = S.metric === "hour" ? 60 : 1;
  bars = [];
  for (let s = Math.floor(v0 / bs) * bs; s < v1; s += bs) {
    const e = Math.min(END, s + bs);
    if (e <= s) break;
    const rate = Math.max(0, (at(e) - at(s)) / ((e - s) / 60));
    bars.push({ s, e, rate, v: total ? at(e) : rate * k });
  }
  // smoothing: a moving average over n bars (the line; the bars too when drawn as a line only)
  const n = +S.smooth, sm = bars.map((b, i) => {
    if (!n || total) return b.v;
    let sum = 0, c = 0;
    for (let j = Math.max(0, i - (n >> 1)); j <= Math.min(bars.length - 1, i + (n >> 1)); j++) { sum += bars[j].v; c++; }
    return sum / c;
  });
  const avg = (at(v1) - at(v0)) / ((v1 - v0) / 60) * k;
  const ymax = parseFloat(S.ymax);
  const top = ymax > 0 ? ymax : niceTop(Math.max(total ? 0 : avg, ...bars.map(b => b.v), 1) * 1.08);
  geo = { X, x0, x1, v0, v1 };

  // chart 1
  const H1 = +S.h1, t1 = 30, b1 = H1 - 22, c1 = $("c1");
  c1.innerHTML = ""; c1.setAttribute("viewBox", "0 0 " + W + " " + H1); c1.setAttribute("height", H1);
  const Y = v => Math.max(t1, b1 - (b1 - t1) * v / top);
  drawBands(c1, X, t1, b1, showBands);
  for (let i = 0; i <= 4; i++) {
    const y = b1 - (b1 - t1) * i / 4;
    if (S.grid || i === 0) el("line", { x1: x0, x2: x1, y1: y, y2: y, stroke: "var(--grid)" }, c1);
    el("text", { x: x0 - 6, y: y + 4, "text-anchor": "end", fill: "var(--dim)" }, c1).textContent = num(top * i / 4);
  }
  const drawBars = !total && S.style !== "line", drawLine = total || S.style !== "bars";
  if (drawBars) for (let i = 0; i < bars.length; i++) {
    const b = bars[i], v = S.style === "bars" ? sm[i] : b.v;
    const bx0 = Math.max(x0, X(b.s)), bx1 = Math.min(x1, X(b.e)), gap = bx1 - bx0 > 6 ? 1 : 0, w = Math.max(1, bx1 - bx0 - 2 * gap);
    el("rect", { x: bx0 + gap, y: Y(v), width: w, height: Math.max(0, b1 - Y(v)), fill: "var(--bar)", opacity: S.style === "both" ? .45 : showBands ? .8 : .95 }, c1);
  }
  if (drawLine && bars.length) {
    let d = "";
    bars.forEach((b, i) => { d += (i ? " L" : "M") + X((b.s + b.e) / 2).toFixed(1) + " " + Y(sm[i]).toFixed(1); });
    el("path", { d, fill: "none", stroke: "var(--bar)", "stroke-width": 2.5, "stroke-linejoin": "round" }, c1);
  }
  if (S.avg && !total) {
    const ya = Y(avg);
    el("line", { x1: x0, x2: x1, y1: ya, y2: ya, stroke: "var(--text)", "stroke-dasharray": "5 4", opacity: .8 }, c1);
    const al = "average " + num(avg) + (k === 60 ? "/h" : "/min") + (v0 > 0 || v1 < END ? " (shown)" : ""), aw = al.length * 6.6 + 10;
    el("rect", { x: x1 - aw, y: ya - 9, width: aw, height: 18, rx: 4, fill: "var(--tipbg)", opacity: .85 }, c1);
    el("text", { x: x1 - 5, y: ya + 4, "text-anchor": "end", fill: "var(--text)" }, c1).textContent = al;
  }
  if (S.asc) for (const p of A) if (p[0] >= v0 && p[0] <= v1) el("line", { x1: X(p[0]), x2: X(p[0]), y1: t1, y2: b1, stroke: "var(--purple)", "stroke-dasharray": "2 3" }, c1);
  axis(c1, X, b1, v0, v1);

  // chart 2: ascensions so far
  const H2 = +S.h2, t2 = 14, b2 = H2 - 22, c2 = $("c2");
  c2.innerHTML = ""; c2.setAttribute("viewBox", "0 0 " + W + " " + H2); c2.setAttribute("height", H2);
  drawBands(c2, X, t2, b2, showBands, true);
  const top2 = Math.max(1, ascs), Y2 = v => b2 - (b2 - t2) * v / top2;
  for (const v of [0, top2]) {
    el("line", { x1: x0, x2: x1, y1: Y2(v), y2: Y2(v), stroke: "var(--grid)" }, c2);
    el("text", { x: x0 - 6, y: Y2(v) + 4, "text-anchor": "end", fill: "var(--dim)" }, c2).textContent = v;
  }
  let d = "M" + x0 + " " + Y2(ascAt(v0));
  for (const p of A) if (p[0] > v0 && p[0] < v1) d += " H" + X(p[0]) + " V" + Y2(p[1]);
  d += " H" + x1;
  el("path", { d, fill: "none", stroke: "var(--purple)", "stroke-width": 2.5 }, c2);
  if (S.asc) for (const p of A) if (p[0] >= v0 && p[0] <= v1) el("circle", { cx: X(p[0]), cy: Y2(p[1]), r: 4, fill: "var(--purple)" }, c2);
  if (!A.length) el("text", { x: x0 + 8, y: b2 - 8, fill: "var(--dim)" }, c2).textContent = "no ascensions yet";
  axis(c2, X, b2, v0, v1);
  for (const c of [c1, c2]) {
    const bot = c === c1 ? b1 : b2;
    c._cross = el("line", { y1: 0, y2: bot, stroke: "var(--text)", opacity: 0 }, c);
    c._sel = el("rect", { y: 0, height: bot, fill: "var(--text)", opacity: 0 }, c);
  }
  phaseTable(); ascTable();
}

function drawBands(svg, X, top, bottom, show, small) {
  if (show) for (const g of segs) {
    if (g.e <= geo.v0 || g.s >= geo.v1) continue;
    const bx0 = Math.max(geo.x0, X(g.s)), bx1 = Math.min(geo.x1, X(g.e));
    el("rect", { x: bx0, y: small ? top : 0, width: Math.max(0, bx1 - bx0), height: bottom - (small ? top : 0) }, svg).style.fill = bandColor(g);
    if (!small && S.labels && g.code !== "D" && bx1 - bx0 > 26) {
      const t = el("text", { x: bx0 + 4, y: 26, fill: g.kind === "Blitzkrieg" ? "var(--text)" : "var(--dim)" }, svg);
      t.textContent = bx1 - bx0 > g.kind.length * 7 + 8 ? g.kind : g.kind.slice(0, 3);
    }
  }
  if (!small && S.days) {
    let lastX = -1e9;
    for (const m of dayMarks) {
      if (m[0] < geo.v0 || m[0] > geo.v1) continue;
      const x = X(m[0]);
      if (x - lastX < 34 || x > geo.x1 - 24) continue;
      el("text", { x: x + 3, y: 12, fill: "var(--dim)" }, svg).textContent = "Day " + m[1];
      lastX = x + 18;
    }
  }
}

function axis(svg, X, bottom, v0, v1) {
  const step = tickStep((v1 - v0) / 60) * 60;
  for (let t = Math.ceil(v0 / step) * step; t <= v1 + 1e-6; t += step) {
    const x = X(t);
    if (S.grid) el("line", { x1: x, x2: x, y1: 0, y2: bottom, stroke: "var(--grid)", opacity: .35 }, svg);
    el("line", { x1: x, x2: x, y1: bottom, y2: bottom + 5, stroke: "var(--grid)" }, svg);
    el("text", { x, y: bottom + 17, "text-anchor": x > geo.x1 - 22 ? "end" : x < geo.x0 + 22 ? "start" : "middle", fill: "var(--dim)" }, svg).textContent = tick(t);
  }
}

// ---- tables
function phaseTable() {
  const [v0, v1] = view, k = {};
  for (const g of segs) {
    const s = Math.max(g.s, v0), e = Math.min(g.e, v1);
    if (e <= s) continue;
    const o = k[g.kind] || (k[g.kind] = { label: kindLabel(g), sec: 0, reb: 0 });
    o.sec += e - s; o.reb += Math.max(0, at(e) - at(s));
  }
  const rows = Object.values(k).filter(o => o.sec >= 30).sort((p, q) => q.reb / q.sec - p.reb / p.sec);
  const span = v1 - v0, rv = at(v1) - at(v0);
  const best = Math.max(...rows.map(o => o.reb / o.sec * 60), rv / span * 60, 1e-9);
  const tr = (label, sec, reb) => "<tr><td>" + label + "</td><td class=n>" + dur(sec) + "</td><td class='n hide-s'>" + Math.round(100 * sec / span) + "%</td><td class='n hide-s'>"
    + Math.round(reb).toLocaleString() + "</td><td class=n><div class=rate><i style='width:" + Math.round(80 * reb / sec * 60 / best) + "px'></i>" + num(reb / sec * 60) + "</div></td><td class=n>" + num(reb / sec * 3600) + "</td></tr>";
  $("tbl").innerHTML = "<tr><th>Phase</th><th class=n>Time</th><th class='n hide-s'>Share</th><th class='n hide-s'>Rebirths</th><th class=n>Rebirths / min</th><th class=n>/ hour</th></tr>"
    + rows.map(o => tr(o.label, o.sec, o.reb)).join("") + tr("<b>" + (v0 > 0 || v1 < END ? "Time shown" : "Whole run") + "</b>", span, rv);
  $("phaseNote").textContent = v0 > 0 || v1 < END ? "(the time shown: " + tick(v0) + " to " + tick(v1) + ")" : "(the whole run)";
  $("tbl").closest(".card").hidden = !segs.length;
}
function ascTable() {
  const card = $("asclist").closest(".card");
  if (!A.length) { card.hidden = true; return; }
  let h = "<tr><th>Ascension</th><th>At</th><th class=n>Took</th><th class=n>Rebirths / min meanwhile</th><th class='n hide-s'>Day</th></tr>", prev = 0;
  A.forEach((p, i) => {
    const t = p[0], s = prev, inView = t >= view[0] && s <= view[1];
    h += "<tr class='click" + (inView ? "" : " out") + "' data-s=" + s + " data-e=" + t + "><td>+" + p[1] + "</td><td>" + when(t) + "</td><td class=n>" + dur(t - s) + (i ? "" : " (from the start)")
      + "</td><td class=n>" + num((at(t) - at(s)) / Math.max(1, (t - s) / 60)) + "</td><td class='n hide-s'>" + (dayAt(t) ?? "-") + "</td></tr>";
    prev = t;
  });
  $("asclist").innerHTML = h;
  for (const r of $("asclist").querySelectorAll("tr.click")) r.onclick = () => { S.range = "custom"; setView(+r.dataset.s - 30, +r.dataset.e + 30); };
}
let hSort = { k: 0, dir: -1 };
function histTable() {
  const card = $("hist").closest(".card");
  if (!HIST.length) { card.hidden = true; return; }
  const rows = HIST.map(r => {
    const u = r[0], dt = new Date(Date.UTC(+u.slice(0, 4), +u.slice(4, 6) - 1, +u.slice(6, 8), +u.slice(8, 10), +u.slice(10, 12), +u.slice(12, 14)));
    return { ended: dt, rt: r[1], ascs: r[2], rebs: r[3], rpm: r[1] ? r[3] / (r[1] / 60) : 0, per: r[5] ? r[4] / r[5] : (r[2] ? r[1] / r[2] : 0), order: r[6] };
  });
  const cols = [["Ended", "ended", 0], ["Ran for", "rt", 1], ["Ascensions", "ascs", 1], ["Rebirths", "rebs", 1], ["Rebirths / min", "rpm", 1], ["Time per ascension", "per", 1], ["Buy order", "order", 0]];
  const key = cols[hSort.k][1];
  rows.sort((a, b) => (a[key] > b[key] ? 1 : a[key] < b[key] ? -1 : 0) * hSort.dir);
  const esc = s => String(s).replace(/[&<>"']/g, c => "&#" + c.charCodeAt(0) + ";");
  let h = "<tr>" + cols.map((c, i) => "<th class='sort" + (c[2] ? " n" : "") + "' data-i=" + i + ">" + c[0] + (hSort.k === i ? (hSort.dir > 0 ? " \u25b4" : " \u25be") : "") + "</th>").join("") + "</tr>";
  for (const r of rows) h += "<tr><td>" + r.ended.toLocaleString([], { dateStyle: "medium", timeStyle: "short" }) + "</td><td class=n>" + dur(r.rt) + "</td><td class=n>+" + r.ascs
    + "</td><td class=n>" + Math.round(r.rebs).toLocaleString() + "</td><td class=n>" + num(r.rpm) + "</td><td class=n>" + (r.per ? dur(r.per) : "-")
    + "</td><td class=order title='" + esc(r.order) + "'>" + esc(r.order.replace(/\|/g, "  \u203a  ")) + "</td></tr>";
  $("hist").innerHTML = h;
  for (const th of $("hist").querySelectorAll("th.sort")) th.onclick = () => { const i = +th.dataset.i; hSort = { k: i, dir: hSort.k === i ? -hSort.dir : -1 }; histTable(); };
}

// ---- hover, drag to zoom, wheel zoom
const tip = $("tip");
let drag = null;
function tAt(svg, clientX) {
  const box = svg.getBoundingClientRect(), W = +svg.getAttribute("viewBox").split(" ")[2];
  const x = (clientX - box.left) * W / box.width;
  return { x, t: geo.v0 + (geo.v1 - geo.v0) * (x - geo.x0) / (geo.x1 - geo.x0) };
}
function hover(svg, e) {
  const { x, t } = tAt(svg, e.clientX);
  if (t < geo.v0 || t > geo.v1) { hideTip(); return; }
  for (const c of [$("c1"), $("c2")]) { c._cross.setAttribute("x1", x); c._cross.setAttribute("x2", x); c._cross.setAttribute("opacity", .35); }
  const b = bars.find(b => t >= b.s && t < b.e), g = segAt(t), day = dayAt(t);
  let h = "<div><b>" + when(t) + "</b></div>";
  if (b) h += "<div>" + num(b.rate) + " rebirths/min  \u00b7  " + num(b.rate * 60) + "/h  <span style='color:var(--dim)'>(" + tick(b.s) + "\u2013" + tick(b.e) + ")</span></div>";
  h += "<div>" + Math.round(at(t)).toLocaleString() + " rebirths earned so far</div>";
  h += "<div>" + ascAt(t) + " ascension" + (ascAt(t) === 1 ? "" : "s") + " so far</div>";
  if (day !== null || g) h += "<div style='color:var(--dim)'>" + (day !== null ? "Day " + day : "") + (day !== null && g ? "  \u00b7  " : "") + (g ? kindLabel(g) : "") + "</div>";
  tip.innerHTML = h; tip.style.display = "block";
  const tw = tip.offsetWidth, th = tip.offsetHeight;
  tip.style.left = Math.min(window.innerWidth - tw - 8, e.clientX + 14) + "px";
  tip.style.top = Math.max(8, Math.min(window.innerHeight - th - 8, e.clientY - th - 10)) + "px";
}
function hideTip() { tip.style.display = "none"; for (const c of [$("c1"), $("c2")]) if (c._cross) c._cross.setAttribute("opacity", 0); }
for (const id of ["c1", "c2"]) {
  const svg = $(id);
  svg.addEventListener("pointerdown", e => { drag = { svg, x: tAt(svg, e.clientX).x }; try { svg.setPointerCapture(e.pointerId); } catch (_) {} });
  svg.addEventListener("pointermove", e => {
    hover(svg, e);
    if (drag && drag.svg === svg) {
      const x = tAt(svg, e.clientX).x, lo = Math.max(geo.x0, Math.min(x, drag.x)), hi = Math.min(geo.x1, Math.max(x, drag.x));
      svg._sel.setAttribute("x", lo); svg._sel.setAttribute("width", Math.max(0, hi - lo)); svg._sel.setAttribute("opacity", .12);
    }
  });
  svg.addEventListener("pointerup", e => {
    if (!drag) return;
    const x = tAt(svg, e.clientX).x, lo = Math.max(geo.x0, Math.min(x, drag.x)), hi = Math.min(geo.x1, Math.max(x, drag.x));
    drag = null;
    const T = px => geo.v0 + (geo.v1 - geo.v0) * (px - geo.x0) / (geo.x1 - geo.x0);
    if (hi - lo >= 8 && T(hi) - T(lo) >= 60) { S.range = "custom"; setView(T(lo), T(hi)); } else render();
  });
  svg.addEventListener("pointerleave", () => { if (!drag) hideTip(); });
  svg.addEventListener("wheel", e => { e.preventDefault(); S.range = "custom"; zoom(e.deltaY > 0 ? 1.25 : 0.8, tAt(svg, e.clientX).t); }, { passive: false });
}

// ---- controls
const ctl = [...document.querySelectorAll("[data-k]")];
function showSettings() {
  for (const c of ctl) {
    const k = c.dataset.k;
    if (k === "bucket") continue;
    if (c.type === "checkbox") c.checked = !!S[k]; else c.value = S[k];
  }
  if (S.range === "custom") ctl.find(c => c.dataset.k === "range").value = "";
}
for (const c of ctl) {
  c.addEventListener(c.type === "range" || c.type === "number" || c.type === "color" ? "input" : "change", () => {
    const k = c.dataset.k;
    S[k] = c.type === "checkbox" ? c.checked : c.value;
    save();
    if (k === "range") rangeView();
    render();
  });
}
$("left").onclick = () => { S.range = "custom"; pan(-0.5); };
$("right").onclick = () => { S.range = "custom"; pan(0.5); };
$("zin").onclick = () => { S.range = "custom"; zoom(0.5); };
$("zout").onclick = () => { S.range = "custom"; zoom(2); };
$("reset").onclick = () => { S.range = "all"; save(); showSettings(); rangeView(); render(); };
$("defaults").onclick = () => { S = Object.assign({}, DEF); save(); showSettings(); rangeView(); render(); };
$("csv").onclick = () => {
  const lines = ["from,to,minutes_from_start,rebirths_per_min,rebirths_per_hour,rebirths_earned_so_far,ascensions_so_far,day,phase"];
  for (const b of bars) { const g = segAt(b.s); lines.push([tick(b.s), tick(b.e), (b.s / 60).toFixed(1), b.rate.toFixed(2), (b.rate * 60).toFixed(0), Math.round(at(b.e)), ascAt(b.e), dayAt(b.s) ?? "", g ? kindLabel(g) : ""].join(",")); }
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([lines.join("\r\n")], { type: "text/csv" }));
  a.download = "unsungfield_rates.csv"; a.click();
};
document.addEventListener("keydown", e => {
  if (/INPUT|SELECT/.test(document.activeElement.tagName)) return;
  if (e.key === "ArrowLeft") { S.range = "custom"; pan(-0.25); }
  else if (e.key === "ArrowRight") { S.range = "custom"; pan(0.25); }
  else if (e.key === "+" || e.key === "=") { S.range = "custom"; zoom(0.5); }
  else if (e.key === "-") { S.range = "custom"; zoom(2); }
  else if (e.key === "0") $("reset").onclick();
});
window.addEventListener("resize", render);
showSettings();
if (S.range === "custom") S.range = "all";
rangeView();
render();
histTable();
</script></body></html>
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
            $res = [UfChart]::Draw($p[1], $p[2])
            # (the interactive copy: only when asked for, and a failure there doesn't spoil the picture)
            if ($res -eq "OK" -and $p.Count -ge 4 -and $p[3]) {
                try { Write-ChartHtml $p[1] $p[3] } catch { $res = "OK (no html: $($_.Exception.Message))" }
            }
            $res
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
    elseif ($Pixel) { [UfDigits]::Read($src, 110) }
    elseif ($Big) { [UfDigits]::ReadOrange($src, "0123456789") }
    elseif ($Popup) { Format-Popup ([UfPopup]::Find($src)) $X $Y }
    elseif ($Row -ge 0) { Read-Hotbar $src $X $Y ($Row - $Y) }
    elseif ($Counts) { Read-Counts $src $Scale }
    else { Read-Lines $src $X $Y $Mode $Scale $Debug }
    $src.Dispose()
}
