#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent
CoordMode "Mouse", "Screen"
CoordMode "Pixel", "Screen"
CoordMode "ToolTip", "Screen"

; Unsungfield macro
;   - Auto ascend: opens the tech tree (K) on the ASCENSION tab, clicks the
;     Ascension node, then keeps clicking the button at the bottom of its popup
;     ("Max every other skill first") with a double click (the game asks for one
;     to confirm) so you ascend as soon as the game lets you.
;   - Auto upgrade: works through your buy steps (skill + level, e.g. Midas to
;     level 1, then Godly Precision to 3, then Midas to MAX) set on the tree in
;     the Upgrades tab: click the skill, double-click Upgrade, +1 level each.
;   - Auto attack: equips your weapon (if its hotbar slot isn't pressed in),
;     holds the mouse down on the game, drags onto the Remote Shop button and
;     lets go there - the game never sees the release, so the weapon keeps
;     swinging. Redone every few minutes.
;   - Title cases (cases.ahk): opens title cases with money while it waits for rebirths,
;     and looks at the tech tree every few minutes whether you can ascend.
;   - Crafting: a planner (what to gather, every job in order) and a machine layout
;     designer, in their own window (crafting\crafting.ahk). Only calculates and
;     draws: it has no part in the run.
;   - Discord webhook: sends a screenshot plus your rebirth and ascension counts
;     on a timer, every time you ascend, and when the macro starts / stops.
;
;   F1  start / stop       F2  quit
;   F3  pause / carry on (keeps the session: runtime, rates, chart)
;   F4  send a status update now
;   F6  set a position (after pressing a "Set" button in the Attack / Settings tab)
;   F7  mark "something just went wrong" in the detailed log, with a screenshot
;
; The counts are read off the "Ascension" panel at the top right with the
; built-in Windows OCR (unsungfield_helper.ps1 - keep it next to this script).
; Every setting saves itself to unsungfield_macro.ini as you change it.

VERSION    := "2.0.1"
ROBLOX     := "ahk_exe RobloxPlayerBeta.exe"
; Unsungfield's page: https://www.roblox.com/games/94376490993311/Unsungfield
; Opening this link starts Roblox in a public server of the game (relaunching).
GAME_LINK  := "roblox://experiences/start?placeId=94376490993311"
GAME_PLACE := "94376490993311"
RELAUNCH_TRIES := 5
RETRY_SLOW := 600000         ; ...and then one every 10 minutes (an internet outage can last)
STUCK_RESTART := 1200000     ; no rebirths for this long: Roblox is restarted (StuckRestart), once an hour at most
COVER_MAX := 180000          ; how long upgrades and ascending wait while the hotbar can't be seen (TreeHeld)
ROBLOX_LOGS := EnvGet("LOCALAPPDATA") "\Roblox\logs"
HELPER_PS1 := A_ScriptDir "\unsungfield_helper.ps1"
; Everything the macro writes (settings, logs, history, screenshots) lives in data\,
; so the folder itself shows just the macro, its helper and the readme.
DATA_DIR   := A_ScriptDir "\data"
INI        := DATA_DIR "\unsungfield_macro.ini"
LOG_FILE   := DATA_DIR "\unsungfield_macro.log"
WORK_DIR   := A_Temp "\unsungfield_macro"
REQ_FILE   := WORK_DIR "\req.txt"
OUT_FILE   := WORK_DIR "\out.txt"
SESSION_FILE := DATA_DIR "\unsungfield_session.txt"
HISTORY_FILE := DATA_DIR "\unsungfield_history.csv"
LAST_RUN_FILE := DATA_DIR "\last_run_chart.txt"   ; the last run's chart data (SaveRunData)
LOG_DIR    := DATA_DIR "\logs"
DEBUG_DIR  := DATA_DIR "\debug"
; The detailed debug log (Settings > "Detailed debug log"): every decision, click,
; key, pixel check and helper request, with millisecond times. Safe to share:
; webhook tokens and the Discord user ID are blanked out.
TRACE_FILE := DATA_DIR "\unsungfield_trace.log"
TRACE_OLD  := DATA_DIR "\unsungfield_trace.old.log"   ; the previous TRACE_MAX
TRACE_MAX  := 100000000         ; bytes per detailed log file (~7.5 MB an hour: 13 to 26 hours in the two)
SHOTS_MAX  := 100               ; debug screenshots kept
SHOTS_KIND := 10                ; ...of one problem (DebugShot)
MoveToDataDir()

; Up to v1.9.3 these sat next to the script: moved into data\ on the first start
; (never overwriting one that's already there).
MoveToDataDir() {
    DirCreate(DATA_DIR)
    for name in ["unsungfield_macro.ini", "unsungfield_macro.log", "unsungfield_session.txt", "unsungfield_history.csv"
               , "unsungfield_trace.log", "unsungfield_trace.old.log"]
        if FileExist(A_ScriptDir "\" name) && !FileExist(DATA_DIR "\" name)
            try FileMove(A_ScriptDir "\" name, DATA_DIR "\" name)
    for name in ["logs", "debug", "screens_keep"]
        if DirExist(A_ScriptDir "\" name) && !DirExist(DATA_DIR "\" name)
            try DirMove(A_ScriptDir "\" name, DATA_DIR "\" name)
}

; Colours sampled from the game (RGB).
GREEN_TAB   := 0x3FA058   ; the selected tab at the bottom of the tech tree
PURPLE_NODE := 0xC973EA   ; the Ascension node's fill
POPUP_TEAL  := 0x61AFBF   ; a skill popup's title bar
; (The Ascension popup's button is grey C9C5BC, like an unbought skill, and a
; skill popup's Upgrade button green 2F9E4F: ButtonKind judges both by colour family.)

; Where to look, as fractions of the Roblox window: [x, y, w, h].
DAILY_AREA := [0.004, 0.514, 0.144, 0.229]   ; the Rewards panel: DAILY (CLICK TO CLAIM / Next in 5h 46m) and PLAYTIME
PANEL_AREA := [0.55, 0.00, 0.45, 0.16]   ; "REBIRTHS 304/2500  ASCENSIONS 32/100"
TABS_AREA  := [0.30, 0.90, 0.40, 0.10]   ; SKILLS / TECH / ASCENSION
TREE_AREA  := [0.16, 0.08, 0.66, 0.78]   ; where the Ascension node can be
NODE_AREA  := [0.10, 0.06, 0.78, 0.86]   ; where tree skills can be
; The "what it's doing" bar over Roblox: the empty bottom-left corner under SAVE,
; left of the hotbar. (Not the top: skill popups can open up there.)
OVERLAY_AREA := [0.006, 0.935, 0.235, 0.055]


; Window colours.
TH := {bg: "14171C", side: "0F1216", card: "1C2129", field: "11151A", line: "29303A", text: "D8DEE6", dim: "7D8794"
     , accent: "4FB3CC", accentHi: "6CC6DC", onAccent: "0B1820", good: "3DD68C", bad: "FF6B6B", warn: "E5B84F"
     , stop: "E5484D", stopHi: "F06368", lineHi: "36404C", navOn: "1C222B", navHi: "171C23"}

; The ascension tree: name, position (from a 2000-wide screenshot, only used to
; draw the order editor) and the skill it hangs off.
TREE_NODES := [
    ["Ascension",        963, 360, "Transcendence"],
    ["Transcendence",    963, 490, ""],
    ["Eternal Body",     838, 455, "Transcendence"],
    ["Divine Armor",     748, 350, "Eternal Body"],
    ["Aegis",            658, 255, "Divine Armor"],
    ["Radiant Aura",     570, 150, "Aegis"],
    ["Soul Harvest",     706, 480, "Eternal Body"],
    ["Phoenix",          577, 505, "Soul Harvest"],
    ["Godly Precision", 1090, 450, "Transcendence"],
    ["Blitz Dash",      1178, 350, "Godly Precision"],
    ["Flash Step",      1268, 255, "Blitz Dash"],
    ["Wind Walker",     1357, 150, "Flash Step"],
    ["Annihilation",    1220, 480, "Godly Precision"],
    ["Godslayer",       1350, 505, "Annihilation"],
    ["Overclock",        885, 600, "Transcendence"],
    ["Bastion",          763, 655, "Overclock"],
    ["Architect",        642, 710, "Bastion"],
    ["Farsight",         872, 735, "Overclock"],
    ["Midas",           1042, 600, "Transcendence"],
    ["Fortune's Favor", 1163, 655, "Midas"],
    ["Golden Eggs",     1284, 710, "Fortune's Favor"],
    ["Enlightenment",   1055, 735, "Midas"],
    ["Mobile Bank",     1068, 865, "Enlightenment"],
    ["Memory Expansion",1083, 995, "Mobile Bank"]
]
SKILLS := []                      ; everything you can buy (all but Ascension)
for nd in TREE_NODES
    if nd[1] != "Ascension"
        SKILLS.Push(nd[1])
; Levels per skill as far as known (5 unless listed). Only limits the editor's
; level picker: a MAX step always buys until the game says MAXED.
; The lobby's start days, one '>' click apart (user, 2026-11-28). Past 65: unknown.
START_DAYS := [1, 5, 10, 15, 25, 35, 50, 65]
MAX_LEVEL := Map("Fortune's Favor", 1, "Phoenix", 1, "Architect", 1, "Mobile Bank", 3, "Memory Expansion", 3)

; Every setting in the window: [cfg name, ini section, ini key, default, lowest,
; highest, control in the window]. Lowest "" = text; 0 / 1 = an ON/OFF switch.
SETTINGS := [
    ["autoAscend",      "Ascend",   "AutoAscend",              1,     0, 1,     "auto"],
    ["clickMs",         "Ascend",   "ClickEveryMs",            1500,  200, 60000, "clickMs"],
    ["webhookOn",       "Webhook",  "WebhookOn",               1,     0, 1,     "webhookOn"],
    ["botOn",           "Webhook",  "BotOn",                   1,     0, 1,     "botOn"],
    ["webhook",         "Webhook",  "Url",                     "",    "", "",   "url"],
    ["userId",          "Webhook",  "UserId",                  "",    "", "",   "userId"],
    ["botToken",        "Webhook",  "BotToken",                "",    "", "",   "botToken"],
    ["botChannel",      "Webhook",  "BotChannel",              "",    "", "",   "botChannel"],
    ["botUsers",        "Webhook",  "BotAlsoObey",             "",    "", "",   "botUsers"],
    ["notifyAscend",    "Webhook",  "MessageOnAscend",         1,     0, 1,     "notifyAsc"],
    ["pingAscend",      "Webhook",  "PingOnAscend",            1,     0, 1,     "ping"],
    ["notifyStartStop", "Webhook",  "MessageOnStartStop",      1,     0, 1,     "startStop"],
    ["attachShot",      "Webhook",  "AttachScreenshot",        1,     0, 1,     "shot"],
    ["attachChart",     "Webhook",  "AttachRateChart",         1,     0, 1,     "chart"],
    ["statusMin",       "Webhook",  "StatusEveryMinutes",      10,    0, 1440,  "statusMin"],
    ["liveStatus",      "Webhook",  "EditOneStatusMessage",    1,     0, 1,     "live"],
    ["showEta",         "Webhook",  "ShowEta",                 1,     0, 1,     "eta"],
    ["showDoing",       "Webhook",  "ShowDoingNow",            1,     0, 1,     "doing"],
    ["showWeapon",      "Webhook",  "ShowWeapon",              1,     0, 1,     "weapon"],
    ["showProblems",    "Webhook",  "ShowProblems",            1,     0, 1,     "probs"],
    ["stopSummary",     "Webhook",  "SessionSummaryOnStop",    1,     0, 1,     "summary"],
    ["alertStuck",      "Alerts",   "AlertWhenStuck",          1,     0, 1,     "alStuck"],
    ["stallMin",        "Alerts",   "NoRebirthsMinutes",       10,    2, 240,   "stallMin"],
    ["ascOverdue",      "Alerts",   "AlertAscensionOverdue",   1,     0, 1,     "overdue"],
    ["alertDc",         "Alerts",   "AlertDisconnected",       1,     0, 1,     "alDc"],
    ["alertClosed",     "Alerts",   "AlertRobloxClosed",       1,     0, 1,     "alClosed"],
    ["dailyRemind",     "Alerts",   "RemindDailyReward",       1,     0, 1,     "dailyRemind"],
    ["pingAlerts",      "Alerts",   "PingOnAlerts",            1,     0, 1,     "pingAlerts"],
    ["autoRejoin",      "Alerts",   "ClickReconnect",          1,     0, 1,     "rejoin"],
    ["rejoinDay",       "Alerts",   "RejoinStartDay",          15,    1, 65,    "rejoinDay"],   ; (65: the lobby's last start day)
    ["lowDayRestart",   "Alerts",   "LowDayRestart",           1,     0, 1,     "lowDay"],
    ["deploySpot",      "Alerts",   "DeploySpot",              0,     0, 9,     "deploySpot"],   ; 0 = as the game shows it
    ["key",             "Settings", "TreeKey",                 "k",   "", "",   "key"],
    ["delay",           "Settings", "UiDelayMs",               500,   100, 5000, "delay"],
    ["readSec",         "Settings", "ReadCountsEverySeconds",  10,    2, 600,   "readSec"],
    ["showBar",         "Settings", "ShowBarOverRoblox",       1,     0, 1,     "showBar"],
    ["showRates",       "Settings", "ShowRatesPopup",          1,     0, 1,     "rates"],
    ["showCraft",       "Settings", "ShowCraftingCard",        1,     0, 1,     "craftHud"],
    ["trace",           "Settings", "DetailedLog",             1,     0, 1,     "trace"],
    ["autoUpgrade",     "Upgrades", "AutoUpgrade",             1,     0, 1,     "autoUpg"],
    ["upgradeSec",      "Upgrades", "CheckEverySeconds",       30,    5, 3600,  "upgSec"],
    ["skipBroke",       "Upgrades", "SkipUnaffordable",        0,     0, 1,     "skipBroke"],
    ["autoCases",       "Cases",    "OpenTitleCases",          0,     0, 1,     "autoCases"],
    ["caseSizes",       "Cases",    "Batches",                 "5",   "", "",   "caseSizes"],   ; which of CASE_BATCHES (1 = x1 ... 8 = x50K); "5,8" = both, in turn
    ["caseCheckMin",    "Cases",    "CheckAscendEveryMinutes", 3,     1, 60,    "caseCheck"],
    ["autoAttack",      "Attack",   "AutoAttack",              0,     0, 1,     "autoAtk"],
    ["weapons",         "Attack",   "Weapons",                 "Ascended Lilac, Shattered Sun", "", "", "weapons"],
    ["equipOnStart",    "Attack",   "EquipOnStart",            1,     0, 1,     "equipStart"],
    ["attackMin",       "Attack",   "RedoEveryMinutes",        12,    1, 240,   "atkMin"],
    ["weaponCheckMin",  "Attack",   "CheckWeaponEveryMinutes", 3,     0, 60,    "wpnMin"]
]
; Positions set with F6, as fractions of the Roblox window: [cfg name, ini key prefix].
; (From cMenu on they're title cases': CASE_POS in cases.ahk.)
POSITIONS := [["btn", "Button"], ["node", "Node"], ["shop", "Shop"]
            , ["cMenu", "CaseMenu"], ["cCos", "CaseCosmetics"], ["cTitles", "CaseTitles"], ["cCase", "CaseCase"], ["cSkip", "CaseSkip"]
            , ["cX1", "CaseX1"], ["cX50K", "CaseX50K"], ["cOk", "CaseOk"], ["cClose", "CaseClose"]]

DllCall("winmm\timeBeginPeriod", "uint", 1)

cfg        := LoadConfig()
ui         := {}
counts     := ""      ; last good read: {reb, rebMax, asc, ascMax}
running    := false
paused     := false
aborting   := false   ; set by Stop so a step in progress gives up early
acting     := false   ; a step is using the mouse / keyboard / helper right now
busy       := false   ; a helper request is in flight
startTick  := 0
stopTick   := 0
ascGained  := 0
rebGained  := 0       ; rebirths earned this run (spending / ascending doesn't subtract)
lastReb    := ""      ; last trusted rebirth count
lastRebAt  := 0
pendingReb := ""      ; a big jump waiting for the next reading to agree
rateLog    := []      ; [tick, rebGained] after each trusted reading this run
ascLog     := []      ; [tick, ascGained] at each ascension this run
phase      := ""      ; "Day" (no spawns) / "Night" / "Eclipse" as last read off the day panel ("" = unknown)
phaseNote  := ""      ; what follows it on the panel ("Blitzkrieg", "Darkest Night"), if it read
phaseDetail := ""     ; the word after a Darkest Night ("Fourth"), for the log and the status
phaseDay   := ""      ; the day number above it
phaseSince := 0       ; when that phase began (0 = it was already on when first read)
phaseSeen  := 0       ; when the panel last read
nextPhase  := 0
phaseLog   := []      ; [tick, "D"/"N"/"E"/"?", day] at each change this run, for the chart
lowReads   := 0       ; panel reads in a row that gave a day below the start day
lowDayNext := 0       ; no low-day restart before this tick
lowDayFloor := 0      ; a restart's new room began on this (low) day: only restart below it
lowDayCheck := false  ; look at the day the new room starts on, after a low-day restart
clicks     := 0
popupBtn   := ""      ; where the popup's button was found last time
popupOff   := ""      ; {dx, dy} from the node click to the popup's button
popupNode  := ""      ; {x, y, h} of the node popupOff was learned on (it only holds there)
ascTrusted := ""      ; the last ascension count read properly (not one taken after 3 odd reads)
popupCheckedAt := 0   ; when the Ascension button was last found by its words (checked every 5 min)
ascTab     := ""      ; where the ASCENSION tab was found last time
openedTree := false   ; we pressed the tree key during this step
nextRead   := 0
nextStatus := 0
pendingReport := ""   ; a report Tick should send next ("start", "status")
armed      := ""      ; "btn" / "node" / "shop" while waiting for F6
hotbarAt   := ""      ; the hotbar's MENU button as OCR found it: {x, y, w, h}
equipPending := false ; check the weapon on the next step (set by Start)
nextAttack := 0       ; when to redo the auto attack trick
overlay    := ""      ; the bar over Roblox
ratesPop   := ""      ; the rates card in Roblox's bottom-right corner
posts      := []      ; Discord messages still uploading: [{pid, res, kind, files, start}]
unsent     := []      ; alerts that couldn't be sent, oldest first: [{kind, extra, at, time}] (ResendStep)
noted      := Map()   ; last thing logged per topic, so repeats aren't logged again
lastShot   := Map()   ; reason -> when a debug screenshot was last saved
helperPid  := 0
lastSent   := "-"
order      := LoadOrder() ; buy steps, in order: [{name, lvl}], lvl 0 = MAX
preset     := LoadPreset() ; the saved order (in [Presets]) that edits go into, "" = none
treeMap    := Map()       ; skill name -> {x, y} where it was found on screen
btnOff     := Map()       ; skill name -> {dx, dy} from the skill to its Upgrade button
maxed      := Map()       ; skills seen MAXED (cleared when you ascend)
levels     := Map()       ; skill -> level last read off its popup
passTried  := Map()       ; "x,y" of skills that wouldn't open this pass
curNodes   := []          ; skills on screen during an upgrade pass
popupOpen  := false       ; we opened a skill popup and haven't closed it
layoutMap  := Map()       ; skill -> node on screen, predicted from the tree layout
upgradeState := ""        ; how the last upgrade pass went: progress / wait / retry
waitingFor := ""          ; the step the last pass couldn't afford, for the status bar
fitCount   := 0           ; skills on screen when zooming out last stopped helping
nextUpgrade := 0
retries    := 0           ; upgrade passes in a row that hit a hiccup
upgrades   := 0
ed         := ""          ; the tree order editor window
; webhook extras
lastGainAt := 0           ; when the rebirths last went up (or an ascension reset them)
lastReadOk := 0           ; when the counts were last read
lastBuyAt  := 0           ; when an upgrade was last bought
activeSince := 0          ; when Roblox last became the active window (alert clocks start no earlier)
alertOn    := Map()       ; alert key -> its title while that alert is on
nextDcCheck := 0          ; when to look for Roblox's "Disconnected" box next
problems   := Map()       ; problem -> times, since the last status update
sessionProblems := Map()  ; problem -> times, this run
lastDebug  := ""          ; newest debug screenshot, e.g. debug\1128_130534_missing_MobileBank.png
activity   := ""          ; what it's doing (the status bar, minus its own Discord messages)
weaponState := ""         ; what the last weapon check found / did
lastAttackAt := 0         ; when the auto attack trick was last done
liveMsgId  := ""          ; the Discord status message being edited in place
liveDest   := ""          ; where it was posted (DiscordDest), "" = not known (a resumed session)
liveStale  := false       ; something was posted below it: move it to the bottom next time
liveBroken := false       ; editing it failed this run: post new status messages instead
revealTried := false      ; zoomed out this upgrade pass to look for a hidden skill
layoutMissed := Map()     ; skill -> {x, y}: where the last layout fit expected the skills it didn't see
brokeCost  := ""          ; "Need N rebirths" on the last skill that couldn't be afforded
waitCost   := ""          ; rebirths the step it's saving up for costs ("" = unknown)
lastPassAt := 0           ; when the last upgrade pass ran
pauseStart := 0           ; when F3 paused the run
nextWeaponCheck := 0      ; when to look at the hotbar between auto attack redos
nextChatCheck := 0        ; when to look whether Roblox's chat is open (and close it)
botPid     := 0           ; the helper's Discord bot process (-Bot), while a bot is set
newRoomAsk := NewAsk()  ; "New room" asked from Discord: done in the main loop (in the day)
popupSeen := ""           ; the button of an open popup, from its level box (FindNode's last look), "" = none seen
pendingWeapon := false    ; "Weapon trick" asked from Discord: done in the main loop, then reported
attackNote := ""          ; how the last auto attack went, in words (for the weapon report)
lastSlots  := []          ; the hotbar as last read (for the weapon report)
gr :={kind: "", range: "all", date: "", dates: [], file: ""}   ; the Graphs window: which graph, its options, the picture shown
weaponFollowAt := 0       ; when to send the weapon report's follow-up (rebirths since), 0 = none
weaponBefore := ""        ; rebirths in the 2 minutes before that weapon trick
nextReconnect := 0        ; no clicking Reconnect again before this
rj         := NewRejoin()  ; the walk through the game's menus after a reconnect (rj.on while it runs)
dcSeen     := ""          ; what the last look for Roblox's "Disconnected" box found ("" = not looked since)
dayDoubt   := false       ; the day panel's last read may have lost a digit: look again soon
diedAt     := 0           ; when the game's Revive window last came up (DeathCheck)
capRun     := {peak: 0, low: 0}   ; at 100/100: the rebirths seen near the cap, and reads in a row near 0 since (CapStep)
menuCheckNow := false     ; look for the game's menus on the next tick (set on F1: you may start on the title screen)
coverSince := 0           ; since when the hotbar can't be seen (something covers the game), 0 = it was seen last time
treeHold   := 0           ; the tech tree stays closed until then (a box under it was just clicked)
lockCheckNow := false     ; check the game's Ctrl mouse lock is off on the next tick (F1, rejoin start / end)
traceDepth := 0           ; nesting of the steps in the detailed log
ignoreInputBefore := 0    ; your mouse / keyboard input before this (up to 3 s after F1 / F3, 1.5 s after F7) doesn't hold the macro up
userHold   := false       ; holding off: you're using the mouse / keyboard
rl         := NewRelaunch() ; Roblox gone (closed, crashed, frozen, server shut down) and relaunching it
rlog       := NewRobloxLog() ; what Roblox's own log says: on the app's Home page, or in which game

; The crafting planner, the machine layout designer and the crafter (stations, Furnace,
; Crusher): their own window, nothing to do with the run. Only the crafter clicks, and only on F5.
#Include "crafting\crafting.ahk"
; Opening title cases between looks at the tech tree: part of the run.
#Include "cases.ahk"

; `AutoHotkey.exe unsungfield_macro.ahk /test` checks the parsing and exits.
if A_Args.Length && A_Args[1] = "/test" {
    try RunSelfTest()
    catch as e                           ; (printed, not a dialog nobody may be there to close)
        FileAppend(Format("ERROR {}: {} (line {}, {})`n{}`n", Type(e), e.Message, e.Line, e.What, e.Stack), "*")
    ExitApp()
}
; `/menutest a.png b.png ...` prints what the rejoin would click on each screenshot, in order.
if A_Args.Length && A_Args[1] = "/menutest" {
    try RunMenuTest()
    catch as e                           ; (printed, not a dialog nobody may be there to close)
        FileAppend(Format("ERROR {}: {} (line {}, {})`n{}`n", Type(e), e.Message, e.Line, e.What, e.Stack), "*")
    ExitApp()
}

; `/casetest a.png b.png ...` prints what the title case opener sees on each screenshot.
if A_Args.Length && A_Args[1] = "/casetest" {
    try RunCaseTest()
    catch as e
        FileAppend(Format("ERROR {}: {} (line {}, {})`n{}`n", Type(e), e.Message, e.Line, e.What, e.Stack), "*")
    ExitApp()
}

; With the hooks in, A_TimeIdlePhysical counts only your own mouse / keyboard,
; not the macro's (injected) input: see UserActive.
InstallKeybdHook()
InstallMouseHook()

BuildGui()
; `/guitest <page> <file>` (a layout check for changes to the window): the settings
; window off screen and not activated, on that page; its handle goes to <file> for
; a capture (PrintWindow), and it closes itself after 10 s. No helper, no game input.
if A_Args.Length >= 3 && A_Args[1] = "/guitest" {
    ShowPage(A_Args[2])
    ui.win.Show("x-4000 y0 NoActivate")
    FileAppend(ui.win.Hwnd, A_Args[3])
    Sleep 10000
    ExitApp()
}
; `/graphtest <graph> <file>` (a check of the Graphs window, from a copy of the macro so
; #SingleInstance leaves yours open): the window off screen, not activated, on that
; graph (run / rebirths / asc / days / history), its handle to <file> for a capture;
; it closes itself after 20 s. Its own helper work folder, so a running macro's
; helper never picks up its requests. No game input.
if A_Args.Length >= 3 && A_Args[1] = "/graphtest" {
    WORK_DIR := A_Temp "\unsungfield_graphtest", REQ_FILE := WORK_DIR "\req.txt", OUT_FILE := WORK_DIR "\out.txt"
    BuildGraphs()
    ui.graphs.Show("x-4000 y0 NoActivate")
    GraphShow(A_Args[2])
    FileAppend(ui.graphs.Hwnd, A_Args[3])
    Sleep 20000
    ExitApp()
}
; `/crafttest <a tab: plan, layout, ... (CRAFT_TABS) / hud / hudedit> <file>`: the same for the crafting window
; and the card over Roblox (from a copy).
if A_Args.Length >= 3 && A_Args[1] = "/crafttest" {
    if InStr(A_Args[2], "hud") {
        hud.mode := "test", hud.edit := A_Args[2] = "hudedit"
        HudShow(), HudShow()
        FileAppend(hud.g.Hwnd, A_Args[3])
    } else {
        BuildCraft()
        CraftTab(A_Args[2])
        craft.win.Show("x-4000 y0 NoActivate")
        FileAppend(craft.win.Hwnd, A_Args[3])
    }
    Sleep 10000
    ExitApp()
}
ui.win.Show(WinActive(ROBLOX) ? "NoActivate" : "")
StartHelper()                       ; loading Windows OCR takes a few seconds
OnExit(OnQuit)
SetTimer(BotTick, 1000)              ; the Discord bot (buttons from your phone), when one is set
SetTimer(UpdateRuntime, 1000)
hud.mode := "live"
SetTimer(StTick, 5000)
SetTimer(HudShow, 400)               ; the crafting card over Roblox (crafting\hud.ahk)
SetTimer(WatchUserInput, 250)
A_TrayMenu.Insert("1&", "Show the window", ShowMainWindow)
A_TrayMenu.Insert("2&")
A_TrayMenu.Default := "Show the window"
A_IconTip := "Unsungfield macro " VERSION

F1::ToggleRun()
F3::TogglePause()
F4::RequestStatus()
F7::MarkTrace()
#HotIf armed != ""
F6::CapturePos()
; Quitting only from Roblox or the macro's own windows, so F2 in another program
; doesn't close it by accident.
#HotIf WinActive(ROBLOX) || WinActive("ahk_pid " ProcessExist())
F2::ExitApp()
F8::ToggleRatesPop()
F10::HudSwitch()
F5::StToggle("craft")                ; crafting at a station or machine (crafting\station.ahk): start / stop
#HotIf

; ================================================================ settings

LoadConfig() {
    if !FileExist(INI)
        FileAppend("", INI, "UTF-16")   ; IniRead can't see the first section past a UTF-8 BOM
    c := {}
    for s in SETTINGS {
        v := Trim(IniRead(INI, s[2], s[3], s[4]))
        c.%s[1]% := s[5] = "" ? v : Clamp(v, s[4], s[5], s[6])
    }
    if c.key = ""
        c.key := "k"
    ; F6 positions: fractions of the Roblox window (0..1), "" = not set
    for p in POSITIONS
        for xy in ["X", "Y"] {
            v := Trim(IniRead(INI, "Positions", p[2] "Rel" xy, ""))
            c.%p[1] xy% := IsNumber(v) && v >= 0 && v <= 1 ? Float(v) : ""
        }
    ConvertOldPositions(c)
    return c
}

Clamp(v, def, lo, hi) => IsInteger(v) ? Max(lo, Min(hi, Integer(v))) : def

; Runs on every change in the window. Only what changed is written to the ini.
SaveSettings(*) {
    for s in SETTINGS {
        k := s[1], ctl := ui.%s[7]%
        v := ctl.Value
        if s[5] = "" {
            v := Trim(v)
            if k = "key" && v = ""
                v := "k"
        } else
            v := Clamp(v, cfg.%k%, s[5], s[6])
        if v == cfg.%k%                  ; (== : the webhook token is case-sensitive)
            continue
        if k = "trace"
            Trace("detailed log switched " (v ? "on" : "off"), true)
        cfg.%k% := v
        IniWrite(v, INI, s[2], s[3])
        if k = "showBar" && !v
            HideOverlay()
        if k = "showCraft"
            HudShow()
        if k = "autoAscend" || k = "autoUpgrade"
            CaseShowCheck()
    }
    ShowWebhookStatus()
}

; Leaving a number box: show the value in use (typing 100 where the least is
; 200 uses 200, so the box says so).
ShowValuesInUse(*) {
    for s in SETTINGS
        if s[5] != "" && (ctl := ui.%s[7]%) is Gui.Edit && ctl.Value != cfg.%s[1]%
            ctl.Value := cfg.%s[1]%
}

SavePositions() {
    for p in POSITIONS
        for xy in ["X", "Y"]
            IniWrite(cfg.%p[1] xy%, INI, "Positions", p[2] "Rel" xy)
    ShowPositions()
}

; Positions used to be saved as screen pixels (ShopX=187): turned into fractions
; of the Roblox window once, the first time Roblox is open. True if any were.
ConvertOldPositions(c) {
    done := false
    for p in POSITIONS {
        if p[1] = "cMenu"                    ; (the title cases' came later, never as pixels)
            break
        x := Trim(IniRead(INI, "Positions", p[2] "X", "")), y := Trim(IniRead(INI, "Positions", p[2] "Y", ""))
        if x = "" && y = "" {                ; never set: just tidy the old keys away
            IniDelete(INI, "Positions", p[2] "X")
            IniDelete(INI, "Positions", p[2] "Y")
            continue
        }
        if IsInteger(x) && IsInteger(y) {
            if !Client(&cx, &cy, &cw, &ch)
                return done                  ; Roblox isn't open: next time
            ; (one outside the window can't be a fraction of it: dropped, set it again)
            if x >= cx && x < cx + cw && y >= cy && y < cy + ch {
                c.%p[1] "X"% := Round((x - cx) / cw, 6), c.%p[1] "Y"% := Round((y - cy) / ch, 6)
                IniWrite(c.%p[1] "X"%, INI, "Positions", p[2] "RelX")
                IniWrite(c.%p[1] "Y"%, INI, "Positions", p[2] "RelY")
            }
        }
        IniDelete(INI, "Positions", p[2] "X")
        IniDelete(INI, "Positions", p[2] "Y")
        done := true
    }
    return done
}

; A position set with F6, on screen right now: {x, y}, or "" when it isn't set.
PosAt(what) {
    fx := cfg.%what "X"%, fy := cfg.%what "Y"%
    if fx = "" || !Client(&cx, &cy, &cw, &ch)
        return ""
    return {x: cx + Round(fx * cw), y: cy + Round(fy * ch)}
}

; For the log: "1280,400" or "auto".
PosStr(what) => (p := PosAt(what)) ? p.x "," p.y : cfg.%what "X"% = "" ? "auto" : "(Roblox not open)"

ValidWebhook(url) => RegExMatch(url, "i)^https://(?:(?:canary|ptb)\.)?discord(?:app)?\.com/api/(?:v\d+/)?webhooks/\d+/[\w-]+(?:\?thread_id=\d+)?$")

; The webhook URL with a path ("/messages/<id>") and a query ("wait=true") added.
; A thread webhook's "?thread_id=N" stays in the query, after the path.
WebhookUrl(path := "", query := "") {
    base := cfg.webhook, q := ""
    if p := InStr(base, "?")
        q := SubStr(base, p + 1), base := SubStr(base, 1, p - 1)
    if query != ""
        q := q = "" ? query : q "&" query
    return base path (q = "" ? "" : "?" q)
}
ValidUserId(id) => RegExMatch(id, "^\d{15,21}$")

; ---------------------------------------------------------------- Discord bot
; With a bot token and a channel set, the bot posts every message (instead of the
; webhook) and the status messages carry buttons: Status, Screenshot, New room,
; Reload Roblox. The helper's -Bot process stays connected to Discord and hands
; each tap from your user ID to the macro (BotTick); the macro does it and answers.
; Mark problem asks for a note first (a text box in Discord, which the helper opens).
ValidBotToken(t) => RegExMatch(t, "^[\w-]{20,}\.[\w-]{4,}\.[\w-]{20,}$")

; The accounts the bot obeys: your user ID (the one pinged), then any others set on
; the Discord page ("other accounts it obeys too"). Only well-formed IDs count.
BotOwners() {
    ids := []
    for v in [cfg.userId, StrSplit(cfg.botUsers, [",", ";", " "])*]
        if ValidUserId(v := Trim(v)) {
            seen := false
            for x in ids
                seen := seen || x == v
            if !seen
                ids.Push(v)
        }
    return ids
}
IsBotOwner(id) {
    for x in BotOwners()
        if x == id
            return true
    return false
}
; Each has an ON/OFF on the Discord page; off keeps its token / URL saved.
BotOn() => cfg.botOn && ValidBotToken(cfg.botToken) && ValidUserId(cfg.botChannel)
WebhookOn() => cfg.webhookOn && ValidWebhook(cfg.webhook)
CanPost() => BotOn() || WebhookOn()

; Where messages go right now, to tell when that changed (the live status message
; can only be edited where it was posted). Kept in memory only and never logged
; (it holds the webhook URL, a secret).
DiscordDest() => BotOn() ? "bot " cfg.botChannel : "webhook " cfg.webhook

NoPostWhy() =>!cfg.botOn && !cfg.webhookOn ? "The bot and the webhook are both switched off (Discord page)"
    : "Set up the bot or a webhook on the Discord page first"

; Where a message goes: the bot's channel, or the webhook (path "/<message id>").
DiscordUrl(path := "", query := "") => BotOn() ? "https://discord.com/api/v10/channels/" cfg.botChannel "/messages" path
    : WebhookUrl(path = "" ? "" : "/messages" path, query)

; curl's extra arguments for the bot: the token comes from a file (in your temp
; folder), so it never shows on a command line or in the log.
AuthArg() => BotOn() ? ' -H @"' BotAuthFile() '"' BotAgent() : ""
; (Discord wants a bot to say it is one: it refused PowerShell's browser-like agent, 11/29)
BotAgent() => ' -A "DiscordBot (https://github.com/bitherg/unsungfield-macro, ' VERSION ')"'
BotAuthFile() {
    f := WORK_DIR "\bot_auth.txt"
    DirCreate(WORK_DIR)
    line := "Authorization: Bot " cfg.botToken
    try if FileExist(f) && FileRead(f) == line
        return f
    try FileDelete(f)
    FileAppend(line, f)
    return f
}

; The bot's application id (the first part of its token is that number in base64).
BotAppId() {
    if !ValidBotToken(cfg.botToken)
        return ""
    b64 := StrSplit(cfg.botToken, ".")[1]
    b64 .= SubStr("===", 1, Mod(4 - Mod(StrLen(b64), 4), 4))
    if !DllCall("Crypt32\CryptStringToBinary", "str", b64, "uint", 0, "uint", 1, "ptr", 0, "uint*", &n := 0, "ptr", 0, "ptr", 0)
        return ""
    buf := Buffer(n)
    DllCall("Crypt32\CryptStringToBinary", "str", b64, "uint", 0, "uint", 1, "ptr", buf, "uint*", &n, "ptr", 0, "ptr", 0)
    id := StrGet(buf, n, "UTF-8")
    return RegExMatch(id, "^\d{15,21}$") ? id : ""
}

; The link that adds the bot to a server: it may see the channel, post, attach
; files and embeds, and have slash commands (view channel, send messages, embed
; links, attach files, read history = 117760).
CopyBotInvite() {
    if !(id := BotAppId()) {
        SetStatus("Paste the bot token first (Developer Portal > your app > Bot > Reset Token)")
        return
    }
    A_Clipboard := "https://discord.com/oauth2/authorize?client_id=" id "&scope=bot%20applications.commands&permissions=117760"
    SetStatus("Invite link copied: open it in a browser and pick your server")
}

; The bot line on the Discord page: set up?, and what its process last said.
ShowBotStatus() {
    if !IsSet(ui) || !IsObject(ui) || !ui.HasOwnProp("botStatus")
        return
    s := "", c := TH.dim
    if !cfg.botOn
        s := "Bot off" (cfg.botToken != "" ? " (its token stays saved)" : "") ": " (WebhookOn() ? "messages go through the webhook below." : "no buttons on your phone.")
    else if cfg.botToken = "" && cfg.botChannel = ""
        s := "No bot: messages go through the webhook below (no buttons)."
    else if !ValidBotToken(cfg.botToken)
        s := "That doesn't look like a bot token.", c := TH.bad
    else if !ValidUserId(cfg.botChannel)
        s := "Paste the channel ID too (Developer Mode on, right-click the channel).", c := TH.bad
    else {
        st := ""
        try st := Trim(FileRead(WORK_DIR "\bot_state.txt"), " `r`n")
        st := RegExReplace(st, "^\d{4}-\d\d-\d\d (\d\d:\d\d):\d\d ", "$1  ")
        s := st = "" ? "Bot set: connecting..." : "Bot: " st
        c := InStr(st, "connected as") ? TH.good : InStr(st, "error") ? TH.bad : TH.dim
        if !ValidUserId(cfg.userId)
            s .= "`nAdd your user ID below: only that account's taps are obeyed.", c := TH.bad
    }
    ui.botStatus.SetFont("c" c)
    ui.botStatus.Value := s
}

; Every second: keeps the bot process running while a bot is set, and does what
; was asked from Discord.
BotTick() {
    global botPid
    static tokenUsed := "", lastStart := 0
    owners := ""                         ; ("id,id": digits and commas only, safe on the command line)
    for id in BotOwners()
        owners .= (owners = "" ? "" : ",") id
    if !BotOn() || owners = "" {
        if botPid && ProcessExist(botPid)
            ProcessClose(botPid)
        if botPid || FileExist(WORK_DIR "\bot_auth.txt")
            try FileDelete(WORK_DIR "\bot_auth.txt")    ; (no bot: no token lying around)
        botPid := 0
    } else {
        if botPid && ProcessExist(botPid) && cfg.botToken cfg.botChannel owners != tokenUsed
            ProcessClose(botPid), botPid := 0             ; (changed in the settings: start it again)
        if (!botPid || !ProcessExist(botPid)) && A_TickCount - lastStart > 30000 {
            lastStart := A_TickCount, tokenUsed := cfg.botToken cfg.botChannel owners
            BotAuthFile()
            try FileDelete(WORK_DIR "\bot_state.txt")
            try Run(Format('powershell.exe -NoProfile -ExecutionPolicy Bypass -File "{1}" -Bot -Dir "{2}" -ParentPid {3} -Channel {4} -Owner {5}'
                , HELPER_PS1, WORK_DIR, ProcessExist(), cfg.botChannel, owners), , "Hide", &botPid)
            Trace("discord bot: started (pid " botPid ")")
        }
    }
    if ui.HasOwnProp("botStatus") && WinActive("ahk_id " ui.win.Hwnd)
        ShowBotStatus()
    ; what was tapped: "command<TAB>app id<TAB>interaction token<TAB>user[<TAB>note]" lines
    f := WORK_DIR "\bot_cmds.txt"
    if !FileExist(f)
        return
    text := ""
    try {
        FileMove(f, f ".work", 1)
        text := FileRead(f ".work", "UTF-8")
        FileDelete(f ".work")
    }
    loop parse text, "`n", "`r" {
        p := StrSplit(A_LoopField, "`t")
        ; (only your user IDs, only these commands, and ids / tokens that can't break out
        ; of the curl line: nothing from Discord is ever run, only matched against these)
        if p.Length >= 4 && IsBotOwner(p[4]) && RegExMatch(p[1], "^(start|status|shot|attack|newroom|reload|mark)$")
            && RegExMatch(p[2], "^\d{15,21}$") && RegExMatch(p[3], "^[\w.-]{20,}$")
            BotCommand(p[1], p[2], p[3], p.Length >= 5 ? CleanNote(p[5]) : "")
        else if A_LoopField != ""
            Trace("discord: ignored a command line that isn't from you or isn't one of the commands")
    }
}

; One command from your phone: start it (in the main loop, between clicks, where
; it can't trip over a step in progress) and say what's happening.
BotCommand(cmd, app, tok, note := "") {
    global pendingReport, newRoomAsk, pendingWeapon
    Log("discord: '" cmd "' from your phone")
    ; Mark problem: the same as F7, whatever the macro is doing (stopped and paused too).
    if cmd = "mark" {
        n := MarkTrace(note, true)
        return BotReply(app, tok, "Marked problem " n " in the log" (note != "" ? ", with your note" : "") ". "
            . (WinActive(ROBLOX) ? "The screenshot follows." : "No screenshot here: Roblox isn't the window in front on your PC."))
    }
    ; Weapon trick: redone now, then a screenshot and what it found (WeaponFromDiscord).
    if cmd = "attack" {
        if running && paused
            return BotReply(app, tok, "The macro is paused: Start / Resume first.")
        if running && rj.on
            return BotReply(app, tok, "It's in the game's menus right now (" rj.why "): try again once it's back in the game.")
        if running {
            pendingWeapon := true
            return BotReply(app, tok, "Redoing the weapon trick now: a screenshot and what it found follow, and 2 minutes later the rebirths since.")
        }
        if station.on
            return BotReply(app, tok, "It's crafting at a station right now: try again once that's done.")
        SetTimer(WeaponFromDiscord, -50)
        return BotReply(app, tok, "The macro is stopped, but doing the weapon trick once now: a screenshot and what it found follow.")
    }
    ; Start / Resume: stopped = F1, paused = F3. Roblox comes to the front first (the
    ; macro waits while another window is in front; a closed Roblox it opens itself).
    if cmd = "start" {
        if running && !paused
            return BotReply(app, tok, "It's already running.")
        if running && paused && WinExist(ROBLOX) && !WinActive(ROBLOX) {    ; (Start does it for a start)
            try WinActivate(ROBLOX)
            try WinWaitActive(ROBLOX, , 2)
        }
        if running && paused {
            TogglePause()
            return BotReply(app, tok, "Carrying on (it was paused).")
        }
        Start()
        return BotReply(app, tok, running ? "Started." (WinExist(ROBLOX) ? "" : " Roblox isn't open: opening Unsungfield first.")
            : "Couldn't start: " ui.status.Value)
    }
    if cmd = "shot" && !WinActive(ROBLOX)
        return BotReply(app, tok, "Roblox isn't the window in front on your PC, so no screenshot: it would show whatever is in front of it instead.")
    if cmd = "status" || cmd = "shot" {
        if running {
            pendingReport := cmd = "shot" ? "shot" : "status"
            return BotReply(app, tok, cmd = "shot" ? "Taking a screenshot now." : "Sending a status update now.")
        }
        SetTimer(cmd = "shot" ? (() => SendReport("shot")) : RequestStatus, -50)
        return BotReply(app, tok, "The macro is stopped, but here it comes" (cmd = "shot" ? ": a screenshot." : ": a status update."))
    }
    if !running
        return BotReply(app, tok, "The macro is stopped: press F1 on the PC first.")
    if paused && cmd = "reload"          ; (closed now, the relaunch would wait for the pause to end)
        return BotReply(app, tok, "The macro is paused: Start / Resume first, then reload.")
    if rj.on
        return BotReply(app, tok, "It's in the game's menus right now (" rj.why "): try again once it's back in the game.")
    if cmd = "newroom" {
        if !cfg.autoRejoin
            return BotReply(app, tok, "'Reconnect, relaunch and rejoin' is switched off in the macro's Alerts page, so it can't walk the menus.")
        newRoomAsk := NewAsk(), newRoomAsk.on := true
        return BotReply(app, tok, phase = "Night" ? "It's night (MAIN MENU only works in the day): I'll go to a new room as soon as it's day."
            : "Going to a new room now: MAIN MENU, then the walk to a new room at day " cfg.rejoinDay ". Watch for the 'Rejoined' message.")
    }
    if cmd = "reload" {
        if !cfg.autoRejoin
            return BotReply(app, tok, "'Reconnect, relaunch and rejoin' is switched off in the macro's Alerts page, so Roblox would stay closed. Not reloading.")
        SetTimer(() => CloseRoblox("asked from Discord"), -50)
        return BotReply(app, tok, "Reloading Roblox: closing it now, relaunching in about a minute, then into a new room.")
    }
}

; The answer under the tap (only you see it): edits the "thinking..." message.
BotReply(app, tok, text) {
    DirCreate(WORK_DIR)
    f := WORK_DIR "\reply" A_TickCount ".json"
    try {
        FileAppend('{"content":' Json(text) '}', f, "UTF-8-RAW")
        Run(A_ComSpec ' /c ""' A_WinDir '\System32\curl.exe" -s -o NUL --max-time 20 -X PATCH' BotAgent() ' -H "Content-Type: application/json" --data-binary @"' f
            . '" "https://discord.com/api/v10/webhooks/' app '/' tok '/messages/@original" & del "' f '""', WORK_DIR, "Hide")
    }
}

; ================================================================ window
; Two windows. Stopped: the settings, with a sidebar of pages on the left and
; the page on the right. Running: a small dashboard (counts, rates, what it's
; doing, stop / pause) instead, with a button that opens the settings again.
; Everything is drawn with plain text controls (custom switches and buttons),
; so nothing falls back to the grey Windows look.

BuildGui() {
    win := Gui("-MaximizeBox", "Unsungfield Macro " VERSION)
    win.BackColor := TH.bg
    win.MarginX := 0, win.MarginY := 0
    win.SetFont("s10 c" TH.text, "Segoe UI")
    win.OnEvent("Close", (*) => running ? HideSettings() : ExitApp())
    ui.win := win
    ui.pages := Map(), ui.navItems := Map(), ui.hoverOf := Map(), ui.hand := Map()
    L := {pg: "", y: 0, bg: TH.bg, card: "", cardY: 0, maxY: 0}   ; the page being built, where the next row goes, the lowest page's bottom
    CX := 218, CW := 444                 ; the page's left edge and width (the sidebar is 0..190)

    Reg(ctrl) {
        if L.pg != ""
            ui.pages[L.pg].Push(ctrl)
        return ctrl
    }
    Txt(opts, text := "", font := "") {
        c := Reg(win.Add("Text", opts " Background" L.bg, text))
        if font != ""
            c.SetFont(font)
        return c
    }
    ; A page: its title and a line about what it's for.
    Page(name, title, sub) {
        if L.pg != ""
            L.maxY := Max(L.maxY, L.y)   ; (the page before: how far down it went)
        L.pg := name, L.bg := TH.bg, ui.pages[name] := []
        Txt(Format("x{} y22 w{} h34", CX, CW), title, "s16 bold cFFFFFF")
        Txt(Format("x{} y58 w{} h20", CX, CW), sub, "s9 c" TH.dim)
        L.y := 98
    }
    ; A card: the rows after it go inside, until CardEnd sizes it.
    Card(caption := "") {
        if caption != "" {
            Txt(Format("x{} y{} w{} h18", CX + 2, L.y, CW), StrUpper(caption), "s8 bold c" TH.dim)
            L.y += 22
        }
        L.card := Reg(win.Add("Text", Format("x{} y{} w{} h10 Background{}", CX, L.y, CW, TH.card)))
        L.cardY := L.y, L.bg := TH.card, L.y += 8
    }
    CardEnd() {
        L.y += 8
        L.card.Move(, , , L.y - L.cardY)
        L.bg := TH.bg, L.y += 18
    }
    Hint(text, lines := 1) {
        h := Txt(Format("x{} y{} w{} h{}", CX + 16, L.y - 6, CW - 32, 17 * lines), text, "s8 c" TH.dim)
        L.y += 17 * lines
        return h
    }
    Toggle(label, value, note := "", noteLines := 1) {
        t := UiToggle(win, CX + 16, L.y, CW - 32, label, value, L.bg)
        Reg(t.lbl), Reg(t.pill)
        L.y += 36
        if note != ""
            Hint(note, noteLines)
        return t
    }
    ; An edit box on a darker field.
    Field(x, y, w, value, opts := "") {
        Reg(win.Add("Text", Format("x{} y{} w{} h30 Background{}", x, y, w, TH.field)))
        e := Reg(win.Add("Edit", Format("x{} y{} w{} r1 -E0x200 Background{} c{} {}", x + 10, y + 6, w - 20, TH.field, TH.text, opts), value))
        e.OnEvent("Change", SaveSettings)
        e.OnEvent("LoseFocus", ShowValuesInUse)
        return e
    }
    NumRow(label, value, note := "", opts := "Number Right") {
        L.lbl := Txt(Format("x{} y{} w{} h32 0x200", CX + 16, L.y, CW - 140), label)
        e := Field(CX + CW - 112, L.y + 1, 96, value, opts)
        L.y += 36
        if note != ""
            Hint(note)
        return e
    }
    ; A label, then a box the width of the card under it.
    TextRow(label, value, opts := "") {
        Txt(Format("x{} y{} w{} h20", CX + 16, L.y, CW - 32), label, "s9 c" TH.dim)
        e := Field(CX + 16, L.y + 22, CW - 32, value, opts)
        L.y += 60
        return e
    }
    Btn(opts, text, fn, accent := false) {
        b := Reg(win.Add("Text", opts " Center 0x200 Background" (accent ? TH.accent : TH.line), text))
        b.SetFont(accent ? "s10 bold c" TH.onAccent : "s10 norm c" TH.text)
        b.OnEvent("Click", fn)
        Hoverable([b], accent ? TH.accent : TH.line, accent ? TH.accentHi : TH.lineHi)
        return b
    }
    ; A row of buttons across the page: [text, function, accent?] each.
    Buttons(specs*) {
        gap := 10, w := (CW - gap * (specs.Length - 1)) // specs.Length, x := CX
        for s in specs {
            Btn(Format("x{} y{} w{} h38", x, L.y, w), s[1], s[2], s.Length > 2 && s[3])
            x += w + gap
        }
        L.y += 50
    }
    ; Text on the left of a card row, small buttons on its right: [text, function] each.
    PosRow(buttons*) {
        bw := buttons.Length > 1 ? 72 : 100, x := CX + CW - 16 - buttons.Length * (bw + 8) + 8
        t := Txt(Format("x{} y{} w{} h30 0x200", CX + 16, L.y, x - CX - 24))
        for b in buttons {
            Btn(Format("x{} y{} w{} h30", x, L.y, bw), b[1], b[2])
            x += bw + 8
        }
        L.y += 38
        return t
    }
    Stat(x, y, w, caption) {
        Reg(win.Add("Text", Format("x{} y{} w{} h70 Background{}", x, y, w, TH.card)))
        Reg(win.Add("Text", Format("x{} y{} w{} h16 Background{}", x + 16, y + 11, w - 32, TH.card), caption)).SetFont("s8 bold c" TH.dim)
        v := Reg(win.Add("Text", Format("x{} y{} w{} h30 Background{}", x + 16, y + 29, w - 32, TH.card), "-"))
        v.SetFont("s15 bold c" TH.text)
        return v
    }

    ; ---- sidebar (always visible)
    side := win.Add("Text", "x0 y0 w190 h716 Background" TH.side)     ; (heights / places set at the end, to fit the tallest page)
    win.Add("Text", "x24 y24 w150 h28 Background" TH.side, "UNSUNGFIELD").SetFont("s14 bold cFFFFFF")
    win.Add("Text", "x24 y52 w150 h18 Background" TH.side, "macro v" VERSION).SetFont("s8 c" TH.dim)
    ui.state := win.Add("Text", "x24 y78 w150 h20 Background" TH.side)
    ny := 108                            ; two halves: the AFK run's pages, and crafting's
    for nd in [["ASCENSION"], ["Ascend", 0xE80F], ["Upgrades", 0xE74A], ["Attack", 0xE945], ["Cases", 0xE7B8, "Title cases"], ["Updates", 0xE9D9, "Status updates"], ["Alerts", 0xE7BA]
             , ["Discord", 0xE715], ["Advanced", 0xE713]
             , ["CRAFTING"], ["Crafting", 0xE8FD, "Planner"], ["Base", 0xE80A, "My base"], ["InGame", 0xE7FC, "In the game"]] {
        name := nd[1]
        if nd.Length = 1 {
            win.Add("Text", Format("x24 y{} w150 h18 Background{}", ny + 6, TH.side), name).SetFont("s8 bold c" TH.dim)
            win.Add("Text", Format("x24 y{} w142 h1 Background{}", ny + 26, TH.line))
            ny += 32
            continue
        }
        bg := win.Add("Text", Format("x0 y{} w190 h40 Background{}", ny, TH.side))
        bar := win.Add("Text", Format("x0 y{} w3 h40 Background{}", ny, TH.accent))
        ic := win.Add("Text", Format("x24 y{} w24 h40 0x200 Background{}", ny, TH.side), Chr(nd[2]))
        ic.SetFont("s11 c" TH.dim, "Segoe MDL2 Assets")
        lb := win.Add("Text", Format("x56 y{} w120 h40 0x200 Background{}", ny, TH.side), nd.Length > 2 ? nd[3] : name)
        for c in [bg, ic, lb]
            c.OnEvent("Click", ShowPage.Bind(name))
        ui.navItems[name] := {bar: bar, ic: ic, lb: lb, grp: Hoverable([bg, ic, lb], TH.side, TH.navHi)}
        ny += name = "Advanced" ? 48 : 40
    }
    ui.startBtn := win.Add("Text", "x16 y604 w158 h46 Center 0x200 Background" TH.accent)
    ui.startBtn.OnEvent("Click", (*) => ToggleRun())
    ui.startGrp := Hoverable([ui.startBtn], TH.accent, TH.accentHi)
    q := win.Add("Text", "x16 y658 w158 h36 Center 0x200 Background" TH.line, "QUIT  ·  F2")
    q.SetFont("s9 bold c" TH.text)
    q.OnEvent("Click", (*) => ExitApp())
    Hoverable([q], TH.line, TH.lineHi)

    ; ---- Ascend
    Page("Ascend", "Ascend", "Your counts, this session, and auto ascend.")
    ui.reb     := Stat(CX, 98, 217, "REBIRTHS")
    ui.asc     := Stat(CX + 227, 98, 217, "ASCENSIONS")
    ui.session := Stat(CX, 178, 217, "THIS SESSION")
    ui.upg     := Stat(CX + 227, 178, 217, "UPGRADES BOUGHT")
    ui.runtime := Stat(CX, 258, 217, "RUNTIME")
    ui.sent    := Stat(CX + 227, 258, 217, "LAST DISCORD MESSAGE")
    ui.sent.SetFont("s10 bold")
    L.y := 350
    Card("Auto ascend")
    ui.auto    := Toggle("Ascend as soon as the game allows it", cfg.autoAscend)
    ui.clickMs := NumRow("Click Ascend every (ms)", cfg.clickMs, "Opens the tree on ASCENSION and double-clicks the node's button.")
    CardEnd()
    Buttons(["Graphs: this run, rebirths, ascensions, days, history", OpenGraphs])

    ; ---- Upgrades
    Page("Upgrades", "Upgrades", "Buys ascension-tree skills in your order.")
    Card("Auto upgrade")
    ui.autoUpg   := Toggle("Upgrade the ascension tree for me", cfg.autoUpgrade)
    ui.skipBroke := Toggle("Skip skills I can't afford yet", cfg.skipBroke, "Off: waits for each step in turn, saving up for it.")
    ui.upgSec    := NumRow("Look for upgrades every (seconds)", cfg.upgradeSec)
    CardEnd()
    Card("Buy order")
    ui.presetText := PosRow(["Switch", PresetMenu], ["Save as", PresetSaveAs], ["Delete", PresetDelete])
    ui.orderText := Txt(Format("x{} y{} w{} h150", CX + 16, L.y, CW - 32))
    L.y += 150
    CardEnd()
    Buttons(["Edit order on the tree", (*) => OpenTreeEditor(), true], ["Forget positions", (*) => ForgetTree()])

    ; ---- Attack
    Page("Attack", "Auto attack", "Keeps your weapon swinging without clicking.")
    Card("Auto attack")
    ui.autoAtk    := Toggle("Auto attack", cfg.autoAttack, "Holds the mouse on the game and lets go over Remote Shop, so it keeps swinging.")
    ui.equipStart := Toggle("Equip the weapon when starting", cfg.equipOnStart)
    ui.atkMin     := NumRow("Redo it every (minutes)", cfg.attackMin)
    ui.wpnMin     := NumRow("Check the weapon every (minutes)", cfg.weaponCheckMin, "Redoes it early if the weapon was put away (say, after dying). 0 = off.")
    CardEnd()
    Card("Weapons")
    ui.weapons := TextRow("By name, first = preferred, a comma between them", cfg.weapons)
    CardEnd()
    Card("Remote Shop button")
    ui.shopPos := PosRow(["Set", (*) => ArmCapture("shop")])
    Hint("Press Set, hover over Remote Shop in Roblox, then press F6.")
    CardEnd()
    Buttons(["Try it now", (*) => TryAttack()])

    ; ---- Title cases (cases.ahk)
    Page("Cases", "Title cases", "Opens title cases with your money while it waits for rebirths.")
    Card("Title cases")
    ui.autoCases := Toggle("Open title cases", cfg.autoCases, "MENU > Cosmetics > TITLES > CASE, with Skip animation ticked. Never with Robux. Not needed with the Auto Title Case pass.", 2)
    CardEnd()
    Card("How many at a time")
    L.y += 4
    sizes := []
    for b in CASE_BATCHES
        sizes.Push(b[1])
    ui.caseSizes := UiPicks(win, CX + 16, L.y, CW - 32, sizes, cfg.caseSizes, Reg)
    L.y += 44
    ui.casePrice := Txt(Format("x{} y{} w{} h17", CX + 16, L.y - 6, CW - 32), "", "s8 c" TH.dim)
    L.y += 17
    Hint("Pick one or more: they're opened in turn. One you can't afford rests a few minutes.")
    CaseShowPrice()
    CardEnd()
    Card("Ascending")
    ui.caseCheck := NumRow("Check if I can ascend every (minutes)", cfg.caseCheckMin)
    ui.caseCheckLbl := L.lbl
    ui.caseCheckHint := Hint("", 2)                ; (CaseShowCheck: the words follow auto ascend / upgrade)
    CardEnd()
    Card("Where it clicks")
    ui.caseCalSum := PosRow(["Set by hand", ShowPage.Bind("CasePos")])
    Hint("Set them by hand only if it keeps missing on your screen.")
    CardEnd()
    Buttons(["Open one now", (*) => TryCases()])

    ; ---- where they click (no sidebar item: opened from the Title cases page)
    Page("CasePos", "Title cases: positions", "Only if it keeps missing on your screen. Used once all nine are set.")
    Card("Where it clicks")
    ui.caseCalNow := Txt(Format("x{} y{} w{} h24", CX + 16, L.y, CW - 32), "", "s9 c" TH.dim)
    L.y += 26
    ui.casePos := {}
    for d in CASE_POS
        ui.casePos.%d[1]% := PosRow(["Set", ((w, *) => ArmCapture(w)).Bind(d[1])])
    Hint("Press Set, hover over it in Roblox, press F6. The sizes between x1 and x50K follow from those two. Set them again if you change the size of Roblox's window.", 2)
    CardEnd()
    Buttons(["Set them one by one", (*) => CaseSetAll(), true], ["Forget them", (*) => CaseForgetPos()], ["Back", ShowPage.Bind("Cases")])

    ; ---- crafting's pages (crafting\pages.ahk; the planner and the rest are a window of their own)
    ui.copt := Map()
    CToggle(name, label, note := "", noteLines := 1) {
        t := CraftToggle(win, CX + 16, L.y, CW - 32, label, CraftOptGet(name), L.bg)
        t.fn := (on) => CraftOptSet(name, on)
        Reg(t.lbl), Reg(t.pill)
        L.y += 36, ui.copt[name] := t
        if note != ""
            Hint(note, noteLines)
    }
    CNum(name, label, note := "") {
        e := NumRow(label, CraftOptGet(name), note)
        e.OnEvent("Change", (*) => CraftOptSet(name, e.Value))
        e.OnEvent("LoseFocus", (*) => e.Value = String(CraftOptGet(name)) ? 0 : e.Value := CraftOptGet(name))
        ui.copt[name] := e
    }
    Page("Crafting", "Planner", "What to make, and everything it takes. Separate from the AFK run.")
    Card("Your plan")
    ui.craftText := Txt(Format("x{} y{} w{} h112", CX + 16, L.y, CW - 32))
    L.y += 112
    CardEnd()
    Buttons(["Planner", OpenCraft.Bind("plan"), true], ["Gather", OpenCraft.Bind("gather")])
    Buttons(["Where to find", OpenCraft.Bind("find")], ["Techs", OpenCraft.Bind("techs")])
    Card("How it plans")
    CToggle("dust", "Crush ore first", "Ore to dust to ingots: half the ore, but one more job each.")
    CToggle("scrap", "Use up Scrap Metal first", "Makes Ferrite Plates from your scrap as far as it goes, then from ingots.")
    CToggle("cables", "My Crusher runs on cables", "Then it needs energy instead of Coal.")
    CardEnd()
    Card("What's in there")
    Txt(Format("x{} y{} w{} h104", CX + 16, L.y, CW - 32), "Gather: how long your drills need for the missing ores, and how many creatures to kill for the drops, from which night.`n`n"
        . "Techs: click the ones you have. The planner then marks what's locked and says what to get first.", "s9 c" TH.dim)
    L.y += 104
    CardEnd()

    Page("Base", "My base", "Draw your base from above, and see what it makes.")
    Card("The layout")
    ui.baseText := Txt(Format("x{} y{} w{} h112", CX + 16, L.y, CW - 32))
    L.y += 112
    CardEnd()
    Buttons(["Machine layout", OpenCraft.Bind("layout"), true], ["Output an hour", OpenCraft.Bind("output")], ["Build order", OpenCraft.Bind("build")])
    Buttons(["Share this layout", ShareLayout], ["Paste a friend's code", SharePaste])
    Card("What you have")
    CNum("extra", "Extra placements", "What your skills and passes add to every machine's limit.")
    CNum("mine", "Mine Drills", "For Gather. Empty: as many as the layout has.")
    CNum("adv", "Advanced Drills")
    CardEnd()
    Card("Day and night, for solar power")
    CNum("day", "A day lasts (seconds)", "90. With AUTO SKIP it's more like 20.")
    CNum("night", "A night lasts (seconds)", "They get longer, up to 180.")
    CardEnd()

    Page("InGame", "In the game", "The part that clicks, only on F5, and the card over Roblox.")
    Card("Crafting for you")
    Txt(Format("x{} y{} w{} h74", CX + 16, L.y, CW - 32), "Stand next to a station, Furnace or Crusher and press F5. It makes the queue's steps there, or collects what's ready and loads the next one. F5 again stops it. It only burns Coal, never Wood.", "s9 c" TH.dim)
    L.y += 74
    CNum("most", "Most jobs to load at once (0 = all)", "To spread a step over several Furnaces: press F5 at each of them.")
    CardEnd()
    Buttons(["Craft in the game", OpenCraft.Bind("station"), true], ["Read my bag", (*) => StToggle("bag")])
    Card("Card over Roblox")
    ui.craftHud := Toggle("Show the card  ·  F10", cfg.showCraft, "While something is queued. Hidden during the AFK run.")
    CToggle("steps", "Next steps on it")
    CNum("stepsN", "How many steps (1-6)")
    CToggle("gather", "What's still to gather on it")
    CNum("gatherN", "How many of those (1-8)")
    CNum("size", "Size (80-175 %)")
    CNum("see", "How solid (35-100 %)")
    CardEnd()
    Buttons(["Move the card", HudEdit])

    ; ---- Discord
    Page("Discord", "Discord", "Messages to a channel, through a bot (with buttons for your phone) or a webhook.")
    Card("Bot (control it from your phone)")
    ui.botOn      := Toggle("Use the bot", cfg.botOn)
    ui.botToken   := TextRow("Bot token (Developer Portal > your app > Bot > Reset Token)", cfg.botToken, "Password")
    ui.botChannel := TextRow("Channel ID to post in (right-click the channel, Copy Channel ID)", cfg.botChannel, "Number")
    ui.botUsers   := TextRow("Other accounts it obeys too (user IDs, separated by commas)", cfg.botUsers)
    ui.botStatus  := Txt(Format("x{} y{} w{} h54", CX + 16, L.y - 4, CW - 32), "", "s9")
    L.y += 54
    Hint("With a bot set, it posts everything, with buttons: Start / Resume, Status, Screenshot, New room, Reload Roblox, Weapon trick (only your user IDs are obeyed).", 2)
    CardEnd()
    Buttons(["Copy the bot's invite link", (*) => CopyBotInvite()])
    Card("Webhook (without a bot)")
    ui.webhookOn := Toggle("Use the webhook", cfg.webhookOn)
    ui.url       := TextRow("Webhook URL (for a thread, add ?thread_id=<id> at the end)", cfg.webhook)
    ui.urlStatus := Txt(Format("x{} y{} w{} h18", CX + 16, L.y - 4, CW - 32), "", "s9")
    L.y += 18
    ui.userId    := TextRow("Your Discord user ID, for pings", cfg.userId, "Number")
    Hint("Developer Mode on, then right-click your name, Copy User ID.")
    CardEnd()
    Card("Messages")
    ui.notifyAsc := Toggle("Message me when I ascend", cfg.notifyAscend)
    ui.ping      := Toggle("Ping me in that message", cfg.pingAscend)
    ui.startStop := Toggle("Message me on start / stop", cfg.notifyStartStop)
    CardEnd()
    Buttons(["Send test", (*) => SendTest()], ["Send status now  ·  F4", (*) => RequestStatus()])

    ; ---- Status updates
    Page("Updates", "Status updates", "A regular message with how the run is going.")
    Card("Status updates")
    ui.statusMin := NumRow("Send one every (minutes, 0 = off)", cfg.statusMin)
    ui.live      := Toggle("One live message, edited in place", cfg.liveStatus)
    ui.shot      := Toggle("Attach a screenshot", cfg.attachShot)
    ui.chart     := Toggle("Attach a rebirth / ascension rate chart", cfg.attachChart)
    CardEnd()
    Buttons(["Graphs", OpenGraphs, true])
    Card("What they show")
    ui.eta     := Toggle("Time left to 100 ascensions / next one", cfg.showEta)
    ui.doing   := Toggle("What it's doing + buy order progress", cfg.showDoing)
    ui.weapon  := Toggle("Weapon + last auto attack", cfg.showWeapon)
    ui.probs   := Toggle("Problems since the last update", cfg.showProblems)
    ui.summary := Toggle("Session summary in the stop message", cfg.stopSummary)
    CardEnd()
    Card("On screen")
    ui.rates := Toggle("Rates in Roblox's bottom-right corner  ·  F8", cfg.showRates
        , "While running: rebirths per minute / hour, the next ascension, time to 100.")
    CardEnd()

    ; ---- Alerts
    Page("Alerts", "Alerts and recovery", "New messages when something's wrong, 'Back to normal' when it's over.")
    Card("Alerts")
    ui.alStuck    := Toggle("No new rebirths (stuck)", cfg.alertStuck)
    ui.stallMin   := NumRow("Stuck after (minutes)", cfg.stallMin)
    ui.overdue    := Toggle("Ascension long overdue", cfg.ascOverdue)
    ui.alDc       := Toggle("Roblox's 'Disconnected' box (and rejoin results)", cfg.alertDc)
    ui.alClosed   := Toggle("Roblox closed or frozen", cfg.alertClosed)
    ui.dailyRemind := Toggle("Daily reward ready to claim (once a day)", cfg.dailyRemind)
    ui.pingAlerts := Toggle("Ping me in alerts", cfg.pingAlerts)
    CardEnd()
    Card("Recovery")
    ui.rejoin    := Toggle("Reconnect, relaunch and rejoin", cfg.autoRejoin
        , "Clicks Reconnect; relaunches Roblox if it closes, crashes or freezes; then walks the menus into a new code-only Dawn room.", 2)
    ui.rejoinDay := NumRow("Start day of the new room", cfg.rejoinDay)
    ui.deploySpot := NumRow("Deploy at spot (1-9, 0 = random)", cfg.deploySpot, "0 = whichever spot the game shows first.")
    ui.lowDay    := Toggle("Restart when the day is below that", cfg.lowDayRestart
        , "In the day (or an eclipse) on a lower day: MAIN MENU, then the same walk into a new room.", 2)
    CardEnd()

    ; ---- Advanced
    Page("Advanced", "Advanced", "Keys, timing, manual positions and the debug log.")
    Card("Game")
    ui.key     := NumRow("Tech tree key", cfg.key, , "Limit1 Center")
    ui.delay   := NumRow("Wait after each key / click (ms)", cfg.delay)
    ui.readSec := NumRow("Read the counts every (seconds)", cfg.readSec)
    CardEnd()
    Card("Manual positions")
    Hint("Only if auto-detect keeps missing: press Set, hover over it in Roblox, press F6.")
    L.y += 4
    ui.btnPos  := PosRow(["Set", (*) => ArmCapture("btn")], ["Auto", (*) => ResetPos("btn")])
    ui.nodePos := PosRow(["Set", (*) => ArmCapture("node")], ["Auto", (*) => ResetPos("node")])
    CardEnd()
    Card("Display and log")
    ui.showBar := Toggle("Show what it's doing in a corner of Roblox", cfg.showBar)
    ui.trace   := Toggle("Detailed debug log (for finding bugs)", cfg.trace
        , "unsungfield_trace.log, next to the script. Saw something go wrong? Press F7 right away.")
    CardEnd()
    Buttons(["Open detailed log", (*) => OpenTrace()], ["Mark a problem  ·  F7", (*) => MarkTrace()])

    ; ---- status bar (always visible): a coloured stripe (green = upgrading,
    ; purple = ascending, ...) next to the current step. It goes under the
    ; tallest page, and the window and sidebar grow to match (the Discord page
    ; outgrew the old fixed height when the bot card came in, and its last rows
    ; ended up under the bar).
    L.maxY := Max(L.maxY, L.y)
    sy := Max(664, L.maxY + 6), H := sy + 52
    L.pg := "", L.bg := TH.card
    win.Add("Text", Format("x{} y{} w{} h36 Background{}", CX, sy, CW, TH.card))
    ui.actStripe := win.Add("Text", Format("x{} y{} w4 h36 Background{}", CX, sy, TH.dim))
    ui.status := win.Add("Text", Format("x{} y{} w{} h36 0x200 Background{}", CX + 16, sy, CW - 24, TH.card), "Ready. Open Roblox, then press F1.")
    ui.status.SetFont("s9 c" TH.text)
    side.Move(, , , H)
    ui.startBtn.Move(, sy - 60)
    q.Move(, sy - 6)
    ui.winH := H

    ; the hand cursor and hover shades on everything clickable
    OnMessage(0x0200, GuiMouseMove)      ; WM_MOUSEMOVE
    OnMessage(0x0020, GuiSetCursor)      ; WM_SETCURSOR
    BuildDash()
    ShowPage("Ascend")
    ShowWebhookStatus()
    ShowPositions()
    ShowOrder()
    CaseShowCheck()
    CraftShow()
    UpdateButtons()
    win.Show("w" CX + CW + 28 " h" H " Hide")
}

; The dashboard while running: counts, rates, what it's doing, and the controls.
BuildDash() {
    d := Gui("-MaximizeBox", "Unsungfield " VERSION)
    d.BackColor := TH.bg
    d.MarginX := 0, d.MarginY := 0
    d.SetFont("s10 c" TH.text, "Segoe UI")
    d.OnEvent("Close", (*) => ExitApp())
    ui.dash := d
    Tile(x, y, w, h, caption, big := true) {
        d.Add("Text", Format("x{} y{} w{} h{} Background{}", x, y, w, h, TH.card))
        d.Add("Text", Format("x{} y{} w{} h16 Background{}", x + 14, y + 10, w - 28, TH.card), caption).SetFont("s8 bold c" TH.dim)
        v := d.Add("Text", Format("x{} y{} w{} h{} Background{}", x + 14, y + 27, w - 28, big ? 30 : 22, TH.card), "-")
        v.SetFont(big ? "s15 bold c" TH.text : "s11 bold c" TH.text)
        return v
    }
    ui.dState := d.Add("Text", "x20 y18 w280 h22 Background" TH.bg)
    g := d.Add("Text", "x346 y12 w34 h32 Center 0x200 Background" TH.bg, Chr(0xE713))
    g.SetFont("s12 c" TH.dim, "Segoe MDL2 Assets")
    g.OnEvent("Click", ShowSettings)
    Hoverable([g], TH.bg, TH.lineHi)
    c := d.Add("Text", "x308 y12 w34 h32 Center 0x200 Background" TH.bg, Chr(0xE9D2))   ; (the Graphs window)
    c.SetFont("s12 c" TH.dim, "Segoe MDL2 Assets")
    c.OnEvent("Click", OpenGraphs)
    Hoverable([c], TH.bg, TH.lineHi)
    ui.dReb := Tile(20, 52, 175, 84, "REBIRTHS")
    ui.dRebSub := d.Add("Text", "x34 y111 w147 h18 Background" TH.card)
    ui.dRebSub.SetFont("s8 c" TH.dim)
    ui.dAsc := Tile(205, 52, 175, 84, "ASCENSIONS")
    ui.dAscSub := d.Add("Text", "x219 y111 w147 h18 Background" TH.card)
    ui.dAscSub.SetFont("s8 c" TH.dim)
    ui.dSession := Tile(20, 146, 113, 60, "SESSION", false)
    ui.dNext    := Tile(143, 146, 114, 60, "NEXT ASCEND", false)
    ui.dUpg     := Tile(267, 146, 113, 60, "UPGRADES", false)
    d.Add("Text", "x20 y216 w360 h54 Background" TH.card)
    ui.dStripe := d.Add("Text", "x20 y216 w4 h54 Background" TH.dim)
    ui.dStatus := d.Add("Text", "x36 y225 w336 h40 Background" TH.card, "-")      ; (two lines: long steps wrap)
    ui.dStatus.SetFont("s9 c" TH.text)
    ui.dStop := d.Add("Text", "x20 y282 w175 h42 Center 0x200 Background" TH.stop, "STOP  ·  F1")
    ui.dStop.SetFont("s10 bold cFFFFFF")
    ui.dStop.OnEvent("Click", (*) => ToggleRun())
    Hoverable([ui.dStop], TH.stop, TH.stopHi)
    ui.dPause := d.Add("Text", "x205 y282 w175 h42 Center 0x200 Background" TH.line, "PAUSE  ·  F3")
    ui.dPause.SetFont("s10 bold c" TH.text)
    ui.dPause.OnEvent("Click", (*) => TogglePause())
    Hoverable([ui.dPause], TH.line, TH.lineHi)
    ui.dSent := d.Add("Text", "x20 y334 w360 h18 Background" TH.bg)
    ui.dSent.SetFont("s8 c" TH.dim)
    d.Show("w400 h362 Hide")
}

; Running: the dashboard instead of the settings (not taking the focus off Roblox).
ShowDash() {
    ui.win.Hide()
    UpdateDash()
    ui.dash.Show("NoActivate")
}

; The gear on the dashboard: the settings, on top.
ShowSettings(*) => ui.win.Show()

; Closing the settings while running: back to the dashboard.
HideSettings() {
    ui.win.Hide()
    if running
        ui.dash.Show("NoActivate")
}

; Stopped: the settings again (not taking the focus off Roblox).
ShowStopped() {
    ui.dash.Hide()
    ui.win.Show(WinActive(ROBLOX) ? "NoActivate" : "")
}

; Tray menu: brings back whichever window fits.
ShowMainWindow(*) => running ? ui.dash.Show() : ui.win.Show()

ShowPage(name, *) {
    ui.page := name
    if name = "Crafting" || name = "Base" || name = "InGame"
        CraftOptsShow()
    for page, list in ui.pages
        for c in list
            c.Visible := page = name
    for page, n in ui.navItems {
        on := page = (name = "CasePos" ? "Cases" : name)
        n.bar.Visible := on
        n.lb.SetFont(on ? "bold cFFFFFF" : "norm c" TH.dim)
        n.ic.SetFont("c" (on ? TH.accent : TH.dim))
        n.grp.normal := on ? TH.navOn : TH.side
        PaintGroup(n.grp, false)
    }
}

; Hover shades: the controls of one button change colour together while the
; mouse is on any of them (and get the hand cursor). Returns the group, whose
; .normal can change later (the selected page, START / STOP).
Hoverable(ctrls, normal, hi) {
    g := {ctrls: ctrls, normal: normal, hi: hi}
    for c in ctrls
        ui.hoverOf[c.Hwnd] := g, ui.hand[c.Hwnd] := true
    return g
}

PaintGroup(g, hover) {
    for c in g.ctrls {
        c.Opt("+Background" (hover ? g.hi : g.normal))
        c.Redraw()
    }
}

GuiMouseMove(wParam, lParam, msg, hwnd) {
    if !ui.HasProp("hoverOf")
        return
    g := ui.hoverOf.Has(hwnd) ? ui.hoverOf[hwnd] : ""
    cur := ui.HasProp("hoverCur") ? ui.hoverCur : ""
    if IsObject(g) && IsObject(cur) && g == cur
        return
    if IsObject(cur)
        PaintGroup(cur, false)
    ui.hoverCur := g
    if IsObject(g) {
        PaintGroup(g, true)
        SetTimer(HoverLeft, 100)
    }
}

; The mouse left the hovered button (no message comes for that): unshade it.
HoverLeft() {
    if !IsObject(g := ui.hoverCur) {
        SetTimer(HoverLeft, 0)
        return
    }
    MouseGetPos(, , , &h, 2)
    for c in g.ctrls
        if c.Hwnd = h
            return
    PaintGroup(g, false)
    ui.hoverCur := ""
    SetTimer(HoverLeft, 0)
}

GuiSetCursor(wParam, lParam, msg, hwnd) {
    if ui.HasProp("hand") && ui.hand.Has(wParam) {
        DllCall("SetCursor", "ptr", DllCall("LoadCursor", "ptr", 0, "ptr", 32649, "ptr"))   ; IDC_HAND
        return true
    }
}

; An ON/OFF switch: a label and a pill, both clickable.
class UiToggle {
    __New(win, x, y, w, label, value, bg) {
        this.on := value ? 1 : 0
        this.lbl := win.Add("Text", Format("x{} y{} w{} h30 0x200 Background{}", x, y, w - 80, bg), label)
        this.pill := win.Add("Text", Format("x{} y{} w60 h26 Center 0x200", x + w - 60, y + 2), "")
        this.lbl.OnEvent("Click", (*) => this.Flip())
        this.pill.OnEvent("Click", (*) => this.Flip())
        ui.hand[this.lbl.Hwnd] := true, ui.hand[this.pill.Hwnd] := true
        this.Paint()
    }
    Value {
        get => this.on
        set {
            this.on := value ? 1 : 0
            this.Paint()
        }
    }
    Flip() {
        this.on := !this.on
        this.Paint()
        SaveSettings()
    }
    Paint() {
        this.pill.Opt("+Background" (this.on ? TH.accent : TH.line))
        this.pill.SetFont(this.on ? "s8 bold c" TH.onAccent : "s8 bold c" TH.dim)
        this.pill.Text := this.on ? "ON" : "OFF"
    }
}

ShowWebhookStatus() {
    ShowBotStatus()
    if !cfg.webhookOn {
        ui.urlStatus.SetFont("c" TH.dim)
        ui.urlStatus.Value := "Webhook off" (cfg.webhook != "" ? " (the URL stays saved)" : "") (BotOn() ? ": the bot posts the messages." : ".")
    } else if cfg.webhook = "" {
        ui.urlStatus.SetFont("c" TH.dim)
        ui.urlStatus.Value := BotOn() ? "Not needed: the bot posts the messages." : "Paste a webhook URL to get messages on your phone."
    } else if ValidWebhook(cfg.webhook) {
        ui.urlStatus.SetFont("c" TH.good)
        ui.urlStatus.Value := Chr(0x2713) " Webhook looks good" (InStr(cfg.webhook, "thread_id") ? " (posts in a thread)" : "")
    } else {
        ui.urlStatus.SetFont("c" TH.bad)
        ui.urlStatus.Value := "That isn't a Discord webhook URL."
    }
}

; Positions as a share of the Roblox window ("7.3% across, 76.3% down").
ShowPositions() {
    W(what, none) => cfg.%what "X"% = "" ? none : Format("{:.1f}% across, {:.1f}% down", cfg.%what "X"% * 100, cfg.%what "Y"% * 100)
    ui.btnPos.Value  := "Popup button:  " W("btn", "auto")
    ui.nodePos.Value := "Ascension node:  " W("node", "auto")
    ui.shopPos.Value := W("shop", "Not set yet")
    CaseShowSpots()
}

ShowCounts() {
    if IsObject(counts) {
        ui.reb.Value := counts.reb " / " counts.rebMax
        ui.asc.Value := counts.asc " / " counts.ascMax
    }
    ui.session.Value := "+" ascGained " ascension" (ascGained = 1 ? "" : "s")
    ui.upg.Value := upgrades
    UpdateDash()
}

; The last Discord message, in both windows.
ShowLastSent() {
    ui.sent.Value := lastSent
    SetText(ui.dSent, "Last Discord message: " lastSent)
}

UpdateButtons() {
    ui.startBtn.SetFont("s11 bold c" (running ? "FFFFFF" : TH.onAccent))
    ui.startBtn.Text := running ? "STOP  ·  F1" : "START  ·  F1"
    ui.startGrp.normal := running ? TH.stop : TH.accent, ui.startGrp.hi := running ? TH.stopHi : TH.accentHi
    PaintGroup(ui.startGrp, false)
    ui.state.SetFont("s9 bold c" (!running ? TH.dim : paused ? TH.warn : TH.good))
    ui.state.Text := !running ? "●  STOPPED" : paused ? "●  PAUSED" : "●  RUNNING"
    ui.dPause.Text := paused ? "CARRY ON  ·  F3" : "PAUSE  ·  F3"
    UpdateDash()
}

UpdateRuntime() {
    ui.runtime.Value := Runtime()
    UpdateDash()
    UpdateRatesPop()
}

SetText(ctl, v) {
    if ctl.Value != v
        ctl.Value := v
}

; The dashboard's numbers (every second while it shows).
UpdateDash() {
    if !ui.HasProp("dash") || !running
        return
    static wasPaused := ""
    SetText(ui.dState, (paused ? "●  PAUSED" : "●  RUNNING") "   " Runtime())
    if paused != wasPaused               ; (a new font every second would flicker)
        ui.dState.SetFont("s9 bold c" (paused ? TH.warn : TH.good)), wasPaused := paused
    r := Rates()
    if IsObject(counts) {
        SetText(ui.dReb, counts.reb " / " counts.rebMax)
        SetText(ui.dAsc, counts.asc " / " counts.ascMax)
    }
    SetText(ui.dRebSub, r.rebMin = "" ? "rate after the first minute" : FmtRate(r.rebMin) " / min  ·  +" rebGained " this run")
    SetText(ui.dAscSub, r.perAsc = "" ? "time per ascension: -" : FmtDuration(r.perAsc) " per ascension")
    SetText(ui.dSession, "+" ascGained " asc")
    due := AscEta(counts, r).next
    SetText(ui.dNext, due = "" ? "-" : due > 0 ? "~" FmtDuration(due) : "any moment")
    SetText(ui.dUpg, upgrades)
}

; Shows what the macro is doing: in both windows, the tray icon's tip and (while
; running) a small bar over Roblox. The colour says what kind of step.
SetStatus(msg) {
    global activity
    static last := ""
    if msg == last
        return
    last := msg
    Trace("status: " msg)
    if !RegExMatch(msg, "i)discord|status update")
        activity := msg
    color := ActivityColor(msg)
    ui.status.Value := msg
    ui.actStripe.Opt("+Background" color)
    ui.actStripe.Redraw()
    ui.dStatus.Value := msg
    ui.dStripe.Opt("+Background" color)
    ui.dStripe.Redraw()
    A_IconTip := SubStr("Unsungfield: " msg, 1, 127)
    ShowOverlay(msg, color)
}

ActivityColor(msg) {
    if RegExMatch(msg, "i)^error|can't|couldn't|failed|isn't open|missing")
        return "FF6B6B"                  ; trouble
    if RegExMatch(msg, "i)^clicking ascend")
        return "8B5CF6"                  ; ascending
    if RegExMatch(msg, "i)saving up|waiting|next check")
        return "E5B84F"                  ; waiting
    if RegExMatch(msg, "i)upgrad|level of")
        return "3DD68C"                  ; buying
    if RegExMatch(msg, "i)ascen")
        return "8B5CF6"                  ; ascending
    if RegExMatch(msg, "i)attack")
        return "FF8A4C"                  ; auto attack
    if RegExMatch(msg, "i)discord|status update|message|counts")
        return "5865F2"                  ; Discord / reading the counts
    if RegExMatch(msg, "i)^(ready|stopped)")
        return TH.dim
    return TH.accent
}

; The bar over Roblox (OVERLAY_AREA: bottom left, away from the tree and popups),
; so nothing the macro reads is under it. Click-through and never focused.
ShowOverlay(msg, color) {
    global overlay
    if !cfg.showBar || !running || !Area(OVERLAY_AREA, &x, &y, &w, &h) {
        HideOverlay()
        return
    }
    if !IsObject(overlay) {
        g := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x20 +E0x08000000")
        g.BackColor := TH.bg
        g.MarginX := 0, g.MarginY := 0
        ; (text may wrap onto a second line, so no single-line centring)
        overlay := {g: g, stripe: g.Add("Text", "x0 y0 w8 h" h), txt: g.Add("Text", Format("x20 y8 w{} h{} Background{}", w - 28, h - 12, TH.bg))}
        overlay.txt.SetFont("s9 bold c" TH.text, "Segoe UI")
        g.Show(Format("x{} y{} w{} h{} NoActivate Hide", x, y, w, h))
        WinSetTransparent(225, g)
    }
    overlay.stripe.Opt("+Background" color)
    overlay.stripe.Redraw()
    overlay.txt.Value := msg
    overlay.g.Show(Format("x{} y{} w{} h{} NoActivate", x, y, w, h))
}

HideOverlay() {
    if IsObject(overlay)
        overlay.g.Hide()
}

; True when a screen rectangle overlaps the bar or the rates card over Roblox
; (so OCR skips it: that text is the macro's own, not the game's).
UnderOverlay(lx, ly, lw, lh) {
    for o in [overlay, ratesPop] {
        if !IsObject(o) || !WinExist("ahk_id " o.g.Hwnd) || !(WinGetStyle(o.g) & 0x10000000)
            continue
        WinGetPos(&ox, &oy, &ow, &oh, o.g)
        if lx < ox + ow && lx + lw > ox && ly < oy + oh && ly + lh > oy
            return true
    }
    return false
}

; ---------------------------------------------------------------- rates card
; A small card in Roblox's bottom-right corner while running (the switch on the
; Status updates page, or F8). Click-through and never focused, like the bar.
; Kept right of NODE_AREA (where tree skills are looked for) and drawn in
; neutral colours (no teal or green: the popup finders look for those), and
; hidden while the menu walk runs.

; [label, value] rows for the card.
RatesRows() {
    r := Rates(), rows := []
    ; the day off the game's panel: "70  ·  Night (Blitzkrieg)", flagged when it's low enough to restart
    d := "-"
    if phase != "" && phaseDay != "" {
        d := phaseDay "  ·  " phase (phaseNote != "" ? " (" phaseNote (phaseDetail != "" ? " - " phaseDetail : "") ")" : "")
        if cfg.lowDayRestart && cfg.autoRejoin && phaseDay < cfg.rejoinDay && !(lowDayFloor && phaseDay >= lowDayFloor)
            d .= "  ·  low"
    }
    rows.Push(["Day", d])
    rows.Push(["Rebirths", r.rebMin = "" ? "-" : FmtRate(r.rebMin) "/min" (r.recentMin != "" ? "  (15m " FmtRate(r.recentMin) ")" : "")])
    if r.rebMin != ""
        rows.Push(["", FmtInt(Round(r.rebMin * 60)) "/hour"])
    rows.Push(["Ascension", r.perAsc = "" ? "-" : "every " FmtDuration(r.perAsc)])
    eta := AscEta(counts, r)
    rows.Push(["Next", !running || eta.next = "" ? "-" : eta.next > 0 ? "~" FmtDuration(eta.next) : "any moment"])
    if IsObject(counts) {
        left := counts.ascMax - counts.asc
        rows.Push(["To " counts.ascMax, left <= 0 ? "done!" : left " left" (eta.all != "" ? "  ·  ~" FmtDuration(eta.all) : "")])
    }
    rows.Push(["Session", "+" ascGained " asc  ·  +" FmtInt(rebGained) " reb"])
    return rows
}

; 4210 -> "4,210"
FmtInt(n) => RegExReplace(String(n), "\G\d+?(?=(\d{3})+(?:\D|$))", "$0,")

; Shows / refreshes / hides the card (every second, from UpdateRuntime).
UpdateRatesPop() {
    global ratesPop
    if !running || !cfg.showRates || rj.on || !WinActive(ROBLOX) || !Client(&cx, &cy, &cw, &ch) {
        if IsObject(ratesPop)
            ratesPop.g.Hide()
        return
    }
    k := A_ScreenDPI / 96, rows := RatesRows()
    pad := Round(10 * k), lh := Round(19 * k), titleH := Round(24 * k)
    x := Max(cx + Round(cw * 0.885), cx + cw - Round(300 * k)), w := cx + cw - Round(cw * 0.005) - x
    h := pad * 2 + titleH + rows.Length * lh, y := cy + Round(ch * 0.94) - h
    if !IsObject(ratesPop) {
        g := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x20 +E0x08000000")
        g.BackColor := TH.bg
        g.MarginX := 0, g.MarginY := 0
        ratesPop := {g: g, w: 0, h: 0, rows: []}
        ratesPop.stripe := g.Add("Text", "x0 y0 w3 h10 Background" TH.warn)
        ratesPop.title := g.Add("Text", "x0 y0 w10 h10 Background" TH.bg)
        ratesPop.title.SetFont("s8 bold c" TH.warn, "Segoe UI")
        ratesPop.time := g.Add("Text", "x0 y0 w10 h10 Right Background" TH.bg)
        ratesPop.time.SetFont("s8 c" TH.dim, "Segoe UI")
        loop 8 {
            lb := g.Add("Text", "x0 y0 w10 h10 Background" TH.bg)
            lb.SetFont("s8 c" TH.dim, "Segoe UI")
            v := g.Add("Text", "x0 y0 w10 h10 0x4000 Background" TH.bg)     ; (SS_ENDELLIPSIS: never wraps)
            v.SetFont("s9 c" TH.text, "Segoe UI")
            ratesPop.rows.Push([lb, v])
        }
        g.Show("NoActivate Hide")
        WinSetTransparent(245, g)        ; (nearly solid: the game's bright panels under it would show through)
    }
    if w != ratesPop.w || h != ratesPop.h {     ; (laid out again only when the size changes)
        ratesPop.w := w, ratesPop.h := h
        lw := Round(w * 0.3)
        ratesPop.stripe.Move(0, 0, Round(3 * k), h)
        ratesPop.title.Move(pad + Round(4 * k), pad, Round(w * 0.45), titleH)
        ratesPop.time.Move(Round(w * 0.45), pad, w - Round(w * 0.45) - pad, titleH)
        for i, r in ratesPop.rows {
            ry := pad + titleH + (i - 1) * lh
            r[1].Move(pad + Round(4 * k), ry, lw, lh)
            r[2].Move(pad + Round(4 * k) + lw, ry, w - lw - 2 * pad - Round(4 * k), lh)
        }
    }
    SetText(ratesPop.title, paused ? "RATES  ·  PAUSED" : "RATES")
    SetText(ratesPop.time, Runtime())
    for i, r in ratesPop.rows {
        if i <= rows.Length
            SetText(r[1], rows[i][1]), SetText(r[2], rows[i][2])
        r[1].Visible := r[2].Visible := i <= rows.Length
    }
    ratesPop.g.Show(Format("x{} y{} w{} h{} NoActivate", x, y, w, h))
}

; F8: the card on / off (the same as its switch).
ToggleRatesPop(*) {
    ui.rates.Value := !ui.rates.Value
    SaveSettings()
    UpdateRatesPop()
}

Runtime() {
    if !startTick
        return "-"
    s := ((running ? (paused ? pauseStart : A_TickCount) : stopTick) - startTick) // 1000
    return Format("{}h {:02}m {:02}s", s // 3600, Mod(s, 3600) // 60, Mod(s, 60))
}

Log(msg) {
    static day := ""
    if day != (today := FormatTime(, "yyyyMMdd")) {
        day := today
        RotateLog(today)
    }
    try FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") "  " msg "`n", LOG_FILE, "UTF-8")
    Trace("LOG  " msg)
}

; A log line that is also a problem: counted for the webhook's "Problems since the
; last update" and the session summary.
Problem(msg) {
    Log(msg)
    CountProblem(msg)
}

; ---------------------------------------------------------------- detailed log
; One line per event: "HH:mm:ss.mmm +ms  <indent>text". +ms is the time since the
; line before, the indent is how deep in the steps it happened, and every step
; opened with TraceScope closes with "< Name -> result (N ms)".
; force: write even with the detailed log off (to say it was switched off).
Trace(msg, force := false) {
    static lines := 0, lastT := 0, f := "", openPath := "", day := ""
    if !(force || IsSet(cfg) && IsObject(cfg) && cfg.trace)
        return
    now := MsNow()
    gap := lastT ? Round(now - lastT) : 0
    lastT := now
    msg := Redact(msg)
    msg := StrReplace(StrReplace(msg, "`r"), "`n", " | ")
    if StrLen(msg) > 2000
        msg := SubStr(msg, 1, 2000) " ...(" StrLen(msg) - 2000 " more chars)"
    pad := traceDepth > 0 ? Format("{:" Min(traceDepth, 20) * 2 "}", "") : ""
    if ++lines >= 2000 {                  ; keep it to TRACE_MAX, plus one old file
        lines := 0
        try {
            if FileGetSize(TRACE_FILE) > TRACE_MAX {
                f := "", openPath := ""   ; (closes it)
                FileMove(TRACE_FILE, TRACE_OLD, 1)
            }
        }
    }
    ; Kept open: opening the file for every line costs ~6 ms, which would
    ; change the very timing being looked at.
    if openPath != TRACE_FILE {
        f := "", openPath := ""
        try f := FileOpen(TRACE_FILE, "a", "UTF-8"), openPath := TRACE_FILE
        day := ""
    }
    if !IsObject(f)
        return
    try {
        if day != A_YDay {               ; (the lines only have the time: the date on top of a file and at midnight)
            day := A_YDay
            f.Write(Format("{}:{}:{}.{} +0     ################ {} ################`n", A_Hour, A_Min, A_Sec, A_MSec, FormatTime(, "yyyy-MM-dd")))
        }
        f.Write(Format("{}:{}:{}.{} +{:-5} {}{}`n", A_Hour, A_Min, A_Sec, A_MSec, gap, pad, msg))
        f.Handle                          ; flushes it to disk, so a crash loses nothing
    }
}

; Milliseconds from the high-resolution clock (A_TickCount only moves in 16 ms steps).
MsNow() {
    static freq := 0
    if !freq
        DllCall("QueryPerformanceFrequency", "Int64*", &freq)
    DllCall("QueryPerformanceCounter", "Int64*", &c := 0)
    return c * 1000 / freq
}

; Webhook tokens, the user ID, your Windows user folder and server / room codes
; (anyone with a code-only room's code can join it) never go into the detailed log.
Redact(s) {
    static home := EnvGet("USERPROFILE")
    s := RegExReplace(s, "i)(webhooks/\d+/)[\w-]+", "$1<token>")
    ; "SERVER CODE QZ7XKW": a word of 4+ letters / digits with a letter in it
    ; (so a coordinate after a "|" is never taken for the code)
    s := RegExReplace(s, "i)((?:SERVER|ROOM)\s*CODE[\s:]*)(?=[A-Z0-9]*[A-Z])[A-Z0-9]{4,}", "$1<code>")
    s := StrReplace(s, A_Temp, "%TEMP%")
    if home != ""
        s := StrReplace(s, home, "%USERPROFILE%")
    if IsSet(cfg) && IsObject(cfg) && cfg.userId != ""
        s := StrReplace(s, cfg.userId, "<userId>")
    if IsSet(cfg) && IsObject(cfg) && cfg.HasOwnProp("botToken") && cfg.botToken != ""
        s := StrReplace(s, cfg.botToken, "<botToken>")
    s := RegExReplace(s, "(webhooks/\d+/)[\w.-]{40,}", "$1<token>")    ; (an interaction's answer address)
    return s
}

; OCR answers ("text|x|y|w|h" lines) for the detailed log: lines in Roblox's chat
; corner become "<chat>", so other players' messages and names stay out of it.
; The title screen's server box sits there too and is kept, as it says which
; kind of server the rejoin is on.
RedactChat(s) {
    out := ""
    loop parse s, "`n", "`r" {
        f := StrSplit(A_LoopField, "|")
        if f.Length >= 5 && IsInteger(f[2]) && IsInteger(f[3]) && IsInteger(f[4]) && IsInteger(f[5])
            && InChat(f[2] + f[4] // 2, f[3] + f[5] // 2) && !RegExMatch(f[1], "i)PUBLIC|PRIVATE|BEGINNER|\bROOM\b|\bDAY\b|^\W*Day\s*\S{1,4}\W*$")   ; (the day panel's "Dayi" = Day 1 too)
            out .= "<chat>|" f[2] "|" f[3] "|" f[4] "|" f[5] "`n"
        else
            out .= A_LoopField "`n"
    }
    return RTrim(out, "`n")
}

; Marks a step in the detailed log: "> Name" now and "< Name -> result (ms)" when
; the function that made it returns (or throws). `return sc.Ret(x)` records x.
class TraceScope {
    __New(name, detail := "") {
        global traceDepth
        this.name := name, this.t := MsNow(), this.res := ""
        Trace("> " name (detail != "" ? "  " detail : ""))
        traceDepth++
    }
    Ret(v) {
        this.res := IsObject(v) ? Obj(v) : v
        return v
    }
    ; Logs `text` as the result but returns `v` (for results that are objects).
    Out(text, v) {
        this.res := text
        return v
    }
    __Delete() {
        global traceDepth
        traceDepth := Max(0, traceDepth - 1)
        Trace("< " this.name (this.res != "" ? " -> " this.res : "") " (" Round(MsNow() - this.t) " ms)")
    }
}

; Which function called the one asking ("UpgradeSkill"), for the click lines.
; Thin wrappers (Ocr, ...) are skipped so it names the step that wanted it.
Caller(up := 0) {
    static wrappers := "|Ocr|OcrText|CountsText|FindSkillPopup|"
    n := 3 + up, w := "?"
    loop 8 {
        try w := Error("", -n).What
        catch
            break
        if w = ""
            return "(top)"
        if !InStr(wrappers, "|" w "|")
            break
        n++
    }
    return w
}

; An object's fields on one line: {x: 1, y: 2} -> "x=1 y=2".
Obj(o) {
    if !IsObject(o)
        return String(o)
    s := ""
    try {
        if o is Array {
            for v in o
                s .= (s = "" ? "" : ", ") Obj(v)
            return "[" s "]"
        }
        for k, v in o.OwnProps()
            s .= (s = "" ? "" : " ") k "=" (v is Array ? Obj(v) : IsObject(v) ? "{" Obj(v) "}" : v)
    }
    return s
}

Hex(c) => Format("{:06X}", c)
PxAt(x, y) => Hex(Pixels(x, y)[1])

; Colours at screen points (x1, y1, x2, y2, ...), as they look. With Windows HDR
; on, AutoHotkey's PixelGetColor reads a washed-out copy of the game (Auto HDR's
; brightening), so they're read through the helper's HDR capture then (one
; request for all the points); PixelGetColor otherwise, or if that fails.
Pixels(pts*) {
    out := []
    if HdrOnCached() {
        parts := ["px"]
        for v in pts
            parts.Push(Round(v))
        r := StrSplit(Trim(Helper(parts*), " `r`n"), " ")
        if r.Length = pts.Length // 2 {
            for c in r
                if RegExMatch(c, "^[0-9A-F]{6}$")
                    out.Push(Integer("0x" c))
                else if c = "-1"             ; (off the screen: nothing there)
                    out.Push(0)
            if out.Length = r.Length
                return out
        }
        out := []
    }
    ; A point off the screen is black: PixelGetColor read FFFFFF there (11/30 14:47,
    ; y 1594), which passes for a popup's white-in-daylight button.
    vx := SysGet(76), vy := SysGet(77), vw := SysGet(78), vh := SysGet(79)
    loop pts.Length // 2 {
        px := Round(pts[A_Index * 2 - 1]), py := Round(pts[A_Index * 2])
        out.Push(px < vx || py < vy || px >= vx + vw || py >= vy + vh ? 0 : Integer(PixelGetColor(px, py)))
    }
    return out
}

; HdrOn(), looked up at most every 10 s (it's asked on every popup check).
HdrOnCached() {
    static at := 0, last := false
    if !at || A_TickCount - at >= 10000
        at := A_TickCount, last := HdrOn()
    return last
}

; Everything that shapes a run, written when it starts: so a log shows the setup.
TraceHeader(what) {
    global traceDepth
    traceDepth := 0
    Trace("")
    Trace("================ " what "  " FormatTime(, "yyyy-MM-dd HH:mm:ss") "  (macro v" VERSION ") ================")
    Trace(Format("AutoHotkey {} {}-bit, Windows {}, screen {}x{} at {} dpi, monitors {}"
        , A_AhkVersion, A_PtrSize * 8, A_OSVersion, A_ScreenWidth, A_ScreenHeight, A_ScreenDPI, MonitorGetCount()))
    if Client(&cx, &cy, &cw, &ch)
        Trace(Format("Roblox client area {},{} {}x{}  active={}", cx, cy, cw, ch, WinActive(ROBLOX) ? "yes" : "no"))
    else
        Trace("Roblox window: not found")
    c := ""
    for k, v in cfg.OwnProps()
        c .= k "=" (k = "webhook" ? (v = "" ? "(none)" : ValidWebhook(v) ? "(set)" : "(invalid)")
                  : k = "userId" ? (v = "" ? "(none)" : "(set)") : v) "  "
    Trace("settings: " c)
    o := ""
    for st in order
        o .= A_Index ". " st.name " " LevelText(st.lvl) "   "
    Trace("buy order: " (o = "" ? "(empty)" : o))
}

OpenTrace() {
    if !FileExist(TRACE_FILE) {
        SetStatus(cfg.trace ? "The detailed log is empty so far - start the macro first" : "Turn on 'Detailed debug log' first")
        return
    }
    try Run('notepad.exe "' TRACE_FILE '"')
}

; F7 / the button / "Mark problem" in Discord: you saw something go wrong. Flags the
; spot and saves a screenshot. From Discord (phone) it can come with a note, and the
; screenshot is posted there too. Returns the mark's number.
MarkTrace(note := "", phone := false) {
    global ignoreInputBefore
    static n := 0
    ; Pressing F7 isn't "using the PC": the macro doesn't hold off or give up a step for it.
    if !phone
        ignoreInputBefore := Max(ignoreInputBefore, A_TickCount + 1500)
    n++
    Trace("")
    Trace("!!!!!!!!!!!!!!!! MARK " n ": you flagged a problem here" (note != "" ? ": " note : "") " !!!!!!!!!!!!!!!!", true)
    Log("you marked a problem" (phone ? " from Discord" : "") " (mark " n ")" (note != "" ? ": " note : ""))
    SetStatus("Marked problem " n " in the detailed log")
    SetTimer(MarkShot.Bind(n, A_TickCount, note, phone), -10)
    return n
}

; A note typed in Discord, for the log: one line, 300 characters at most. (Only ever
; written to the log and the Discord message, never put on a command line.)
CleanNote(s) => SubStr(Trim(RegExReplace(s, "[\x00-\x1F\x7F]+", " ")), 1, 300)

; The mark's screenshot, as soon as the step in progress lets go of the helper.
; (Re-armed rather than waited for here: this thread is sitting on top of it.)
MarkShot(n, since, note := "", phone := false) {
    if busy && A_TickCount - since < 10000 {
        SetTimer(MarkShot.Bind(n, since, note, phone), -200)
        return
    }
    DebugShot("mark" n)
    if phone && WinActive(ROBLOX)        ; (another window in front would be what's on the picture)
        SendReport("mark", {title: "Marked problem " n, text: note})
}

; A new log every day: an older unsungfield_macro.log moves to logs\<its day>.log,
; and only the newest 7 of those are kept.
RotateLog(today) {
    if !FileExist(LOG_FILE)
        return
    try logDay := FormatTime(FileGetTime(LOG_FILE, "M"), "yyyyMMdd")
    catch
        return
    if logDay = today
        return
    try {
        DirCreate(LOG_DIR)
        dest := LOG_DIR "\unsungfield_" logDay ".log"
        if FileExist(dest)                   ; (a second file for that day: add to it)
            FileAppend(FileRead(LOG_FILE, "UTF-8"), dest, "UTF-8"), FileDelete(LOG_FILE)
        else
            FileMove(LOG_FILE, dest)
        names := ""
        loop files LOG_DIR "\unsungfield_*.log"
            names .= A_LoopFileFullPath "`n"
        names := Sort(RTrim(names, "`n"), "R")
        loop parse names, "`n"
            if A_Index > 7
                FileDelete(A_LoopField)
    }
}

; Counts what went wrong for the webhook ("upgrade Mobile Bank: not found x2"):
; the part before any "(details)" is the problem.
CountProblem(msg) {
    if !running
        return
    key := Trim(RegExReplace(msg, "\s*\(.*$"))
    if StrLen(key) > 90
        key := SubStr(key, 1, 88) "..."
    problems[key] := (problems.Has(key) ? problems[key] : 0) + 1
    sessionProblems[key] := (sessionProblems.Has(key) ? sessionProblems[key] : 0) + 1
}

; "• upgrade Mobile Bank: not found  ×2" lines, most frequent first.
ProblemList(m, most := 6) {
    if !m.Count
        return ""
    s := ""
    for k, n in m
        s .= Format("{:06}", 999999 - n) "`t" k "`t" n "`n"
    s := Sort(RTrim(s, "`n"))
    out := "", shown := 0
    loop parse s, "`n" {
        f := StrSplit(A_LoopField, "`t")
        if ++shown > most {
            out .= "...and " (m.Count - most) " more`n"
            break
        }
        out .= Chr(0x2022) " " f[2] (f[3] > 1 ? "  " Chr(0xD7) f[3] : "") "`n"
    }
    return RTrim(out, "`n")
}

ArmCapture(what) {
    global armed
    armed := what
    if (help := CasePosHelp(what)) != "" {
        ToolTip(help, 20, 20)
        return
    }
    names := Map("btn", "'Max every other skill first' button", "node", "Ascension node",
        "shop", "Remote Shop button")
    ToolTip("Hover over the " names[what] " in Roblox and press F6", 20, 20)
}

; Saved as a share of the Roblox window, so it stays right if the window moves.
CapturePos() {
    global armed
    MouseGetPos(&x, &y)
    if !Client(&cx, &cy, &cw, &ch) || x < cx || y < cy || x >= cx + cw || y >= cy + ch {
        ToolTip("That's outside the Roblox window - hover over it in Roblox and press F6", 20, 20)
        return                           ; (still armed: try again)
    }
    cfg.%armed "X"% := Round((x - cx) / cw, 6), cfg.%armed "Y"% := Round((y - cy) / ch, 6)
    what := armed, armed := ""
    SavePositions()
    if CasePosNext(what)                 ; (title cases' positions, one after another)
        return
    ToolTip("Saved", 20, 20)
    SetTimer(() => ToolTip(), -1200)
}

ResetPos(what) {
    global popupBtn
    if what = "btn"
        cfg.btnX := "", cfg.btnY := "", popupBtn := ""
    else
        cfg.nodeX := "", cfg.nodeY := ""
    SavePositions()
}

; ================================================================ start / stop

ToggleRun() {
    if station.on                         ; (F1 ends a crafting run too, and starts nothing)
        station.stop := "you stopped it"
    else if running
        Stop()
    else
        Start()
}

Start() {
    global running, paused, aborting, startTick, ascGained, clicks, popupBtn, popupOff, popupNode, ascTrusted, ascTab
    global nextRead, nextStatus, pendingReport, nextUpgrade, upgrades, maxed, levels
    global treeMap, btnOff, layoutMap, popupOpen, upgradeState, fitCount, retries, nextAttack, waitingFor
    global rebGained, lastReb, lastRebAt, pendingReb, rateLog, ascLog, equipPending, phaseLog, nextPhase
    global lowReads, lowDayNext, lowDayFloor, lowDayCheck, phase, phaseNote, phaseDetail, phaseDay, phaseSince, phaseSeen
    global lastGainAt, lastReadOk, lastBuyAt, activeSince, alertOn, nextDcCheck, problems, sessionProblems
    global weaponState, lastAttackAt, liveMsgId, liveStale, liveBroken, waitCost, nextWeaponCheck, nextReconnect
    global rj, dcSeen, menuCheckNow, lockCheckNow, nextChatCheck, pendingWeapon, weaponFollowAt, coverSince, treeHold, newRoomAsk, dayDoubt, diedAt, capRun
    global counts, hotbarAt, lastPassAt, passTried, brokeCost, curNodes, revealTried, ignoreInputBefore, userHold, rl, cs
    if running
        return
    if station.on {                       ; (crafting at a station has the mouse)
        SetStatus("Crafting at a station is going on: stop it with F5 first")
        return
    }
    SaveSettings()
    if !FileExist(HELPER_PS1) {
        SetStatus("unsungfield_helper.ps1 is missing - keep it next to this script")
        return
    }
    opening := !WinExist(ROBLOX)         ; Roblox isn't open: Tick opens Unsungfield straight away
    ; Roblox open but another window in front (the macro's own, say): switch to it,
    ; since the macro waits while another window is in front (user, 11/29).
    if !opening && !WinActive(ROBLOX) {
        was := ActiveWindowName()
        try WinActivate(ROBLOX)
        try WinWaitActive(ROBLOX, , 2)
        Log("switched to Roblox (" was " was in front)" (WinActive(ROBLOX) ? "" : " - but Windows kept it behind: click into Roblox"))
    }
    if ConvertOldPositions(cfg)          ; old screen-pixel positions, now that Roblox is open
        ShowPositions()
    statusOn := cfg.statusMin > 0 && CanPost()
    if !cfg.autoAscend && !statusOn && !(cfg.autoUpgrade && order.Length) && !cfg.autoAttack && !CasesOn() {
        SetStatus("Nothing to do: turn on auto ascend, upgrade, attack or title cases, or add a webhook with status updates")
        return
    }
    running := true, paused := false, aborting := false
    startTick := A_TickCount, ascGained := 0, clicks := 0
    popupBtn := "", popupOff := "", popupNode := "", ascTrusted := "", ascTab := ""
    nextRead := 0, nextUpgrade := 0, upgrades := 0, retries := 0, nextAttack := 0, maxed := Map(), levels := Map()
    treeMap := Map(), btnOff := Map(), layoutMap := Map(), popupOpen := false, upgradeState := "", fitCount := 0
    waitingFor := "", waitCost := "", noted.Clear()
    rebGained := 0, lastReb := "", lastRebAt := 0, pendingReb := "", rateLog := [], ascLog := []
    phaseLog := [], nextPhase := 0, lowReads := 0, lowDayNext := 0, lowDayFloor := 0, lowDayCheck := false
    ; (the day and phase are read afresh: what was read before a stop can be out of
    ; date by now, and showed as "Day 70 · Night (Blitzkrieg)" on day 71, 11/29 19:57)
    phase := "", phaseNote := "", phaseDetail := "", phaseDay := "", phaseSince := 0, phaseSeen := 0
    equipPending := cfg.equipOnStart
    lastGainAt := lastReadOk := lastBuyAt := activeSince := A_TickCount
    alertOn := Map(), nextDcCheck := 0, problems := Map(), sessionProblems := Map()
    weaponState := "", lastAttackAt := 0, liveMsgId := "", liveStale := false, liveBroken := false
    nextWeaponCheck := 0, nextChatCheck := 0, nextReconnect := 0, rj := NewRejoin(), dcSeen := "", menuCheckNow := true, lockCheckNow := true
    ; The counts are read afresh: you may have ascended by hand since the last run.
    counts := "", hotbarAt := "", lastPassAt := 0, passTried := Map(), brokeCost := "", curNodes := [], revealTried := false
    nextStatus := A_TickCount + cfg.statusMin * 60000
    ignoreInputBefore := A_TickCount + 3000, userHold := false    ; (pressing F1, letting go and moving off isn't "using the PC")
    rl := NewRelaunch()
    pendingWeapon := false, weaponFollowAt := 0, coverSince := 0, treeHold := 0
    diedAt := 0, capRun := {peak: 0, low: 0}
    cs := NewCases()
    newRoomAsk := NewAsk(), dayDoubt := false     ; (asked in the last run: not in this one)
    if opening    ; (no minute's wait, no "Roblox closed" alert: you asked for it to be opened)
        rl.gone := A_TickCount - 60000, rl.active := true, rl.fromStart := true
    KeepAwake(true)
    resumed := ResumeSession()           ; restarted within 10 min: same session
    TraceHeader(resumed ? "STARTED AGAIN (same session)" : "STARTED")
    pendingReport := cfg.notifyStartStop && CanPost() ? (resumed ? "resume" : "start") : ""
    ShowCounts()
    UpdateButtons()
    Log((resumed ? "started again" : "started") " (auto ascend " (cfg.autoAscend ? "on" : "off") ")")
    if HdrOnCached()
        Log((HdrReal() ? "Windows HDR is on" : "Windows' Auto Color Management is on (SDR, not Windows HDR)")
            . ": the screen is read through the DXGI capture, converted to the colours you see")
    if opening
        Log("Roblox isn't open - opening Unsungfield")
    SetStatus(opening ? "Opening Unsungfield" : "Running")
    ShowDash()
    if WinExist(ROBLOX)
        WinActivate(ROBLOX)
    SetTimer(Tick, -300)
}

Stop() {
    global running, paused, aborting, stopTick
    if !running
        return
    if paused                            ; the pause doesn't count
        ShiftClock(A_TickCount - pauseStart)
    running := false, paused := false, aborting := true
    stopTick := A_TickCount
    KeepAwake(false)
    UpdateRatesPop()                      ; (hides it)
    Trace(Format("STOP requested (acting={} busy={} upgradeState='{}' upgrades={} clicks={})", acting, busy, upgradeState, upgrades, clicks))
    UpdateButtons()
    Log(Format("stopped after {} (+{} ascensions)", Runtime(), ascGained))
    try FileDelete(SESSION_FILE)          ; F1 ends the session...
    RecordRun()                           ; ...and it goes into the history
    SaveRunData()                         ; (the chart of it, for "Open the rate chart" later)
    SetStatus("Stopped")
    ShowStopped()
    if cfg.notifyStartStop && CanPost()
        SetTimer(SendStopReport, -100)
}

; ================================================================ session / history
; The run is saved every minute (and on quit) to SESSION_FILE. Quitting with F2
; while it runs - say to load an update - and starting again within 10 minutes
; carries on with the same runtime, rates, chart, problems and live Discord
; message. Stopping with F1 ends the session: it goes into HISTORY_FILE, one line
; per run, which tells how fast each buy order ascends.

SaveSession() {
    if !running || !startTick
        return
    endT := paused ? pauseStart : A_TickCount
    s := "saved " A_NowUTC "`nelapsed " (endT - startTick) "`nascGained " ascGained "`nrebGained " rebGained
       . "`nupgrades " upgrades "`nliveMsgId " liveMsgId "`norder " OrderKey() "`n"
    for p in rateLog
        s .= "r " (p[1] - startTick) " " p[2] "`n"
    for p in ascLog
        s .= "a " (p[1] - startTick) " " p[2] "`n"
    for p in phaseLog
        s .= "d " (p[1] - startTick) " " p[2] " " (p[3] = "" ? "-" : p[3]) " " PhaseTypeTok(p) "`n"
    for k, n in sessionProblems
        s .= "p " n " " k "`n"
    try {
        f := FileOpen(SESSION_FILE ".tmp", "w", "UTF-8")
        f.Write(s)
        f.Close()
        FileMove(SESSION_FILE ".tmp", SESSION_FILE, 1)
    }
}

; Called by Start: picks up the saved session if it was saved under 10 minutes
; ago. An older one is written to the history instead. True if resumed.
ResumeSession() {
    global startTick, ascGained, rebGained, upgrades, liveMsgId, rateLog, ascLog, sessionProblems, phaseLog
    if !FileExist(SESSION_FILE)
        return false
    m := Map(), r := [], a := [], d := [], pr := Map()
    try {
        loop parse FileRead(SESSION_FILE, "UTF-8"), "`n", "`r" {
            f := StrSplit(A_LoopField, " ", , 3)
            if f.Length < 2
                continue
            if f[1] = "r" && f.Length = 3
                r.Push([Integer(f[2]), Integer(f[3])])
            else if f[1] = "a" && f.Length = 3
                a.Push([Integer(f[2]), Integer(f[3])])
            else if f[1] = "d" && f.Length = 3 && RegExMatch(f[3], "^([DNE?]) (\d+|-)(?: (\S+))?$", &dm)
                d.Push([Integer(f[2]), dm[1], dm[2] = "-" ? "" : Integer(dm[2]), dm[3] = "-" ? "" : StrReplace(dm[3], "_", " ")])
            else if f[1] = "p" && f.Length = 3
                pr[f[3]] := Integer(f[2])
            else
                m[f[1]] := f.Length = 3 ? f[2] " " f[3] : f[2]
        }
    } catch
        return false
    try FileDelete(SESSION_FILE)
    ; (all of these checked here: Start has already set the run going, and a throw
    ; further down would leave it "running" with no main loop)
    for k in ["elapsed", "ascGained", "rebGained", "upgrades"]
        if !m.Has(k) || !IsInteger(m[k])
            return false
    if !m.Has("saved") || !IsInteger(m["saved"]) || StrLen(m["saved"]) != 14
        return false
    age := DateDiff(A_NowUTC, m["saved"], "Seconds")
    if age < 0 || age > 600 {
        ; too old to carry on: keep it in the history
        g := AscGaps(a)
        last := a.Length ? a[a.Length][2] : 0
        AddHistory(m["saved"], Integer(m["elapsed"]) // 1000, last, m.Has("rebGained") ? m["rebGained"] : 0
            , g.sec, g.count, m.Has("order") ? m["order"] : "")
        return false
    }
    startTick := A_TickCount - Integer(m["elapsed"])
    ascGained := Integer(m["ascGained"]), rebGained := Integer(m["rebGained"]), upgrades := Integer(m["upgrades"])
    liveMsgId := m.Has("liveMsgId") && RegExMatch(m["liveMsgId"], "^\d+$") ? m["liveMsgId"] : ""
    rateLog := [], ascLog := []
    for p in r
        rateLog.Push([startTick + p[1], p[2]])
    for p in a
        ascLog.Push([startTick + p[1], p[2]])
    ; (the gap while the macro was closed: phase unknown, then whatever it reads now)
    phaseLog := []
    for p in d
        phaseLog.Push([startTick + p[1], p[2], p[3], p[4]])
    phaseLog.Push([startTick + Integer(m["elapsed"]), "?", "", ""])
    sessionProblems := pr
    Log(Format("carried on with the last session ({} in, +{} ascensions; it was saved {} ago)"
        , Runtime(), ascGained, FmtDuration(age)))
    return true
}

; The buy order as one string ("Midas:1|Godly Precision:3|Midas:0").
OrderKey() {
    s := ""
    for st in order
        s .= (A_Index > 1 ? "|" : "") st.name ":" st.lvl
    return s
}

; One line per run: when it ended (UTC), runtime, ascensions, rebirths earned, the
; seconds between its ascensions and how many ascensions that covers, the buy order.
AddHistory(endedUtc, runtimeS, ascs, rebs, gapSec, gapCount, buyOrder) {
    if runtimeS < 300                    ; too short to say anything
        return
    if !FileExist(HISTORY_FILE)
        try FileAppend("ended_utc,runtime_s,ascensions,rebirths_earned,seconds_between_ascensions,ascensions_timed,buy_order`n", HISTORY_FILE, "UTF-8")
    try FileAppend(Format('{},{},{},{},{},{},"{}"`n', endedUtc, runtimeS, ascs, rebs, Round(gapSec), gapCount, StrReplace(buyOrder, '"', "'")), HISTORY_FILE, "UTF-8")
}

; This run into the history (when it's stopped).
RecordRun() {
    g := AscGaps(ascLog)
    AddHistory(A_NowUTC, (stopTick - startTick) // 1000, ascGained, rebGained, g.sec, g.count, OrderKey())
}

; From a list of [time ms, ascensions so far]: the seconds from its first to its
; last ascension, and how many ascensions that covers.
AscGaps(times) {
    sec := 0, count := 0
    loop times.Length - 1
        sec += (times[A_Index + 1][1] - times[A_Index][1]) / 1000, count += times[A_Index + 1][2] - times[A_Index][2]
    return {sec: sec, count: count}
}

; "This buy order: 14m 05s per ascension (3 runs) · the order before: 18m 10s (2 runs)"
OrderHistory() {
    if !FileExist(HISTORY_FILE)
        return ""
    cur := OrderKey(), sums := Map(), prev := ""
    try text := FileRead(HISTORY_FILE, "UTF-8")
    catch
        return ""
    loop parse text, "`n", "`r" {
        if !RegExMatch(A_LoopField, '^\d{14},\d+,\d+,\d+,(\d+),(\d+),"(.*)"$', &m) || !Integer(m[2])
            continue
        if !sums.Has(m[3])
            sums[m[3]] := {s: 0, n: 0, runs: 0}
        sums[m[3]].s += Integer(m[1]), sums[m[3]].n += Integer(m[2]), sums[m[3]].runs++
        if m[3] != cur
            prev := m[3]
    }
    if !sums.Has(cur)
        return ""
    t := sums[cur]
    s := Format("This buy order: {} per ascension ({} run{})", FmtDuration(t.s / t.n), t.runs, t.runs = 1 ? "" : "s")
    if prev != "" {
        p := sums[prev]
        s .= Format("  ·  the order before: {} ({} run{})", FmtDuration(p.s / p.n), p.runs, p.runs = 1 ? "" : "s")
    }
    return s
}

; F3: stops clicking but keeps the session. The clock stops too: on carrying on,
; every timestamp moves forward by the pause, so runtime, rates and the alert
; clocks don't count it.
; Moves every run timestamp forward by d ms (a pause that shouldn't count).
ShiftClock(d) {
    global startTick, lastGainAt, lastReadOk, lastBuyAt, activeSince, lastAttackAt, nextStatus, phaseSince, phaseSeen
    startTick += d
    for e in rateLog
        e[1] += d
    for e in ascLog
        e[1] += d
    for e in phaseLog                    ; (the chart's day / night bands stay lined up with the rates)
        e[1] += d
    if phaseSince
        phaseSince += d
    if phaseSeen
        phaseSeen += d
    lastGainAt += d, lastReadOk += d, lastBuyAt += d, activeSince += d, nextStatus += d
    if lastAttackAt
        lastAttackAt += d
}

TogglePause() {
    global paused, aborting, pauseStart, nextAttack, nextUpgrade, nextRead, ignoreInputBefore, userHold
    if !running
        return
    if !paused {
        paused := true, aborting := true      ; a step in progress gives up early
        pauseStart := A_TickCount
        Trace(Format("PAUSE (acting={} busy={} upgradeState='{}')", acting, busy, upgradeState))
        Log("paused")
        UpdateButtons()
        SetStatus("Paused - press F3 to carry on")
        return
    }
    d := A_TickCount - pauseStart
    ShiftClock(d)
    nextAttack := nextUpgrade := nextRead := 0    ; look at everything again right away
    paused := false, aborting := false
    ignoreInputBefore := A_TickCount + 3000, userHold := false    ; (the F3 press, and the next 3 s)
    Log(Format("carrying on after a {} pause", FmtDuration(d / 1000)))
    UpdateButtons()
    SetStatus("Running")
    SetTimer(Tick, -100)
}

; Waits for the step in progress to finish first. (Looping here would hang:
; an interrupted AutoHotkey thread can't resume until this one returns.)
SendStopReport() {
    global acting
    if acting {
        SetTimer(SendStopReport, -200)
        return
    }
    acting := true
    try SendReport("stop")
    finally acting := false
}

RequestStatus() {
    global pendingReport, acting, aborting
    if running {
        pendingReport := "status"        ; Tick sends it between clicks
        SetStatus("Sending a status update...")
        return
    }
    if acting {
        SetTimer(RequestStatus, -200)
        return
    }
    if !CanPost() {
        SetStatus(NoPostWhy())
        return
    }
    acting := true, aborting := false
    try StatusReport("status")
    finally acting := false
}

SendTest() {
    global acting
    if acting {
        SetTimer(SendTest, -200)
        return
    }
    if !CanPost() {
        SetStatus(NoPostWhy())
        return
    }
    acting := true
    try SetStatus(SendReport("test") ? "Sending a test message to Discord..." : "Test message failed - couldn't start the upload")
    finally acting := false
}

; ================================================================ main loop

Secs(t) => t ? Round((t - A_TickCount) / 1000) : 0
MapKeys(m) {
    s := ""
    for k in m
        s .= (s = "" ? "" : ",") k
    return "[" s "]"
}
MapPairs(m) {
    s := ""
    for k, v in m
        s .= (s = "" ? "" : ",") k ":" v
    return "[" s "]"
}
ActiveWindowName() {
    try return WinGetProcessName("A") " '" SubStr(WinGetTitle("A"), 1, 40) "'"
    return "?"
}

Tick() {
    global acting, activeSince, userHold, aborting
    static nextSave := 0, lastWin := "", lastState := "", lastStateAt := 0, busyWaits := 0
    static inactiveAt := 0, nextFocusTry := 0      ; (since when Roblox isn't in front; the next try to switch back)
    if !running || paused
        return
    if acting {
        if ++busyWaits = 25              ; 5 s of "a step is still using the mouse"
            Trace("tick: still waiting for the step in progress (5 s) - something may be stuck", true)
        SetTimer(Tick, -200)
        return
    }
    busyWaits := 0
    win := !WinExist(ROBLOX) ? "gone" : !WinActive(ROBLOX) ? "inactive (active: " ActiveWindowName() ")" : "active"
    if win != lastWin
        Trace("roblox window: " win), lastWin := win
    if !WinExist(ROBLOX) {
        SetStatus(cfg.autoRejoin ? "Roblox isn't open" : "Roblox isn't open - waiting")
        acting := true
        try {
            CheckAlerts(!rl.fromStart)
            RelaunchStep()
        } finally acting := false
        SetTimer(Tick, -2000)
        return
    }
    if rl.gone                           ; it's back (relaunched, or opened by you)
        RobloxBack()
    ; "Not Responding" for 2 minutes: close it, so it gets relaunched.
    if cfg.autoRejoin && (fr := RobloxFrozen()) {
        if fr = 2 {
            acting := true
            try CloseRoblox("it was frozen ('Not Responding') for 2 minutes")
            finally acting := false
        }
        SetTimer(Tick, -2000)
        return
    }
    ; The Roblox app's Home page (or another of its pages), not a game: open
    ; Unsungfield and walk the menus, as after a relaunch. In another game: wait,
    ; nothing gets clicked there.
    lg := RobloxWhere()
    if lg.where = "app" || lg.where = "game" && lg.place != "" && lg.place != GAME_PLACE {
        acting := true
        try AwayStep(lg)
        finally acting := false
        SetTimer(Tick, -2000)
        return
    }
    if rl.home && lg.where = "game"      ; in Unsungfield after opening it from Home
        BackFromHome()
    if !WinActive(ROBLOX) {
        if !inactiveAt
            inactiveAt := A_TickCount
        ; Just relaunched and you're away: bring the game to the front so it can carry on.
        if rl.active && A_TimeIdlePhysical > 60000 {
            try WinActivate(ROBLOX)
            Trace("relaunch: brought the new Roblox window to the front")
        }
        ; Something else came to the front while you're away (an update prompt, a
        ; launcher, a message box): the macro would wait here for good, with the alert
        ; clocks held too. After 3 minutes of that with no input from you (user, 11/30),
        ; bring Roblox back; if Windows won't let it, say so on Discord.
        if A_TickCount - inactiveAt >= 180000 && A_TimeIdlePhysical >= 180000 && A_TickCount >= nextFocusTry {
            nextFocusTry := A_TickCount + 60000
            was := ActiveWindowName()
            try WinActivate(ROBLOX)
            try WinWaitActive(ROBLOX, , 2)
            if WinActive(ROBLOX) {
                Log("Roblox wasn't the active window for " FmtDuration((A_TickCount - inactiveAt) / 1000) " (" was " was in front) - switched back to it")
                inactiveAt := 0
                SetTimer(Tick, -500)
                return
            }
            NoteProblem("focus", "Roblox isn't the active window (" was " is in front) and switching back to it failed - trying again every minute")
            if A_TickCount - inactiveAt >= 600000 {
                acting := true
                try SetAlert("focus", true, "Roblox isn't the active window"
                    , was " has been in front for " FmtDuration((A_TickCount - inactiveAt) / 1000) " and Windows won't switch back to Roblox. The macro waits until Roblox is in front again.")
                finally acting := false
            }
        }
        if A_TimeIdlePhysical < 180000
            activeSince := A_TickCount      ; you're using the PC: the alert clocks wait too
        SetStatus("Waiting for Roblox to be the active window")
        SetTimer(Tick, -1000)
        return
    }
    if inactiveAt {
        inactiveAt := 0
        if alertOn.Has("focus") {
            acting := true
            try SetAlert("focus", false)
            finally acting := false
        }
    }
    ; You're using the mouse / keyboard: nothing gets clicked until you've
    ; stopped for 5 s. (The alert clocks keep running, so input that never
    ; stops still ends in a "stuck" alert rather than a silent wait.)
    if UserActive() {
        if !userHold
            userHold := true, Trace("hold: you're using the mouse / keyboard - waiting until you stop")
        SetStatus("You're using the mouse / keyboard - waiting until you stop")
        SetTimer(Tick, -500)
        return
    }
    if userHold {
        userHold := false, aborting := false     ; (stopped / paused never get this far)
        Trace("hold over: no input from you for 5 s - carrying on")
    }
    ; The macro's state, written when it changes (or every 30 s while it doesn't).
    state := Format("rejoin={} upgradeState='{}' retries={} waitingFor='{}' waitCost={} counts={} popupOpen={} treeMap={} maxed={} levels={}"
        , rj.on ? "on(phase '" rj.phase "' loaded " rj.loaded ")" : "off", upgradeState, retries, waitingFor, waitCost
        , IsObject(counts) ? counts.reb "/" counts.rebMax " asc " counts.asc "/" counts.ascMax : "none"
        , popupOpen, treeMap.Count, MapKeys(maxed), MapPairs(levels))
    if state != lastState || A_TickCount - lastStateAt > 30000 {
        Trace(Format("tick: {}  | next upgrade in {}s, read in {}s, attack in {}s, status in {}s"
            , state, Secs(nextUpgrade), Secs(nextRead), cfg.autoAttack ? Secs(nextAttack) : "-", cfg.statusMin ? Secs(nextStatus) : "-"))
        lastState := state, lastStateAt := A_TickCount
    }
    acting := true
    try {
        TickBody()
    } catch as e {
        ; Don't let one bad step stop the macro: note it and carry on next tick.
        Problem(Format("error: {} (line {}, {})", e.Message, e.Line, e.What))
        Trace(Format("ERROR {}: {}  extra='{}'  file line {}  | stack: {}", Type(e), e.Message, e.Extra, e.Line, e.Stack))
        SetStatus("Error: " e.Message " - carrying on")
    } finally acting := false
    if running && paused                 ; F3 came in during that step
        SetStatus("Paused - press F3 to carry on")
    if running && !paused {
        if A_TickCount >= nextSave       ; so a restart can carry on with this session
            nextSave := A_TickCount + 60000, SaveSession(), SaveRunData()
        SetTimer(Tick, -(cs.going ? 50 : upgradeState = "progress" ? 100 : cfg.autoAscend ? cfg.clickMs : 1000))
    }
}

; Your own mouse / keyboard input (not the macro's) in the last 5 s, after F1 / F3.
UserActive() => A_TimeIdlePhysical < 5000 && A_TickCount - A_TimeIdlePhysical > ignoreInputBefore

; Every 250 ms: you moved the mouse or typed in Roblox while a step is clicking:
; that step gives up early (as on F3), and Tick holds off until you stop.
WatchUserInput() {
    global aborting, userHold
    if !running || paused || !acting || aborting || A_TimeIdlePhysical >= 400
        || A_TickCount - A_TimeIdlePhysical <= ignoreInputBefore || !WinActive(ROBLOX)
        return
    aborting := true, userHold := true
    Trace("hold: you moved the mouse / typed - the step in progress gives up")
}

TickBody() {
    global nextRead, nextUpgrade, retries, nextWeaponCheck, rj, lockCheckNow, nextPhase, nextChatCheck, pendingWeapon
    static lastHold := "", lastSkip := ""
    cs.going := false
    ; Started, rejoining or just back in the game: make sure the game's mouse lock is off.
    if lockCheckNow {
        lockCheckNow := false
        EnsureMouseFree(rj.on ? "rejoining" : "starting")
    }
    ; In the game's menus after a reconnect: walking them is all this tick does.
    if rj.on && !cfg.autoRejoin
        rj.on := false, Log("rejoin: switched off - stopped walking the menus")
    if !rj.on
        ScreenCheck()                    ; may click Reconnect / notice the menus and start the walk
    if rj.on {
        if running && !paused
            RejoinStep()
        TickReports()
        return
    }
    ; A box was just clicked (Memory Repository): the tree stays closed until it's had
    ; time to go, and the look after that (menuCheckNow) has been.
    if running && !paused && A_TickCount < treeHold {
        TickReports()
        return
    }
    ; Roblox's chat open: close it (once a minute is plenty; it only opens if clicked or typed in).
    if running && !paused && A_TickCount >= nextChatCheck {
        nextChatCheck := A_TickCount + 60000
        CloseChat("it covers the top-left corner")
    }
    ; A low day, in the day: off to a new room (the walk runs from the next tick).
    if running && !paused && LowDayStep()     ; (it waits out an upgrade pass itself, and says so)
        return
    ; "New room" from Discord: in the day (MAIN MENU only works then), between upgrade passes.
    if running && !paused && NewRoomStep()
        return
    ; "Weapon trick" from Discord: redo it now (between upgrade buys), then report.
    if pendingWeapon && upgradeState != "progress" {
        pendingWeapon := false
        WeaponFromDiscord()
        if !running || paused
            return
    }
    if equipPending && !cfg.autoAttack {
        EquipStep()
        if !running || paused
            return
    }
    ; Between redos, a quick look at the hotbar: weapon put away (after dying, say)
    ; = redo the auto attack now instead of waiting for its timer.
    if cfg.autoAttack && cfg.weaponCheckMin && A_TickCount >= nextWeaponCheck && upgradeState != "progress"
        && A_TickCount < nextAttack - 30000 {
        nextWeaponCheck := A_TickCount + cfg.weaponCheckMin * 60000
        WeaponCheckStep()
        if !running || paused || menuCheckNow    ; (no hotbar to be seen: look what covers it, with the tree still closed)
            return
    }
    ; Auto attack first (it closes the tree), but never in the middle of buying.
    if cfg.autoAttack && A_TickCount >= nextAttack && upgradeState != "progress" {
        AttackStep()
        if !running || paused
            return
        if coverSince {                  ; the next tick looks what covers the game, with the tree still closed
            TickReports()
            return
        }
    }
    ; The hotbar can't be seen: something covers the game, and the tree opened over that
    ; would hide it from every look and take its clicks (12/02: hours under the Memory
    ; Repository box, and 12 minutes on the deploy screen). No upgrades or ascending
    ; until it's gone - for 3 minutes at most, in case it's only misread.
    if TreeHeld() {
        SetStatus("Something covers the game (no hotbar) - the tech tree stays closed while I look for it")
        if running && !paused && A_TickCount >= nextPhase {
            ReadPhase()
            nextPhase := A_TickCount + PhaseWait()
        }
        TickReports()
        return
    }
    ; Title cases, between looks at the tech tree (CaseTurn says whose turn it is).
    if running && !paused && CaseTurn() {
        cs.going := CaseStep()
        if running && !paused && A_TickCount >= nextPhase {
            ReadPhase()
            nextPhase := A_TickCount + PhaseWait()
        }
        TickReports()
        return
    }
    if !running || paused || aborting    ; (stopped, or you took the mouse, while it looked at the tree)
        return
    upgrading := cfg.autoUpgrade && order.Length
    ; Saving up for a known price: the rebirth count (read anyway) says when it's
    ; affordable, so the tree isn't opened before then. A pass still runs every
    ; 5 minutes in case the price was misread.
    if upgrading && A_TickCount >= nextUpgrade && upgradeState = "wait" && waitCost != "" && !cfg.skipBroke
        && IsObject(counts) && counts.reb < waitCost && A_TickCount - lastReadOk < 60000
        && A_TickCount - lastPassAt < 300000 {
        nextUpgrade := A_TickCount + 2000
        if (skip := waitingFor " " counts.reb "/" waitCost) != lastSkip
            Trace(Format("upgrade pass skipped: saving up for {} ({} of {} rebirths, last read {}s ago)"
                , waitingFor, counts.reb, waitCost, (A_TickCount - lastReadOk) // 1000)), lastSkip := skip
    }
    if upgrading && A_TickCount >= nextUpgrade {
        lastSkip := ""
        UpgradeStep()
        retries := upgradeState = "retry" ? retries + 1 : 0
        ; keep going while it's buying; only wait when saving up / all done
        nextUpgrade := A_TickCount + (upgradeState = "progress" ? 200 : upgradeState = "retry" ? 2000 : cfg.upgradeSec * 1000)
        Trace(Format("upgrade pass ended: state '{}', retries {}, next pass in {} s", upgradeState, retries, Secs(nextUpgrade)))
    }
    ; Never ascend in the middle of upgrading: only once a pass has finished and
    ; is just saving up for RP (or the order is done). A pass that hit a hiccup
    ; and is about to retry counts as mid-upgrade too, unless it keeps failing.
    ; Right after an ascension (state "") it upgrades the fresh tree first.
    buying := upgrading && (upgradeState = "progress" || upgradeState = ""
        || (upgradeState = "retry" && retries < 3))
    if cfg.autoAscend && (hold := buying ? "ascending held back: mid-upgrade (state '" upgradeState "', retries " retries ")" : "ascending allowed") != lastHold
        Trace(hold), lastHold := hold
    if cfg.autoAscend && running && !paused && !buying
        cs.ascTries++, AscendStep()
    ; The counts also tell when you ascended (the tree resets), which matters for upgrades too.
    if (cfg.autoAscend || cfg.autoUpgrade) && running && !paused && !buying && A_TickCount >= nextRead {
        CheckCounts()
        nextRead := A_TickCount + cfg.readSec * 1000
    }
    ; Day / night off the panel on the left, for the status update and the chart.
    if running && !paused && A_TickCount >= nextPhase {
        ReadPhase()
        ; (a first read of a low day is checked again in 3 s, not 15: the restart waits
        ; for two reads agreeing, and on 11/29 16:55 the run was stopped before the second)
        nextPhase := A_TickCount + PhaseWait()
    }
    TickReports()
}

; When to read the day panel again. Solo, dying at night puts the room back on day 1, and
; with AUTO SKIP a day is over in about 20 s: look often from the death on.
PhaseWait() => lowReads = 1 || dayDoubt || DiedLately() && phase != "Day" ? 3000 : 15000
DiedLately() => diedAt && A_TickCount - diedAt < 240000

; The tech tree mustn't be opened now: something that needs a click is (or may be) under it.
TreeHeld() => running && (A_TickCount < treeHold || cfg.autoAttack && coverSince && A_TickCount - coverSince < COVER_MAX)

; Status updates, reports and alerts: at the end of every tick.
TickReports() {
    global nextStatus, pendingReport, weaponFollowAt
    ; 2 minutes after a weapon trick asked from Discord: how many rebirths came in since.
    if running && !paused && weaponFollowAt && A_TickCount >= weaponFollowAt {
        weaponFollowAt := 0
        since := RebirthsSince(120000)
        SendReport("weapon", {title: "Weapon trick: 2 minutes on"
            , text: "**Rebirths in the 2 minutes since:** " (since = "" ? "couldn't tell (the counts weren't read)" : "+" since)
                . (weaponBefore != "" ? "`n**The 2 minutes before:** +" weaponBefore : "")})
    }
    if running && !paused && cfg.statusMin > 0 && A_TickCount >= nextStatus {
        nextStatus := A_TickCount + cfg.statusMin * 60000
        if pendingReport = ""
            pendingReport := "status"
    }
    if running && !paused && pendingReport != "" {
        kind := pendingReport, pendingReport := ""
        if kind = "shot"                 ; (a screenshot asked from Discord: the screen as it is)
            SendReport("shot")
        else
            StatusReport(kind)
    }
    if running && !paused
        CheckAlerts()
    if running && !paused
        DailyStep()
    if running && !paused
        StuckRestart()
}

; The game's daily reward (Rewards panel, left): one Discord message when it can be
; claimed, then one a day while it's still there. Nothing is clicked (user, 12/02). The
; next one unlocks 18 hours after a claim, and after 48 without one the streak is lost.
; Read through the dimmed tree too (dark mode: 71 of 76 saved shots, the other 5 "").
DailyStep() {
    global liveStale
    static next := 0, last := "", n := 0
    if !cfg.dailyRemind || !CanPost() || rj.on || A_TickCount < next
        return
    next := A_TickCount + 600000
    if !Area(DAILY_AREA, &x, &y, &w, &h)
        return
    s := DailyState(Ocr(x, y, w, h, "dark", 2))
    if s = "" {                          ; (a flash, or something over it)
        next := A_TickCount + 60000
        return
    }
    n := s = last ? n + 1 : 1, last := s
    if n < 2 {                           ; (both states count from the second read that agrees)
        next := A_TickCount + 20000
        return
    }
    told := IniRead(INI, "Alerts", "DailyToldAt", "")
    if s = "wait" {                      ; claimed since: the next one is told about at once
        if told != ""
            IniWrite("", INI, "Alerts", "DailyToldAt")
        return
    }
    if !DailyDue(told, A_NowUTC)
        return
    Log("daily reward: ready to claim - telling you on Discord")
    if SendReport("daily", {text: "Click it in the **Rewards** panel on the left. "
        . (told = "" ? "It unlocked 18 hours after your last claim; after 48 hours the streak is lost."
                     : "It was already waiting at my last reminder: after 48 hours without a claim the streak is lost.")}) {
        liveStale := true
        IniWrite(A_NowUTC, INI, "Alerts", "DailyToldAt")
    }
}

; told: when the last reminder went out (UTC, "" = none since the last claim).
DailyDue(told, now) => !IsTime(told) || (h := DateDiff(now, told, "Hours")) >= 24 || h < 0

; The panel's OCR lines -> "ready" (DAILY says CLICK TO CLAIM), "wait" (Next in 5h 46m) or
; "" (can't tell). PLAYTIME under it has a CLICK TO CLAIM of its own: only lines between the
; two headings count.
DailyState(lines) {
    top := "", bot := ""
    for l in lines {
        if top = "" && RegExMatch(l.text, "i)^\W*DAILY\b")
            top := l.y
        else if bot = "" && RegExMatch(l.text, "i)^\W*PLAY\s*TIME\b")
            bot := l.y
    }
    if top = "" || bot = ""
        return ""
    for l in lines
        if l.y > top && l.y < bot {
            if RegExMatch(l.text, "i)\bNEXT\s*IN\b")
                return "wait"
            if RegExMatch(l.text, "i)CLICK\s*TO|TO\s*CLAIM")
                return "ready"
        }
    return ""
}

; No rebirths and no buys for 20 minutes, nothing seen that explains it, and nobody at
; the PC: Roblox is closed, and the relaunch walks into a new room (user, 12/02: the
; deploy screen stall would have lasted all night). Once an hour at most.
StuckRestart() {
    static last := 0, ranAt := 0, from := 0, bought := 0
    now := A_TickCount
    ; (after a minute or more away from here - paused, another window in front, you at the
    ; PC, a rejoin - the 20 minutes start over: the counts may not have been read yet. And
    ; a buy counts, whether or not there's a Discord to send alerts to.)
    if now - ranAt > 60000 || upgrades != bought
        from := now, bought := upgrades
    ranAt := now
    if !cfg.autoRejoin || !(cfg.autoAscend || cfg.autoUpgrade) || rj.on || rl.gone
        return
    quiet := now - Max(lastGainAt, lastBuyAt, activeSince, from)
    if !StuckTooLong(quiet - Max(0, CaseQuiet() - STUCK_RESTART), A_TimeIdlePhysical, last ? A_TickCount - last : "", counts)
        return
    last := A_TickCount
    m := Round(quiet / 60000)
    DebugShot("stuck_restart")
    if CanPost()
        SendReport("alert", {title: "Stuck: restarting Roblox", text: "No new rebirths for " m " minutes and I can't tell why. "
            . "Closing Roblox, relaunching it and going into a new room on day " cfg.rejoinDay ". (Once an hour at most.)"})
    CloseRoblox("no rebirths for " m " minutes")
}

; quiet, idle, sinceLast: ms without a rebirth or buy, without your input, since the last
; restart ("" = none). At the rebirth cap there's nothing to gain: not stuck.
StuckTooLong(quiet, idle, sinceLast, c) => quiet >= STUCK_RESTART && idle >= 300000
    && (sinceLast = "" || sinceLast >= 3600000) && !(IsObject(c) && c.reb >= c.rebMax)

; ================================================================ alerts

; Stuck / disconnected: a new Discord message (with a ping) when it starts and a
; "Back to normal" one when it's over. Runs inside Tick, so it never clashes
; with a step that's using the helper.
CheckAlerts(robloxGone := false) {
    global lastBuyAt, dcSeen
    static lastUpg := 0
    if !CanPost() || !running || paused
        return
    ; an alert switched off on the Extras tab is dropped quietly (no "Back to normal")
    for key, on in Map("closed", cfg.alertClosed, "stuck", cfg.alertStuck, "overdue", cfg.ascOverdue, "dc", cfg.alertDc)
        if !on && alertOn.Has(key)
            alertOn.Delete(key)
    now := A_TickCount
    if cfg.alertClosed
        SetAlert("closed", robloxGone, "Roblox closed"
            , "The Roblox window is gone (" (rl.why != "" ? rl.why : "closed or crashed") "). "
            . (cfg.autoRejoin ? "The macro relaunches it in a minute and goes back into a new room."
                              : "The macro is waiting for it to come back."))
    if robloxGone
        return
    if upgrades != lastUpg
        lastUpg := upgrades, lastBuyAt := now
    ; Rebirths coming in (or buying) = working. The clock starts no earlier than
    ; Roblox last became the active window.
    reading := cfg.autoAscend || cfg.autoUpgrade        ; the counts are read regularly
    since := Max(lastGainAt, lastBuyAt, activeSince)
    if reading && cfg.alertStuck {
        unread := now - Max(lastReadOk, activeSince) >= cfg.stallMin * 60000
        stuck := now - since >= Max(cfg.stallMin * 60000, CaseQuiet())
        if stuck && !alertOn.Has("stuck") {
            m := Round((now - since) / 60000)
            SetAlert("stuck", true, unread ? "Can't read the counts" : "No new rebirths for " m " min"
                , unread ? "The rebirth / ascension panel hasn't been readable for " m " minutes."
                         : "Rebirths haven't gone up for " m " minutes"
                         . (IsObject(counts) ? " (stuck at " counts.reb ")." : ".")
                         . " The character may be dead, out of the fight, or the game may have disconnected.")
        } else if !stuck
            SetAlert("stuck", false)
    }
    ; An ascension much later than usual (after at least one this run, to know "usual").
    if cfg.autoAscend && cfg.ascOverdue {
        r := Rates(), late := false
        if r.perAsc != "" && ascLog.Length {    ; (at 100/100 too: CapStep sees those)
            waited := (now - Max(ascLog[ascLog.Length][1], activeSince)) / 1000
            late := waited > Max(r.perAsc * 2.5, r.perAsc + 1200)
        }
        if late && !alertOn.Has("overdue")
            SetAlert("overdue", true, "Ascension overdue"
                , "No ascension for " FmtDuration((now - ascLog[ascLog.Length][1]) / 1000)
                . " - usually one every " FmtDuration(r.perAsc) ".")
        else if !late
            SetAlert("overdue", false)
    }
    ; Roblox's "Disconnected" box, as ScreenCheck last found it.
    if cfg.alertDc && dcSeen != "" {
        SetAlert("dc", dcSeen, "Disconnected"
            , "Roblox is showing its 'Disconnected' box - the game lost the connection or kicked you.")
        dcSeen := ""
    }
}

; Looks for Roblox's "Disconnected" box once rebirths have stopped for a minute
; (every 30 s), while that alert is on, or every minute when the counts aren't
; being read. With rejoin on it clicks Reconnect, and also notices the game's
; own menus (title screen, save slots, deploy screen...) and walks through them.
ScreenCheck() {
    global nextDcCheck, dcSeen, menuCheckNow
    first := menuCheckNow, menuCheckNow := false     ; right after F1: look straight away
    if !cfg.autoRejoin && !(cfg.alertDc && CanPost())
        return
    now := A_TickCount
    reading := cfg.autoAscend || cfg.autoUpgrade
    since := Max(lastGainAt, lastBuyAt, activeSince)
    if !first && (now < nextDcCheck || !(alertOn.Has("dc") || !reading || now - since >= 60000))
        return
    nextDcCheck := now + (reading || alertOn.Has("dc") ? 30000 : 60000)
    dcSeen := DisconnectShown()          ; clicks Reconnect and starts the walk, with rejoin on
    if dcSeen || !cfg.autoRejoin || rj.on
        return
    sc := TraceScope("ScreenCheck", first ? "just started: looking for the game's menus"
        : "rebirths stopped " (now - since) // 1000 " s ago: looking for the game's menus")
    lines := MenuLines("light")
    p := MenuPlan(lines, NewRejoin())
    ; The tech tree opens over the title screen too (with only SKILLS / TECH), and
    ; then hides its buttons: on 11/29 a kick to the title at 10:00 went unseen
    ; for 8 minutes while the macro clicked for a missing ASCENSION tab. Close
    ; the tree and look again. (Only the tree on its SKILLS page with no ASCENSION
    ; tab: in the game the macro keeps ASCENSION picked, and rebirths at the 2500
    ; cap would otherwise close it every 30 s.)
    if p.kind = "" && MLine(lines, "i)^SKILLS$") && MLine(lines, "i)^TECH$") && !MLine(lines, "i)^ASCENSION$")
        && MLine(lines, "i)reset\s*skills") {
        Trace("the tech tree is open over whatever is under it: closing it to look")
        if CloseTree()
            p := MenuPlan(MenuLines("light"), NewRejoin())
    }
    if p.kind = ""
        return sc.Ret("not in the menus")
    StartRejoin("the game's " p.kind " screen is showing", 0)
    return sc.Ret("in the menus (" p.kind ")")
}

; Turns an alert on / off and sends its message. Each one is sent once until it's over.
SetAlert(key, on, title := "", text := "") {
    global liveStale
    if on && !alertOn.Has(key) {
        alertOn[key] := title
        Log("alert: " title)
        if SendReport("alert", {title: title, text: text})
            liveStale := true
    } else if !on && alertOn.Has(key) {
        t := alertOn[key]
        alertOn.Delete(key)
        Log("alert over: " t)
        if SendReport("recovered", {title: "Back to normal", text: t " - that's over, it's working again."})
            liveStale := true
    }
}

; Roblox's own box for a lost connection / kick, in the middle of the window.
; With rejoin on, it also clicks that button (at most once a minute) and then
; walks the game's menus into a new room (RejoinStep).
DisconnectShown() {
    global nextReconnect
    if !Client(&cx, &cy, &cw, &ch)
        return false
    sc := TraceScope("DisconnectShown")
    text := "", btn := "", leave := ""
    lines := MiddleLines("dark")
    for l in lines {
        text .= l.text "`n"
        if RegExMatch(l.text, "i)^\W*Reconnect\W*$")
            btn := l
        else if RegExMatch(l.text, "i)^\W*(Leave|OK)\W*$")
            leave := l
    }
    ; The game's Memory Repository box first: its banner can say "LOST IN A SERVER
    ; SHUTDOWN", which on 11/30 07:01 passed for a disconnect, so the box was never
    ; clicked. (Roblox's real box over it would bring its Reconnect button.)
    if RegExMatch(text, "i)MEMORY\s*REPOSITORY") && !IsObject(btn) {
        MemoryRepository(lines)
        return sc.Ret(false)
    }
    if !RegExMatch(text, "i)\bDisconnected\b|Error\s*Code|\bReconnect\b|lost connection|kicked|shut\s*down")
        return sc.Ret(false)
    Trace("disconnect words seen; Reconnect button " (IsObject(btn) ? "at " btn.x "," btn.y : "not found") "; text: " text)
    sc.Ret(true)
    if cfg.autoRejoin && IsObject(btn) && A_TickCount >= nextReconnect {
        nextReconnect := A_TickCount + 60000
        Log("disconnected: clicking Reconnect")
        SetStatus("Disconnected - clicking Reconnect")
        ClickAt(btn.x + btn.w // 2, btn.y + btn.h // 2)
        StartRejoin("clicked Reconnect", 15000)     ; the menus come up once the game has loaded
    } else if cfg.autoRejoin && !IsObject(btn) && IsObject(leave) && A_TickCount >= nextReconnect {
        ; No Reconnect (the server shut down, say): Leave closes Roblox, and
        ; RelaunchStep opens the game again.
        nextReconnect := A_TickCount + 60000
        ClickLeave(leave)
    }
    return true
}

; The game's MEMORY REPOSITORY box (the items lost when you left, offered back:
; 1 MEMORY TOKEN / 100 ASCEND CREDIT / RESTORE R$, or NOT NOW) comes up after
; joining, and dims the whole screen under it: on 11/29 21:31 the hotbar couldn't
; be read through it. The user's pick: 100 ASCEND CREDIT. If two clicks on that
; don't close it (no daily uses left, say), NOT NOW. Robux: never.
; The tech tree opens on top of it: its words still read through the dimmed tree, but
; every click lands on the tree (12/02, on and off from 9:46 to 13:43). So the tree is
; closed first.
; lines: DisconnectShown's OCR of the middle of the window (screen px).
MemoryRepository(lines) {
    global treeHold, nextAttack
    static tries := 0, lastAt := 0       ; clicks on this box, and the last one
    if A_TickCount - lastAt > 120000     ; (a new box: count again)
        tries := 0
    if tries >= 6 {                      ; (not held up for good by a box that won't go: again in 2 minutes)
        NoteProblem("memory repository", "memory repository box: " tries " clicks didn't close it - leaving it for 2 minutes")
        return
    }
    if FindAscTab() {
        Log("memory repository box: the tech tree is open over it - closing the tree first")
        if !CloseTree() {
            NoteProblem("memory repository", "memory repository box: the tech tree over it wouldn't close")
            return
        }
        lines := MiddleLines("dark")
    }
    treeHold := A_TickCount + 6000
    b := MemoryButtons(lines)
    if !b.credit                         ; (a word one OCR mode drops, the other often has)
        b := MemoryButtons(Joined(lines, MiddleLines("light")))
    if b.credit && tries < 2
        t := b.credit, what := "100 ASCEND CREDIT"
    else if b.notNow
        t := b.notNow, what := "NOT NOW (" (b.credit ? "100 ASCEND CREDIT didn't close it" : "can't see 100 ASCEND CREDIT") ")"
    else {
        treeHold := 0
        if !b.box {
            Trace("memory repository box: gone by the time the tree was closed")
            return
        }
        NoteProblem("memory repository", "memory repository box: can't see 100 ASCEND CREDIT or NOT NOW to click")
        DebugShot("memory_repository")
        return
    }
    if tries
        DebugShot("memory_repository_" (tries + 1))    ; (still there after a click: what does it show?)
    lastAt := A_TickCount, tries++
    Log("memory repository box: clicking " what)
    SetStatus("Memory Repository box: clicking " what)
    ClickAt(MidX(t), MidY(t))
    nextAttack := Min(nextAttack, A_TickCount + 6000)    ; weapon out and swinging again once it's gone
    SetTimer(LookAgainSoon, -4000)       ; look again once it's had time to close (not sooner: a
}                                        ; second click on a box still fading out would spend twice)

; The box in OCR lines: {box: it's there, credit, notNow: its buttons' lines or ""}.
MemoryButtons(lines) {
    r := {box: false, credit: "", notNow: ""}
    for l in lines {
        if RegExMatch(l.text, "i)ASCEND\s*CRED")
            r.credit := r.credit || l
        else if RegExMatch(l.text, "i)^\W*NOT\s*NOW\W*$")
            r.notNow := r.notNow || l
        else if RegExMatch(l.text, "i)MEMORY\s*REPOSITORY")
            r.box := true
    }
    return r
}

; Two lists in one.
Joined(a, b) {
    r := a.Clone()
    r.Push(b*)
    return r
}

; The middle of the window, where Roblox's and the game's boxes come up.
MiddleLines(mode) => Client(&cx, &cy, &cw, &ch) ? Ocr(cx + cw * 0.25, cy + ch * 0.2, cw * 0.5, ch * 0.6, mode, 1) : []

LookAgainSoon() {
    global menuCheckNow := true
}

; The Disconnected box without a Reconnect button: Leave, then relaunch.
ClickLeave(l) {
    global rl
    Problem("disconnected with no Reconnect button (did the server shut down?): clicking " Trim(l.text) " - Roblox will be relaunched")
    SetStatus("Disconnected, no Reconnect - leaving, Roblox will be relaunched")
    rl.why := "the server shut down or dropped you (no Reconnect button)", rl.active := true
    ClickAt(l.x + l.w // 2, l.y + l.h // 2)
}

; ================================================================ relaunch
; Roblox gone (closed, crashed, frozen and closed, or left after the server
; shut down): with "Reconnect, relaunch and rejoin" on, the game is opened again
; from its link a minute later, and the menu walk (RejoinStep) takes it into a
; new room. RELAUNCH_TRIES tries, 5 minutes apart, then one every 10 minutes; a rejoin
; that gets back into the game starts the count over.

NewRelaunch() => ({gone: 0, home: 0, tries: 0, next: 0, launchedAt: 0, active: false, why: "", gaveUp: false, fromStart: false})

; (fromStart: F1 with Roblox closed - opened whatever the switch says.)
RelaunchStep() {
    global rl
    if !cfg.autoRejoin && !rl.fromStart
        return
    now := A_TickCount
    if !rl.gone {
        rl.gone := now
        Log("Roblox is gone" (rl.why != "" ? " (" rl.why ")" : "") " - relaunching it in a minute")
    }
    if rl.tries >= RELAUNCH_TRIES && !rl.gaveUp && now >= rl.next
        return RelaunchSlowDown("Roblox is gone")
    ; Roblox running with no window: still starting from the link run here (or
    ; stuck that way after 5 minutes). One this macro didn't open is the Roblox
    ; app waiting in the tray (its log may not even have a stage line yet): the
    ; link opens the game in it.
    if ProcessExist("RobloxPlayerBeta.exe") && rl.launchedAt {
        if now - rl.launchedAt > 300000
            CloseRoblox("it was running without a window for 5 minutes")
        else
            SetStatus("Roblox is starting...")
        return
    }
    wait := Max(rl.gone + 60000, rl.next) - now
    if wait > 0 {
        SetStatus(Format("Roblox isn't open - relaunching it in {} s", Ceil(wait / 1000)))
        return
    }
    rl.tries++, rl.next := now + (rl.gaveUp ? RETRY_SLOW : 300000), rl.launchedAt := now, rl.active := true
    what := (rl.fromStart ? "opening Unsungfield" : "relaunching Roblox") " (" TryText() ")"
    if rl.fromStart && rl.tries = 1
        Log(what)                        ; (asked for, not a problem)
    else
        Problem(what)
    SetStatus(StrUpper(SubStr(what, 1, 1)) SubStr(what, 2))
    try Run(GAME_LINK)
    catch as e
        Problem("relaunch: couldn't open the game's link: " e.Message)
}

; The Roblox window is there again: after a relaunch, walk the menus into a room.
RobloxBack() {
    global rl
    Log("Roblox is open again" (rl.launchedAt ? Format(" ({} after the relaunch)", FmtDuration((A_TickCount - rl.launchedAt) / 1000)) : ""))
    rl.gone := 0, rl.fromStart := false, rl.launchedAt := 0   ; (a window that goes again later = to the tray, not "starting")
    if rl.active && cfg.autoRejoin && !rj.on
        StartRejoin("Roblox was relaunched", 20000)     ; the game takes a while to load
}

; The quick tries are used up: say so once, then one try every 10 minutes (user, 12/02:
; an outage longer than that used to leave it idle for the rest of the night).
RelaunchSlowDown(what) {
    global rl
    rl.gaveUp := true, rl.next := A_TickCount + RETRY_SLOW
    SetStatus(what " - " RELAUNCH_TRIES " tries didn't get into the game, trying every 10 minutes now")
    Problem("relaunch: " RELAUNCH_TRIES " tries didn't get into the game - trying every 10 minutes from now on")
    SetAlert("relaunch", true, "Couldn't relaunch Roblox"
        , "Tried " RELAUNCH_TRIES " times and the game never got going again. I keep trying every 10 minutes.")
}
TryText() => rl.gaveUp ? "try " rl.tries ", one every 10 min" : "try " rl.tries " of " RELAUNCH_TRIES

; On the Roblox app's Home page (or in another game): opens Unsungfield from its
; link (with "Reconnect, relaunch and rejoin" on), and again 90 s later if it
; didn't take, RELAUNCH_TRIES times, then every 10 minutes. Waits while you're using the PC.
AwayStep(lg) {
    global rl, rj
    if rj.on
        rj.on := false, Log("rejoin: Roblox left the game - stopped walking the menus")
    CheckAlerts()
    if lg.where = "game" {
        SetStatus("Roblox is in another game (place " lg.place ") - waiting for Unsungfield")
        return
    }
    if !cfg.autoRejoin {
        SetStatus("On the Roblox home page - join Unsungfield, or turn on 'Reconnect, relaunch and rejoin'")
        return
    }
    now := A_TickCount
    if !rl.home {
        rl.home := now
        Log("Roblox is on its home page, not in the game - opening Unsungfield")
    }
    if UserActive() {
        SetStatus("On the Roblox home page - opening Unsungfield once you stop using the mouse / keyboard")
        return
    }
    if rl.tries >= RELAUNCH_TRIES && !rl.gaveUp && now >= rl.next
        return RelaunchSlowDown("Still on the Roblox home page")
    if now < rl.next {
        SetStatus(Format("On the Roblox home page - opening Unsungfield again in {} s", Ceil((rl.next - now) / 1000)))
        return
    }
    rl.tries++, rl.next := now + (rl.gaveUp ? RETRY_SLOW : 90000), rl.launchedAt := now, rl.active := true
    Problem("opening Unsungfield from the Roblox home page (" TryText() ")")
    SetStatus("On the Roblox home page - opening Unsungfield (" TryText() ")")
    try Run(GAME_LINK)
    catch as e
        Problem("couldn't open the game's link: " e.Message)
}

; In the game again after AwayStep opened it: walk the menus into a room.
BackFromHome() {
    global rl
    Log("in the game again" (rl.launchedAt ? Format(" ({} after opening it)", FmtDuration((A_TickCount - rl.launchedAt) / 1000)) : ""))
    rl.home := 0, rl.launchedAt := 0     ; (a window that goes later = to the tray, not "starting")
    if cfg.autoRejoin && !rj.on
        StartRejoin("joined from the Roblox home page", 20000)
}

; Back in the game after a relaunch (or any rejoin): the tries start over.
RelaunchDone() {
    global rl
    if rl.gaveUp
        SetAlert("relaunch", false)
    rl := NewRelaunch()
}

; Closes Roblox (frozen, stuck, or a Reconnect that keeps failing), so that
; RelaunchStep opens it again a minute later.
CloseRoblox(why) {
    global rl
    Problem("closing Roblox: " why)
    SetStatus("Closing Roblox: " why)
    rl.why := why, rl.active := true
    loop 5 {
        if !ProcessExist("RobloxPlayerBeta.exe")
            break
        ProcessClose("RobloxPlayerBeta.exe")
        Sleep 500
    }
    rl.gone := A_TickCount               ; the minute's wait starts now
}

; Windows' own "Not Responding" test on the Roblox window: 1 while it's hung
; (for under 2 minutes), 2 once it has been hung for 2 minutes straight, else 0.
RobloxFrozen() {
    static since := 0
    if !(hwnd := WinExist(ROBLOX)) || !DllCall("IsHungAppWindow", "ptr", hwnd) {
        since := 0
        return 0
    }
    if !since {
        since := A_TickCount
        Log("Roblox isn't responding")
    }
    if A_TickCount - since < 120000 {
        SetStatus("Roblox isn't responding (" (A_TickCount - since) // 1000 " s) - closing it at 2 min")
        return 1
    }
    since := 0
    return 2
}

; True when Windows' advanced colour is on for a display: HDR, or Auto Color
; Management on an SDR signal. Plain captures (AutoHotkey's PixelGetColor) can
; then come out off, so the screen is read through the helper's DXGI capture,
; which gives the colours as they look (checked under both: 11/28 HDR, 11/29 15:26
; ACM on the new monitor, slot PLAY green 2F9E4F as on SDR).
HdrOn() => AdvColorFlags() & 2

; Real Windows HDR: advanced colour on without "wide colour enforced" (that bit is
; Auto Color Management on an SDR signal: the new monitor of 11/29 reports 0x7 with
; HDR only in the monitor's own menu). Auto HDR only brightens games under this.
HdrReal() => (f := AdvColorFlags()) & 2 && !(f & 4)

; DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO flags of the first display with advanced
; colour on (1 supported, 2 enabled, 4 wide colour enforced, 8 force-disabled), else 0.
AdvColorFlags() {
    np := 0, nm := 0
    if DllCall("GetDisplayConfigBufferSizes", "uint", 2, "uint*", &np, "uint*", &nm)    ; (QDC_ONLY_ACTIVE_PATHS)
        return 0
    paths := Buffer(np * 72, 0), modes := Buffer(nm * 64, 0)
    if DllCall("QueryDisplayConfig", "uint", 2, "uint*", &np, "ptr", paths, "uint*", &nm, "ptr", modes, "ptr", 0)
        return 0
    loop np {
        o := (A_Index - 1) * 72          ; DISPLAYCONFIG_PATH_INFO; its target info starts at +20
        info := Buffer(32, 0)            ; DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO
        NumPut("uint", 9, "uint", 32, info, 0)
        NumPut("int64", NumGet(paths, o + 20, "int64"), "uint", NumGet(paths, o + 28, "uint"), info, 8)
        if !DllCall("DisplayConfigGetDeviceInfo", "ptr", info) && ((f := NumGet(info, 20, "uint")) & 2)
            return f
    }
    return 0
}

; HDR on and Windows' Auto HDR on for games: the game's colours come out boosted
; in captures (washed out, pale). The detectors allow for that; the Discord
; screenshots get darkened back. (Looked up at most once a minute.)
HdrBoosted() {
    static at := 0, last := false
    if at && A_TickCount - at < 60000
        return last
    at := A_TickCount
    auto := ""
    try auto := RegRead("HKCU\Software\Microsoft\DirectX\UserGpuPreferences", "DirectXUserGlobalSettings")
    last := HdrReal() && InStr(auto, "AutoHDREnable=1") > 0
    return last
}

; ---------------------------------------------------------------- where Roblox is
; The Roblox app (Home and its other pages) and the games run in one process and
; one window, so the window alone doesn't say whether you're in the game.
; Roblox's own log does: "setStage: (stage:LuaApp)" = the app's pages,
; "(stage:UGCGame)" then "! Joining game '...' place N" = in game N. The log is
; the one the crash handler names for that process, read only where it has grown.

NewRobloxLog() => ({pid: 0, path: "", lookedAt: 0, pos: 0, where: "", place: "", readAt: 0})

; rlog, brought up to date: .where = "app", "game" (.place: which one, "" while
; joining) or "" (can't tell - taken as the game, as before).
RobloxWhere() {
    global rlog
    pid := (hwnd := WinExist(ROBLOX)) ? WinGetPID(hwnd) : ProcessExist("RobloxPlayerBeta.exe")
    if !pid {
        rlog := NewRobloxLog()
        return rlog
    }
    if pid != rlog.pid
        rlog := NewRobloxLog(), rlog.pid := pid
    now := A_TickCount
    if rlog.path = "" && (!rlog.lookedAt || now - rlog.lookedAt >= 10000) {
        rlog.lookedAt := now
        if (rlog.path := RobloxLogPath(pid)) != ""
            Trace("roblox log (pid " pid "): " rlog.path)
    }
    if rlog.path != "" && now - rlog.readAt >= 1500 {
        rlog.readAt := now
        was := rlog.where "|" rlog.place
        try ReadRobloxLog(rlog)
        catch as e
            Trace("roblox log: couldn't read it: " e.Message)
        if rlog.where "|" rlog.place != was
            Trace("roblox log: " (rlog.where = "app" ? "on the app's pages (Home)" : rlog.where = "game" ? "in a game, place " (rlog.place != "" ? rlog.place : "(joining)") : "?"))
    }
    return rlog
}

; The log file of Roblox process pid: the one its crash handler was started for
; (its command line has --annotation=PID=<pid> and --attachment=<name>=<path>),
; else the newest Player log.
RobloxLogPath(pid) {
    try for p in ComObjGet("winmgmts:").ExecQuery("SELECT CommandLine FROM Win32_Process WHERE Name = 'RobloxCrashHandler.exe'") {
        cl := p.CommandLine
        if RegExMatch(cl, "--annotation=PID=" pid "\b") && RegExMatch(cl, '--attachment=[^="]*=([^"]+?\.log)', &m) && FileExist(m[1])
            return m[1]
    }
    best := "", bestAt := ""
    loop files ROBLOX_LOGS "\*_Player_*_last.log" {
        if InStr(A_LoopFileName, "CrashHandler") || A_LoopFileSize < 4096     ; (the link's starter writes ~1 KB and quits)
            || !RegExMatch(A_LoopFileName, "_(\d{8}T\d{6}Z)_Player_", &t)
            continue
        if t[1] > bestAt
            best := A_LoopFilePath, bestAt := t[1]
    }
    return best
}

; Reads what's new in the log into st. The first time, from the end backwards
; (4 MB at a time) until a stage / join line turns up.
ReadRobloxLog(st) {
    f := FileOpen(st.path, "r")
    if !f
        return
    len := f.Length
    if len < st.pos
        st.pos := 0
    if !st.pos {
        hi := len
        loop {
            lo := Max(0, hi - 0x400000)
            c := LogChunk(f, lo, hi - lo)
            if hi = len
                st.pos := lo + c[2]      ; (a half-written last line: read next time)
            if RobloxLogScan(st, c[1]) || !lo
                break
            hi := lo + 4096              ; (overlapping, for a line cut in two)
        }
    } else if len > st.pos {
        c := LogChunk(f, st.pos, len - st.pos)     ; (whole lines only: the rest next time)
        RobloxLogScan(st, c[1])
        st.pos += c[2]
    }
    f.Close()
}

; n bytes of f from `from`, up to the last line end: [text, bytes used].
LogChunk(f, from, n) {
    buf := Buffer(Max(n, 1)), f.Pos := from
    n := f.RawRead(buf, n)
    used := n
    while used && NumGet(buf, used - 1, "UChar") != 10
        used--
    return [used ? StrGet(buf, used, "UTF-8") : "", used]
}

; Applies the stage / join lines in text to st, in order. True if there were any.
RobloxLogScan(st, text) {
    found := false, p := 1
    while p := RegExMatch(text, "setStage: \(stage:(\w+)\)|leaveUGCGameInternal|! Joining game '[^']*' place (\d+)", &m, p) {
        found := true
        if m[2] != ""
            st.where := "game", st.place := m[2]
        else if m[1] = "UGCGame"
            st.where := "game", st.place := ""
        else
            st.where := "app", st.place := ""
        p += m.Len
    }
    return found
}

; ================================================================ rejoin
; After a reconnect the game starts on its title screen, not in play. The walk
; (your way of doing it, by hand):
;   "This server is far ahead" -> STAY HERE
;   title -> PLAY -> save slots -> PLAY under SLOT 1 -> deploy screen -> < BACK
;     (loads the save, so the new room can start past day 1)
;   title -> SERVERS -> NEW GAME -> DAWN OF THE ARMAGEDDON -> CONTINUE
;   lobby -> CODE ONLY, start day up to 15 with '>', START GAME  (moves to a new server)
;   title (PRIVATE ROOM) -> PLAY -> PLAY under SLOT 1 -> DEPLOY
; Each step reads the whole screen (OCR, both modes) and picks the click from
; what's showing, so a slow load or a click that didn't register just means the
; same step again. MenuPlan decides, RejoinStep clicks.

NewRejoin() => ({on: false, why: "", start: 0, next: 0, seen: 0, phase: "", phaseMiss: 0, loaded: false
    , deployed: false, gone: 0            ; gone: looks in a row with no menu on screen after DEPLOY
    , dayClicks: 0, dayMiss: 0, blind: 0, dayDone: false, last: "", same: 0, target: cfg.rejoinDay, dcSince: 0
    , codeOk: false, newRoom: false       ; newRoom: leave the room we're in (low-day restart), even a private one
    , ranAt: 0                            ; when RejoinStep last ran (WalkClock)
    , unsteady: 0, unsteadyKey: ""        ; (looks at a screen still moving, and at what: RejoinStep)
    , spotDone: false, spotNote: "", spotMiss: 0, spotClicks: 0})   ; picking the deploy spot (cfg.deploySpot)

; A lobby tab's button is the picked one: blue (3C4DA2) on both sides of its
; text, where the others are white.
TabPicked(t, px := "") {
    s := ""
    for x in [t.x1, t.x2] {
        c := Integer(px ? px(x, t.y) : Pixels(x, t.y)[1]), r := c >> 16 & 0xFF, b := c & 0xFF
        s .= Format(" {:06X}", c)
        if !(b - r >= 60 && r < 140)
            return (Trace("tab colours at y " t.y ":" s " - not picked"), false)
    }
    Trace("tab colours at y " t.y ":" s " - picked")
    return true
}

; The colour (0xRRGGBB) at x,y of a picture file, for /menutest.
FilePixel(file, x, y) {
    hbm := LoadPicture(file)
    hdc := DllCall("CreateCompatibleDC", "ptr", 0, "ptr")
    old := DllCall("SelectObject", "ptr", hdc, "ptr", hbm, "ptr")
    c := DllCall("GetPixel", "ptr", hdc, "int", x, "int", y, "uint")        ; (0xBBGGRR)
    DllCall("SelectObject", "ptr", hdc, "ptr", old), DllCall("DeleteDC", "ptr", hdc), DllCall("DeleteObject", "ptr", hbm)
    return (c & 0xFF) << 16 | c & 0xFF00 | c >> 16 & 0xFF
}

; The game's own mouse lock (toggled with Ctrl, like Roblox's shift-lock) holds
; the cursor in the middle of the window: no click reaches a button and the
; auto attack's drag goes nowhere. The test: put the cursor off-centre and see
; whether the game pulls it back.
MouseLocked() {
    if !Client(&wx, &wy, &ww, &wh)
        return false
    mx := wx + ww // 2, my := wy + wh // 2
    MouseMove mx + 200, my + 150, 0
    Nudge()
    Sleep 150
    MouseGetPos(&x, &y)
    locked := Abs(x - mx) <= 3 && Abs(y - my) <= 3
    Trace(Format("mouse lock check: put the cursor at {},{}, it's at {},{} -> {}", mx + 200, my + 150, x, y, locked ? "LOCKED" : "free"))
    return locked
}

; Ctrl only when the lock is really on: it's a toggle, so pressing it on a free
; mouse would lock it.
EnsureMouseFree(why, presses := 2) {
    if !MouseLocked()
        return true
    loop presses {
        Log("the mouse is locked in the middle of the screen (" why "): pressing Ctrl to free it")
        SetStatus("Mouse locked - pressing Ctrl to free it")
        PressKey("Ctrl")
        Sleep 300
        if !MouseLocked() {
            Log("  the mouse is free again")
            return true
        }
    }
    Problem("  pressed Ctrl " (presses = 1 ? "once" : "twice") " but the mouse is still locked")
    DebugShot("mouse_locked")
    return false
}

; The cursor sits in the middle of the window though it was just sent to x,y: the
; game's mouse lock pulled it back, and the click (or drag) never got there.
CursorStuck(x, y) {
    MouseGetPos(&mx, &my)
    return Client(&cx, &cy, &cw, &ch) && PulledToMiddle(mx, my, x, y, cx + cw // 2, cy + ch // 2)
}
PulledToMiddle(mx, my, x, y, midX, midY) => Abs(mx - midX) <= 3 && Abs(my - midY) <= 3 && (Abs(x - mx) > 50 || Abs(y - my) > 50)

; The lock can come on in the middle of playing (12/02 13:43-14:43, nothing pressed:
; 2210 clicks on the Ascension node and 6 attack drags all ended in the middle of the
; screen). Called when CursorStuck says so: "free" = it isn't locked after all, "freed",
; or "locked" = still on. Ctrl is a toggle, so: only when the check confirms the lock,
; once, and not again for 30 s. The tree is closed first (Ctrl is known to work there).
FreeMouse(why) {
    static last := 0
    if !MouseLocked()
        return "free"
    if last && A_TickCount - last < 30000 {
        SetStatus("The game's mouse lock is on - trying to free it again in a moment")
        return "locked"
    }
    last := A_TickCount
    CloseTree()
    return EnsureMouseFree(why, 1) ? "freed" : "locked"
}

; The start day to aim for: the setting, or the listed day just under it (65 at most:
; the lobby has no later one, user 11/30).
DayStep(want) {
    best := START_DAYS[1]
    for d in START_DAYS
        if d <= want
            best := d
    return best
}

; Why a start day read off the lobby's "DAY 15" box can't be right ("" = fine).
; The box is in a monospaced pixel font (Press Start 2P: 8 font px per letter,
; letters 7 font px tall), so the OCR box's width says how many characters there
; are: a dropped or doubled digit shows (idea from the Unsungrinder macro, which
; checks the menu's day the same way). OCR's 5/8/S mix-ups keep the length, so
; the day must also be one of the lobby's steps (65 is the last).
StartDayDoubt(l, v) {
    ; ("DAY " is 4 characters on screen even when OCR drops the space)
    ; (letters OCR makes of the pixel-font digits aren't the word: "so" is 50, 2
    ; characters - on 11/30 it was taken for "DAY" + 2 and the 50 never trusted)
    want := StrLen(v) + (RegExMatch(l.text, "i)^\W*([a-z]{2,})", &w) && FixDigits(w[1]) = "" ? 4 : 0)
    if l.h >= 6 {
        u := l.h / 7
        chars := Round((l.w + u) / (8 * u))
        if chars != want
            return Format("{} px wide = {} characters, '{}' has {}", l.w, chars, l.text, want)
    }
    return IndexOf(START_DAYS, Integer(v)) ? "" : "not one of the lobby's start days"
}

; From one start day to another the short way round: the arrows wrap both ways
; (65 '>' = 1, 1 '<' = 65: user, 11/30), so day 1 -> 65 is a single '<'.
; {n: clicks, up: true = '>'}; both days must be on the list.
DayPath(from, to) {
    k := START_DAYS.Length, i := IndexOf(START_DAYS, Integer(from)), j := IndexOf(START_DAYS, Integer(to))
    right := Mod(j - i + k, k), left := Mod(i - j + k, k)
    return right <= left ? {n: right, up: true} : {n: left, up: false}
}

StartRejoin(why, wait) {
    global rj, lockCheckNow
    rj := NewRejoin()
    lockCheckNow := true
    rj.on := true, rj.why := why
    cs.open := 0, cs.at := "", cs.checked := false, cs.visit := true, cs.visitAt := A_TickCount   ; (title cases: that window is gone)
    rj.start := rj.seen := A_TickCount
    rj.next := A_TickCount + wait
    Log("rejoin: " why " - going through the game's menus into a new Dawn room (day " cfg.rejoinDay ")")
    SetStatus("Rejoining: " why)
}

EndRejoin(ok, msg) {
    global rj, nextAttack, nextWeaponCheck, activeSince, popupBtn, ascTab, nextRead, equipPending, lockCheckNow
    global phase, phaseNote, phaseDetail, phaseSince, nextPhase, phaseDay, lowReads, menuCheckNow, coverSince, treeHold
    rj.on := false
    coverSince := 0, treeHold := 0
    lockCheckNow := true                 ; the attack's drag needs a free mouse too
    ; (another room: its day and phase are read afresh, nothing carried over from the last
    ; one - the old room's "day 1" reads too, which would count towards another restart)
    phase := "", phaseNote := "", phaseDetail := "", phaseSince := 0, nextPhase := 0, phaseDay := "", lowReads := 0
    if ok
        Log("rejoin: " msg)
    else
        Problem("rejoin: " msg)
    if !ok {
        DebugShot("rejoin_gave_up")
        SetStatus("Rejoin: " msg)
        ReportRejoin(false, msg)
        return
    }
    newRoomAsk.on := false               ; (a New room still being waited for: this is one)
    SetStatus("Rejoined - back to playing")
    ReportRejoin(true, msg)
    RelaunchDone()
    ; Back in play: look at everything again from scratch.
    activeSince := A_TickCount           ; the stuck alert's clock starts over
    menuCheckNow := true                 ; the Memory Repository box comes up now: look before the tech tree opens over it
    popupBtn := "", ascTab := "", nextRead := 0
    nextAttack := 0, nextWeaponCheck := 0    ; weapon out and swinging first, before upgrades / ascending
    equipPending := cfg.equipOnStart
}

; How the walk went, on Discord (with the "Disconnected" alerts on): how long it
; took, or where it gave up (pinged, with "Ping me in alerts").
ReportRejoin(ok, msg) {
    global liveStale
    if !cfg.alertDc || !CanPost() || !running
        return
    took := FmtDuration((A_TickCount - rj.start) / 1000)
    text := ok ? "Back in the game after " took " in the menus (" rj.why ")."
        : "Stopped going through the menus after " took ": " msg ". It tries again the next time it sees the menus"
        . " while rebirths have stopped, but you may need to step in."
    if SendReport("rejoin", {title: ok ? "Rejoined" : "Rejoin gave up", text: text, failed: !ok})
        liveStale := true
}

; The walk's clocks (10 minutes in the menus = close Roblox, 3 with no menu, 5 of a
; failing Reconnect) only count time it was walking: a pause, another window in front
; or you using the PC move them along, or it would close Roblox the moment you're done.
WalkClock(r, now) {
    if r.ranAt && (gap := now - r.ranAt) > 15000 {
        r.start += gap, r.seen += gap
        if r.dcSince
            r.dcSince += gap
        Trace("rejoin: the walk stood still for " gap // 1000 " s - that doesn't count")
    }
    r.ranAt := now
}

; One step of the walk: read the screen, click what MenuPlan says.
RejoinStep() {
    global nextReconnect, ascTab
    now := A_TickCount
    WalkClock(rj, now)
    if now < rj.next
        return
    if now - rj.start > 600000 {
        if !cfg.autoRejoin
            return EndRejoin(false, "gave up after 10 minutes in the menus - over to you")
        EndRejoin(false, "gave up after 10 minutes in the menus - relaunching Roblox")
        return CloseRoblox("10 minutes in the menus without getting back into the game")
    }
    sc := TraceScope("RejoinStep", Format("phase '{}' loaded {} deployed {}", rj.phase, rj.loaded, rj.deployed))
    CloseChat("rejoining: it covers the server box")
    ParkCursor()                         ; (so it can't hide a word: "< B CK" on 11/29)
    lines := MenuLines()
    ; Roblox's "Gameplay has been paused" (still loading): clicks go nowhere until it's gone.
    for l in lines
        if RegExMatch(l.text, "i)been\s*\W?[pdb]a[uv]s|gameplay.{0,12}pause") {
            SetStatus("Rejoining: the game is still loading")
            rj.next := now + 800
            return sc.Ret("gameplay paused (loading): '" l.text "'")
        }
    ; The tech tree open over the menus (its SKILLS / TECH tabs along the bottom): the
    ; menus' buttons can't be clicked through it - close it first. (11/30 16:15: a status
    ; update had opened it over the lobby, and the walk clicked '>' and START GAME into
    ; the tree for a minute, round and round.)
    if Client(&cx, &cy, &cw, &ch) && MLine(lines, "i)^\W*SKILLS\W*$", (l) => l.y > cy + ch * 0.85)
        && MLine(lines, "i)^\W*TECH\W*$", (l) => l.y > cy + ch * 0.85) {
        ascTab := ""
        Log("rejoin: the tech tree is open over the menus - closing it")
        PressKey(cfg.key)
        rj.next := now + 800
        return sc.Ret("closed the tech tree")
    }
    snap := rj.Clone()                   ; (MenuPlan counts its clicks in rj: undone if this one waits)
    p := MenuPlan(lines, rj, (x, y, w, h) => Trim(Helper("big", x, y, w, h), " `r`n"), (x, y, w, h) => Ocr(x, y, w, h, "light", 2))
    if p.kind = "" {
        ; (two looks in a row: one misread of the deploy screen isn't being in the game)
        if rj.deployed && ++rj.gone >= 2
            return (EndRejoin(true, "deployed - back in the game"), sc.Ret("done"))
        if rj.deployed {
            rj.next := now + 1000
            return sc.Ret("no menu after DEPLOY - one more look to be sure")
        }
        if now - rj.seen > 180000
            return (EndRejoin(false, "no game menu seen for 3 minutes - carrying on as if in the game"), sc.Ret("no menus"))
        SetStatus("Rejoining: waiting for the game's menus (" (now - rj.seen) // 1000 " s)")
        rj.next := now + 2000
        return sc.Ret("not a menu screen")
    }
    rj.seen := now, rj.gone := 0
    MenuSample(p.kind)
    key := p.kind "|" p.what
    rj.same := key = rj.last ? rj.same + 1 : 0, rj.last := key
    if rj.same = 6 {
        Log("rejoin: the " p.kind " screen isn't moving on (" p.what ")")
        DebugShot("rejoin_" StrReplace(p.kind, " ", "_"))
    }
    slow := rj.same >= 6 ? 3000 : 0      ; stuck on one screen: slow down
    if p.x = "" {
        SetStatus("Rejoining - " p.kind ": " p.what)
        rj.next := now + p.wait + slow
        return sc.Ret("wait: " p.what)
    }
    ; A spot worked out from the text around it (not read off the button): only
    ; click it when it's the green button it should be (there or 40 px either
    ; side: the button's white text may be right under it).
    if p.green && (gc := Pixels(p.x, p.y, p.x - 40, p.y, p.x + 40, p.y))
        && ButtonKind(gc[1]) != "green" && ButtonKind(gc[2]) != "green" && ButtonKind(gc[3]) != "green" {
        Trace(Format("rejoin: {} at {},{} isn't green ({} / {} / {}) - not clicking", p.what, p.x, p.y
            , PxAt(p.x - 40, p.y), PxAt(p.x, p.y), PxAt(p.x + 40, p.y)))
        SetStatus("Rejoining - " p.kind ": waiting for " p.what)
        rj.deployed := snap.deployed         ; (DEPLOY wasn't clicked after all)
        rj.next := now + 1500 + slow
        return sc.Ret("not green")
    }
    if p.HasOwnProp("ifPicked") && TabPicked(p.ifPicked) {
        rj.codeOk := true
        Log("rejoin: lobby - " p.what " is already picked")
        rj.next := now + 200
        return sc.Ret(p.what " already picked")
    }
    ; Only click a screen that holds still: one still sliding or zooming in takes
    ; the click nowhere (11/29 15:26: BACK clicked while the deploy screen came in).
    ; If it never holds still (something moving behind the button), click on the
    ; third look anyway.
    if !Steady(p.x, p.y) {
        n := (rj.unsteadyKey = key ? rj.unsteady : 0) + 1     ; (both in NewRejoin: 11/29 19:05 one was missing, an error x4)
        if n < 3 {
            for k, v in snap.OwnProps()      ; as if this read hadn't happened
                rj.%k% := v
            rj.unsteady := n, rj.unsteadyKey := key, rj.last := key, rj.seen := now
            SetStatus("Rejoining - " p.kind ": waiting for the screen to hold still")
            rj.next := A_TickCount + 300
            return sc.Ret("screen still moving around " p.what " - not clicking yet")
        }
        Trace("rejoin: the screen around " p.what " keeps changing - clicking anyway")
    }
    rj.unsteady := 0
    if p.kind = "disconnected" {
        rj.dcSince := rj.dcSince ? rj.dcSince : now
        if now - rj.dcSince > 300000 {
            EndRejoin(false, "Reconnect hasn't worked for 5 minutes - relaunching Roblox")
            CloseRoblox("Reconnect hasn't worked for 5 minutes")
            return sc.Ret("closing Roblox to relaunch it")
        }
        if now < nextReconnect {
            rj.next := now + 2000
            return sc.Ret("Reconnect clicked less than a minute ago")
        }
        nextReconnect := now + 60000
    }
    if p.kind = "shut down" {             ; Leave: Roblox closes, RelaunchStep opens it again
        if now < nextReconnect {
            rj.next := now + 2000
            return sc.Ret("Leave clicked less than a minute ago")
        }
        nextReconnect := now + 60000
        EndRejoin(false, "the server is gone (no Reconnect button) - leaving and relaunching Roblox")
        ClickLeave({text: "Leave", x: p.x, y: p.y, w: 0, h: 0})
        return sc.Ret("left: Roblox will be relaunched")
    }
    Log("rejoin: " p.kind " -> " p.what)
    SetStatus("Rejoining - " p.kind ": " p.what)
    ClickAt(p.x, p.y)
    ; The cursor pulled back to the centre after the click = the game's mouse
    ; lock is on and the click went nowhere: free it, then the same step again.
    Sleep 150
    if CursorStuck(p.x, p.y) {
        Trace(Format("rejoin: the cursor snapped back to the centre after clicking {},{} - the mouse is locked", p.x, p.y))
        EnsureMouseFree("clicking " p.what)
        rj.next := A_TickCount + 300
        return sc.Ret("clicked " p.what " but the mouse was locked")
    }
    rj.next := A_TickCount + Max(p.wait, cfg.delay) + slow
    return sc.Ret("clicked " p.what " at " p.x "," p.y)
}

; The whole Roblox window read with OCR (light and dark text). Each line gets
; .chat = in Roblox's chat corner (only the title's server box is read there).
MenuLines(modes*) {
    if !Client(&cx, &cy, &cw, &ch)
        return []
    lines := []
    for m in (modes.Length ? modes : ["light", "dark"])
        for l in Ocr(cx, cy, cw, ch, m, 1) {
            l.chat := InChat(MidX(l), MidY(l))
            lines.Push(l)
        }
    return lines
}

MidX(l) => l.x + l.w // 2
MidY(l) => l.y + l.h // 2

; Roblox's chat (top left) covers the game's MAIN MENU / server box corner, its
; lines get read as screen text, and MAIN MENU doesn't work while it's open (user,
; 11/28). Its icon in Roblox's top bar (the speech bubble right of the menu button)
; is filled white while the chat is open and an outline (often with an unread
; count) while it's closed; clicking it toggles the chat. Measured on the 11/29
; debug shots at 1440p: open = FFFFFF / F7F7F8 at the four points in the bubble,
; closed = 161517 inside it; the top bar between the icons is dark either way.
ChatOpen() {
    if !Client(&cx, &cy, &cw, &ch)
        return false
    return ChatOpenFrom(Pixels(cx + 163, cy + 35, cx + 183, cy + 35, cx + 165, cy + 48, cx + 173, cy + 52, cx + 140, cy + 42))
}

; c: the four bubble points, then the top bar beside it.
ChatOpenFrom(c) {
    if c.Length < 5 || Max(c[5] >> 16 & 0xFF, c[5] >> 8 & 0xFF, c[5] & 0xFF) > 0x60
        return false                     ; (no dark top bar there: no telling)
    loop 4 {
        r := c[A_Index] >> 16 & 0xFF
        if r < 0xD0 || Min(r, c[A_Index] >> 8 & 0xFF, c[A_Index] & 0xFF) < 0x90   ; (white, or white under the red tint)
            return false
    }
    return true
}

; Sure the chat is closed: the top bar dark, and the bubble dark where an open
; chat's is white (points 1, 3 and 4: point 2 can be the blue unread badge).
; ChatOpen() false only means "not seen open" (no top bar: no telling).
ChatClosedFrom(c) {
    if c.Length < 5
        return false
    for i in [5, 1, 3, 4]
        if Max(c[i] >> 16 & 0xFF, c[i] >> 8 & 0xFF, c[i] & 0xFF) > (i = 5 ? 0x60 : 0x80)
            return false
    return true
}

; (kept for 2 s: a tree scan asks about every skill it finds)
ChatClosed() {
    static at := 0, last := false
    if A_TickCount - at < 2000
        return last
    at := A_TickCount
    last := Client(&cx, &cy, &cw, &ch)
        && ChatClosedFrom(Pixels(cx + 163, cy + 35, cx + 183, cy + 35, cx + 165, cy + 48, cx + 173, cy + 52, cx + 140, cy + 42))
    return last
}

; In the chat corner while the chat may be open there (so nothing seen there is the game's).
ChatCovers(x, y) => InChat(x, y) && !ChatClosed()

; Closes Roblox's chat if it's open. True when it's closed (or was already).
; One click per 20 s at most, so a misread can't keep toggling it.
CloseChat(why) {
    static lastTry := 0
    if !ChatOpen()
        return true
    if A_TickCount - lastTry < 20000
        return false
    lastTry := A_TickCount
    if !Client(&cx, &cy, &cw, &ch)
        return false
    Log("chat: Roblox's chat is open - closing it (" why ")")
    ClickAt(cx + 173, cy + 42)
    Sleep 300
    if !ChatOpen()
        return true
    NoteProblem("chat", "chat: clicked the chat icon but the chat still looks open")
    DebugShot("chat_open")
    return false
}

; Puts the cursor at the window's right edge, off the menus' buttons and text, so
; it can't hide a word from the OCR (11/29 15:26: "< B CK" with it on BACK, and the
; walk stuck) or keep a button in its hover colour. Menus only: in the game a move
; can turn the camera.
ParkCursor() {
    if !Client(&cx, &cy, &cw, &ch)
        return
    px := cx + cw - 15, py := cy + ch // 2
    MouseGetPos(&mx, &my)
    if Abs(mx - px) <= 2 && Abs(my - py) <= 2
        return
    MouseMove px, py, 0
    Nudge()
}

; Whether the area around a button holds still for a moment (two pixel checksums
; 200 ms apart): a screen still sliding, zooming or fading in changes it.
Steady(x, y, w := 160, h := 36) {
    r := [Round(x - w / 2), Round(y - h / 2), w, h]
    a := Trim(Helper("sum", r*), " `r`n")
    Sleep 200
    b := Trim(Helper("sum", r*), " `r`n")
    if a != b
        Trace(Format("steady {},{}: {} -> {} - still changing", x, y, a, b))
    return a != "" && a = b
}

; The first line outside the chat corner whose text matches re (and ok(line), if given).
MLine(lines, re, ok := "") {
    for l in lines
        if !l.chat && RegExMatch(l.text, re) && (!ok || ok(l))
            return l
    return ""
}

; What to do: click x,y ("" = just wait), and how long to give the game afterwards.
; green = a spot worked out from the text around it: only clicked if it's green.
Act(kind, x, y, what, wait := 1000, green := false) {
    return {kind: kind, x: x = "" ? "" : Round(x), y: y = "" ? "" : Round(y), what: what, wait: wait, green: green}
}

; Which menu screen the OCR lines show, and what to click on it. Updates st
; (phase, save loaded, start day clicks...). kind "" = not one of the menus.
; Positions worked out from other text use ratios measured on the game at
; 2560x1440, scaled by the distance between two labels on the same screen.
; readSpot(x, y, w, h): the deploy screen's big spot number there ("" = don't pick a
; spot: the callers that only want to know which screen it is). readText(x, y, w, h):
; OCR lines there read at 2x (the start day box, whose "25" the full-screen read drops).
MenuPlan(lines, st, readSpot := "", readText := "") {
    F(re, ok := "") => MLine(lines, re, ok)

    ; Roblox's own box (lost connection / kicked)
    if (r := F("i)^\W*Reconnect\W*$")) && F("i)Disconnected|Error\s*Code|lost connection|kicked|shut\s*down")
        return Act("disconnected", MidX(r), MidY(r), "Reconnect", 15000)
    ; ...and the same box with no Reconnect button (the server shut down): Leave
    if (b := F("i)^\W*(Leave|OK)\W*$")) && F("i)Disconnected|Error\s*Code|lost connection|kicked|shut\s*down")
        return Act("shut down", MidX(b), MidY(b), "Leave (no Reconnect button)", 5000)

    ; "This server is far ahead" (joined a server far past day 1)
    if F("i)server\s*is\s*far\s*ahead") || F("i)^MOVE\s*TO\s*A\s*FRESH") {
        if (b := F("i)STAY\s*HERE"))
            return Act("far ahead", MidX(b), MidY(b), "STAY HERE")
        return Act("far ahead", "", "", "STAY HERE not read yet")
    }

    ; CHOOSE DIFFICULTY: the text under the cards describes the picked one
    if F("i)CHOOSE\s*DIFFICULTY") {
        if F("i)Money\s*x\s*2|Armageddon\s*can") {
            if (b := F("i)^CONTINUE$"))
                return Act("difficulty", MidX(b), MidY(b), "CONTINUE")
            return Act("difficulty", "", "", "Dawn is picked, CONTINUE not read yet")
        }
        card := ""                       ; the card's label (higher up than the text under the cards)
        for l in lines
            if !l.chat && RegExMatch(l.text, "i)^DAWN\s*OF") && (!card || l.y < card.y)
                card := l
        if card
            return Act("difficulty", MidX(card), MidY(card), "DAWN OF THE ARMAGEDDON")
        if (h := F("i)^HARD$")) && (n := F("i)^NORMAL$"))
            return Act("difficulty", 2 * MidX(h) - MidX(n), MidY(h), "the card right of HARD")
        return Act("difficulty", "", "", "can't see the Dawn card")
    }

    ; YOUR LOBBY: CODE ONLY, Dawn, start day, START GAME
    if (t := F("i)^YOUR\s*LOBBY$")) || (F("i)^START\s*DAY$") && F("i)^SERVER\s*TYPE$")) {
        x0 := t ? t.x - 40 : 0           ; the lobby panel (the title's server box is left of it)
        inPanel := (l) => l.x >= x0
        P(re) => MLine(lines, re, inPanel)
        ; The server type's description says CODE ONLY is picked - but it's pale
        ; grey on white and OCR often misses it, so RejoinStep also looks at the
        ; button itself (blue = picked) before clicking it (st.codeOk).
        if !st.codeOk && !P("i)private\s*ro|room\s*code") {
            if (b := P("i)^CODE\s*ONLY$")) {
                a := Act("lobby", MidX(b), MidY(b), "CODE ONLY")
                m := Max(4, Round(b.h * 0.6))     ; (8 px at 1440p; the button's edge is ~20 px out)
                a.ifPicked := {x1: b.x - m, x2: b.x + b.w + m, y: MidY(b)}
                return a
            }
            return Act("lobby", "", "", "can't see CODE ONLY")
        }
        sd := P("i)^START\s*DAY$"), chg := P("i)^CHANGE$")
        u := sd && chg ? chg.x - sd.x : sd ? sd.h * 25 : ""     ; 355 px at 1440p
        if chg {                         ; the difficulty, left of CHANGE
            row := ""
            for l in lines
                if !l.chat && l.x >= x0 && l.x < chg.x && Abs(MidY(l) - MidY(chg)) <= 12
                    row .= l.text " "
            if Trim(row) != "" && !RegExMatch(row, "i)DAWN|ARMAG")
                return Act("lobby", MidX(chg), MidY(chg), "CHANGE (difficulty reads '" Trim(row) "')")
        }
        day := ""
        if sd {
            ; the row under START DAY:  [<]  DAY 15  [>]  (the number may be a line of its own)
            ay := ""
            for l in lines
                if !l.chat && l.x >= sd.x && l.x < sd.x + 0.66 * u && l.y > sd.y + sd.h && l.y < sd.y + 0.2 * u {
                    ay := ay != "" ? ay : MidY(l)
                    if day = "" && (v := FixDigits(StrReplace(RegExReplace(l.text, "i)DAY"), " "))) != "" {
                        if (why := StartDayDoubt(l, v)) = ""
                            day := v, ay := MidY(l)
                        else
                            Trace("lobby: start day '" l.text "' -> " v " not trusted (" why ")")
                    }
                }
            ; The full-screen read can keep the word and drop the number: on 11/30 every
            ; rejoin's "DAY 25" came back as "DAY", read at 2x it's "DAY 25". So the box
            ; alone again, at 2x (only the lobby's own start days count from it).
            if day = "" && ay != "" && HasMethod(readText) {
                for l in readText(Round(sd.x + 0.15 * u), Round(ay - 0.065 * u), Round(0.47 * u), Round(0.13 * u))
                    if day = "" && (v := FixDigits(StrReplace(RegExReplace(l.text, "i)DAY"), " "))) != "" {
                        if IndexOf(START_DAYS, Integer(v))
                            day := v, ay := MidY(l)
                        else
                            Trace("lobby: start day read at 2x '" l.text "' -> " v " not trusted (not one of the lobby's start days)")
                    }
                if day != ""
                    Trace("lobby: start day " day " read from the box at 2x")
            }
            ay := ay != "" ? ay : sd.y + sd.h // 2 + 0.113 * u
            tgt := DayStep(st.target)
            ; Read: the short way round to it (the arrows wrap: 1 '<' = 65).
            if day != "" && day != tgt && st.dayClicks < 20 {
                st.dayMiss := 0
                way := DayPath(day, tgt)
                st.dayClicks++
                return Act("lobby", sd.x + (way.up ? 0.701 : 0.062) * u, ay
                    , (way.up ? "'>'" : "'<'") " (start day " day ", want " tgt ")", 600)
            }
            ; Unreadable: counted from day 1, where the lobby opens - but only before the
            ; first START GAME. A START GAME that didn't take leaves the day wherever the
            ; clicks put it, and counting again from 1 would land somewhere else.
            if day = "" && !st.dayDone && st.blind < (way := DayPath(1, tgt)).n {
                if ++st.dayMiss < 3
                    return Act("lobby", "", "", "reading the start day", 800)
                st.blind++
                return Act("lobby", sd.x + (way.up ? 0.701 : 0.062) * u, ay
                    , (way.up ? "'>'" : "'<'") " (start day unreadable, click " st.blind " of " way.n " from day 1)", 600)
            }
        }
        st.dayDone := true                   ; (START GAME next: no more blind clicks this walk)
        st.phase := "", st.loaded := false, st.dayClicks := 0, st.blind := 0, st.dayMiss := 0
        st.newRoom := false                  ; (the next title screen is the new room's)
        if (b := P("i)^START\s*GAME$"))
            return Act("lobby", MidX(b), MidY(b), "START GAME (day " (day != "" ? day : "?") ")", 10000)
        if (inv := P("i)INVITE\s*FRIENDS")) && u
            return Act("lobby", MidX(inv) - 0.817 * u, MidY(inv), "START GAME (left of INVITE FRIENDS)", 10000, true)
        return Act("lobby", "", "", "can't see START GAME")
    }

    ; SERVERS popup over the title
    if F("i)SERVER\s*LIST") && !F("i)SAVE\s*SLOTS") {
        if (b := F("i)^NEW\s*GAME$"))
            return Act("servers", MidX(b), MidY(b), "NEW GAME")
        return Act("servers", "", "", "can't see NEW GAME")
    }

    ; SAVE SLOTS: the green button under SLOT 1 (OCR doesn't read its "PLAY")
    if (s1 := F("i)^SLOT\s*[1Il|]$")) || F("i)SAVE\s*SLOTS") {
        d := ""
        if s1
            for k in [2, 3, 4]
                if (s := F("i)^SLOT\s*" k "$")) {
                    d := (s.x - s1.x) / (k - 1)          ; 382 px at 1440p
                    break
                }
        if !d
            return Act("slots", "", "", "can't see SLOT 1 / SLOT 2")
        if (b := F("i)^PLAY$", (l) => l.y > s1.y && Abs(MidX(l) - (s1.x + 0.403 * d)) < 0.3 * d))
            return Act("slots", MidX(b), MidY(b), "PLAY under SLOT 1", 1500)
        return Act("slots", s1.x + 0.403 * d, s1.y + 1.128 * d, "PLAY under SLOT 1", 1500, true)
    }

    ; the deploy screen:  [<]  5 OF 9  [>]  DEPLOY,  < BACK  RANDOM
    ; ("OF 9" can read as just "9": on 12/02 14:45 that passed for being in the game, so
    ; BACK beside RANDOM is enough too)
    rd := F("i)^RANDOM$")
    if F("i)^DEPLOY") || rd && (F("i)^OF\s*[\dSgB]\W*$") || F("i)^\W*BACK$", (l) => Abs(MidY(l) - MidY(rd)) < rd.h && l.x < rd.x)) {
        ; The green button says LOADING YOUR SAVE... at first (17 s and more on 12/02):
        ; clicks do nothing until it says DEPLOY. (The button's words are about one RANDOM
        ; width above RANDOM; "Loading: bank", the map, is three times as far up.)
        if rd && F("i)^\W*(LOADING|YOUR|SAVE)\b", (l) => MidY(rd) - MidY(l) > 0.4 * rd.w && MidY(rd) - MidY(l) < 1.7 * rd.w
            && Abs(MidX(l) - (MidX(rd) - 1.54 * rd.w)) < 2.5 * rd.w)
            return Act("deploy", "", "", "the save is still loading", 700)
        ; (after a click the cursor sits on the word: "< B CK", "CK" left of RANDOM count too)
        bk := F("i)^\W*BACK$") || rd && F("i)^\W*B?\s*A?\s*C\s*K$", (l) => Abs(MidY(l) - MidY(rd)) < rd.h && l.x < rd.x)
        if st.phase = "public" {
            ; Not our server: the save is loaded now, go back and make a room.
            st.loaded := true
            if bk
                return Act("deploy", MidX(bk), MidY(bk), "< BACK (not our server)", 1500)
            ; BACK's button is left of RANDOM's, one button-width over (318 px at 1440p, RANDOM's word 103 px)
            if rd
                return Act("deploy", MidX(rd) - 3.08 * rd.w, MidY(rd), "< BACK (not our server, left of RANDOM)", 1500)
            return Act("deploy", "", "", "can't see BACK")
        }
        ; The spot to deploy at (setting; 0 = as the game shows it, which is a random
        ; one): the big orange number over "OF 9" (OCR can't read it: the helper
        ; matches it against the game's pixel font), then one arrow click at a time
        ; the short way round (they wrap, 9 spots), reading it again each step.
        if cfg.deploySpot && !st.spotDone && readSpot {
            want := cfg.deploySpot, u := ""
            ; At 1440p: "OF 9" 51 px wide, its middle 1278,1177; RANDOM 104 px, 161 px right / 178 down from that
            ; (OCR often reads it "OF S": 11/29 21:31)
            if (of := F("i)^OF\s*[\dSgB]\W*$"))
                u := of.w / 51, mx := MidX(of), my := MidY(of)
            else if rd
                u := rd.w / 104, mx := MidX(rd) - 161 * u, my := MidY(rd) - 178 * u
            if !u
                st.spotDone := true, st.spotNote := ", can't find the spot number"
            else {
                ; the number: 43 px, 64 px above "OF 9"; the arrows 469 px either side, 67 px up
                n := readSpot(Round(mx - 107 * u), Round(my - 99 * u), Round(214 * u), Round(90 * u))
                if RegExMatch(n, "^[1-9]$") {
                    n := Integer(n), st.spotMiss := 0
                    if n = want
                        st.spotDone := true, st.spotNote := ", spot " n
                    else if st.spotClicks >= 20
                        st.spotDone := true, st.spotNote := Format(", spot {} (wanted {}: 20 arrow clicks didn't get there)", n, want)
                    else {
                        right := Mod(want - n + 9, 9) <= 4
                        st.spotClicks++
                        return Act("deploy", mx + (right ? 469 : -469) * u, my - 67 * u
                            , Format("'{}' (spot {}, want {})", right ? ">" : "<", n, want), 1200)
                    }
                } else if ++st.spotMiss < 4
                    return Act("deploy", "", "", "reading the spot number" (n != "" ? " ('" n "')" : ""), 600)
                else
                    st.spotDone := true, st.spotNote := ", spot number unreadable"
            }
        }
        st.deployed := true
        if (b := F("i)^DEPLOY"))
            return Act("deploy", MidX(b), MidY(b), "DEPLOY" st.spotNote, 4000)
        if bk && rd
            return Act("deploy", (MidX(bk) + MidX(rd)) / 2, Min(MidY(bk), MidY(rd)) - 0.3 * (MidX(rd) - MidX(bk))
                , "DEPLOY (above BACK / RANDOM" st.spotNote ")", 4000, true)
        ; (DEPLOY's middle: 159 px left of RANDOM's word and 109 px up, the word 103 px wide)
        if rd
            return Act("deploy", MidX(rd) - 1.54 * rd.w, MidY(rd) - 1.06 * rd.w, "DEPLOY (above-left of RANDOM" st.spotNote ")", 4000, true)
        st.deployed := false
        return Act("deploy", "", "", "can't see DEPLOY")
    }

    ; the title screen: PLAY / SERVERS / SETTINGS / UPDATES / STORE / FEEDBACK
    sv := F("i)^SERVERS$"), n := 0
    for re in ["i)^SERVERS$", "i)^SETTINGS$", "i)^UPDATES$", "i)^STORE$", "i)FEEDBACK"]
        n += F(re) ? 1 : 0
    if sv && n >= 3 {
        ; Low-day restart: the room we just left is the one to get away from, private
        ; or not, and the save is loaded (we were in the game): straight to SERVERS.
        if st.newRoom {
            st.phase := "public", st.loaded := true      ; (so a deploy screen means BACK)
            return Act("title", MidX(sv), MidY(sv), "SERVERS (a new room: the day was too low)")
        }
        s := (st2 := F("i)^SETTINGS$")) ? MidY(st2) - MidY(sv) : sv.h * 5.7   ; button spacing, 80 px at 1440p
        ; The server box ("PUBLIC SERVER  DAY 27" / "PRIVATE ROOM  DAWN"), above PLAY.
        ; It's inside the chat corner, so chat lines count here.
        box := ""
        for l in lines
            if l.x < sv.x + 3 * s && MidY(l) > MidY(sv) - 3.2 * s && MidY(l) < MidY(sv) - 2 * s
                box .= l.text " "
        ph := RegExMatch(box, "i)PRIVATE|ROOM") ? "private" : RegExMatch(box, "i)PUBLIC|BEGINNER|SERVER") ? "public" : ""
        if ph = "" && ++st.phaseMiss < 3
            return Act("title", "", "", "reading the server box ('" Trim(box) "')")
        st.phase := ph != "" ? ph : "public"         ; unsure: not ours, make a room
        if st.phase = "public" && st.loaded
            return Act("title", MidX(sv), MidY(sv), "SERVERS (" st.phase " server)")
        if (b := F("i)^PLAY$", (l) => l.y < sv.y && l.x < sv.x + 3 * s))
            return Act("title", MidX(b), MidY(b), "PLAY (" st.phase " server)")
        return Act("title", MidX(sv), MidY(sv) - 1.175 * s, "PLAY (" st.phase " server)", 1000, true)
    }
    return Act("", "", "", "")
}

; One round of auto ascend: tree open on ASCENSION, node popup open, click its button.
AscendStep() {
    global popupBtn, popupOff, popupNode, popupCheckedAt, clicks
    sc := TraceScope("AscendStep", Format("popupBtn={} popupOff={} manual btn={} node={}"
        , IsObject(popupBtn) ? popupBtn.x "," popupBtn.y : "-", IsObject(popupOff) ? popupOff.dx "," popupOff.dy : "-"
        , PosStr("btn"), PosStr("node")))
    if !EnsureAscTab() {
        if !aborting
            SetStatus("Couldn't open the tech tree on the ASCENSION tab - trying again")
        return sc.Ret("no ASCENSION tab")
    }
    btn := cfg.btnX != "" ? PosAt("btn") : popupBtn
    Sleep 50                             ; let the popup settle before looking for it
    if IsObject(btn) && PopupShown(btn) {
        DoubleClickAt(btn.x, btn.y)
        if !aborting && CursorStuck(btn.x, btn.y) && (u := FreeMouse("ascending")) != "free"
            return sc.Ret("the mouse was locked, the button not clicked - " u)
        clicks++
        ShowCounts()
        SetStatus(AscendMsg())
        return sc.Ret("clicked the known button (click #" clicks ")")
    }
    if IsObject(btn) && WaitRedButton(btn)
        return sc.Ret("the button is red - waiting for it to turn green")
    ; A fully visible node means its popup is closed: click the node. If only a
    ; sliver (or nothing) shows, the popup is probably open on top of it, and
    ; clicking the sliver would close it: look for the popup's button instead.
    node := FindNode()
    ; Its popup is open (its LV box was seen): use its button, clicking the node could close it.
    if cfg.btnX = "" && IsObject(popupSeen) {
        b := popupSeen
        if PopupShown(b) {
            Trace("the popup is open (its LV box shows): its button is at " b.x "," b.y)
            popupBtn := b
            DoubleClickAt(b.x, b.y)
            clicks++
            ShowCounts()
            SetStatus(AscendMsg())
            return sc.Ret("clicked the open popup's button at " b.x "," b.y " (click #" clicks ")")
        }
        if WaitRedButton(b)
            return sc.Ret("the button is red - waiting for it to turn green")
    }
    if cfg.btnX = "" && (!node || node.h < 40) && (b := LocatePopup()) {
        Trace("node " (node ? "only a sliver (h " node.h ")" : "not visible") ": its popup looks open, clicking the button found by text")
        popupBtn := b
        DoubleClickAt(b.x, b.y)
        clicks++
        ShowCounts()
        SetStatus(AscendMsg())
        return sc.Ret("clicked the popup button at " b.x "," b.y " (click #" clicks ")")
    }
    if !node {
        if UnzoomTree("looking for the Ascension node")     ; (zoomed in too far: back out, and the next round finds it)
            return sc.Ret("no node - zoomed out to see the tree")
        SetStatus("Can't see the Ascension node - keep it on screen in the tree")
        return sc.Ret("no node")
    }
    ; The offset only holds for the node it was learned on: zoomed or moved, and
    ; above all with the node at the top edge (the popup then opens over it), the
    ; button sits elsewhere. On 11/30 an offset learned zoomed out (node 1108,297:
    ; -1,191) was kept once the node was back at 1280,75, where the button is at
    ; 0,219: PopupShown passed on the grey above the button (its title check hit
    ; the purple node itself), and 40 min of double clicks missed RE-ASCEND.
    if IsObject(popupOff) && (!IsObject(popupNode) || NodeMoved(node, popupNode)) {
        Trace(Format("the node is at {},{} (h {}), not where the popup offset was learned ({}) - learning it again"
            , node.x, node.y, node.h, IsObject(popupNode) ? popupNode.x "," popupNode.y " h " popupNode.h : "unknown"))
        popupOff := "", popupBtn := ""
    }
    ClickAt(node.x, node.y)
    Sleep cfg.delay
    if aborting
        return sc.Ret("aborted")
    if CursorStuck(node.x, node.y) && (u := FreeMouse("ascending")) != "free"
        return sc.Ret("the mouse was locked, the node not clicked - " u)
    if cfg.btnX = "" {
        ; The popup opens just under the click, so once the button has been
        ; found its offset from the node is enough - no need to read the screen.
        btn := ""
        ; Every 5 minutes, the button found again by its words or title (not by the
        ; offset, and not by the colour check alone, which a wrong spot can pass: 11/30
        ; 14:15-14:55) - a wrong aim is put right within minutes, whatever caused it.
        if IsObject(popupOff) && A_TickCount - popupCheckedAt >= 300000 {
            popupCheckedAt := A_TickCount
            Sleep 50
            if (b := LocatePopup()) && (Abs(b.x - (node.x + popupOff.dx)) > 12 || Abs(b.y - (node.y + popupOff.dy)) > 12) {
                Problem(Format("ascend: the button is at {},{}, not at {},{} where the remembered offset aims - aiming at it from now on"
                    , b.x, b.y, node.x + popupOff.dx, node.y + popupOff.dy))
                popupOff := {dx: b.x - node.x, dy: b.y - node.y}
                popupNode := {x: node.x, y: node.y, h: node.h}
            } else
                Trace("ascend: 5-minute check - " (b ? "the button is where the offset aims (" b.x "," b.y ")" : "button not found by its words; keeping the offset"))
        }
        if IsObject(popupOff) {
            b := {x: node.x + popupOff.dx, y: node.y + popupOff.dy}
            loop 6 {                     ; it may still be opening: look again every 50 ms
                if PopupShown(b) {
                    btn := b
                    break
                }
                Sleep 50
            }
            if !btn {
                ; Stale (on 11/29 a rejoin left -1,-125 behind while the popup now
                ; opened 205 px under the click): forget it, it's learned again below.
                Trace("popup not where the remembered offset puts it (" b.x "," b.y ") after 6 looks - forgetting the offset")
                popupOff := ""
            }
        }
        if !btn {
            Sleep 50
            btn := LocatePopup(node.x, node.y)
            if !btn {
                SetStatus("Clicked the Ascension node but couldn't find its popup")
                DebugShot("no_asc_popup")
                return sc.Ret("node clicked, no popup")
            }
            popupOff := {dx: btn.x - node.x, dy: btn.y - node.y}
            popupNode := {x: node.x, y: node.y, h: node.h}
            popupCheckedAt := A_TickCount
            Trace("learned the popup offset from the node: " popupOff.dx "," popupOff.dy)
        }
        popupBtn := btn
    }
    DoubleClickAt(btn.x, btn.y)
    clicks++
    ShowCounts()
    SetStatus(AscendMsg())
    return sc.Ret("node -> popup -> clicked " btn.x "," btn.y " (click #" clicks ")")
}

; The popup's button is red for a few seconds when only one of the two clicks landed
; on the green RE-ASCEND (12/01 19:11 and 20:40: the rebirths got there between the
; clicks), then green again. Leave it alone meanwhile: taken for a closed popup, the
; macro clicked elsewhere and closed it. True while waiting, 8 s at most.
WaitRedButton(b) {
    static since := 0, last := 0
    if !PopupRed(b)
        return false
    if A_TickCount - last > 3000         ; (a new one)
        since := A_TickCount
    last := A_TickCount
    if A_TickCount - since > 8000
        return false
    SetStatus("Clicking Ascend  ·  waiting for the button to turn green")
    return true
}

; The Ascension node somewhere else than before (panned, or zoomed: its size changed).
NodeMoved(a, b) => Abs(a.x - b.x) > 12 || Abs(a.y - b.y) > 12
    || (a.h > 0 && b.h > 0 && Abs(a.h - b.h) > Max(8, b.h * 0.15))

; ================================================================ auto attack

; The game keeps swinging the weapon while the mouse is held down. Pressing on
; the game world and letting go over a UI button (Remote Shop) means the game
; never sees the release, so it keeps swinging with no clicking needed.
AttackStep() {
    global nextAttack, ascTab, weaponState, lastAttackAt, nextWeaponCheck, attackNote, menuCheckNow, coverSince
    sc := TraceScope("AttackStep", "shop=" PosStr("shop"))
    nextAttack := A_TickCount + 60000            ; if something's missing, try again in a minute
    attackNote := "not done: stopped part way (you used the mouse / keyboard, or it was paused)"
    if cfg.shopX = "" {
        attackNote := "not done: the Remote Shop spot isn't set (Attack page)"
        SetStatus("Auto attack: set the Remote Shop spot on the Attack tab")
        return sc.Ret(false)
    }
    if !Client(&cx, &cy, &cw, &ch) || !(shop := PosAt("shop")) {
        attackNote := "not done: no Roblox window"
        return sc.Ret(false)
    }
    ; It's done over the game itself, so close the tech tree first.
    if !CloseTree() {
        attackNote := "not done: the tech tree wouldn't close"
        SetStatus("Auto attack: couldn't close the tech tree - trying again in a minute")
        return sc.Ret(false)
    }
    if aborting
        return sc.Ret(false)
    SetStatus("Auto attack: checking the weapon")
    weapon := weaponState := EquipWeapon()
    if aborting
        return sc.Ret(false)
    if InStr(weapon, "hotbar not found") {
        ; Something covers the screen (the hotbar is always there in the game): on
        ; 11/29 21:32 the Memory Repository box, right where the drag presses down.
        ; No drag over whatever that is: try again soon, not at the next redo.
        nextAttack := A_TickCount + 30000
        menuCheckNow := true             ; (look for that box - Memory Repository, a disconnect, the game's menus - on the next tick)
        if !coverSince
            coverSince := A_TickCount    ; (upgrades and ascending wait: TreeHeld)
        else if A_TickCount - coverSince >= COVER_MAX
            NoteProblem("cover", "the hotbar hasn't been seen for 3 minutes and nothing to click was found over the game - carrying on with upgrades and ascending")
        attackNote := "not done: the hotbar can't be seen (something over the screen?) - no drag; trying again in 30 s"
        Log("auto attack: the hotbar can't be seen (something over the screen?) - no drag, trying again in 30 s")
        SetStatus("Auto attack: hotbar not found - trying again in 30 s")
        return sc.Ret(false)
    }
    coverSince := 0
    if noted.Has("cover")                ; (said again the next time)
        noted.Delete("cover")
    ; Hold on the game, drag onto Remote Shop, let go there.
    hx := cx + cw // 2, hy := cy + Round(ch * 0.45)
    Trace(Format("drag: press at {},{} (pixel {}), release on Remote Shop {},{} (pixel {})"
        , hx, hy, PxAt(hx, hy), shop.x, shop.y, PxAt(shop.x, shop.y)))
    AttackDrag(hx, hy, shop, &mx, &my)
    if !aborting && CursorStuck(shop.x, shop.y) {
        u := FreeMouse("auto attack")
        if u != "locked" && !aborting {
            Trace("drag: it ended in the middle of the screen (mouse lock: " u ") - doing it again")
            AttackDrag(hx, hy, shop, &mx, &my)
        }
        if !aborting && CursorStuck(shop.x, shop.y) {
            nextAttack := A_TickCount + 35000
            attackNote := "not done: the game's mouse lock holds the cursor in the middle of the screen - trying again in 35 s"
            NoteProblem("attacklock", "auto attack: the game's mouse lock keeps the cursor in the middle of the screen - not done, trying again in 35 s")
            SetStatus("Auto attack: the mouse is locked - trying again in 35 s")
            return sc.Ret(false)
        }
    }
    if noted.Has("attacklock")
        noted.Delete("attacklock")
    lastAttackAt := A_TickCount
    attackNote := Format("done at {}: held at {},{}, let go on Remote Shop at {},{} (wanted {},{})"
        , FormatTime(, "HH:mm:ss"), hx, hy, mx, my, shop.x, shop.y)
    Log("auto attack: done (" weapon ")")
    nextAttack := A_TickCount + cfg.attackMin * 60000
    nextWeaponCheck := A_TickCount + cfg.weaponCheckMin * 60000
    SetStatus("Auto attack on - redoing it in " cfg.attackMin " min")
    return sc.Ret(true)
}

; The drag itself: hold on the game at hx,hy, move to the shop button, let go. mx,my: where it let go.
AttackDrag(hx, hy, shop, &mx, &my) {
    MouseMove hx, hy, 0
    Sleep 25
    Nudge()
    Click "Down"
    try {
        Sleep 150
        loop 12 {
            f := A_Index / 12
            MouseMove Round(hx + (shop.x - hx) * f), Round(hy + (shop.y - hy) * f), 0
            Sleep 15
        }
        Nudge()
        Sleep 150
    } finally Click "Up"
    MouseGetPos(&mx, &my)
    Trace(Format("drag: released at {},{} (wanted {},{})", mx, my, shop.x, shop.y))
}

; "Weapon trick" from Discord: the auto attack done now (the weapon check, then the
; hold-and-drag), then a screenshot and what it found, so you can tell from your
; phone whether it's swinging; 2 minutes later a second message with the rebirths
; since. Running: called from TickBody. Stopped: on its own, like "Try it now".
WeaponFromDiscord() {
    global acting, aborting
    if running
        return WeaponTrickReport()
    if acting
        return SetTimer(WeaponFromDiscord, -200)
    if !WinExist(ROBLOX)
        return SendReport("weapon", {title: "Weapon trick", text: "Roblox isn't open: nothing done.", failed: true})
    acting := true, aborting := false
    try {
        WinActivate(ROBLOX)
        WinWaitActive(ROBLOX, , 2)
        Sleep 300
        WeaponTrickReport()
    } finally acting := false
}

WeaponTrickReport() {
    global weaponFollowAt, weaponBefore
    before := RebirthsSince(120000)
    Log("discord: redoing the weapon trick")
    AttackStep()
    Sleep 1500                           ; (the screenshot then shows it swinging, or not)
    hb := ""
    for s in lastSlots
        hb .= (hb = "" ? "" : "`n") (s.state = 1 ? "**" : "") s.n ": " (s.text = "" ? "(no name read)" : s.text)
            . (s.state = 1 ? " - in hand**" : s.state = -1 ? " (in hand? can't tell)" : "")
    text := "**Weapon:** " (weaponState != "" ? weaponState : "not checked")
        . "`n**Drag:** " attackNote
        . "`n**Hotbar as read:**`n" (hb = "" ? "(not read)" : hb)
        . (before != "" ? "`n**Rebirths in the 2 minutes before:** +" before : "")
        . (running ? "`nA second message in 2 minutes says how many rebirths came in since." : "")
    failed := InStr(attackNote, "done at") != 1 || InStr(weaponState, "not found") || InStr(weaponState, "unreadable")
    SendReport("weapon", {title: "Weapon trick", text: text, failed: failed})
    weaponFollowAt := running ? A_TickCount + 120000 : 0, weaponBefore := before
}

; Rebirths earned in the last `ms` milliseconds of this run ("" when the run is
; younger than that or the counts weren't read in that time).
RebirthsSince(ms) {
    if !running || !rateLog.Length || rateLog[1][1] > A_TickCount - ms
        return ""
    for e in rateLog
        if e[1] >= A_TickCount - ms
            return rebGained - e[2]
    return ""
}

; "Try it now" on the Attack tab. While running, it just moves the next redo up.
TryAttack() {
    global nextAttack, acting, aborting
    if running {
        nextAttack := 0
        SetStatus("Auto attack: doing it on the next step")
        return
    }
    if acting {
        SetTimer(TryAttack, -200)
        return
    }
    if !WinExist(ROBLOX) {
        SetStatus("Open Roblox first")
        return
    }
    SaveSettings()
    acting := true, aborting := false
    try {
        WinActivate(ROBLOX)
        WinWaitActive(ROBLOX, , 2)
        Sleep 300
        AttackStep()
    } finally acting := false
}

; Closes the tech tree if it's open, and the title cases' window (unless cases = false).
; False if one stays open.
CloseTree(cases := true) {
    global ascTab
    sc := TraceScope("CloseTree")
    if cases && !CloseCases()
        return sc.Ret(false)
    if !FindAscTab() {
        Trace("the tree was already closed")
        return sc.Ret(true)
    }
    PressKey(cfg.key)
    ascTab := ""
    Sleep cfg.delay
    return sc.Ret(!FindAscTab())
}

; "Equip the weapon when starting" with auto attack off (auto attack's first run,
; right at the start, checks it anyway).
EquipStep() {
    global equipPending, weaponState
    equipPending := false
    if !WeaponNames().Length
        return
    SetStatus("Checking the weapon")
    if !CloseTree() {
        Problem("start: couldn't close the tech tree to check the weapon")
        return
    }
    if aborting
        return
    weaponState := EquipWeapon()
    if InStr(weaponState, "not found")
        Problem("start: " weaponState)
    else
        Log("start: " weaponState)
}

; Makes sure one of the weapons on the Attack tab is in hand. They can sit in any
; hotbar slot, so it reads the names under the slots. If one of them is already
; equipped it leaves it alone (its key would put it away again); otherwise it
; presses the first one's slot key. Returns what it did, for the log.
EquipWeapon() {
    sc := TraceScope("EquipWeapon")
    return sc.Ret(EquipWeaponBody())
}

EquipWeaponBody() {
    want := WeaponNames()
    if !want.Length
        return "no weapons listed, left the hotbar alone"
    ; Not found: a rebirth flash, a popup or the white flash of spawning in may be
    ; over it (that one lasts a few seconds after DEPLOY), so look again for ~10 s.
    ; (under 3 slots = something covers it, such as the tree's tabs: not the hotbar)
    slots := ReadHotbar()
    loop 6 {
        if slots.Length >= 3 || aborting
            break
        SetStatus("Auto attack: waiting for the hotbar to show (" A_Index " of 6)")
        Sleep 1500
        CloseTree()                      ; (the tree's tabs cover the hotbar: it may have been open after all)
        slots := ReadHotbar()
    }
    if slots.Length < 3 {
        NoteProblem("weapon", "auto attack: couldn't find the hotbar (looked for its MENU button)")
        DebugShot("no_hotbar")
        return "hotbar not found, left it alone"
    }
    found := []                          ; [{name, slot}] in the order of the list
    loop 3 {
        found := []
        for name in want {
            best := BestSlot(slots, name, &scores)
            Trace(Format("weapon '{}': name score per slot{} -> {}", name, scores, best ? "slot " best.n " (state " best.state ")" : "no match"))
            if best
                found.Push({name: name, slot: best})
        }
        ; The first choice not there but a later one is: look again before settling
        ; for it (right after a rejoin the names can still be half drawn: "Lil" for
        ; Lilac on 11/29 19:12, and Shattered Sun went in).
        if A_Index = 3 || !found.Length || found[1].name = want[1] || aborting
            break
        Trace("weapon: " want[1] " (first on the list) not found, " found[1].name " was - looking at the hotbar again")
        Sleep 1000
        if (again := ReadHotbar()).Length >= 3
            slots := again
    }
    ; The remembered weapon's slot shows as equipped but its name didn't read
    ; (on 11/29 "A scenclecl Lil ac..." lost to Shattered Sun, which got pressed
    ; and put the Lilac away): count it as that weapon, in its place in the list.
    if (r := RememberedWeapon()) && (s := SlotN(slots, r.n)) && s.state = 1 {
        pos := 0, known := false
        for name in want
            if name = r.name
                pos := A_Index
        for f in found
            known := known || f.name = r.name || f.slot.n = r.n
        if pos && !known {
            i := 1
            while i <= found.Length && WeaponRank(want, found[i].name) < pos
                i++
            found.InsertAt(i, {name: r.name, slot: s})
            Trace("weapon: " r.name "'s remembered slot " r.n " is in hand though its name read '" s.text "' - counting it")
        }
    }
    if found.Length
        RememberWeapon(found[1].slot.n, found[1].name)
    else if NamesUnreadable(slots) {
        ; Under Auto HDR the names can't be read (white letters on white): the slot
        ; remembered from the last time they could. Equipped or not still shows.
        if (r := RememberedWeapon()) && (s := SlotN(slots, r.n)) {
            Trace("weapon: names unreadable - using the remembered slot " r.n " (" r.name ")")
            found.Push({name: r.name, slot: s})
        } else {
            for s in slots
                if s.state = 1
                    return "names unreadable; slot " s.n " is in hand - left it alone"
            NoteProblem("weapon", "auto attack: can't read the names under the hotbar slots, and "
                . (r ? "the remembered slot " r.n " isn't among the " slots.Length " seen" : "no weapon slot remembered yet"))
            DebugShot("no_weapon")
            return "names unreadable, left the hotbar alone"
        }
    }
    if !found.Length {
        seen := ""
        for s in slots
            seen .= (seen = "" ? "" : ", ") s.n "=" (s.text = "" ? "?" : s.text)
        NoteProblem("weapon", "auto attack: none of '" cfg.weapons "' on the hotbar (read " seen ")")
        DebugShot("no_weapon")
        return "weapon not found, left the hotbar alone"
    }
    ; The list is in order of preference: only the first one found counts as done.
    ; A later one in hand gets swapped for it (pressing the first's slot key).
    f := found[1]
    if f.slot.state = 1
        return f.name " already equipped (slot " f.slot.n ")"
    if f.slot.state = -1 {
        NoteProblem("weapon", "auto attack: couldn't tell if " f.name " (slot " f.slot.n ") is equipped, left it alone")
        return "unsure if " f.name " is equipped, left it alone"
    }
    for g in found
        if g.slot.state = 1
            Log("auto attack: " g.name " (slot " g.slot.n ") is in hand - switching to " f.name ", first on the list")
    PressKey(f.slot.n = 10 ? "0" : String(f.slot.n))
    Sleep cfg.delay
    for s in ReadHotbar()
        if s.n = f.slot.n && s.state = 1
            return "equipped " f.name " (slot " f.slot.n ")"
    Problem("auto attack: pressed " f.slot.n " for " f.name " but its slot doesn't look equipped")
    DebugShot("weapon_not_equipped")
    return "pressed " f.slot.n " for " f.name
}

; The hotbar is partly under the tree's tab bar, so the tree is closed for the
; look (the next ascend step opens it again). Only a clear "none of them is in
; hand" brings the auto attack forward; an unreadable hotbar changes nothing.
WeaponCheckStep() {
    global nextAttack, weaponState, menuCheckNow
    want := WeaponNames()
    if !want.Length
        return
    tsc := TraceScope("WeaponCheckStep")
    SetStatus("Checking the weapon")
    if !CloseTree(false) || aborting     ; (the title cases' window doesn't cover the hotbar)
        return tsc.Ret("tree wouldn't close / aborted")
    slots := ReadHotbar()
    if !slots.Length {
        menuCheckNow := true             ; (a box over the game? the next tick looks, before the tree opens over it)
        return tsc.Ret("hotbar unreadable - no conclusion, looking for something over the game")
    }
    ; The remembered slot in hand, whatever its name read as: leave it (on 11/29 a
    ; misread hotbar called the Lilac "put away" and the redo swapped it out).
    if (r := RememberedWeapon()) && (s := SlotN(slots, r.n)) && s.state = 1 && WeaponRank(want, r.name) = 1
        return tsc.Ret("remembered slot " r.n " (" r.name ") in hand - left alone")
    ; The list is in order of preference: the first weapon found decides.
    for name in want {
        best := BestSlot(slots, name)
        if !best
            continue
        if best.state != 0               ; in hand (or can't tell): leave it
            return tsc.Ret(name " in slot " best.n ", state " best.state " - left alone")
        ; Found but not in hand: redo the auto attack (it swaps out any later weapon)
        weaponState := "put away - redoing the auto attack"
        Problem("weapon check: " name " (first on the list) isn't in hand - redoing the auto attack now")
        nextAttack := 0
        return tsc.Ret(name " in slot " best.n " not in hand - redo")
    }
    ; No name matched. With the names unreadable, the remembered slot's frame says.
    if !NamesUnreadable(slots) || !(r && (s := SlotN(slots, r.n)))
        return tsc.Ret("no weapon name matched - no conclusion")
    if s.state != 0
        return tsc.Ret("names unreadable; remembered slot " r.n " state " s.state " - left alone")
    ; A misaligned read (slots shifted by one, no names) can put the frame on the
    ; wrong number: some other slot showing as equipped isn't a clear "put away".
    for o in slots
        if o.state = 1
            return tsc.Ret("names unreadable; slot " o.n " shows equipped - no conclusion")
    weaponState := "put away - redoing the auto attack"
    Problem("weapon check: none of '" cfg.weapons "' is in hand - redoing the auto attack now")
    nextAttack := 0
}

; The weapon's slot as last seen with readable names ("n|name" in the ini), for
; when they can't be read (Auto HDR turns the names white on white).
RememberedWeapon() {
    v := IniRead(INI, "Attack", "LastWeaponSlot", "")
    return RegExMatch(v, "^(\d+)\|(.+)$", &m) ? {n: Integer(m[1]), name: m[2]} : ""
}

RememberWeapon(n, name) {
    r := RememberedWeapon()
    if r && r.n = n && r.name == name
        return
    IniWrite(n "|" name, INI, "Attack", "LastWeaponSlot")
    Log("weapon: " name " is in slot " n " (remembered for when the names can't be read)")
}

; Fewer than half the slots have a name that reads like one.
NamesUnreadable(slots) {
    n := 0
    for s in slots
        n += StrLen(RegExReplace(s.text, "[^A-Za-z]")) >= 5
    return n * 2 < slots.Length
}

SlotN(slots, n) {
    for s in slots
        if s.n = n
            return s
    return ""
}

; The hotbar slot whose name fits the weapon best ("" if none does at all).
; scores: each slot's score, for the log (" 1=0 2=2 ...").
BestSlot(slots, name, &scores := "") {
    best := "", bestScore := 0, scores := ""
    for s in slots {
        sc := NameScore(s.text, name)
        scores .= " " s.n "=" sc
        if sc > bestScore
            best := s, bestScore := sc
    }
    return best
}

; A weapon's place in the Attack tab's list (1 = preferred), 999 if not on it.
WeaponRank(want, name) {
    for n in want
        if n = name
            return A_Index
    return 999
}

WeaponNames() {
    names := []
    for n in StrSplit(cfg.weapons, ",")
        if Trim(n) != ""
            names.Push(Trim(n))
    return names
}

; The hotbar's slots: [{n, x, y, state, text}], state 1 = equipped, 0 = not,
; -1 = unsure; text = the name under the slot as OCR read it. The helper finds
; the slot boxes to the right of the MENU button.
;
; A read whose first slot sits a slot or more right of the MENU button is not the
; hotbar as it is: right after the tree closes its tab bar is still fading out over
; the slots, and the helper reads 2-4 nameless "slots" numbered from the wrong one
; (11/29 13:33: "slot 2" was really slot 5; pressing 2 put the Lilac away). Such a
; read is retried and, if it stays like that, counts as no read at all.
ReadHotbar() {
    loop 3 {
        slots := ReadHotbarOnce()
        if !slots.Length || !HotbarShifted(slots)
            return slots
        Trace(Format("hotbar: first slot at x={}, {} px right of the MENU button - the tree's tab bar still fading over it? looking again"
            , slots[1].x, slots[1].x - (hotbarAt.x + hotbarAt.w)))
        Sleep 300
    }
    Trace("hotbar: still shifted - taken as unreadable")
    return []
}

HotbarShifted(slots) {
    if !IsObject(hotbarAt)
        return false
    n := slots.Length
    pitch := n >= 2 ? (slots[n].x - slots[1].x) / (n - 1) : 102 * hotbarAt.h / 18
    return slots[1].x - (hotbarAt.x + hotbarAt.w) > 1.5 * pitch
}

ReadHotbarOnce() {
    global hotbarAt, lastSlots
    if !Client(&cx, &cy, &cw, &ch)
        return []
    loop 2 {
        if !IsObject(hotbarAt) {
            for l in Ocr(cx, cy + ch * 0.7, cw, ch * 0.3, "light", 2)
                if RegExMatch(l.text, "i)^\W*MENU\W*$")
                    hotbarAt := l
            Trace("hotbar: MENU button " (IsObject(hotbarAt) ? "at " Obj(hotbarAt) : "not found by OCR"))
            if !IsObject(hotbarAt)
                return []
        }
        m := hotbarAt
        row := m.y + m.h // 2
        x := m.x + m.w + 2
        y := Max(cy, row - m.h * 4)
        out := Helper("hotbar", x, y, cx + cw - x, Min(m.h * 8, cy + ch - y), row)
        slots := []
        loop parse out, "`n", "`r" {
            f := StrSplit(A_LoopField, "|", , 5)
            if f.Length >= 5 && IsInteger(f[1]) && IsInteger(f[4])
                slots.Push({n: Integer(f[1]), x: Integer(f[2]), y: Integer(f[3]), state: Integer(f[4]), text: f[5]})
        }
        Trace("hotbar: " slots.Length " slots: " Obj(slots))
        if slots.Length
            return lastSlots := slots
        hotbarAt := ""                   ; the window may have changed: look for MENU again
    }
    return []
}

; How well a slot's OCR'd name fits a weapon name: the number of the name's words
; (4+ letters) found in it, allowing for OCR slips ("Lilao", "Ascenclecl", "Lilac...").
NameScore(text, name) {
    toks := StrSplit(Trim(RegExReplace(StrLower(text), "[^a-z0-9]+", " ")), " ")
    words := StrSplit(Trim(RegExReplace(StrLower(name), "[^a-z0-9]+", " ")), " ")
    long := 0
    for w in words
        long += StrLen(w) >= 4
    ; OCR also splits words at random ("A scenclecl Lil ac..."): failing the word by
    ; word match, look for the word in the text run together without spaces.
    flat := RegExReplace(StrLower(text), "[^a-z0-9]")
    score := 0
    for w in words {
        if long && StrLen(w) < 4
            continue
        for t in toks {
            if t = w
                || StrLen(w) >= 5 && StrLen(t) >= 5 && SubStr(t, 1, 5) = SubStr(w, 1, 5)
                || StrLen(w) >= 5 && Abs(StrLen(t) - StrLen(w)) <= 3 && Lev(t, w) <= Max(1, StrLen(w) // 4) {
                score++
                continue 2
            }
        }
        if StrLen(w) >= 5 && FlatHas(flat, w) {
            score++
            continue
        }
        ; Only the start of the word showed ("Lil" for Lilac: 11/29 19:12, right after
        ; a rejoin, and the Shattered Sun next on the list got equipped instead).
        for t in toks
            if StrLen(w) >= 5 && StrLen(t) >= 3 && StrLen(t) < StrLen(w) && SubStr(w, 1, StrLen(t)) = t {
                score++
                continue 2
            }
    }
    return score
}

; Whether the run-together text holds the word: its first 5 letters, or any
; stretch of its length within OCR-slip distance of it.
FlatHas(flat, w) {
    n := StrLen(w)
    if InStr(flat, SubStr(w, 1, 5))
        return true
    loop StrLen(flat) - n + 1
        if Lev(SubStr(flat, A_Index, n), w) <= Max(1, n // 4)
            return true
    return false
}

; "Clicking Ascend", plus what the upgrades are waiting on and when they look again.
AscendMsg() {
    if !(cfg.autoUpgrade && order.Length) || waitingFor = ""
        return "Clicking Ascend"
    if waitingFor = "(buy order done)"
        return "Clicking Ascend  ·  buy order done"
    if waitCost != "" && IsObject(counts) && !cfg.skipBroke
        return Format("Clicking Ascend  ·  saving up for {} ({} / {} rebirths)", waitingFor, counts.reb, waitCost)
    s := Max(0, (nextUpgrade - A_TickCount) // 1000)
    return Format("Clicking Ascend  ·  saving up for {}, next try in {}s", waitingFor, s)
}

; Reads the counts and spots an ascension (the count going up).
CheckCounts() {
    global counts, lastReadOk, ascTrusted
    static oddAsc := "", oddN := 0       ; an unlikely ascension count, and how many reads in a row said it
    sc := TraceScope("CheckCounts", "had " (IsObject(counts) ? Obj(counts) : "none"))
    c := ReadCounts()
    if !c
        return sc.Ret("unreadable")
    lastReadOk := A_TickCount
    odd := IsObject(counts) && (c.asc < counts.asc || c.asc > counts.asc + 5 || c.ascMax != counts.ascMax)
    if !odd
        oddAsc := "", oddN := 0
    if odd {
        ; Ascensions never go down, so a lower number is usually a misread, and so
        ; is a big jump or another max. But the number we had may have been the
        ; misread: once three reads in a row agree, the new number is taken as the
        ; count (without counting it as ascensions), so one bad read can't lock it in.
        key := c.asc "/" c.ascMax
        oddN := key = oddAsc ? oddN + 1 : 1, oddAsc := key
        if oddN < 3
            return sc.Ret(Format("ascensions read {} (had {}/{}) - ignored as a misread ({} of 3 reads agreeing)", key, counts.asc, counts.ascMax, oddN))
        Problem(Format("counts: ascensions read {} three times in a row (had {}/{}) - taking it as the count", key, counts.asc, counts.ascMax))
        oddAsc := "", oddN := 0
        ; Above the last count that was read properly (and not by much): you ascended
        ; while the count we had was a misread. Without this, an ascension during a bad
        ; count (07:46 on 11/30: 100 taken for 30 s) set the number but left the buy
        ; order "done" - the fresh tree would never be bought into.
        if IsInteger(ascTrusted) && c.asc > ascTrusted && c.asc <= ascTrusted + 5
            return sc.Ret(Ascended(c, ascTrusted))
        if !IsInteger(ascTrusted)         ; (otherwise it stays: only a proper read moves it)
            ascTrusted := c.asc
        counts := c
        TrackRebirths(c, true)            ; a new starting point for the rebirths too
        ShowCounts()
        return sc.Ret("new ascension count " Obj(c))
    }
    if IsObject(counts) && c.asc != counts.asc {
        ; A higher one is checked again before it counts.
        Sleep 300
        c2 := ReadCounts()
        if !c2 || c2.asc != c.asc
            return sc.Ret(Format("ascensions read {} (had {}) but the second read said {} - ignored"
                , c.asc, counts.asc, c2 ? c2.asc : "nothing"))
        return sc.Ret(Ascended(c, counts.asc))
    }
    if !IsObject(counts) || !IsInteger(ascTrusted)
        ascTrusted := c.asc               ; the first read
    if CapStep(capRun, c)
        return sc.Ret(AscendedAgain(c))
    TrackRebirths(c)
    counts := c
    ShowCounts()
    return sc.Ret(Obj(c))
}

; You ascended (the count went from `from` to c.asc): the tree resets, so forget it
; and buy into the fresh one before ascending again.
Ascended(c, from) {
    global counts, ascGained, popupBtn, maxed, levels, popupOff, popupNode, treeMap, btnOff, layoutMap, fitCount, upgradeState
    global nextUpgrade, retries, waitingFor, waitCost, liveStale, ascTrusted
    ascGained += c.asc - from
    popupBtn := "", popupOff := "", popupNode := ""   ; the tree resets and the node moves
    maxed := Map(), levels := Map()   ; ...and every skill goes back to level 0
    treeMap := Map(), btnOff := Map(), layoutMap := Map(), fitCount := 0, upgradeState := ""
    nextUpgrade := 0, retries := 0    ; buy into the fresh tree before trying to ascend again
    waitingFor := "", waitCost := "", noted.Clear()
    counts := c, ascTrusted := c.asc
    ShowCounts()
    Log(Format("ascended -> {}/{} (rebirths {}/{})", c.asc, c.ascMax, c.reb, c.rebMax))
    if running
        ascLog.Push([A_TickCount, ascGained])
    TrackRebirths(c, true)            ; rebirths go back to 0: a new starting point, not a loss
    if cfg.notifyAscend && CanPost() && SendReport("ascend")
        liveStale := true             ; the live status message moves below it next time
    return "ASCENSION seen: " Obj(c) " - tree memory cleared"
}

; At 100/100 you can still ascend for 2500 rebirths: rebirths, level and money go, the
; money becomes Ascend Credits, the count stays at 100 and the Ascension tree is kept
; (the game's manual, skills-and-progress.md; not seen live yet). So there it's the
; rebirths that tell: near the cap, then near 0 in 3 reads in a row (buys cost far less,
; and a misread doesn't last 3). st = capRun. True when an ascension shows.
CapStep(st, c) {
    if c.asc < c.ascMax {
        st.peak := 0, st.low := 0
        return false
    }
    if c.reb >= c.rebMax * 0.9
        st.peak := c.reb, st.low := 0
    else if !st.peak || c.reb > c.rebMax * 0.1
        st.low := 0
    else if ++st.low >= 3 {
        st.peak := 0, st.low := 0
        return true
    }
    return false
}

; Ascended at 100/100: counted and reported like any other, but the tree is kept, so
; nothing is forgotten or bought again.
AscendedAgain(c) {
    global counts, ascGained, liveStale
    ascGained++
    TrackRebirths(c)                      ; (the drop itself was confirmed by the reads before)
    counts := c
    ShowCounts()
    Log(Format("ascended -> {}/{} again (rebirths {}/{})", c.asc, c.ascMax, c.reb, c.rebMax))
    if running
        ascLog.Push([A_TickCount, ascGained])
    if cfg.notifyAscend && CanPost() && SendReport("ascend", {text: "Ascended again at " c.asc "/" c.ascMax
        . ": the count stays there, and your money became Ascend Credits."})
        liveStale := true
    return "ASCENSION seen at the cap: " Obj(c)
}

; The day panel on the left, under TEAM / SOLO: "Day 75", the TIME LEFT / ALIVE
; timers, sometimes a progress bar, then the phase: "DAY" (no mob spawns, so the
; rates drop), "NIGHT - <difficulty> ..." (spawns) or "ECLIPSE - ..." (an event in the
; day, with spawns). Read in dark mode (light mode misses it); the phase line has to
; sit under the "Day N" line at its left edge, so chat text can't pass for it. The
; night type after it ("BLITZKRIEG", "EASY", "NIGHTMARE") is coloured and by
; brightness sits on the dark mode's threshold, so the panel is read a second time
; in the helper's "colour" mode (all hues alike): 28 of 28 debug shots of 11/29 gave
; the type that way, where dark mode got the "Day N" line the colour read missed on
; 3 red-tinted ones. Both reads together: day, phase and type on all of them.
ReadPhase() {
    global phase, phaseNote, phaseDetail, phaseDay, phaseSince, phaseSeen, lowReads, lowDayFloor, lowDayCheck, dayDoubt
    static panel := [0.008, 0.326], lastWide := 0, cutDay := "", cutN := 0     ; cut..: a day that may have lost its last digit, and its reads in a row
    dayDoubt := false
    if !Client(&cx, &cy, &cw, &ch)
        return false
    res := PhaseAt(panel, cx, cy, cw, ch)
    ; Not where it was: the panel can move (user, 11/29), so look down the whole left
    ; side once (at most every 30 s), and read it properly where it turned up.
    if !res && A_TickCount - lastWide >= 30000 {
        lastWide := A_TickCount
        if (w := PhaseFromLines(Ocr(cx, cy + ch * 0.05, cw * 0.25, ch * 0.85, "dark", 1))) {
            was := panel
            panel := [(w.at.x - 16 * cw / 2560 - cx) / cw, (w.at.y - 25 * ch / 1440 - cy) / ch]
            Log(Format("day panel: found at {},{} (was looked for at {},{})", w.at.x, w.at.y
                , Round(cx + was[1] * cw + 16 * cw / 2560), Round(cy + was[2] * ch + 25 * ch / 1440)))
            res := PhaseAt(panel, cx, cy, cw, ch) || w
        }
    }
    if !res {
        lowReads := 0
        ; unreadable for 2 minutes (menus, a flash, the panel hidden): unknown from then on
        if phase != "" && A_TickCount - phaseSeen > 120000 {
            Log("day panel: can't read the day for 2 minutes - day / night unknown until it can")
            phase := "", phaseNote := "", phaseDetail := "", phaseSince := 0
            PhaseMark("?", "")
        }
        return false
    }
    ; "Day 7" right after day 70-79 is nearly always a lost digit (12/01 11:56, 12/02 09:44),
    ; and two in a row would leave a good room: it takes 4 reads that agree (DayCutReads).
    if DayCutShort(res.day, phaseDay) {
        cutN := res.day = cutDay ? cutN + 1 : 1, cutDay := res.day
        if cutN < (need := DayCutReads(res.day, phaseDay, DiedLately())) {
            Trace(Format("day panel: Day {} right after Day {} - a lost digit? ({} of {} reads)", res.day, phaseDay, cutN, need))
            dayDoubt := true, phaseSeen := A_TickCount
            return true
        }
        lowReads := 1                    ; (confirmed: the next line makes it 2, enough for the low-day restart)
    }
    cutDay := "", cutN := 0
    ; What it sees, in the log: on the first read and whenever the day or phase changes
    ; (or the word after a Darkest Night: "Darkest Night - Fourth").
    if res.day != phaseDay || res.phase != phase || res.note != "" && res.note != phaseNote
        || res.detail != "" && res.detail != phaseDetail {
        type := res.note != "" ? res.note : res.phase = phase ? phaseNote : ""
        det := res.detail != "" ? res.detail : res.phase = phase && res.day = phaseDay ? phaseDetail : ""
        Log(Format("day panel: Day {}  ·  {}{}  ·  {}", res.day, res.phase
            , type != "" ? " (" type (det != "" ? " - " det : "") ")" : ""
            , res.phase = "Day" ? "no spawns" : "spawns"))
    }
    phaseSeen := A_TickCount
    lowReads := res.day < cfg.rejoinDay ? lowReads + 1 : 0
    if lowReads = 1 && cfg.lowDayRestart && cfg.autoRejoin && !(lowDayFloor && res.day >= lowDayFloor)
        Log(Format("low day: Day {} is below the start day {} - checking it again in 3 s, then restarting{}"
            , res.day, cfg.rejoinDay, res.phase = "Night" ? " once it's day (MAIN MENU only works in the day)" : ""))
    ; The first look after a low-day restart's walk: the day the new room began on.
    ; Still low (the lobby only goes so far: 65 is its last start day) = don't restart
    ; again while the day stays at or above it, or it would go round in circles.
    if lowDayCheck && !rj.on && rj.deployed {
        lowDayCheck := false
        lowDayFloor := res.day < cfg.rejoinDay ? res.day : 0
        if lowDayFloor
            Problem(Format("low-day restart: the new room began on day {}, still below the start day {} - "
                . "no more restarts unless the day drops below {}", res.day, cfg.rejoinDay, res.day))
        else
            Log(Format("low-day restart: the new room is on day {}", res.day))
    }
    ; A new phase, or a new day (a new room, or the run reset to day 1, can stay
    ; night): the type read before doesn't carry over (a day-70 Blitzkrieg must
    ; not label the next room's night).
    if res.day != phaseDay && res.phase = phase
        phaseNote := "", phaseDetail := ""
    if res.phase != phase {
        Trace(Format("phase: {} -> {} (day {}{})", phase = "" ? "unknown" : phase, res.phase, res.day, res.note != "" ? ", " res.note : ""))
        phaseSince := phase = "" ? 0 : A_TickCount
        phaseNote := "", phaseDetail := ""
    } else if res.note != "" && res.note != phaseNote && phaseNote != ""
        Trace(Format("phase: {} type {} -> {}", phase, phaseNote, res.note))
    phase := res.phase, phaseDay := res.day
    if res.note != ""                    ; (a read without the type keeps the one we had)
        phaseNote := res.note
    if res.detail != ""
        phaseDetail := res.detail
    PhaseMark(SubStr(phase, 1, 1), phaseDay, phaseNote)
    DeathCheck(cx, cy, cw, ch)
    return true
}

; day is prev with its last digits gone (7 after 75, 1 after 15).
DayCutShort(day, prev) => prev != "" && StrLen(day) < StrLen(prev) && SubStr(prev, 1, StrLen(day)) = String(day)

; How many reads such a day takes. Day 1 is what a reset gives (day 7 or 12 never is), and
; a day with AUTO SKIP lasts about 20 s, too short for 4 reads: 2 do when the character
; was just seen dead, or when it would have to be two lost digits at once (1 after 122).
DayCutReads(day, prev, died) => day = 1 && (died || StrLen(prev) >= 3) ? 2 : 4

; You died: the game's "Revive?" window in the middle of the screen ("You died!
; Revive now, or stay a ghost until the night ends.", Revive R$ / Free Revive).
; Logged once per death, nothing clicked (user, 12/01: on 12/01 the character died
; 5 times ~30 s into the day-71 night, and each time the room went back to day 1).
; Looked for on each day panel read outside the day (nothing spawns then); both OCR
; modes read the window on the 08:07 shot, and nothing like it on the others.
DeathCheck(cx, cy, cw, ch) {
    global diedAt
    static dead := 0, missed := 0
    if phase = "Day" {
        dead := 0, missed := 0
        return
    }
    text := OcrText(cx + cw * 0.38, cy + ch * 0.32, cw * 0.24, ch * 0.2, "dark", 2)
    if IsDeathText(text) {
        missed := 0
        if !dead {
            dead := diedAt := A_TickCount
            Log(Format("died on Day {}  ·  {}{} - the game's Revive window is up (left alone)"
                , phaseDay, phase, phaseNote != "" ? " (" phaseNote ")" : ""))
            Trace("death: revive window text: " StrReplace(Trim(text, "`n"), "`n", " | "))
        }
    } else if dead && ++missed >= 2 {        ; (two reads in a row without it: gone)
        Trace("death: the Revive window is gone (" FmtDuration((A_TickCount - dead) / 1000) " after it came up)")
        dead := 0, missed := 0
    }
}

; (The tech tree's popup covers part of it: "evive now," and "ghost unfil tie night en" on 12/02.)
IsDeathText(text) => RegExMatch(text, "i)\byou\s*died\b|evive\s*now\b|\bstay\s*a\s*ghost\b|\bg?host\s+un\w+\s+\w+\s+night")

; The day panel read at its spot (client fractions of the region's top-left; the
; region is the panel's size at 1440p, 390x260 px, scaled): dark and colour reads.
PhaseAt(panel, cx, cy, cw, ch) {
    x := cx + panel[1] * cw, y := cy + panel[2] * ch
    lines := Ocr(x, y, cw * 0.152, ch * 0.18, "dark", 2)
    for l in Ocr(x, y, cw * 0.152, ch * 0.18, "colour", 2)
        lines.Push(l)
    return PhaseFromLines(lines)
}

; {phase, day, note, at} from the OCR lines of the day panel, or "" when it isn't
; there. note = the night type (NightType), "" if none read; at = the "Day N" line.
; A "Day N" line only counts with the phase line under it, in the same column (3
; to 12 of its line heights down: the progress bar can sit between them), so the
; Rewards panel's own "Day 1" and chat text can't pass for it. Of several phase
; lines (the dark and the colour read), the one that gave a type wins.
PhaseFromLines(lines) {
    best := ""
    for dl in lines {
        if !RegExMatch(dl.text, "^\W*Day\s*([0-9OoIil|SsBZz]{1,4})\W*$", &dm) || (day := DayNumber(dm[1])) = ""
            continue
        for l in lines {
            ; (case matters: "Day 75" is the header, "DAY" the phase)
            if l.y < dl.y + dl.h * 3 || l.y > dl.y + dl.h * 12 || Abs(l.x - dl.x) > 40
                || !RegExMatch(l.text, "^\W*(DAY|NIGHT|NIGH|IGHT|ECLIPSE|ECLIP|INTERMISSION|INTERMISS\w*|\w?NTERMISSION)\b\s*(.*)$", &m)
                continue
            ; INTERMISSION (between phases; seen 11/30 from 11:44, also as a room starts on
            ; day 1) counts as day (user, 11/30): no spawns, and MAIN MENU works then.
            inter := InStr(m[1], "TERMIS")
            p := inter ? "Day" : SubStr(m[1], 1, 1) = "E" ? "Eclipse" : m[1] = "DAY" ? "Day" : "Night"
            r := {phase: p, day: day, note: inter ? "Intermission" : p = "Day" ? "" : NightType(m[2])
                , detail: p = "Day" ? "" : NightDetail(m[2]), at: dl}
            if !best || best.note = "" && r.note != ""
                best := r
        }
    }
    return best
}

; The day number as OCR read it: "Day 1" comes out "Dayi" (11/29 16:37: the macro
; couldn't see day 1), so 1 also from i / l / I / |, 0 from O, 5 from S, 8 from B, 2 from Z.
DayNumber(s) {
    s := RegExReplace(s, "[Oo]", "0"), s := RegExReplace(s, "[Iil|]", "1"), s := RegExReplace(s, "[Ss]", "5")
    s := RegExReplace(s, "B", "8"), s := RegExReplace(s, "[Zz]", "2")
    return RegExMatch(s, "^\d{1,4}$") ? Integer(s) : ""
}

TitleCase(s) => RegExReplace(s, "(\w+)", "$T1")

; The night type from what follows "NIGHT -" / "ECLIPSE -" on the panel ("BLITZKRIEG",
; "BRUTAL • DAWN", "DARKEST NIGHT - FOURTH", "ARtvlAGEDDON" as OCR read it): one of the
; types seen in the game, allowing for OCR slips; else its first word; "" if none.
NightType(rest) {
    s := StrUpper(Trim(RegExReplace(rest, "^[-–·•.\s]+"), " -–·•."))
    if s = ""
        return ""
    if InStr(s, "DARKEST")
        return "Darkest Night"
    RegExMatch(s, "^[A-Z0-9]+", &w)
    word := w ? w[0] : ""
    ; The same word with OCR's stray marks taken out of it ("NIGHN.DARE"), and the M it
    ; reads as IVI put back ("ARIVIAGEDDC)N": both 12/01).
    RegExMatch(s, "^[^\s\-–·•]+", &w)
    whole := StrReplace(RegExReplace(w ? w[0] : "", "[^A-Z0-9]"), "IVI", "M")
    for v in [whole, word]
        for t in ["Blitzkrieg", "Mild", "Easy", "Normal", "Hard", "Brutal", "Nightmare", "Armageddon"] {
            u := StrUpper(t)
            if v = u || StrLen(v) >= 4 && Abs(StrLen(v) - StrLen(u)) <= 3 && Lev(v, u) <= Max(1, StrLen(u) // 3)
                || StrLen(v) >= 4 && SubStr(u, 1, StrLen(v)) = v     ; (the start of one: "NIGHTM")
                return t
        }
    ; The tags after the type ("NIGHTMARE • NOON CRIMSON"): first only when the type
    ; itself didn't read ("NIGHT • • NOON AMBER", 12/01), so no type then.
    for t in ["DAWN", "NOON", "DUSK", "MIDNIGHT", "AMBER", "CRIMSON", "INDIGO", "VIOLET"]
        if Lev(whole, t) <= Max(1, StrLen(t) // 4)
            return ""
    ; Some other type: only a clean word of 4+ letters, so a scrap of OCR ("Nc" on
    ; 11/29 19:09, half of NIGHTMARE) doesn't become a night type on the charts.
    return RegExMatch(word, "^[A-Z]{4,}$") ? TitleCase(StrLower(word)) : ""
}

; The word after a Darkest Night ("DARKEST NIGHT - FOURTH" -> "Fourth"), for the log
; and the status (user, 11/30); "" for any other night. Kept out of the night type,
; so the charts still put every Darkest Night together.
NightDetail(rest) {
    if !RegExMatch(StrUpper(rest), "DARKEST\W*NIGHT[\s\-–·•.:]+([A-Z]{3,})\b", &d)
        return ""
    return TitleCase(StrLower(d[1]))
}

; Low-day restart: on a day below the start day (two panel reads in a row agreeing),
; in the day or an eclipse (MAIN MENU only works then), press MAIN MENU and walk the
; menus into a new room, the same walk as after a disconnect but leaving even a
; private room. Never in the middle of buying, and at most once every 10 minutes.
LowDayStep() {
    global lowDayNext, lowReads, lowDayCheck, rj
    static lastWhy := ""
    if rj.on || phaseDay = "" || lowReads < 2 || phaseDay >= cfg.rejoinDay || A_TickCount - phaseSeen > 30000
        return (lastWhy := "", false)    ; (not a confirmed low day: nothing to say)
    ; A confirmed low day it isn't acting on: say why in the log, once per reason.
    why := !(cfg.lowDayRestart && cfg.autoRejoin) ? "the low-day restart" (cfg.autoRejoin ? "" : " (or rejoin)") " is switched off"
        : lowDayFloor && phaseDay >= lowDayFloor ? "the last restart's new room also began low (day " lowDayFloor ") - only a lower day restarts again"
        : A_TickCount < lowDayNext ? "the last try was under " (lowDayNext - A_TickCount > 130000 ? "10" : "2") " minutes ago - next try in " FmtDuration((lowDayNext - A_TickCount) / 1000)
        : phase != "Day" && phase != "Eclipse" ? "it's " StrLower(phase) " - waiting for the day (MAIN MENU only works in the day)"
        : upgradeState = "progress" ? "an upgrade pass is buying - restarting once it's done"
        : ""
    if why != "" {
        key := RegExReplace(why, " - next try in .*")
        if key != lastWhy
            Log(Format("low day: Day {} is below the start day {}, not restarting yet: {}", phaseDay, cfg.rejoinDay, why))
        lastWhy := key
        if InStr(why, "waiting for the day")
            SetStatus(Format("Day {} is below the start day {}: waiting for the day to restart", phaseDay, cfg.rejoinDay))
        return false
    }
    lastWhy := ""
    sc := TraceScope("LowDayStep", Format("day {} ({}), start day {}", phaseDay, phase, cfg.rejoinDay))
    lowDayNext := A_TickCount + 120000   ; (a failed try waits 2 minutes)
    Log(Format("low day: day {} is below the start day {} and it's {} - MAIN MENU, then a new room"
        , phaseDay, cfg.rejoinDay, phase = "Day" ? "day" : "an eclipse"))
    DebugShot("low_day_" phaseDay)       ; (what it saw: on 11/29 19:11 a reset to day 1 left no picture)
    return sc.Ret(GoToNewRoom(Format("low-day restart (day {}, start day {})", phaseDay, cfg.rejoinDay)))
}

; MAIN MENU, then the rejoin walk into a new room at the start day, leaving even a
; private room (rj.newRoom). For the low-day restart and "New room" from Discord.
; Only works in the day (or an eclipse). True once the menus are up and the walk began.
; "New room" asked from Discord (newRoomAsk): tried in the day; if the title screen
; doesn't come up (12/02 11:36: a box was over the game, and nobody was told) it says
; so and tries again in the next day, or after 10 minutes, 3 times in all.
NewAsk() => {on: false, tries: 0, night: false, next: 0}

NewRoomStep() {
    global newRoomAsk
    a := newRoomAsk
    if !a.on || rj.on
        return false
    if phase = "Night" {
        a.night := true
        return false
    }
    if upgradeState = "progress" || a.tries && !a.night && A_TickCount < a.next
        return false
    Log("new room: asked from Discord - MAIN MENU, then a new room" (a.tries ? " (try " a.tries + 1 " of 3)" : ""))
    if GoToNewRoom("asked from Discord") {
        a.on := false
        return true
    }
    if aborting || !running              ; (you took over: that wasn't a try)
        return false
    a.tries++, a.night := false, a.next := A_TickCount + 600000
    a.on := a.tries < 3
    Problem("new room (asked from Discord): try " a.tries " of 3 didn't get to the title screen")
    SendReport("rejoin", {title: "New room didn't work", failed: true
        , text: "I pressed MAIN MENU but the title screen didn't come up." (a.on
            ? " I'll try again in the next day, or in 10 minutes (try " a.tries + 1 " of 3)."
            : " That was the last of 3 tries. Reload Roblox gets into a new room another way.")})
    return false
}

GoToNewRoom(why) {
    global lowReads, lowDayCheck, lowDayNext, rj
    SetStatus("New room: going to the title screen")
    CloseTree()
    CloseChat("MAIN MENU doesn't work while it's open")
    if !(b := FindMainMenu()) {
        NoteProblem("lowday", "new room: can't find the MAIN MENU button (top left)")
        DebugShot("no_main_menu")
        return false
    }
    ClickAt(b.x, b.y)
    Sleep 150
    if !aborting && CursorStuck(b.x, b.y) && FreeMouse("MAIN MENU") = "freed"
        ClickAt(b.x, b.y)
    loop 12 {
        Sleep 1000
        if aborting || !running
            return false
        ParkCursor()                     ; (off MAIN MENU: in the menus from here on, or about to be)
        if (p := MenuPlan(MenuLines("light"), NewRejoin())).kind != "" {
            Trace("new room: the " p.kind " screen is up after " A_Index " s")
            StartRejoin(why, 0)
            rj.newRoom := true
            lowReads := 0, lowDayCheck := true
            lowDayNext := A_TickCount + 600000
            return true
        }
    }
    NoteProblem("lowday", "new room: pressed MAIN MENU but the title screen didn't come up (night after all? chat open?)")
    DebugShot("main_menu_no_title")
    return false
}

; The game's MAIN MENU button, top left under Roblox's buttons ({x, y} of its middle).
; Its grey reads in one OCR mode or the other, depending on what's behind it.
FindMainMenu() {
    if !Client(&cx, &cy, &cw, &ch)
        return ""
    for mode in ["light", "dark"]
        for l in Ocr(cx, cy, cw * 0.15, ch * 0.12, mode, 2)
            if RegExMatch(l.text, "i)^\W*MAIN\s*MENU\W*$")
                return {x: MidX(l), y: MidY(l)}
    return ""
}

; A change of phase, day or night type, for the chart (only while running, never
; twice the same). Entries: [tick, "D"/"N"/"E"/"?", day, night type].
PhaseMark(code, day, type := "") {
    if !running
        return
    if phaseLog.Length && (l := phaseLog[phaseLog.Length])[2] = code && l[3] = day && (l.Length >= 4 ? l[4] : "") = type
        return
    phaseLog.Push([A_TickCount, code, day, type])
    if phaseLog.Length > 3000
        phaseLog.RemoveAt(1)
}

; A phaseLog entry's night type as one word for the files ("Darkest_Night", "-" if none).
PhaseTypeTok(p) => p.Length >= 4 && p[4] != "" ? StrReplace(p[4], " ", "_") : "-"

; For the status update: "Day 75 · Night (Blitzkrieg) · 3m 10s in".
PhaseText() {
    if phase = ""
        return phaseSeen ? "can't read the day panel right now" : "not read yet"
    s := (phaseDay != "" ? "Day " phaseDay "  ·  " : "") phase (phaseNote != "" ? " (" phaseNote (phaseDetail != "" ? " - " phaseDetail : "") ")" : "")
    s .= phase = "Day" ? "  ·  no spawns" : "  ·  spawns"
    if phaseSince
        s .= "  ·  " FmtDuration((A_TickCount - phaseSince) / 1000) " in"
    return s
}

; Adds up the rebirths earned this run for the rates. Only increases count:
; spending rebirths on upgrades or ascending lowers the number without being a
; loss. A big jump either way is usually a misread, so it only counts once the
; next reading agrees with it.
TrackRebirths(c, reset := false) {
    global rebGained, lastReb, lastRebAt, pendingReb, lastGainAt
    if !running || c.reb > c.rebMax
        return
    now := A_TickCount
    if reset || c.reb >= c.rebMax            ; a fresh start, or full: not stuck either way
        lastGainAt := now
    if lastReb != "" && !reset {
        d := c.reb - lastReb
        if Abs(d) > (lim := RebJumpLimit(now)) {
            up := d > 0
            agrees := pendingReb != "" && (pendingReb > lastReb) = up
                && (up ? c.reb >= pendingReb - Max(5, pendingReb // 20)
                       : c.reb <= pendingReb + RebJumpLimit(now))
            if !agrees {
                Trace(Format("rebirths: {} -> {} is a jump of {} (limit {}) - held until the next read agrees", lastReb, c.reb, d, Round(lim)))
                pendingReb := c.reb
                return
            }
            Trace(Format("rebirths: the jump to {} was confirmed by the next read", c.reb))
        }
        if d > 0
            rebGained += d, lastGainAt := now
        if d != 0
            Trace(Format("rebirths: {} -> {} ({:+d}), earned this run {}", lastReb, c.reb, d, rebGained))
    }
    pendingReb := "", lastReb := c.reb, lastRebAt := now
    rateLog.Push([now, rebGained])
    if rateLog.Length > 5000
        rateLog.RemoveAt(1)
}

; How much the rebirths can change between two readings before it looks like a misread.
RebJumpLimit(now) {
    span := now - startTick
    perMs := span > 60000 ? rebGained / span : 0
    return Max(50, 3 * perMs * (now - lastRebAt))
}

; Rebirth and ascension rates for this run (or the last one, once stopped).
Rates() {
    endT := running ? (paused ? pauseStart : A_TickCount) : stopTick
    mins := startTick ? (endT - startTick) / 60000 : 0
    r := {mins: mins, rebMin: "", recentMin: "", ascMin: "", perAsc: ""}
    if mins < 1
        return r
    r.rebMin := rebGained / mins
    r.ascMin := ascGained / mins
    ; the last 15 minutes, once the run is long enough for that to differ
    if mins >= 20 {
        for s in rateLog
            if s[1] >= endT - 15 * 60000 {
                if endT - s[1] >= 5 * 60000
                    r.recentMin := (rebGained - s[2]) / ((endT - s[1]) / 60000)
                break
            }
    }
    if ascLog.Length >= 2
        r.perAsc := (ascLog[ascLog.Length][1] - ascLog[1][1]) / 1000 / (ascLog[ascLog.Length][2] - ascLog[1][2])
    else if ascGained
        r.perAsc := mins * 60 / ascGained
    return r
}

; Rebirths the next ascension needs with n done: the popup's "Need N rebirths" was
; 25 for each one done every time (2100 at 84 ... 2200 at 88; 2475 at 99 fits the 2500 cap).
; At 100 it's 2500 each time (the game's manual), which this gives too. The very first: 10.
AscCost(n) => n ? 25 * n : 10

; Seconds to the next ascension and to the last one, from the rebirths still needed
; and the rate (r = Rates()): the last 15 minutes' for the next, the whole run's for
; the rest. "" = no rate yet. (It used to go by the average time per ascension: 12/01
; 20:40 it said 22 min with the button ready.)
AscEta(c, r) {
    e := {next: "", all: ""}
    if !IsObject(c) || r.rebMin = "" || r.rebMin <= 0
        return e
    e.next := Max(0, AscCost(c.asc) - c.reb) / (r.recentMin != "" && r.recentMin > 0 ? r.recentMin : r.rebMin) * 60
    if c.asc >= c.ascMax                 ; (at 100/100 only the next one is left to tell)
        return e
    after := 0
    loop c.ascMax - c.asc - 1
        after += AscCost(c.asc + A_Index)
    e.all := e.next + after / r.rebMin * 60
    return e
}

FmtRate(v) => v = "" ? "-" : v >= 100 ? String(Round(v)) : RegExReplace(Round(v, v >= 10 ? 1 : 2), "\.?0+$")

FmtDuration(sec) {
    if sec = ""
        return "-"
    sec := Round(sec)
    return sec >= 3600 ? Format("{}h {:02}m", sec // 3600, Mod(sec, 3600) // 60)
         : Format("{}m {:02}s", sec // 60, Mod(sec, 60))
}

; The Graphs window (user, 12/01: graphs in the macro itself, not the browser).
; Pictures the helper draws at the window's size: this run's rate chart (the one
; Discord gets), and from the daily logs + the run history (UfGraphs): rebirths,
; time per ascension, the in-game day through a date, and a day-by-day history.
; The picture area is 960x520 window units; Windows' scaling makes that 1200x650
; pixels at 125%, the size the helper is asked for, so nothing gets stretched.
OpenGraphs(*) {
    if !ui.HasProp("graphs")
        BuildGraphs()
    ui.graphs.Show()
    if gr.kind = ""
        gr.kind := startTick && rateLog.Length >= 2 || FileExist(LAST_RUN_FILE) ? "run" : "history"
    GraphShow(gr.kind)
}

BuildGraphs() {
    g := Gui("-MaximizeBox", "Unsungfield graphs")
    g.BackColor := TH.bg
    g.MarginX := 0, g.MarginY := 0
    g.SetFont("s10 c" TH.text, "Segoe UI")
    g.OnEvent("Close", (*) => ui.graphs.Hide())
    g.OnEvent("Escape", (*) => ui.graphs.Hide())
    ui.graphs := g, ui.gTabs := Map()
    x := 20
    for t in [["run", "This run"], ["rebirths", "Rebirths"], ["asc", "Ascensions"], ["days", "Day progress"], ["history", "History"]] {
        b := g.Add("Text", Format("x{} y14 w116 h34 Center 0x200 Background{}", x, TH.line), t[2])
        b.SetFont("s10 norm c" TH.text)
        b.OnEvent("Click", GraphShow.Bind(t[1]))
        ui.gTabs[t[1]] := {ctl: b, grp: Hoverable([b], TH.line, TH.lineHi)}
        x += 122
    }
    ; on the right: the range (rebirths / ascensions / history) or the date (day
    ; progress), then Refresh
    ui.gRange := g.Add("DropDownList", "x640 y19 w170 Choose1", ["Everything", "Last 7 days", "Last 30 days"])
    ui.gRange.OnEvent("Change", GraphOption)
    ui.gDate := g.Add("DropDownList", "x640 y19 w170")
    ui.gDate.OnEvent("Change", GraphOption)
    r := g.Add("Text", "x820 y14 w160 h34 Center 0x200 Background" TH.accent, "Refresh")
    r.SetFont("s10 bold c" TH.onAccent)
    r.OnEvent("Click", (*) => GraphShow(gr.kind))
    Hoverable([r], TH.accent, TH.accentHi)
    g.Add("Text", "x20 y60 w960 h520 Background" TH.card)
    ui.gPic := g.Add("Picture", "x20 y60 w960 h520")
    ui.gMsg := g.Add("Text", "x20 y588 w960 h20 Background" TH.bg)
    ui.gMsg.SetFont("s9 c" TH.dim)
    g.Show("w1000 h616 Hide")
}

GraphShow(kind, *) {
    gr.kind := kind
    for k, t in ui.gTabs {
        on := k = kind
        t.grp.normal := on ? TH.accent : TH.line, t.grp.hi := on ? TH.accentHi : TH.lineHi
        t.ctl.SetFont(on ? "bold c" TH.onAccent : "norm c" TH.text)
        PaintGroup(t.grp, false)
    }
    ui.gRange.Visible := kind = "rebirths" || kind = "asc" || kind = "history"
    ui.gDate.Visible := kind = "days"
    ui.gMsg.Value := "Drawing..."
    GraphDrawSoon()
}

GraphOption(*) {
    gr.range := ["all", "7", "30"][ui.gRange.Value]
    if ui.gDate.Value && ui.gDate.Value <= gr.dates.Length
        gr.date := gr.dates[ui.gDate.Value]
    GraphShow(gr.kind)
}

; Between the main loop's steps (a step may be using the helper): once nothing is
; acting. (Not left to the loop itself: with this window in front, Roblox isn't
; the active window and the loop takes no steps.)
GraphDrawSoon() {
    global acting
    if acting
        return SetTimer(GraphDrawSoon, -200)
    acting := true
    try DrawGraph()
    finally acting := false
}

DrawGraph() {
    if !ui.HasProp("graphs")
        return
    s := A_ScreenDPI / 96
    DirCreate(WORK_DIR)
    png := WORK_DIR "\graph" A_TickCount ".png", r := "", note := ""
    try {
        if gr.kind = "run" {
            have := startTick && rateLog.Length >= 2
            if !have && !FileExist(LAST_RUN_FILE)
                return GraphNote("No run to chart yet: start the macro and give it a few minutes of reading the counts.", true)
            data := WORK_DIR "\graph_run.txt"
            if have
                WriteChartData(data)
            else
                FileCopy(LAST_RUN_FILE, data, 1)
            r := Helper("chart", data, png)
            try FileDelete(data)
            note := have ? (running ? "This run so far" : "The last run") : "The last run, as saved"
        } else {
            r := Helper("graph", gr.kind, png, Round(960 * s), Round(520 * s), Round(s, 3)
                , gr.kind = "days" ? gr.date : gr.range, LOG_DIR, LOG_FILE, HISTORY_FILE, running ? 1 : 0)
            if RegExMatch(r, "dates=([\d,-]*)", &m)
                GraphDates(m[1])
            note := gr.kind = "rebirths" ? "From the run history (data\unsungfield_history.csv)" : "From the macro's daily logs (data\logs, the last 7 days)"
        }
    } catch as e
        r := "ERROR " e.Message
    if SubStr(Trim(r, " `r`n"), 1, 2) != "OK" || !FileExist(png) {
        why := Trim(r, " `r`n") = "" ? "no answer from the helper" : Trim(r, " `r`n")
        try FileDelete(png)
        return GraphNote("Couldn't draw it (" why ")", true)
    }
    PngSize(png, &pw, &ph)
    if !pw
        pw := Round(960 * s), ph := Round(520 * s)
    w := Round(pw / s), h := Round(ph / s)
    ui.gPic.Value := "*w" pw " *h" ph " " png
    ui.gPic.Move(20 + Max(0, (960 - w) // 2), 60 + Max(0, (520 - h) // 2), w, h)
    ui.gPic.Visible := true
    if gr.file != "" && gr.file != png
        try FileDelete(gr.file)
    gr.file := png
    GraphNote(note "  ·  drawn at " FormatTime(, "HH:mm:ss") "  ·  Refresh for newer numbers")
}

GraphNote(text, clear := false) {
    if clear
        ui.gPic.Visible := false
    ui.gMsg.Value := text
}

; The dates the logs have day readings for (newest first), into the date list.
GraphDates(list) {
    dates := list = "" ? [] : StrSplit(list, ",")
    same := dates.Length = gr.dates.Length
    for i, d in dates
        if same && d != gr.dates[i]
            same := false
    if same
        return
    gr.dates := dates
    ui.gDate.Delete()
    names := []
    for d in dates
        names.Push(FormatTime(StrReplace(d, "-") "000000", "ddd d MMM yyyy"))
    ui.gDate.Add(names)
    pick := 1
    for i, d in dates
        if d = gr.date
            pick := i
    if dates.Length
        ui.gDate.Choose(pick), gr.date := dates[pick]
}

; A PNG's width and height (its IHDR chunk), 0 if it can't be read.
PngSize(path, &w, &h) {
    w := 0, h := 0
    try {
        f := FileOpen(path, "r")
        f.Seek(16)
        b := Buffer(8)
        f.RawRead(b, 8)
        f.Close()
        w := (NumGet(b, 0, "UChar") << 24) | (NumGet(b, 1, "UChar") << 16) | (NumGet(b, 2, "UChar") << 8) | NumGet(b, 3, "UChar")
        h := (NumGet(b, 4, "UChar") << 24) | (NumGet(b, 5, "UChar") << 16) | (NumGet(b, 6, "UChar") << 8) | NumGet(b, 7, "UChar")
    }
}

; The current run's chart data, kept on disk (every minute while running, and at the
; stop), so the chart can still be opened after the macro is closed and started again.
SaveRunData() {
    if !startTick || rateLog.Length < 2
        return
    try {
        WriteChartData(LAST_RUN_FILE ".tmp")
        FileMove(LAST_RUN_FILE ".tmp", LAST_RUN_FILE, 1)
    }
}

; The chart's data for the helper: seconds since the start, rebirths earned / ascensions so far.
WriteChartData(path) {
    endT := running ? (paused ? pauseStart : A_TickCount) : stopTick
    s := "end " Round((endT - startTick) / 1000) "`n"
    for p in rateLog
        s .= "r " Round((p[1] - startTick) / 1000) " " p[2] "`n"
    for p in ascLog
        s .= "a " Round((p[1] - startTick) / 1000) " " p[2] "`n"
    for p in phaseLog                    ; day / night bands (with the night type)
        s .= "d " Round((p[1] - startTick) / 1000) " " p[2] " " (p[3] = "" ? "-" : p[3]) " " PhaseTypeTok(p) "`n"
    ; (when the run began, as a local clock time)
    s .= "start " FormatTime(DateAdd(A_Now, -Round((A_TickCount - startTick) / 1000), "Seconds"), "yyyy-MM-ddTHH:mm:ss") "`n"
    f := FileOpen(path, "w", "UTF-8-RAW")
    f.Write(s)
    f.Close()
}

; Status-type report: make sure the counts are fresh and visible, then send.
StatusReport(kind) {
    global openedTree, ascTab
    openedTree := false
    SetStatus("Sending a status update to Discord")
    if WinExist(ROBLOX) {
        if !WinActive(ROBLOX) {
            WinActivate(ROBLOX)
            WinWaitActive(ROBLOX, , 2)
            Sleep 300
        }
        ; Not while walking the menus: the tree would open over them (11/30 16:15, the
        ; lobby's buttons were then clicked through it and the walk went round in circles).
        ; The counts read last are sent instead.
        if rj.on || TreeHeld()
            Trace("status update: " (rj.on ? "rejoining" : "something covers the game") " - not opening the tech tree to read the counts")
        else if EnsureAscTab() {
            Sleep 200
            CheckCounts()
        }
        ReadPhase()
    }
    SendReport(kind)
    ; Put the tree back the way it was if only the report needed it open.
    if openedTree && !(running && (cfg.autoAscend || cfg.autoUpgrade)) {
        PressKey(cfg.key)
        ascTab := ""
    }
    openedTree := false
}

; ================================================================ game screen

; Opens the tech tree on the ASCENSION tab if it isn't already. True when it is.
EnsureAscTab() {
    global ascTab, openedTree
    if IsObject(ascTab) && TabGreen(ascTab)
        return true
    sc := TraceScope("EnsureAscTab", "remembered tab: " (IsObject(ascTab) ? Obj(ascTab) : "none"))
    if !CloseCases()                     ; (the title cases' window)
        return sc.Ret(false)
    loop 3 {
        if aborting
            return sc.Ret(false)
        t := FindAscTab()
        if !t {                         ; tree is closed
            Trace("try " A_Index ": no ASCENSION label - tree looks closed, pressing " cfg.key)
            PressKey(cfg.key)
            openedTree := true
            Sleep cfg.delay
            ; The key toggles the tree: give it time to show before pressing it again
            ; (on 11/30 10:36 three presses left it open only after the last look).
            t0 := A_TickCount
            while !aborting && A_TickCount - t0 < 1500 && !(t := FindAscTab())
                Sleep 150
            if !t
                continue
            ascTab := t
            if TabGreen(t)
                return sc.Ret(true)
            Trace("try " A_Index ": the tree opened, ASCENSION not selected - clicking it")
            ClickAt(t.x + t.w // 2, t.y + t.h // 2)
            Sleep cfg.delay
            if TabGreen(t)
                return sc.Ret(true)
            continue
        }
        ascTab := t
        if TabGreen(t)
            return sc.Ret(true)
        Trace("try " A_Index ": ASCENSION tab found but not selected - clicking it")
        ClickAt(t.x + t.w // 2, t.y + t.h // 2)
        Sleep cfg.delay
        if TabGreen(t)
            return sc.Ret(true)
    }
    DebugShot("no_asc_tab")
    return sc.Ret(false)
}

; The ASCENSION tab's label, or "" when the tree is closed.
FindAscTab() {
    if !Area(TABS_AREA, &x, &y, &w, &h)
        return ""
    lines := Ocr(x, y, w, h, "light"), sk := "", te := ""
    for l in lines {
        if RegExMatch(l.text, "i)^\W*SKILLS\W*$")
            sk := l
        else if RegExMatch(l.text, "i)^\W*TECH\W*$")
            te := l
    }
    for l in lines
        if p := InStr(l.text, "ASCENS") {
            if StrLen(l.text) <= 10 {
                Trace("FindAscTab: " Obj(l))
                return l
            }
            ; OCR joined it with the other tabs: take its share of the line.
            n := StrLen(l.text)
            t := {text: "ASCENSION", x: l.x + Round(l.w * (p - 1) / n), y: l.y, w: Round(l.w * 9 / n), h: l.h}
            Trace("FindAscTab: cut out of the joined line '" l.text "': " Obj(t))
            return t
        }
    ; ASCENSION's white letters on the green tab can be unreadable (at night, HDR off),
    ; but SKILLS and TECH (dark on white) still say the tree is open: the tab is as
    ; far right of TECH as TECH is of SKILLS (1064 / 1228 / 1395 at 1440p).
    if IsObject(sk) && IsObject(te) && te.x > sk.x {
        mid := MidX(te) + (MidX(te) - MidX(sk)), tw := Round(te.h * 7.5)
        t := {text: "ASCENSION", x: mid - tw // 2, y: te.y, w: tw, h: te.h}
        Trace("FindAscTab: no ASCENSION label, but SKILLS and TECH are there - the tab should be at " Obj(t))
        return t
    }
    Trace("FindAscTab: no ASCENSION label")
    return ""
}

; The picked tab is green, the others white. Any clear green under / beside the
; label counts (2 of 3 spots): it's 3FA058, or 4DE478 in a capture brightened by
; Windows Auto HDR.
TabGreen(t) {
    if !HdrOnCached() && PixelSearch(&gx, &gy, t.x - 14, t.y - 6, t.x + t.w + 14, t.y + t.h + 6, GREEN_TAB, 40)
        return true
    n := 0, s := ""
    for c in Pixels(t.x + t.w // 2, t.y + t.h + 4, t.x - 8, t.y + t.h // 2, t.x + t.w + 8, t.y + t.h // 2) {
        s .= " " Hex(c)
        n += ButtonKind(c) = "green"
    }
    if n >= 2
        return true
    if cfg.trace
        Trace(Format("TabGreen {},{}: not green (under / left / right of the label:{})", t.x, t.y, s))
    return false
}

; Centre of the purple Ascension node, or "" if it isn't on screen.
FindNode() {
    global popupSeen := ""
    sc := TraceScope("FindNode")
    return sc.Ret(FindNodeBody())
}

FindNodeBody() {
    if cfg.nodeX != ""
        return (p := PosAt("node")) ? {x: p.x, y: p.y, h: 999} : ""
    if !Area(TREE_AREA, &x, &y, &w, &h)
        return ""
    ; With Windows HDR on, AutoHotkey's own pixel search sees a washed-out copy of
    ; the game: the helper's HDR capture finds the node instead.
    if HdrOnCached()
        return NodeFromBoxes(x, y, w, h)
    sy := y, strays := 0
    loop 40 {
        if sy >= y + h || !PixelSearch(&fx, &fy, x, sy, x + w, y + h, PURPLE_NODE, 40) {
            Trace("no purple node in the tree area (" strays " stray purple pixels skipped)")
            return NodeFromBoxes(x, y, w, h)
        }
        ; A real node is a solid patch, not a stray pixel.
        if Near(PixelGetColor(fx, fy + 10), PURPLE_NODE, 45) && Near(PixelGetColor(fx, fy + 20), PURPLE_NODE, 45) {
            ; The first hit is the hexagon's top corner. Search back up from
            ; below for its bottom edge and click halfway between.
            if PixelSearch(&bx, &by, fx + 40, Min(fy + Round(h * 0.3), y + h), fx - 40, fy, PURPLE_NODE, 40)
                return {x: fx, y: (fy + by) // 2, h: by - fy}
            Trace("node top at " fx "," fy " but no bottom edge found")
            return {x: fx, y: fy + 30, h: 0}
        }
        strays++
        sy := fy + 1
    }
    Trace("gave up after 40 stray purple pixels")
    return NodeFromBoxes(x, y, w, h)
}

; With Windows Auto HDR boosting the game, the node isn't purple on screen (a pale
; pink): the helper's node finder knows it by its level box ("ASC 52") with the
; node's colour above it. The node's middle is ~2.4 box heights above the box's
; (2.3 boosted, 2.7 not, measured at two zooms).
; An open popup has a level box too ("LV 85/...", 112x27 at any zoom, flatter than a
; node's 48x15): that's not the node, but it tells where the popup's button is
; (popupSeen). On 12/01 it was taken for the node and the click closed the popup.
NodeFromBoxes(x, y, w, h, retried := false) {
    global popupSeen
    boxes := []
    for line in StrSplit(Helper("nodes", x, y, w, h), "`n", "`r") {
        f := StrSplit(line, "|")
        if f.Length < 6
            continue
        if IsPopupLevelBox(f[3], f[4]) {
            popupSeen := ButtonFromLevelBox(f[1], f[2], f[3])
            Trace(Format("an open popup's level box at {},{} ({}x{}): its button would be at {},{}", f[1], f[2], f[3], f[4], popupSeen.x, popupSeen.y))
        } else
            boxes.Push(f)
    }
    for f in boxes {
        if f[5] = "1" {
            bh := Integer(f[4])
            n := {x: f[1] + f[3] // 2, y: f[2] + bh // 2 - Round(bh * 2.4), h: bh * 5}
            Trace(Format("Ascension node from its level box at {},{} ({}x{}): {},{}", f[1], f[2], f[3], bh, n.x, n.y))
            return n
        }
    }
    ; Roblox draws its own cursor, and after clicking the node it sits right on the
    ; node's level box: move it off the tree (empty space left of the panels) and
    ; look once more.
    MouseGetPos(&mx, &my)
    if !retried && mx >= x && mx < x + w && my >= y && my < y + h && Client(&cx, &cy, &cw, &ch) {
        Trace(Format("no Ascension level box - the cursor is over the tree ({},{}): moving it off and looking again", mx, my))
        MouseMove cx + Round(cw * 0.08), cy + Round(ch * 0.45), 0
        Nudge()
        Sleep 150
        return NodeFromBoxes(x, y, w, h, true)
    }
    Trace("no Ascension level box either")
    return ""
}

; The level box of an open popup rather than of a node in the tree.
IsPopupLevelBox(w, h) => w >= 80 && w > h * 3.7

; The popup's button from its level box's top-left corner and width (112 px at 1440p).
ButtonFromLevelBox(x, y, w) => {x: Round(x - 44 * w / 112), y: Round(y + 174 * w / 112)}

; Finds the "Max every other skill first" button of the popup that opened
; after clicking the node at (nx, ny). Only the button's own words count: the
; description above it also says "Every".
LocatePopup(nx := "", ny := "") {
    if !Client(&cx, &cy, &cw, &ch)
        return ""
    ; Words alone aren't enough (a chat message can say "max every..."): the
    ; match must sit on the popup's grey bar under its purple title, and never
    ; in the chat's corner.
    sc := TraceScope("LocatePopup", nx = "" ? "" : "node at " nx "," ny)
    best := "", titles := []
    for l in Ocr(cx, cy, cw, ch, "light", 1) {
        ; The popup's own title ("Ascension", white on purple) reads well, also when
        ; the green RE-ASCEND button's words don't: the button's centre is a fixed
        ; 153 px right of the title's start and 198 px below it (checked on every
        ; saved popup, HDR and not, wherever the popup sat). The panel at the top
        ; right has the same title: PopupShown rules it out.
        if RegExMatch(l.text, "i)^\W*Ascension\W*$") && !InChat(l.x, l.y)
            titles.Push({x: l.x + 153, y: l.y + l.h // 2 + 198})
        ; (or "Need 1325 rebirths" while you can't ascend yet - the popup can open
        ; above the node then, so "205 px under the click" below misses it)
        ; (or the green "RE-ASCEND" once you can: the description's "RE-ASCEND
        ; here." fails PopupShown, and the lowest match wins anyway)
        if !RegExMatch(l.text, "i)max\s*ev|skill\s*fi|o\w{1,3}er\s*skill|need\s*\S+\s*reb|re\W{0,2}a\s?scend")
            continue
        b := {x: l.x + l.w // 2, y: l.y + l.h // 2}
        chat := InChat(b.x, b.y)
        Trace(Format("button words '{}' at {},{}{}", l.text, b.x, b.y, chat ? " - in the chat corner, ignored" : ""))
        if !chat && PopupShown(b) && (!best || b.y > best.y)
            best := b
    }
    if best
        return sc.Ret(best)
    for b in titles
        if PopupShown(b) {
            Trace("button found from the popup's title at " b.x "," b.y)
            return sc.Ret(b)
        }
    ; Text not recognised (it may change once you can ascend): the button
    ; is the bar about 205 px under the click.
    if nx = ""
        return sc.Ret("")
    b := {x: nx, y: ny + 205}
    return sc.Ret(PopupShown(b) ? b : "")
}

; Roblox's chat: the top-left corner, under the Roblox buttons.
InChat(x, y) {
    if !Client(&cx, &cy, &cw, &ch)
        return false
    return x < cx + cw * 0.22 && y < cy + ch * 0.37
}

; The Ascension popup's button is a wide light-grey bar under a purple title
; bar. Unbought skills are the same grey, so check the bar's width (well past
; its text on both sides) and the purple title, not just one grey pixel.
; (ButtonKind, not one exact grey: the bar darkens while the mouse is on it.)
; (In the game's daytime look the grey bar comes out white: then the bar is checked
; at 4 points and the title at 2, so a bright sky behind a closed popup can't pass.)
; Once the rebirths are full the bar is the green RE-ASCEND button instead: green
; counts too. The title is checked at 3 points and 1 (bar grey/green) or 2 (white)
; must be purple: the node was just clicked right above the button, so Roblox's
; white hand cursor can sit on one of them (it read F6F6F6 there).
PopupShown(b) {
    c := AscPopupPixels(b)
    l := c[1], r := c[2], t := c[3]
    purple := IsPurple(t) + IsPurple(c[6]) + IsPurple(c[7])
    kl := ButtonKind(l), kr := ButtonKind(r)
    if kl != "" && kl = kr
        ok := purple >= 1
    else
        ok := PopupButtonKind(l) = "gray" && PopupButtonKind(r) = "gray" && PopupButtonKind(c[4]) = "gray"
            && PopupButtonKind(c[5]) = "gray" && purple >= 2
    if !cfg.trace
        return ok
    Trace(Format("PopupShown {},{}: {}  (bar left {} {}, right {} {}, title {} {} / {} / {}, {} of 3 purple)", b.x, b.y, ok ? "yes" : "no"
        , Hex(l), PopupButtonKind(l) = "" ? "?" : PopupButtonKind(l), Hex(r), PopupButtonKind(r) = "" ? "?" : PopupButtonKind(r)
        , Hex(t), IsPurple(t) ? "purple" : "not purple", Hex(c[6]), Hex(c[7]), purple))
    return ok
}

; The bar's left / right end, the title, the bar again (further in) and the title again twice.
AscPopupPixels(b) => Pixels(b.x - 130, b.y, b.x + 130, b.y, b.x, b.y - 198, b.x - 100, b.y, b.x + 100, b.y, b.x + 60, b.y - 198
    , b.x + 120, b.y - 198)

; The popup is open with its button red (see WaitRedButton): white text can cover up
; to two of the bar's four points.
PopupRed(b) => PopupRedFrom(AscPopupPixels(b))
PopupRedFrom(c) => IsRedButton(c[1]) + IsRedButton(c[2]) + IsRedButton(c[4]) + IsRedButton(c[5]) >= 2
    && IsPurple(c[3]) + IsPurple(c[6]) + IsPurple(c[7]) >= 2

; C9392C, 912D23 under the mouse. (The red tint's greys stay far paler: C5918C.)
IsRedButton(c) {
    r := c >> 16 & 0xFF, g := c >> 8 & 0xFF, b := c & 0xFF
    return r >= 0x80 && r - g >= 0x50 && r - b >= 0x50 && Abs(g - b) <= 0x28
}

ReadCounts() {
    if !Area(PANEL_AREA, &x, &y, &w, &h)
        return ""
    ; "counts" = OCR, plus the numbers read again against the game's pixel font,
    ; where OCR can't tell 8 from 5 (both look like S): "REBIRTHS 82/2500" lines
    ; first, then the plain OCR text as the fallback.
    loop 2 {
        text := CountsText(x, y, w, h, 2)
        if c := ParseCounts(text)
            return c
        Trace("counts: couldn't parse the panel (scale 2): " (text = "" ? "(no text)" : text))
        ; The player list is drawn over the panel and hides the counts; Tab closes it.
        if A_Index = 1 && WinActive(ROBLOX) && RegExMatch(text, "i)People|Kills|Best\s*Day") {
            Trace("counts: the player list is over the panel - pressing Tab")
            PressKey("Tab")
            Sleep 300
            continue
        }
        break
    }
    c := ParseCounts(text := CountsText(x, y, w, h, 3))
    if !c
        Trace("counts: still unreadable at scale 3: " (text = "" ? "(no text)" : text))
    return c
}

CountsText(x, y, w, h, scale) {
    out := Helper("counts", Round(x), Round(y), Round(w), Round(h), scale)
    return SubStr(out, 1, 5) = "ERROR" ? "" : out
}

OcrText(x, y, w, h, mode, scale) {
    text := ""
    for l in Ocr(x, y, w, h, mode, scale)
        text .= l.text "`n"
    return text
}

; "REBIRTHS 304/2500 ... ASCENSIONS 32/100" -> {reb, rebMax, asc, ascMax}
ParseCounts(text) {
    r := ParsePair(text, "REB\w*")
    a := ParsePair(text, "ASC\w*")
    ; (never more ascensions than the max: 11/30 16:11 "ASCENSIONS 100 093)", the
    ; "75/" lost and a rebirth count's tail after it, passed for 100 of 93)
    ; (past the max only right at it: you may be able to ascend on after 100/100)
    if !r || !a || a[1] > a[2] && !(a[2] = 100 && a[1] <= 200 && (!IsObject(counts) || counts.asc >= 99))
        return ""
    return {reb: r[1], rebMax: r[2], asc: a[1], ascMax: a[2]}
}

ParsePair(text, word) {
    ; (a number can't run on into a word: on 11/30 OCR dropped "73/" and gave
    ; "ASCENSIONS 100 zoom", where "zoo" passed for a 200 - read 100 three times
    ; in a row, it was taken as the count)
    num := "([0-9OoIl|SsBZz]{1,6})(?![A-Za-z])"
    if !RegExMatch(text, "i)\b" word "\b[ \t]*" num "[ \t]*[/\\,'.:; \t]+[ \t]*" num, &m)
        return ""
    a := FixDigits(m[1]), b := FixDigits(m[2])
    if a = "" || b = "" || Integer(b) = 0
        return ""
    return [Integer(a), Integer(b)]
}

; OCR sometimes reads 0 as O, 1 as l / I / |, and the game's pixel font
; draws 5 like S, 8 like B and 2 like Z.
FixDigits(s) {
    s := RegExReplace(s, "[Oo]", "0")
    s := RegExReplace(s, "[Il|]", "1")
    s := RegExReplace(s, "[Ss]", "5")
    s := RegExReplace(s, "B", "8")
    s := RegExReplace(s, "[Zz]", "2")
    return RegExMatch(s, "^\d+$") ? s : ""
}

; ================================================================ input

; Roblox ignores a click that arrives with only an absolute cursor jump, so
; nudge the mouse with a real relative move before pressing.
ClickAt(x, y) {
    if cfg.trace
        TraceInput("click", x, y)
    MouseMove Round(x), Round(y), 0
    Sleep 25
    Nudge()
    Click "Down"
    Sleep 50
    Click "Up"
}

; A real 1 px relative move there and back, so Roblox notices where the cursor is.
Nudge() {
    DllCall("mouse_event", "uint", 1, "int", 1, "int", 0, "uint", 0, "uptr", 0)
    Sleep 25
    DllCall("mouse_event", "uint", 1, "int", -1, "int", 0, "uint", 0, "uptr", 0)
    Sleep 25
}

; The popup's button needs a double click to confirm the ascension.
DoubleClickAt(x, y) {
    if cfg.trace
        TraceInput("double-click", x, y)
    ClickAt(x, y)
    Sleep 80
    Click "Down"
    Sleep 50
    Click "Up"
}

PressKey(k) {
    if cfg.trace
        Trace(Format("KEY {}  from {}{}", k, Caller(), WinActive(ROBLOX) ? "" : "  !! Roblox is NOT the active window (" ActiveWindowName() ")"))
    SendEvent "{" k " down}"
    Sleep 50
    SendEvent "{" k " up}"
}

; A click line: where, from which step, what colour is there, where the cursor
; was, and a warning when the click would land outside Roblox or on another window.
TraceInput(kind, x, y) {
    x := Round(x), y := Round(y)
    MouseGetPos(&mx, &my)
    warn := ""
    if !WinActive(ROBLOX)
        warn .= "  !! Roblox is NOT the active window (" ActiveWindowName() ")"
    if Client(&cx, &cy, &cw, &ch) && (x < cx || y < cy || x >= cx + cw || y >= cy + ch)
        warn .= Format("  !! outside the Roblox client area {},{} {}x{}", cx, cy, cw, ch)
    ; (not Roblox's top bar or MAIN MENU above the chat's lines: the chat icon and
    ; MAIN MENU are clicked there on purpose)
    if InChat(x, y) && !(Client(&cx, &cy, &cw, &ch) && y < cy + ch * 0.09)
        warn .= "  !! in the chat corner"
    Trace(Format("{} {},{}  from {}  pixel {}  cursor was {},{}{}", StrUpper(kind), x, y, Caller(1), PxAt(x, y), mx, my, warn))
}

Near(c, ref, v) {
    return Abs((c >> 16 & 0xFF) - (ref >> 16 & 0xFF)) <= v
        && Abs((c >> 8 & 0xFF) - (ref >> 8 & 0xFF)) <= v
        && Abs((c & 0xFF) - (ref & 0xFF)) <= v
}

Client(&cx, &cy, &cw, &ch) {
    try {
        WinGetClientPos(&cx, &cy, &cw, &ch, ROBLOX)
        return cw > 100 && ch > 100
    }
    return false
}

Area(a, &x, &y, &w, &h) {
    if !Client(&cx, &cy, &cw, &ch)
        return false
    x := cx + Round(cw * a[1]), y := cy + Round(ch * a[2])
    w := Round(cw * a[3]), h := Round(ch * a[4])
    return true
}

; ================================================================ Discord

; kind: "status" | "ascend" | "start" | "stop" | "test" | "alert" | "recovered"
; (extra = {title, text} for the last two). Takes the screenshot, then uploads in
; the background (curl.exe, which ships with Windows) so the macro carries on
; meanwhile; CheckPosts logs how it went. True if it started.
; With "One live status message" on, status updates edit one message in place;
; once something else was posted below it, the old copy is deleted and a new
; one posted, so it stays at the bottom.
SendReport(kind, extra := "") {
    global lastSent, liveMsgId, liveStale, problems, liveBroken
    static seq := 0
    if !CanPost()
        return false
    DirCreate(WORK_DIR)
    n := ++seq
    ; The live message went to another place (the bot switched on / off, another
    ; channel or webhook): it can't be edited or deleted from here, start a new one.
    if liveMsgId != "" && liveDest != "" && liveDest != DiscordDest() {
        Trace("live status message " liveMsgId " was posted " (InStr(liveDest, "bot") = 1 ? "by the bot" : "through the webhook")
            . ", messages go " (BotOn() ? "through the bot" : "through the webhook") " now (or another channel / URL): starting a new one")
        liveMsgId := "", liveBroken := false
    }
    live := kind = "status" && running && cfg.liveStatus && !liveBroken
    if live && liveMsgId != "" && liveStale {
        DeleteMessage(liveMsgId)
        liveMsgId := ""
    }
    if live
        liveStale := false
    edit := live && liveMsgId != ""
    shot := ""
    ; (only with Roblox in front: the capture is that patch of the screen, so another
    ; window covering it, a browser or a chat, would go to Discord instead)
    late := IsObject(extra) && extra.HasProp("late")     ; (a resent alert: a picture of now would be the wrong one)
    wantShot := !late && cfg.attachShot || kind = "shot" || kind = "weapon" || kind = "mark"
    if wantShot && !WinActive(ROBLOX)
        Trace("screenshot left out: Roblox isn't the window in front (" ActiveWindowName() ")")
    else if wantShot && Client(&cx, &cy, &cw, &ch) {
        file := WORK_DIR "\shot" n ".jpg"     ; JPEG: much smaller than a PNG, so a quicker upload
        if InStr(Helper("shot", cx, cy, cw, ch, file, HdrBoosted() ? "1.6" : "1"), "OK") = 1
            shot := file
    }
    ; The rate chart needs a few minutes of readings first. (Only the picture: the
    ; interactive chart.html that went with it can't be opened in Discord's phone
    ; app, so it's no longer attached - user, 11/29.)
    chart := "", data := ""
    if cfg.attachChart && (kind = "status" || kind = "ascend" || kind = "stop") && startTick && rateLog.Length >= 2 {
        data := WORK_DIR "\chart" n ".txt"
        file := WORK_DIR "\chart" n ".png"
        try {
            WriteChartData(data)
            if InStr(Helper("chart", data, file), "OK") = 1
                chart := file
        }
    }
    payload := WORK_DIR "\payload" n ".json"
    res := WORK_DIR "\post" n ".txt"
    body := live ? WORK_DIR "\body" n ".json" : ""
    try FileDelete(res)
    f := FileOpen(payload, "w", "UTF-8-RAW")
    f.Write(BuildPayload(kind, shot != "", chart != "", extra, edit))
    f.Close()
    if kind = "status"
        problems := Map()                ; listed in this one: start counting afresh
    ; The URL was checked by ValidWebhook (letters, digits, - and _ only, and a
    ; thread id), the message id is digits and the paths are ours, so nothing in
    ; this line can break out of its quotes (the "&" is inside them). ?wait=true makes Discord answer with the message
    ; (for its id).
    ; (with a bot: its channel, the token from a file; the bot's answer always has the message)
    url := DiscordUrl(edit ? "/" liveMsgId : "", live && !edit ? "wait=true" : "")
    cmd := '"' A_WinDir '\System32\curl.exe" -s -o ' (live ? '"' body '"' : 'NUL')
        . ' -w "%{http_code}" --max-time 40' (edit ? ' -X PATCH' : '') AuthArg()
        . ' -F "payload_json=<' payload ';type=application/json"'
    if shot != ""
        cmd .= ' -F "files[0]=@' shot ';type=image/jpeg;filename=status.jpg"'
    if chart != ""
        cmd .= ' -F "files[1]=@' chart ';type=image/png;filename=chart.png"'
    cmd .= ' "' url '" > "' res '"'
    try Run(A_ComSpec ' /c "' cmd '"', WORK_DIR, "Hide", &pid)
    catch as e {
        Problem("webhook " kind " failed: " e.Message)
        return false
    }
    Trace(Format("webhook {} queued: {}, screenshot {}, chart {}, curl pid {}", kind
        , edit ? "editing live message " liveMsgId : live ? "new live message" : "new message"
        , cfg.attachShot ? (shot != "" ? "ok" : "FAILED") : "off", cfg.attachChart ? (chart != "" ? "ok" : "none yet") : "off", pid))
    posts.Push({extra: extra, at: late ? extra.late : A_TickCount, time: late ? extra.time : FormatTime(, "HH:mm")
        , pid: pid, res: res, kind: kind, files: [payload, shot, chart, data, body], start: A_TickCount
        , live: live, edit: edit, body: body, dest: DiscordDest()})
    SetTimer(CheckPosts, 300)
    lastSent := FormatTime(, "HH:mm:ss") " " kind " (sending)"
    ShowLastSent()
    return true
}

; Deletes one of our webhook's messages (the old live status message), in the background.
DeleteMessage(id) {
    if !RegExMatch(id, "^\d+$") || !CanPost()
        return
    try Run(A_ComSpec ' /c ""' A_WinDir '\System32\curl.exe" -s -o NUL --max-time 30 -X DELETE' AuthArg() ' "'
        . DiscordUrl("/" id) '""', WORK_DIR, "Hide")
}

; Finishes off uploads that are done: logs them and deletes their files.
CheckPosts() {
    global lastSent, liveMsgId, liveBroken, pendingReport, liveDest
    i := posts.Length
    while i >= 1 {
        p := posts[i]
        done := !ProcessExist(p.pid)
        if !done && A_TickCount - p.start > 60000 {
            try ProcessClose(p.pid)
            done := true
        }
        if done {
            code := ""
            try code := Trim(FileRead(p.res), " `r`n")
            ok := RegExMatch(code, "^2\d\d$")
            lastSent := FormatTime(, "HH:mm:ss") " " p.kind (ok ? "" : " (failed)")
            ShowLastSent()
            if ok
                Log("webhook " p.kind (p.edit ? " (edited)" : "") " sent")
            else
                Problem("webhook " p.kind (p.edit ? " (edited)" : "") " failed: http " (code = "" ? "?" : code))
            if !ok && ResendWorth(p.kind, code)
                KeepUnsent(p)
            if p.kind = "test"
                SetStatus(ok ? "Test message sent - check Discord" : "Test message failed - is the URL right?")
            if p.live && ok && !p.edit {
                b := ""
                try b := FileRead(p.body, "UTF-8")
                if (id := MessageId(b)) != ""
                    liveMsgId := id, liveDest := p.dest
            } else if p.live && p.edit && !ok && code != "" {
                if code = "404" || code = "400" || code = "403" {
                    ; Deleted in Discord (404): post a new one. 400 / 403: editing
                    ; doesn't work here, so post new messages for the rest of this run.
                    liveMsgId := ""
                    if code != "404" {
                        liveBroken := true
                        Problem("couldn't edit the live status message (http " code ") - posting new ones this run")
                    }
                    if running && pendingReport = ""
                        pendingReport := "status"
                } else {
                    ; A timeout (000), rate limit (429) or Discord hiccup (5xx) passes:
                    ; keep the message and edit it again at the next update.
                    Problem("couldn't edit the live status message (http " code ") - trying again at the next update")
                }
            }
            for file in [p.res, p.files*]
                if file != ""
                    try FileDelete(file)
            posts.RemoveAt(i)
        }
        i--
    }
    if !posts.Length
        SetTimer(CheckPosts, 0)
}

; Alerts that didn't reach Discord (12/02 00:00: "Disconnected" with the internet down)
; are sent again, one a minute until one gets through, then the rest. Not status updates
; and the like: the next one says it all. Nor what Discord refused (4xx: it would again).
ResendWorth(kind, code) => (kind = "alert" || kind = "recovered" || kind = "rejoin" || kind = "ascend" || kind = "daily")
    && (code = "" || code = "000" || code = "429" || SubStr(code, 1, 1) = "5")

KeepUnsent(p) {
    i := 1                               ; (back in its place: oldest first)
    while i <= unsent.Length && unsent[i].at <= p.at
        i++
    unsent.InsertAt(i, {kind: p.kind, extra: p.extra, at: p.at, time: p.time})
    if unsent.Length > 20
        unsent.RemoveAt(1)
    SetTimer(ResendStep, -60000)
}

ResendStep() {
    global liveStale
    while unsent.Length && A_TickCount - unsent[1].at > 43200000     ; (12 hours old: never mind)
        unsent.RemoveAt(1)
    if !unsent.Length || !CanPost()
        return
    if posts.Length || busy              ; (something's on its way: see how that goes first)
        return SetTimer(ResendStep, -5000)
    u := unsent.RemoveAt(1)
    Log("sending the " u.kind " message from " u.time " again")
    if !SendReport(u.kind, LateExtra(u))
        unsent.InsertAt(1, u)
    else
        liveStale := true
    if unsent.Length
        SetTimer(ResendStep, -5000)      ; (if this one fails too, KeepUnsent makes it a minute)
}

; The message's text with when it was from (the numbers under it are today's).
LateExtra(u) {
    e := IsObject(u.extra) ? u.extra.Clone() : {}
    if !e.HasProp("late")
        e.text := (e.HasProp("text") && e.text != "" ? e.text "`n" : "") "*(Sent late: this was at " u.time ". Discord couldn't be reached then.)*"
    e.late := u.at, e.time := u.time
    return e
}

; The message id in Discord's answer: the top-level "id" (the attachments,
; embeds and author inside have ids of their own, so those are cut out first).
MessageId(body) {
    s := Trim(body, " `r`n`t")
    if SubStr(s, 1, 1) != "{"
        return ""
    s := SubStr(s, 2, -1)
    ; empty every string with anything but letters / digits / _ in it (it could
    ; hold brackets); keys and ids stay
    out := "", pos := 1
    while p := RegExMatch(s, '"(?:[^"\\]|\\.)*"', &m, pos) {
        out .= SubStr(s, pos, p - pos) (RegExMatch(m[0], '^"\w*"$') ? m[0] : '""')
        pos := p + m.Len
    }
    s := out SubStr(s, pos)
    loop {
        t := RegExReplace(s, "\{[^{}\[\]]*\}|\[[^{}\[\]]*\]", "0")
        if t == s
            break
        s := t
    }
    return RegExMatch(s, '(?:^|,)\s*"id"\s*:\s*"(\d+)"', &m) ? m[1] : ""
}

BuildPayload(kind, hasShot, hasChart := false, extra := "", edit := false) {
    static titles := Map("status", "Status update", "ascend", "Ascended!", "start", "Macro started"
                       , "stop", "Macro stopped  ·  session summary", "test", "Test message"
                       , "alert", "Alert", "recovered", "Back to normal", "resume", "Macro started again  ·  same session"
                       , "exit", "Macro exited", "rejoin", "Rejoin", "shot", "Screenshot", "weapon", "Weapon trick"
                       , "mark", "Marked problem", "daily", "Daily reward: ready to claim")
    static colors := Map("status", 5793266, "ascend", 15844367, "start", 5763719, "resume", 5763719, "stop", 15548997
                       , "test", 5793266, "alert", 15548997, "recovered", 5763719, "exit", 15548997, "rejoin", 5763719, "shot", 5793266
                       , "weapon", 5793266, "mark", 15105570, "daily", 15844367)
    c := counts
    fields := []                         ; [name, value, inline]
    F(name, value, inline := true) => fields.Push([name, value, inline])
    F("Rebirths",   IsObject(c) ? c.reb " / " c.rebMax : "?")
    F("Ascensions", IsObject(c) ? c.asc " / " c.ascMax : "?")
    if kind = "alert" || kind = "recovered" || kind = "rejoin" || kind = "daily" {
        F("Runtime", Runtime())
        if cfg.showDoing && activity != ""
            F("Doing now", activity, false)
    } else {
        F("This session", "+" ascGained " ascension" (ascGained = 1 ? "" : "s"))
        ; Rates, in rows of three: rebirths, then ascensions, then what's ahead.
        if kind != "start" && startTick {
            r := Rates()
            F("Rebirths / min", FmtRate(r.rebMin) (r.recentMin != "" ? " (last 15m: " FmtRate(r.recentMin) ")" : ""))
            F("Rebirths / hour", FmtRate(r.rebMin = "" ? "" : r.rebMin * 60))
            F("Rebirths earned", "+" rebGained)
            F("Ascensions / min", FmtRate(r.ascMin))
            F("Ascensions / hour", FmtRate(r.ascMin = "" ? "" : r.ascMin * 60))
            F("Time per ascension", FmtDuration(r.perAsc))
            if cfg.showEta && IsObject(c) {
                left := c.ascMax - c.asc, eta := AscEta(c, r)
                if left <= 0 || eta.all != ""
                    F("To " c.ascMax " ascensions", left <= 0 ? "Done!" : left " left  ·  ~" FmtDuration(eta.all))
                if running && eta.next != ""
                    F("Next ascension", eta.next > 0 ? "in ~" FmtDuration(eta.next) : "any moment")
            }
        }
        F("Runtime", Runtime())
        F("Upgrades bought", upgrades)
        F("Macro", (running ? (paused ? "Paused" : "Running") : "Stopped") "  ·  auto ascend " (cfg.autoAscend ? "on" : "off"))
        if kind = "status" || kind = "test" {
            F("Day / night", PhaseText(), false)
            if cfg.showDoing
                F("Doing now", DoingNow(), false)
            if cfg.showWeapon && (cfg.autoAttack || weaponState != "") {
                w := weaponState != "" ? weaponState : "not checked yet"
                if cfg.autoAttack && lastAttackAt
                    w .= "`nAttack trick redone " FmtDuration((A_TickCount - lastAttackAt) / 1000) " ago"
                F("Weapon", w, false)
            }
            if cfg.showProblems {
                pl := ProblemList(problems)
                if pl != "" && lastDebug != ""
                    pl .= "`nNewest debug screenshot: " lastDebug
                F("Problems since the last update", pl = "" ? "None" : pl, false)
            }
        }
        if kind = "stop" && startTick && cfg.stopSummary
            F("Session summary", SessionSummary(), false)
    }
    if kind = "shot" || kind = "weapon" || kind = "mark" {   ; (asked from Discord: just the essentials)
        fields := fields.Length >= 2 ? [fields[1], fields[2]] : fields
        F("Day / night", PhaseText(), false)
        if kind != "weapon"
            F("Doing now", activity != "" ? activity : running ? "-" : "Stopped", false)
    }
    fs := ""
    for x in fields
        fs .= (A_Index > 1 ? "," : "") '{"name":' Json(x[1]) ',"value":' Json(x[2] = "" ? "-" : x[2]) ',"inline":' (x[3] ? "true" : "false") '}'
    failed := IsObject(extra) && extra.HasProp("failed") && extra.failed
    ping := ValidUserId(cfg.userId) && (kind = "ascend" && cfg.pingAscend || (kind = "alert" || kind = "daily" || failed) && cfg.pingAlerts)
    title := kind = "alert" && IsObject(extra) ? "Alert: " extra.title
           : (kind = "rejoin" || kind = "weapon" || kind = "mark") && IsObject(extra) ? extra.title
           : kind = "stop" && !cfg.stopSummary ? "Macro stopped" : titles[kind]
    s := '{'
    if !edit && !BotOn()                 ; (an edit can't change the name; a bot posts under its own)
        s .= '"username":"Unsungfield Macro",'
    s .= '"content":' Json(ping ? "<@" cfg.userId ">" : "")
    s .= ',"allowed_mentions":' (ping ? '{"users":[' Json(cfg.userId) ']}' : '{"parse":[]}')
    color := failed ? 15548997 : colors[kind]
    s .= ',"embeds":[{"title":' Json(title) ',"color":' color
    if IsObject(extra) && extra.HasProp("text") && extra.text != ""
        s .= ',"description":' Json(extra.text)
    s .= ',"fields":[' fs ']'
    if hasShot
        s .= ',"image":{"url":"attachment://status.jpg"}'
    s .= ',"footer":{"text":"Unsungfield macro v' VERSION (edit ? "  ·  updates every " cfg.statusMin " min" : "") '"}'
    s .= ',"timestamp":' Json(FormatTime(A_NowUTC, "yyyy-MM-dd'T'HH:mm:ss'Z'")) '}'
    if hasChart
        s .= ',{"title":"Rates this run","color":' color
            . ',"image":{"url":"attachment://chart.png"}}'
    s .= ']'
    ; An edit keeps only the attachments listed: the new uploads (by their files[n] number).
    if edit {
        att := []
        if hasShot
            att.Push('{"id":0,"filename":"status.jpg"}')
        if hasChart
            att.Push('{"id":1,"filename":"chart.png"}')
        a := ""
        for x in att
            a .= (A_Index > 1 ? "," : "") x
        s .= ',"attachments":[' a ']'
    }
    ; With a bot: the buttons for your phone, under the status / start / test /
    ; screenshot messages (a plain webhook can't have them). The two that leave the
    ; game ask "are you sure?" first (the bot process does that).
    ; (at most 5 buttons to a row: Weapon trick starts a second one)
    if BotOn() && (kind = "status" || kind = "start" || kind = "resume" || kind = "test" || kind = "shot" || kind = "stop" || kind = "weapon" || kind = "mark")
        s .= ',"components":[{"type":1,"components":['
            . '{"type":2,"style":3,"label":"Start / Resume","custom_id":"uf:start"},'
            . '{"type":2,"style":2,"label":"Status","custom_id":"uf:status"},'
            . '{"type":2,"style":2,"label":"Screenshot","custom_id":"uf:shot"},'
            . '{"type":2,"style":1,"label":"New room","custom_id":"uf:newroom"},'
            . '{"type":2,"style":4,"label":"Reload Roblox","custom_id":"uf:reload"}]}'
            . ',{"type":1,"components":[{"type":2,"style":2,"label":"Weapon trick","custom_id":"uf:attack"},'
            . '{"type":2,"style":2,"label":"Mark problem","custom_id":"uf:mark"}]}]'
    s .= '}'
    return s
}

; What it's doing, and how far along the buy order is.
DoingNow() {
    s := activity != "" ? activity : "-"
    if !(cfg.autoUpgrade && order.Length)
        return s
    done := 0, next := ""
    for st in order
        if StepDone(st)
            done++
        else if next = ""
            next := st.name " " LevelText(st.lvl)
    s .= "`nBuy order: " done " / " order.Length " steps done"
    if next != ""
        s .= "  ·  next: " next (waitingFor = next ? " (saving up)" : "")
    return s
}

; For the stop message: how the run went.
SessionSummary() {
    gaps := []                           ; seconds per ascension, between ascensions
    loop ascLog.Length - 1
        gaps.Push((ascLog[A_Index + 1][1] - ascLog[A_Index][1]) / 1000 / Max(1, ascLog[A_Index + 1][2] - ascLog[A_Index][2]))
    if !gaps.Length && ascLog.Length     ; just one: from the start
        gaps.Push((ascLog[1][1] - startTick) / 1000 / Max(1, ascLog[1][2]))
    s := "Ascensions: +" ascGained
    if gaps.Length {
        lo := gaps[1], hi := gaps[1], sum := 0
        for g in gaps
            lo := Min(lo, g), hi := Max(hi, g), sum += g
        s .= "  (avg " FmtDuration(sum / gaps.Length)
        s .= gaps.Length > 1 ? ", fastest " FmtDuration(lo) ", slowest " FmtDuration(hi) ")" : ")"
    }
    s .= "`nRebirths earned: +" rebGained "`nUpgrades bought: " upgrades (cs.opened ? "`nTitle cases opened: " FmtInt(cs.opened) : "") "`nRuntime: " Runtime()
    if cfg.autoUpgrade && order.Length && (oh := OrderHistory()) != ""
        s .= "`n" oh
    pl := ProblemList(sessionProblems, 5)
    s .= "`nProblems:" (pl = "" ? " none" : "`n" pl)
    return s
}

Json(s) {
    s := StrReplace(String(s), "\", "\\")
    s := StrReplace(s, '"', '\"')
    s := StrReplace(s, "`r", "")
    s := StrReplace(s, "`n", "\n")
    s := StrReplace(s, "`t", "\t")
    ; (any other control character would make the message invalid JSON: Discord refuses it)
    if RegExMatch(s, "[\x01-\x1F]")
        loop 31
            s := StrReplace(s, Chr(A_Index), Format("\u{:04x}", A_Index))
    return '"' StrReplace(s, Chr(0x7F), "\u007f") '"'
}

; ================================================================ helper process
; unsungfield_helper.ps1 stays running so Windows OCR only loads once.

StartHelper() {
    global helperPid
    if helperPid && ProcessExist(helperPid)
        return true
    if !FileExist(HELPER_PS1)
        return false
    DirCreate(WORK_DIR)
    try FileDelete(REQ_FILE)
    try FileDelete(OUT_FILE)
    old := helperPid
    Run(Format('powershell.exe -NoProfile -ExecutionPolicy Bypass -File "{1}" -Server -Dir "{2}" -ParentPid {3}'
             , HELPER_PS1, WORK_DIR, ProcessExist()), , "Hide", &helperPid)
    Trace(Format("helper started: pid {}{}", helperPid, old ? " (pid " old " had gone - RESTART)" : ""))
    return true
}

OnQuit(reason, *) {
    SaveSession()                        ; still running: start again within 10 min to carry on
    if running
        SaveRunData()
    Log("exit (" reason ")" (running ? " - the session is saved, start within 10 min to carry on" : ""))
    if running && cfg.notifyStartStop && CanPost()
        SendExitReport(reason)
    KeepAwake(false)
    StopHelper()
    try FileDelete(WORK_DIR "\bot_auth.txt")   ; (the bot token's copy for curl: only while the macro runs)
}

; While running, Windows mustn't sleep or turn the screen off: a dark or locked
; screen reads as nothing, and nothing gets clicked.
KeepAwake(on) => DllCall("SetThreadExecutionState", "uint", on ? 0x80000003 : 0x80000000)   ; ES_CONTINUOUS (| SYSTEM | DISPLAY)

; The macro is closing mid-run (F2, a restart to load a new copy, shutdown...):
; say so on Discord, so a silent stop doesn't go unnoticed. Sent and waited for
; right here (a few seconds at most), since nothing runs after this.
SendExitReport(reason) {
    static why := Map("Exit", "it was quit (F2, or its window was closed)", "Close", "it was closed"
        , "Single", "it was started again (say, to load a new copy)", "Reload", "it was reloaded"
        , "Logoff", "Windows is logging off", "Shutdown", "Windows is shutting down", "Error", "of an error")
    DirCreate(WORK_DIR)
    payload := WORK_DIR "\payload_exit.json"
    text := "The macro closed because " (why.Has(reason) ? why[reason] : "of '" reason "'") "."
        . (reason = "Logoff" || reason = "Shutdown" ? "" : " The session is saved: start it again within 10 minutes to carry on.")
    try {
        f := FileOpen(payload, "w", "UTF-8-RAW")
        f.Write(BuildPayload("exit", false, false, {title: "Macro exited", text: text}))
        f.Close()
        t := reason = "Logoff" || reason = "Shutdown" ? 4 : 8
        RunWait(A_ComSpec ' /c ""' A_WinDir '\System32\curl.exe" -s -o NUL --max-time ' t AuthArg()
            . ' -F "payload_json=<' payload ';type=application/json" "' DiscordUrl() '""', WORK_DIR, "Hide")
    }
    try FileDelete(payload)
}

StopHelper() {
    if helperPid && ProcessExist(helperPid)
        ProcessClose(helperPid)
}

; Sends one request (fields joined by tabs) and returns the answer, "" on failure.
; Every request carries a number and the answer starts with "#<number>", so a
; late answer to a request that timed out is thrown away instead of being
; taken as the answer to the next one.
Helper(parts*) {
    global busy, helperPid
    static seq := 0, timeouts := 0       ; timeouts: requests in a row the helper didn't answer
    req := ""
    if cfg.trace
        for p in parts
            req .= (A_Index > 1 ? " " : "") p
    if busy {
        ; Another thread (a hotkey, a timer) is mid-request: this one gets nothing.
        Trace("HELPER BUSY - dropped '" req "' from " Caller() " (it gets an empty answer)")
        return ""
    }
    busy := true
    try {
        if !StartHelper() {
            Trace("HELPER can't start - '" req "' from " Caller())
            return ""
        }
        id := ++seq
        line := id
        for p in parts
            line .= "`t" p
        try FileDelete(OUT_FILE)
        try FileDelete(REQ_FILE ".tmp")
        FileAppend(line, REQ_FILE ".tmp", "UTF-8-RAW")
        FileMove(REQ_FILE ".tmp", REQ_FILE, 1)
        t0 := A_TickCount, stale := 0
        deadline := A_TickCount + 20000  ; (the first OCR waits for it to load)
        loop {
            if A_TickCount > deadline || !ProcessExist(helperPid) {
                alive := ProcessExist(helperPid)
                Trace(Format("HELPER {} #{} '{}' from {} after {} ms{}", alive ? "TIMED OUT" : "DIED"
                    , id, req, Caller(), A_TickCount - t0, stale ? " (" stale " stale answers dropped)" : ""))
                ; Alive but not answering (hung): every request would wait the full
                ; 20 s. After two in a row, close it; the next request starts a new one.
                if alive && ++timeouts >= 2 {
                    timeouts := 0
                    Problem("the screen reader (helper) stopped answering - restarting it")
                    try ProcessClose(helperPid)
                    helperPid := 0
                }
                return ""
            }
            if FileExist(OUT_FILE) {
                text := ""
                try text := FileRead(OUT_FILE, "UTF-8")
                nl := InStr(text, "`n")
                if nl && Trim(SubStr(text, 1, nl - 1), "`r ") = "#" id {
                    out := SubStr(text, nl + 1)
                    timeouts := 0
                    if cfg.trace {
                        ans := Trim(out, "`r`n ")
                        if parts[1] = "ocr"
                            ans := RedactChat(ans)
                        Trace(Format("helper #{} {} ms  {}  [from {}]  -> {}", id, A_TickCount - t0, req, Caller()
                            , ans = "" ? "(nothing)" : StrLen(ans) > 700 ? SubStr(ans, 1, 700) " ...(" StrLen(ans) " chars)" : ans))
                        if InStr(ans, "ERROR") = 1
                            Trace("  !! the helper reported an error")
                    }
                    return out
                }
                if nl {                  ; an old answer: drop it and keep waiting
                    stale++
                    Trace("helper: dropped a stale answer (" Trim(SubStr(text, 1, nl - 1), "`r ") ") while waiting for #" id)
                    try FileDelete(OUT_FILE)
                }
            }
            Sleep 10
        }
    } finally {
        busy := false
    }
}

; Lines of text in a screen rectangle: [{text, x, y, w, h}, ...]
Ocr(x, y, w, h, mode, scale := 2) {
    lines := [], hidden := ""
    for l in ParseOcr(Helper("ocr", Round(x), Round(y), Round(w), Round(h), mode, scale))
        if !UnderOverlay(l.x, l.y, l.w, l.h)   ; our own bar's text isn't the game's
            lines.Push(l)
        else
            hidden .= " '" l.text "'"
    if hidden != ""
        Trace("ocr: skipped text under our own status bar:" hidden)
    return lines
}

; The helper's "text|x|y|w|h" lines as objects.
ParseOcr(out) {
    lines := []
    loop parse out, "`n", "`r" {
        f := StrSplit(A_LoopField, "|")
        if f.Length >= 5 && f[1] != "" && IsInteger(f[2])
            lines.Push({text: f[1], x: Integer(f[2]), y: Integer(f[3]), w: Integer(f[4]), h: Integer(f[5])})
    }
    return lines
}

; ================================================================ self test

; /menutest a.png b.png ...: each screenshot read with the helper (both OCR
; modes), then what the rejoin walk would do on it. The screenshots count as
; one walk, so give them in the order the screens come up. day=N first: aim
; for start day N instead of the setting.
RunMenuTest() {
    st := NewRejoin(), out := ""
    tmp := A_Temp "\unsungfield_menutest.txt"
    for i, f in A_Args {
        if i = 1
            continue
        if RegExMatch(f, "i)^day=(\d+)$", &m) {
            st.target := Integer(m[1])
            continue
        }
        if f = "codeok" {                ; take CODE ONLY as picked (a lobby shot with another type picked)
            st.codeOk := true
            continue
        }
        if f = "live" {                  ; the Roblox window as it is now, read the way the macro does (no clicks)
            p := MenuPlan(lines := MenuLines(), st, (x, y, w, h) => Trim(Helper("big", x, y, w, h), " `r`n"), (x, y, w, h) => Ocr(x, y, w, h, "light", 2))
            out .= Format("live ({} lines read): {} -> {}{}   [phase '{}' loaded {}]`n", lines.Length
                , p.kind = "" ? "(not a menu)" : p.kind
                , p.x = "" ? "wait (" p.what ")" : "click " p.what " at " p.x "," p.y, p.green ? " if green" : p.HasOwnProp("ifPicked") ? " unless picked (blue)" : ""
                , st.phase, st.loaded)
            continue
        }
        lines := []
        for m in ["light", "dark"] {
            try FileDelete(tmp)
            RunWait(A_ComSpec ' /c ""powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "' HELPER_PS1
                . '" -ImagePath "' f '" -Mode ' m ' -Scale 1 > "' tmp '""', , "Hide")
            for l in ParseOcr(FileExist(tmp) ? FileRead(tmp) : "") {
                l.chat := false
                lines.Push(l)
            }
        }
        SplitPath(f, &name)
        loop 2 {
            p := MenuPlan(lines, st, SpotFromFile.Bind(String(f)), TextFromFile.Bind(String(f)))
            ; A tab that may already be picked: its colour, read off the picture
            ; (as RejoinStep reads it off the screen), and if so the next step.
            if A_Index = 1 && p.HasOwnProp("ifPicked") && TabPicked(p.ifPicked, FilePixel.Bind(String(f))) {
                st.codeOk := true
                out .= name ": " p.kind " -> " p.what " is already picked (blue)`n"
                continue
            }
            break
        }
        out .= Format("{}: {} -> {}{}   [phase '{}' loaded {}]`n", name, p.kind = "" ? "(not a menu)" : p.kind
            , p.x = "" ? "wait (" p.what ")" : "click " p.what " at " p.x "," p.y, p.green ? " if green" : p.HasOwnProp("ifPicked") ? " unless picked (blue)" : ""
            , st.phase, st.loaded)
    }
    try FileDelete(tmp)
    FileAppend(out, "*")
}

; A screenshot of each menu screen the walk meets, for dev\tests\menus.ps1: saved
; in data\testshots\menus\<screen>.png when that screen has none yet (so a
; handful of files, ever). Kept out of git there: they show room codes and chat.
MenuSample(kind) {
    static tried := Map()
    if tried.Has(kind) || !Client(&cx, &cy, &cw, &ch)
        return
    tried[kind] := true
    dir := DATA_DIR "\testshots\menus"
    name := StrReplace(kind, " ", "_") ".png"
    if FileExist(dir "\" name)
        return
    DirCreate(dir)
    if InStr(Helper("shot", cx, cy, cw, ch, dir "\" name), "OK") = 1
        Log("  saved data\testshots\menus\" name " (a sample of the " kind " screen, for the menu tests)")
}

; The deploy screen's spot number in a picture file (MenuPlan's readSpot, for /menutest).
SpotFromFile(file, x, y, w, h) {
    tmp := A_Temp "\unsungfield_menutest_spot.txt"
    try FileDelete(tmp)
    RunWait(A_ComSpec ' /c ""powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "' HELPER_PS1
        . '" -ImagePath "' file '" -Big -X ' x ' -Y ' y ' -W ' w ' -H ' h ' > "' tmp '""', , "Hide")
    n := FileExist(tmp) ? Trim(FileRead(tmp), " `r`n") : ""
    try FileDelete(tmp)
    return n
}

; /menutest: OCR lines of a part of a screenshot, read at 2x (as Ocr(..., "light", 2) live).
TextFromFile(file, x, y, w, h) {
    tmp := A_Temp "\unsungfield_menutest_text.txt"
    try FileDelete(tmp)
    RunWait(A_ComSpec ' /c ""powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "' HELPER_PS1
        . '" -ImagePath "' file '" -X ' x ' -Y ' y ' -W ' w ' -H ' h ' -Mode light -Scale 2 > "' tmp '""', , "Hide")
    lines := ParseOcr(FileExist(tmp) ? FileRead(tmp) : "")
    try FileDelete(tmp)
    return lines
}

; The detailed log's own machinery: nesting, results, callers, blanking out
; secrets, and the line formats. Prints the trace it wrote, then "trace ok" or
; what's wrong.
TraceSelfTest() {
    cfg.trace := 1
    saved := cfg.userId
    cfg.userId := "123456789012345678"
    bad := []
    r1 := TstOuter()
    if r1 != "inner-value"
        bad.Push("Out() changed the return value: " r1)
    if (r2 := TstRet()) != false
        bad.Push("Ret(false) came back as " r2)
    try TstThrow()
    Trace("webhook https://discord.com/api/webhooks/111222333/AbC-dEf_123 user 123456789012345678 temp " A_Temp "\x home " EnvGet("USERPROFILE") "\y")
    Trace("multi`nline`r`ntext")
    Trace("ocr BUILD vA7Q2 SERVER CODE QZ7XKW|72|1110|286|34 | ROOM CODE: K9P2QX|80|60|10|10 | MENU|670|1378|66|18")
    Trace(InfoStr({name: "Midas", now: "", maxed: false, need: true, lv: 1, max: 5, cost: 15}))
    Trace(NodeStr({x: 10, y: 20, bx: 1, by: 2, bw: 40, bh: 18, purple: false, gray: true}))
    Trace(Obj({a: 1, b: [1, 2], c: {d: "e"}}))
    cfg.userId := saved
    text := FileRead(TRACE_FILE, "UTF-8")
    FileAppend("---- trace written by the test:`n" text "----`n", "*")
    for want in ["> TstOuter  outer detail", "    > TstInner", "< TstInner -> inner text", "< TstOuter -> inner-value"
               , "< TstThrow", "webhooks/111222333/<token>", "user <userId>", "temp %TEMP%\x", "home %USERPROFILE%\y"
               , "multi | line | text", "SERVER CODE <code>|72|1110", "ROOM CODE: <code>|80", "MENU|670|1378", "title='Midas' LV 1/5", "10,20 grey box 40x18", "a=1 b=[1, 2] c={d=e}", "from TstClicker"]
        if !InStr(text, want)
            bad.Push("missing: " want)
    for leak in ["AbC-dEf_123", "123456789012345678", "QZ7XKW", "K9P2QX"]
        if InStr(text, leak)
            bad.Push("LEAKED: " leak)
    if InStr(text, EnvGet("USERPROFILE") "\")
        bad.Push("LEAKED the user folder path")
    FileAppend(bad.Length ? "TRACE PROBLEMS:`n  " StrJoin(bad, "`n  ") "`n" : "trace ok`n", "*")
}
TstOuter() {
    sc := TraceScope("TstOuter", "outer detail")
    v := TstInner()
    return sc.Ret(v)
}
TstInner() {
    sc := TraceScope("TstInner")
    TstClicker()
    return sc.Out("inner text", "inner-value")
}
TstClicker() => TstWho()
TstWho() => Trace("called from " Caller())
TstRet() {
    sc := TraceScope("TstRet")
    return sc.Ret(false)
}
TstThrow() {
    sc := TraceScope("TstThrow")
    throw Error("test")
}
StrJoin(a, sep) {
    s := ""
    for v in a
        s .= (A_Index > 1 ? sep : "") v
    return s
}

RunSelfTest() {
    global counts
    ; Everything the test writes goes to a temp folder: never your real log,
    ; session or history (the history part deletes its file).
    global LOG_FILE, TRACE_FILE, TRACE_OLD, SESSION_FILE, HISTORY_FILE, LAST_RUN_FILE
    dir := A_Temp "\unsungfield_selftest"
    DirCreate(dir)
    ; The same output whatever your settings: no bot here (the bot has its own
    ; part below), so the messages are the webhook kind.
    cfg.botToken := "", cfg.botChannel := "", cfg.botOn := 1, cfg.webhookOn := 1
    ; ...and the same buy order, whatever yours is (nothing written to the ini: no preset)
    global preset := ""
    order.Length := 0
    for st in ParseOrder("Transcendence:1|Midas:1|Enlightenment:1|Mobile Bank:0|Godly Precision:1|Annihilation:0|Transcendence:0|Midas:0|Enlightenment:0|Eternal Body:1|Soul Harvest:1|Phoenix:0")
        order.Push(st)
    LOG_FILE := dir "\macro.log", TRACE_FILE := dir "\trace.log", TRACE_OLD := dir "\trace.old.log"
    SESSION_FILE := dir "\session.txt", HISTORY_FILE := dir "\history.csv", LAST_RUN_FILE := dir "\last_run_chart.txt"
    try FileDelete(TRACE_FILE)
    TraceSelfTest()
    samples := [
        "pwR`nSERVER`nAscension`nLV 105`nREBIRTHS 304/2500`nPTS OO`nRP 304`nASCENSIONS 32/100",
        "REBIRTHS 3O4/25OO`nASCENSIONS 32,' 100",
        "ASCENSIONS 100`nREBIRTHS 1/2500",
        "REBIRTHS SS8/2500`nASCENSIONS 32/100",
        "People`nKills`n324,598",
        "REBIRTHS 1002/2500 | SERVER 126, 730, II PHASE 1/3 Ascension LV 759 REBIRTHS 1002/2500 PTS 46 RP 1002 ASCENSIONS 100 zoom Righi-Clicic",
        "REBIRTHS 2165/2500 | ASCENS IONS 74;' 100 HSD: move QtE: pages ASCENSIONS 74;' 100 HSD: move",
        "REBIRTHS 1093/2500 | SERVER 136,504189 136, 504, 1S9 Ascension LV 922 REBIRTHS 1093/2500 PTS 209 RP 1093 ASCENSIONS 100 093) HSD: move"
    ]
    for s in samples {
        c := ParseCounts(s)
        FileAppend(Format("sample {}: {}`n", A_Index, c ? Format("reb {}/{} asc {}/{}", c.reb, c.rebMax, c.asc, c.ascMax) : "no read"), "*")
    }
    for t in ["Midas", "Forwne•s Favor", "Formne•s Favor", "Transcendence", "Memory Expansion", "Godly Precislon", "Ascension", "UNIQUE"]
        FileAppend(Format("skill '{}' -> '{}'`n", t, MatchSkill(t)), "*")
    counts := ParseCounts(samples[1])
    cfg.userId := "123456789012345678", cfg.pingAscend := 1
    FileAppend(BuildPayload("ascend", true) "`n", "*")
    FileAppend(BuildPayload("status", false) "`n", "*")
    ; webhook extras, with a made-up run
    global startTick, stopTick, ascGained, rebGained, ascLog, rateLog, activity, weaponState, lastDebug
    startTick := A_TickCount - 3600000, stopTick := A_TickCount, ascGained := 3, rebGained := 4200
    ascLog := [[startTick + 600000, 1], [startTick + 1500000, 2], [startTick + 3000000, 3]]
    rateLog := [[startTick, 0], [stopTick, 4200]]
    activity := "Clicking Ascend  ·  saving up for Phoenix MAX", weaponState := "Ascended Lilac already equipped (slot 5)"
    lastDebug := "debug\1128_130534_missing_MobileBank.png"
    problems["upgrade Mobile Bank: not found"] := 2, problems["auto attack: couldn't find the hotbar"] := 1
    sessionProblems["upgrade Mobile Bank: not found"] := 5
    ; A noted problem (the log pointed at a temp file meanwhile); the same note again isn't counted.
    global LOG_FILE
    keepLog := LOG_FILE, LOG_FILE := A_Temp "\unsungfield_selftest.log"
    NoteProblem("selftest", "upgrade Phoenix: not found")
    NoteProblem("selftest", "upgrade Phoenix: not found")
    LOG_FILE := keepLog
    try FileDelete(A_Temp "\unsungfield_selftest.log")
    FileAppend("noted problem: logged (no error)`n", "*")
    FileAppend("problems:`n" ProblemList(problems) "`n", "*")
    counts := ParseCounts(samples[1])
    for row in RatesRows()
        FileAppend(Format("rates card: {:-10} {}`n", row[1], row[2]), "*")
    ; Roblox's log, written a bit at a time (made-up lines in its format)
    lf := A_Temp "\unsungfield_selftest_roblox.log"
    try FileDelete(lf)
    st := NewRobloxLog(), st.path := lf
    LogT(x) => "2026-01-01T00:00:00.000Z,1.0,5608,6 [FLog::SingleSurfaceApp] " x "`n"
    LogJ(id, place) => "2026-01-01T00:00:01.000Z,2.0,58d8,6 [FLog::Output] ! Joining game '" id "' place " place " at 10.0.0.1`n"
    steps := [["Home", LogT("setStage: (stage:Native)") LogT("setStage: (stage:LuaApp)")]
        , ["open the game (line half written)", LogT("launchUGCGameInternal") LogT("setStage: (stage:UGCGame)") SubStr(LogJ("aaaa-1111", GAME_PLACE), 1, 60)]
        , ["the rest of the line", SubStr(LogJ("aaaa-1111", GAME_PLACE), 61)]
        , ["new room (teleport)", LogJ("bbbb-2222", GAME_PLACE)]
        , ["Leave", LogT("leaveUGCGameInternal") LogT("setStage: (stage:LuaApp)")]
        , ["another game", LogT("setStage: (stage:UGCGame)") LogJ("cccc-3333", "1234567")]]
    for s in steps {
        FileAppend(s[2], lf, "UTF-8-RAW")
        ReadRobloxLog(st)
        FileAppend(Format("roblox log: {:-34} -> {} {}`n", s[1], st.where, st.place), "*")
    }
    st := NewRobloxLog(), st.path := lf         ; first look at a log already written
    ReadRobloxLog(st)
    FileAppend(Format("roblox log: {:-34} -> {} {}`n", "(read from the end)", st.where, st.place), "*")
    FileDelete(lf)
    FileAppend(BuildPayload("status", true, true, "", true) "`n", "*")
   FileAppend(BuildPayload("alert", true, false, {title: "No new rebirths for 10 min", text: "stuck at 52"}) "`n", "*")
    FileAppend(BuildPayload("recovered", false, false, {title: "Back to normal", text: "Roblox closed - over"}) "`n", "*")
    FileAppend(BuildPayload("stop", false, true) "`n", "*")
    FileAppend(BuildPayload("exit", false, false, {title: "Macro exited", text: "The macro closed because it was quit."}) "`n", "*")
    FileAppend(BuildPayload("rejoin", true, false, {title: "Rejoin gave up", text: "Stopped in the lobby", failed: true}) "`n", "*")
    ; webhook URLs: plain and in a thread
    saved := cfg.webhook
    for u in ["https://discord.com/api/webhooks/111/AbC-1", "https://discord.com/api/webhooks/111/AbC-1?thread_id=222"
            , "https://discord.com/api/webhooks/111/AbC-1?wait=true"] {
        cfg.webhook := u
        FileAppend(Format("webhook {}: valid {}  post {}  edit {}  live {}`n", A_Index, ValidWebhook(u) ? 1 : 0
            , WebhookUrl(), WebhookUrl("/messages/5"), WebhookUrl("", "wait=true")), "*")
    }
    cfg.webhook := saved
    ; a bot (made-up token: its first part is "123456789012345678" in base64)
    keepBot := [cfg.botToken, cfg.botChannel]
    ; (put together from pieces, so GitHub's secret scanner doesn't take this fake one for a real token)
    cfg.botToken := "MTIzNDU2Nzg5MDEyMzQ1Njc4" "." "GabcDe" "." "abcdefghij" "abcdefghij" "abcdefghij" "0123456789", cfg.botChannel := "987654321098765432"
    FileAppend(Format("bot: on {}  app id {}  post {}  edit {}  auth file {}`n", BotOn() ? 1 : 0, BotAppId()
        , DiscordUrl(), DiscordUrl("/5"), InStr(AuthArg(), "bot_auth.txt") ? "yes" : "no"), "*")
    FileAppend(BuildPayload("status", true, true, "", true) "`n", "*")      ; (with the buttons, no username)
    FileAppend(BuildPayload("shot", true) "`n", "*")
    FileAppend(BuildPayload("weapon", true, false, {title: "Weapon trick", text: "**Weapon:** Ascended Lilac already equipped (slot 4)", failed: false}) "`n", "*")
    FileAppend(BuildPayload("mark", true, false, {title: "Marked problem 2", text: 'stuck on the "box"'}) "`n", "*")
    FileAppend(BuildPayload("mark", true, false, {title: "Marked problem 3", text: ""}) "`n", "*")
    FileAppend(Format("bot token in the log: {}`n", Redact("token " cfg.botToken)), "*")
    ; the ON/OFF switches, with both set up
    keepSw := [cfg.botOn, cfg.webhookOn, cfg.webhook], cfg.webhook := "https://discord.com/api/webhooks/111/AbC-1"
    for sw in [[1, 1], [0, 1], [1, 0], [0, 0]] {
        cfg.botOn := sw[1], cfg.webhookOn := sw[2]
        FileAppend(Format("bot {} webhook {}: posts through {}`n", sw[1] ? "on" : "off", sw[2] ? "on" : "off"
            , !CanPost() ? "nothing (" NoPostWhy() ")" : BotOn() ? "the bot" : "the webhook"), "*")
    }
    cfg.botOn := keepSw[1], cfg.webhookOn := keepSw[2], cfg.webhook := keepSw[3]
    ; who it obeys (made-up IDs): your ID, then the others, each once, junk left out
    keepUsers := [cfg.userId, cfg.botUsers]
    cfg.userId := "123456789012345678", cfg.botUsers := "234567890123456789, 345678901234567890;junk 123456789012345678"
    o := ""
    for id in BotOwners()
        o .= (o = "" ? "" : ",") id
    FileAppend(Format("bot obeys: {}  ·  a stranger: {}`n", o, IsBotOwner("999999999999999999") ? "obeyed!" : "ignored"), "*")
    cfg.userId := keepUsers[1], cfg.botUsers := keepUsers[2]
    try FileDelete(WORK_DIR "\bot_auth.txt")
    cfg.botToken := keepBot[1], cfg.botChannel := keepBot[2]
    ; Roblox's lost-connection box, with and without a Reconnect button (the server shut down)
    Ln(t, y) => {text: t, x: 1000, y: y, w: 200, h: 20, chat: false}
    for box in [[Ln("Disconnected", 500), Ln("Lost connection to the game server (Error Code: 277)", 540), Ln("Leave", 620), Ln("Reconnect", 660)]
              , [Ln("Disconnected", 500), Ln("The game has shut down (Error Code: 288)", 540), Ln("Leave", 620)]
              , [Ln("Leave", 620), Ln("Are you sure?", 540)]] {
        pl := MenuPlan(box, NewRejoin())
        FileAppend(Format("box {}: {} -> {}`n", A_Index, pl.kind = "" ? "(not a menu)" : pl.kind, pl.x = "" ? "wait" : pl.what " at " pl.x "," pl.y), "*")
    }
    ; the title screen of a private room: a normal rejoin plays on in it, a low-day restart leaves it
    title := [Ln("PRIVATE ROOM DAWN", 480), Ln("PLAY", 620), Ln("SERVERS", 700), Ln("SETTINGS", 780)
            , Ln("UPDATES", 860), Ln("STORE", 940), Ln("FEEDBACK", 1020)]
    for nr in [false, true] {
        st := NewRejoin(), st.newRoom := nr
        pl := MenuPlan(title, st)
        FileAppend(Format("private title, new room {}: {} -> {}`n", nr, pl.kind, pl.what), "*")
    }
    ; the deploy screen (lines as OCR read the 1440p one): picking spot 5 from what the number reads
    deploy := [{text: "OF 9", x: 1253, y: 1170, w: 51, h: 14, chat: false}, {text: "DEPLOY", x: 1195, y: 1237, w: 170, h: 26, chat: false}
             , {text: "< BACK", x: 1076, y: 1348, w: 92, h: 18, chat: false}, {text: "RANDOM", x: 1388, y: 1346, w: 104, h: 18, chat: false}]
    keepSpot := cfg.deploySpot
    for c in [[5, "2"], [5, "7"], [5, "9"], [5, "1"], [5, "5"], [5, "?"], [0, "2"]] {
        cfg.deploySpot := c[1], st := NewRejoin(), n := c[2]
        loop 4 {                         ; (an unreadable number: a few looks, then DEPLOY where it is)
            pl := MenuPlan(deploy, st, (*) => n)
            if pl.x != ""
                break
        }
        FileAppend(Format("deploy, want {}, reads '{}': {} at {},{}`n", c[1], n, pl.what, pl.x, pl.y), "*")
    }
    ; ...with "OF 9" read as "OF S" and RANDOM not read (the number's place from "OF S" alone)
    cfg.deploySpot := 5, st := NewRejoin()
    pl := MenuPlan([{text: "OF S", x: 1254, y: 1171, w: 50, h: 11, chat: false}, deploy[2]], st, (*) => "2")
    FileAppend(Format("deploy, 'OF S', want 5, reads '2': {} at {},{}`n", pl.what, pl.x, pl.y), "*")
    ; 12/02 14:45: the save still loading (wait), and "OF 9" read as "9" (still the deploy screen)
    L4(t, x, y, w, h) => {text: t, x: x, y: y, w: w, h: h, chat: false}
    bottom := [L4("< BACK", 1076, 1348, 92, 17), L4("RANDOM", 1388, 1347, 103, 17), L4("9", 1293, 1171, 11, 11)]
    loading := [L4("Load ing :", 1185, 1037, 110, 15), L4("bank", 1318, 1037, 58, 13)
              , L4("LOADING", 1073, 1241, 141, 18), L4("YOUR", 1241, 1241, 78, 18), L4("SAVE. ..", 1343, 1241, 136, 18)]
    for c in [["save loading", Joined(bottom, loading), "private"], ["save loading, not our server", Joined(bottom, loading), "public"]
            , ["only the map loading", Joined(bottom, [loading[1], loading[2]]), "private"], ["'OF 9' read as '9'", bottom, "private"]] {
        st := NewRejoin(), st.phase := c[3]
        pl := MenuPlan(c[2], st)
        FileAppend(Format("deploy, {}: {} -> {}{}  deployed {}`n", c[1], pl.kind = "" ? "(not a menu)" : pl.kind, pl.what
            , pl.x = "" ? " (wait)" : " at " pl.x "," pl.y, st.deployed), "*")
    }
    cfg.deploySpot := keepSpot
    ; the walk's clocks over a 20-minute pause, and over a normal step
    for gap in [1200000, 2000] {
        w := NewRejoin(), w.start := 1000, w.seen := 5000, w.dcSince := gap = 2000 ? 0 : 4000, w.ranAt := 6000
        WalkClock(w, 6000 + gap)
        FileAppend(Format("walk clock, {} s away: start {} seen {} reconnect {}`n", gap // 1000, w.start, w.seen, w.dcSince), "*")
    }
    ; a day that may have lost its last digit
    for t in [[7, 75], [7, 70], [1, 71], [1, 15], [75, 7], [70, 71], [65, ""], [7, 7]]
        FileAppend(Format("day {} after {}: {}`n", t[1], t[2] = "" ? "nothing" : t[2], DayCutShort(t*) ? "lost a digit?" : "fine"), "*")
    for t in [[1, 122, false], [12, 122, false], [7, 75, true], [1, 15, true], [1, 15, false]]
        FileAppend(Format("day {} after {}{}: {} reads`n", t[1], t[2], t[3] ? ", seen dead" : "", DayCutReads(t*)), "*")
    ; ascending at 100/100: the rebirths of the reads, one after another
    for t in [["ascended", 100, [2470, 2490, 2500, 2, 7, 12, 17]], ["one misread", 100, [2490, 24, 2495, 2500]], ["two misreads", 100, [2490, 24, 25, 2500]]
            , ["unreadable while it happened", 100, [2300, 60, 65, 70]], ["just got to 100", 100, [0, 5, 10, 15]], ["a buy", 100, [2400, 2385, 2390]]
            , ["not at 100 yet", 99, [2470, 3, 8, 13]], ["twice", 100, [2500, 1, 6, 11, 1200, 2500, 3, 8, 13]]] {
        st := {peak: 0, low: 0}, at := ""
        for v in t[3]
            if CapStep(st, {reb: v, rebMax: 2500, asc: t[2], ascMax: 100})
                at .= " read " A_Index
        FileAppend(Format("cap, {}: {}`n", t[1], at = "" ? "no ascension" : "ascended at" at), "*")
    }
    ; the daily reward's panel (lines as OCR gives them, with their y), and when to say so
    DL(a*) {
        r := []
        loop a.Length // 2
            r.Push({text: a[A_Index * 2 - 1], x: 80, y: a[A_Index * 2], w: 100, h: 12})
        return r
    }
    for set in [DL("Rewards", 757, "DAILY - WEEK 2 - x1.25", 813, "112.5K Money + 1 Air Strike", 836, "CLICK TO CLAIM", 860, "PLAYTIME", 928, "CLICK TO CLAIM", 1000)
              , DL("Rewards", 757, "DAILY - WEEK 2 - x1.25", 813, "Next in 5h 46m", 860, "PLAYTIME", 928, "CLICK TO CLAIM", 1000)
              , DL("DAILY REWARD", 813, "Next in 38m 38s", 860, "PLAYTIME", 928, "09:48 left", 1000)
              , DL("DAILY REWARD", 813, "PLAYTIME", 928, "CLICK TO CLAIM", 1000), DL("PLAYTIME", 928, "CLICK TO CLAIM", 1000), []]
        FileAppend("daily reward panel " A_Index ": " ((s := DailyState(set)) = "" ? "can't tell" : s) "`n", "*")
    for t in [["", "20261202200000"], ["20261202190000", "20261202200000"], ["20261201200000", "20261202200000"], ["20261201200100", "20261202200000"], ["20261203200000", "20261202200000"]]
        FileAppend(Format("daily reward, told {}: {}`n", t[1] = "" ? "never" : t[1], DailyDue(t*) ? "tell" : "not yet"), "*")
    ; ascending on past 100/100 (only right at it)
    keepCounts := counts
    for t in [["", "REBIRTHS 5/2500 ASCENSIONS 101/100"], [99, "REBIRTHS 5/2500 ASCENSIONS 100/100"], [100, "REBIRTHS 5/2500 ASCENSIONS 101/100"]
            , [75, "REBIRTHS 5/2500 ASCENSIONS 175/100"], [93, "REBIRTHS 5/2500 ASCENSIONS 100 093"], [100, "REBIRTHS 5/2500 ASCENSIONS 701/100"]] {
        counts := t[1] = "" ? "" : {reb: 5, rebMax: 2500, asc: t[1], ascMax: 100}
        pc := ParseCounts(t[2])
        FileAppend(Format("counts at {}: '{}' -> {}`n", t[1] = "" ? "the start" : t[1], t[2], pc ? pc.asc "/" pc.ascMax : "no read"), "*")
    }
    counts := keepCounts
    ; stuck long enough for a restart? (minutes quiet, idle, since the last restart, rebirths)
    for t in [[21, 30, "", 900], [19, 30, "", 900], [21, 2, "", 900], [45, 30, 40, 900], [45, 30, 61, 900], [45, 30, "", 2500], [45, 30, "", ""]]
        FileAppend(Format("stuck {} min, idle {}, last restart {}, rebirths {}: {}`n", t[1], t[2], t[3] = "" ? "none" : t[3] " min ago", t[4] = "" ? "unread" : t[4]
            , StuckTooLong(t[1] * 60000, t[2] * 60000, t[3] = "" ? "" : t[3] * 60000, t[4] = "" ? "" : {reb: t[4], rebMax: 2500}) ? "restart" : "wait"), "*")
    ; which messages are sent again, and how a late one looks
    for t in [["alert", "000"], ["ascend", "502"], ["rejoin", ""], ["alert", "404"], ["status", "000"], ["recovered", "429"]]
        FileAppend(Format("failed {} with http '{}': {}`n", t[1], t[2], ResendWorth(t*) ? "again later" : "dropped"), "*")
    for ex in [{title: "Disconnected", text: "The box is up."}, ""] {
        le := LateExtra({kind: "alert", extra: ex, at: 5, time: "00:00"})
        FileAppend("late: " StrReplace(LateExtra({kind: "alert", extra: le, at: 5, time: "00:00"}).text, "`n", " | ") "`n", "*")    ; (said once, however often it's resent)
    }
    for t in ["MAXED", "Need 2 rebirths", "", "lVlAXED", "Nccd 2 rebirlhs"]
        FileAppend(Format("grey button '{}', level box unreadable: {}`n", t, SaysMaxed(t) ? "maxed" : "not maxed"), "*")
    ; which debug screenshots go when one more is saved (oldest first in the list)
    shots(k, n, t := 0) {
        r := []
        loop n
            r.Push(Format("1202_{:06}_{}.png", t + A_Index, k = "mark" || k = "box" ? k (k = "box" ? "_" : "") A_Index : k))
        return r
    }
    for c in [["9 of a kind, one more", shots("no_hotbar", 9), "no_hotbar"], ["31 of a kind, one more", shots("no_hotbar", 31), "no_hotbar"]
            , ["10 numbered ones, one more", shots("box", 10), "box_11"], ["20 marks, one more", shots("mark", 20), "mark21"]
            , ["60 marks then 40 others, one more", Joined(shots("mark", 60), shots("x", 40, 60)), "y"], ["100 marks, one more", shots("mark", 100), "y"]] {
        d := ShotsToDelete(c[2], c[3])
        FileAppend(Format("shots, {}: {} deleted{}`n", c[1], d.Length, d.Length ? " (" d[1] " .. " d[d.Length] ")" : ""), "*")
    }
    ; the Revive window, whole and half under the tech tree (12/02 14:44), and other text there
    for t in ["You died! Revive now, or stay a ghost until the night ends.", "Max everyo er skill firs`nevive now,`nghost unfil tie night en`nRevive"
            , "host unil me night e", "Max every other skill first`nBiomass`nAGC 93", "Phoenix: revive once per night"]
        FileAppend(Format("death text '{}': {}`n", StrReplace(t, "`n", " | "), IsDeathText(t) ? "died" : "no"), "*")
    ; the cursor pulled to the middle (1280,720) by the mouse lock: sent to, found at
    for t in [[1474, 275, 1280, 720], [187, 1099, 1280, 721], [1474, 275, 1474, 275], [1300, 700, 1280, 720], [187, 1099, 900, 800]]
        FileAppend(Format("cursor sent to {},{}, found at {},{}: ", t*) (PulledToMiddle(t[3], t[4], t[1], t[2], 1280, 720) ? "locked" : "fine") "`n", "*")
    ; the Memory Repository box's buttons, and a note from Discord
    mb := MemoryButtons([L4("O MEMORY REPOSITORY", 812, 352, 355, 31), L4("100 ASCEND CREDIT", 1290, 960, 188, 20), L4("NOT NOW", 1568, 1052, 118, 18)])
    FileAppend(Format("memory box: {} credit {} not now {}  ·  another screen: {}`n", mb.box, mb.credit ? mb.credit.x : "-", mb.notNow ? mb.notNow.x : "-"
        , MemoryButtons([L4("ASCENSION 93", 1521, 328, 107, 8)]).box), "*")
    FileAppend("note: '" CleanNote(" it's`tstuck`r`non the box ") "'  a 400-character one: " StrLen(CleanNote(StrReplace(Format("{:400}", ""), " ", "x"))) "`n", "*")
    ; weapon names as OCR reads them under the hotbar slots
    for t in [["Ascended Lilao", "Ascended Lilac"], ["Ascenclecl Lilac...", "Ascended Lilac"], ["Shattered Sun", "Ascended Lilac"]
            , ["Shatterod Sun", "Shattered Sun"], ["Curve Blade +10", "Shattered Sun"]
            , ["A scenclecl Lil ac...", "Ascended Lilac"], ["Strararmacla +1", "Ascended Lilac"], ["UUSIIACKLEDI", "Shattered Sun"]
            , ["Lil", "Ascended Lilac"], ["Lil", "Shattered Sun"], ["Land Anchor +10", "Ascended Lilac"], ["Sav Blade", "Shattered Sun"]
            , ["Rete)geuse t 10", "Ascended Lilac"], ["Shatt", "Shattered Sun"]]
        FileAppend(Format("name score '{}' vs '{}': {}`n", t[1], t[2], NameScore(t[1], t[2])), "*")
    ; the lobby's start day box (OCR box sizes as read at 1440p: "DAY 1" = 64x12)
    for t in [["DAY 1", 64, 12], ["DAY 15", 80, 12], ["DAY1", 64, 12], ["15", 28, 12], ["DAY 6S", 80, 12]
            , ["DAY 5", 80, 12], ["DAY 155", 80, 12], ["DAY 55", 80, 12], ["DAY 30", 80, 12], ["DAY 75", 80, 12]
            , ["so", 25, 12], ["DAYso", 80, 12]] {
        v := FixDigits(StrReplace(RegExReplace(t[1], "i)DAY"), " "))
        why := StartDayDoubt({text: t[1], w: t[2], h: t[3]}, v)
        FileAppend(Format("start day '{}' {}x{} -> {}: {}`n", t[1], t[2], t[3], v, why = "" ? "ok" : why), "*")
    }
    ; the lobby's start day arrows wrap both ways (1 '<' = 65): the short way round
    for t in [[1, 65], [25, 65], [5, 65], [65, 1], [50, 15], [1, 15], [65, 65]] {
        w := DayPath(t[1], t[2])
        FileAppend(Format("start day {} -> {}: {} x {}`n", t[1], t[2], w.n, w.up ? "'>'" : "'<'"), "*")
    }
    FileAppend(Format("start day setting 70 -> aims for {}`n", DayStep(70)), "*")
    ; hotbar reads (slot x positions as seen 11/29, MENU button 670+66 wide): the real
    ; row, one slot, and the shifted ones read while the tree's tab bar fades out
    global hotbarAt
    keepBar := hotbarAt, hotbarAt := {x: 670, y: 1378, w: 66, h: 18}
    for xs in [[804, 906, 1008, 1108, 1210, 1312, 1412, 1514, 1616], [794], [1108, 1210, 1312, 1412]
            , [906, 1008, 1108, 1210, 1312, 1412, 1514, 1616], [1210, 1312]] {
        slots := [], s := ""
        for x in xs
            slots.Push({n: A_Index, x: x}), s .= (s = "" ? "" : ",") x
        FileAppend(Format("hotbar slots at {}: {}`n", s, HotbarShifted(slots) ? "shifted - read again" : "ok"), "*")
    }
    hotbarAt := keepBar
    ; the day panel, as OCR read it on the 11/29 debug shots (and chat that must not count)
    PanelLn(t, x, y, w := 60, h := 14) => {text: t, x: x, y: y, w: w, h: h}
    for set in [[PanelLn("Day 70", 36, 494, 57, 18), PanelLn("TIME LEFT", 44, 582), PanelLn("NIGHT - BLITZKRIEG", 42, 626)]
              , [PanelLn("Day 66", 36, 494, 58, 18), PanelLn("NIGHT -", 42, 658), PanelLn("• NOOt", 200, 658)]
              , [PanelLn("Day 71", 36, 494, 56, 18), PanelLn("ECLIPSE -", 42, 626)]
              , [PanelLn("Day 78", 36, 494, 58, 18), PanelLn("DAY", 42, 626)]
              , [PanelLn("Day 75", 36, 494, 57, 18), PanelLn("NIGHT - DARKEST NIGHT - FOURTH", 42, 626)]
              , [PanelLn("Day 68", 36, 494, 57, 18), PanelLn("NIGHT - DARKEST NIGHT - FIRST", 42, 626)]       ; (user's shot, 11/30)
              , [PanelLn("Day 5 night soon", 36, 420), PanelLn("NIGHT is coming", 40, 440)]
              , [PanelLn("Day 70", 36, 494, 57, 18), PanelLn("night - easy", 42, 626)]
              , [PanelLn("Day 77", 36, 494, 58, 18), PanelLn("NIGHT -", 42, 658), PanelLn("NIGHT ARtvlAGEDDON", 42, 658)]
              , [PanelLn("Day 71", 36, 494, 56, 18), PanelLn("ECLIPSE - ARMAGEDDON • DUSK VIOLET", 42, 626)]
              , [PanelLn("Day 73", 36, 494, 58, 18), PanelLn("NIGHT - BRUTAL • DAWI", 42, 658)]
              , [PanelLn("Day 66", 36, 494, 58, 18), PanelLn("NIGHT - NIGHTMARE NOOF", 42, 658)]
              , [PanelLn("Day 76", 36, 494, 58, 18), PanelLn("NIGHT - EASY MIDNIGY", 42, 658)]
              , [PanelLn("Dayi", 36, 494, 46, 18), PanelLn("TIME TEFi", 43, 576), PanelLn("DAY", 42, 626)]          ; (day 1, 11/29 16:37)
              , [PanelLn("Day 70", 37, 494, 57, 17), PanelLn("NIGHT - BLITZKRIEG", 42, 626), PanelLn("Day 1", 279, 832, 38, 15)]   ; (+ the Rewards panel's "Day 1")
              , [PanelLn("Day 1", 279, 832, 38, 15), PanelLn("DAYS STREAK", 348, 886)]                            ; (the Rewards panel alone)
              , [PanelLn("Day 12", 36, 800, 58, 18), PanelLn("NIGHT - BRUTAL", 42, 964)]                      ; (the panel moved down)
              , [PanelLn("Dayi", 36, 494, 46, 18), PanelLn("INTERMISSION", 42, 626, 128, 14)]                     ; (11/30 11:44:40, the room back on day 1)
              , [PanelLn("Day 69", 36, 494, 58, 18), PanelLn("NTERMISSION", 42, 626, 120, 14)]] {
        r := PhaseFromLines(set)
        FileAppend(Format("day panel {}: {}`n", A_Index, r ? Format("day {} {} '{}'{}", r.day, r.phase, r.note, r.detail != "" ? " - " r.detail : "") : "not read"), "*")
    }
    ; time to the next ascension / to 100: rebirths, ascensions, rates (whole run, last 15 min)
    for t in [[2148, 86, 25.1, 24.6], [2150, 86, 25.1, 24.6], [0, 88, 24.4, ""], [100, 99, 25, 25], [0, 100, 25, 25], [50, 88, "", ""], [50, 88, 0, ""]] {
        e := AscEta({reb: t[1], rebMax: 2500, asc: t[2], ascMax: 100}, {rebMin: t[3], recentMin: t[4]})
        FileAppend(Format("eta {} rebirths, {} ascensions, {}/min: next {}, to 100 {}`n", t[1], t[2], FmtRate(t[3]), FmtDuration(e.next), FmtDuration(e.all)), "*")
    }
    ; the Ascension popup's button, as captured on 12/01: red (3 times), grey, green, tinted
    for t in [["19:11:15", 0xFDF7F6, 0x922C23, 0xAE61BF, 0xE6CAC9, 0x922C23, 0xB867CB, 0xC26CD6]
            , ["19:11:18", 0xFFFFFF, 0xC9392C, 0xAC65CC, 0xC9392C, 0xC9392C, 0xB76BD9, 0xC170E6]
            , ["20:40:51", 0xFDF8F7, 0x912D23, 0xAF63C1, 0x912D23, 0x912D23, 0xB968CD, 0xC36ED9]
            , ["grey", 0x8D8A84, 0x8D8A84, 0xAC65CC, 0x8D8A84, 0x8D8A84, 0xB76BD9, 0xC170E6]
            , ["green", 0x216F37, 0x216F37, 0xAB64CB, 0x216F37, 0x216F37, 0xB66AD9, 0xC170E5]
            , ["grey with the red tint", 0xCAB0AD, 0xCAADAA, 0xB459A3, 0x5F4747, 0x3E2425, 0xBC5DAC, 0xC35FB2]
            , ["no popup, a red scene", 0x6C2A2C, 0xC9392C, 0x743A31, 0xC9392C, 0xC9392C, 0x743B38, 0x753B3D]]
        FileAppend(Format("ascend button {}: {}`n", t[1], PopupRedFrom([t[2], t[3], t[4], t[5], t[6], t[7], t[8]]) ? "red" : "not red"), "*")
    ; level boxes: a popup's (and the button it gives), or a node's at several zooms
    for t in [[1440, 140, 112, 27], [1492, 367, 112, 26], [1457, 95, 112, 26], [1372, 482, 48, 15], [1386, 446, 54, 17], [1415, 608, 69, 22], [1372, 475, 48, 22]] {
        b := ButtonFromLevelBox(t[1], t[2], t[3])
        FileAppend(Format("level box {}x{}: {}`n", t[3], t[4], IsPopupLevelBox(t[3], t[4]) ? "a popup's, button " b.x "," b.y : "a node's"), "*")
    }
    ; Roblox's chat icon, as captured on the 11/29 debug shots (four points in the bubble, the top bar)
    for t in [["11:39 closed", 0x161517, 0x84A8FF, 0x383739, 0x19181A, 0x171517]
            , ["11:41 closed", 0x161518, 0x84A8FF, 0x38373A, 0x19181B, 0x161517]
            , ["11:12 closed, red tint", 0x571012, 0xA26CAD, 0x6B2629, 0x571215, 0x571012]
            , ["13:00 open", 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0x131317]
            , ["13:33 open", 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0x19191E]
            , ["15:26 open", 0xF7F7F8, 0xF7F7F8, 0xF7F7F8, 0xF7F7F8, 0x121215]
            , ["no top bar (white screen)", 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF]]
        FileAppend(Format("chat icon {}: {}`n", t[1], ChatOpenFrom(px := [t[2], t[3], t[4], t[5], t[6]]) ? "open"
            : ChatClosedFrom(px) ? "closed" : "can't tell"), "*")
    ; night types as read after "NIGHT -": known ones, slips, a clean new word, scraps
    for s in ["- BLITZKRIEG", "- MILD • DAWN", "- NIGHTM", "- Nc", "- BRUTAL NOOf", "ARtvlAGEDDON", "- DARKEST NIGHT - FOURTH", "- WEIRDO", "- 7x"
            , "• • NOON AMBER", "• • MIDNIGHT VIOLET", "• • DAWN VIOLET", "• NOON INDIGO", "• DAWI", "- NIGHn.dARE DUSK VIOLET", "- NIGHT/ARE DUSK AMBER"
            , "ARIVIAGEDDC)N", "• ARLIAGEDDON • DAWN VIOLET", "- ARMAGEDDON NOON INDIGO", "- EASY MIDNIGHT INDIGO", "- BRUTAL•DUSK AMBER"]
        FileAppend(Format("night type '{}': '{}'`n", s, NightType(s)), "*")
    global phase, phaseNote, phaseDay, phaseSince, phaseSeen
    keep := [phase, phaseNote, phaseDay, phaseSince, phaseSeen]
    phase := "Night", phaseNote := "Blitzkrieg", phaseDay := 70, phaseSince := A_TickCount - 190200, phaseSeen := A_TickCount
    FileAppend("phase field: " PhaseText() "`n", "*")
    phase := "Day", phaseNote := "", phaseSince := 0
    FileAppend("phase field: " PhaseText() "`n", "*")
    phase := keep[1], phaseNote := keep[2], phaseDay := keep[3], phaseSince := keep[4], phaseSeen := keep[5]
    ; session: save, wipe, carry on
    global running, upgrades, liveMsgId
    running := true, upgrades := 7, liveMsgId := "1234567890", sessionProblems["x: not found"] := 2
    SaveSession()
    running := false, ascGained := 0, rebGained := 0, upgrades := 0, liveMsgId := "", ascLog := [], rateLog := []
    ok := ResumeSession()
    stopTick := A_TickCount              ; (as if stopped just now: the runtime is exactly the saved hour)
    FileAppend(Format("session resumed: {} -> runtime {}, +{} asc, +{} reb, {} upgrades, live {}, {} rate / {} asc points, problems {}`n"
        , ok, Runtime(), ascGained, rebGained, upgrades, liveMsgId, rateLog.Length, ascLog.Length, sessionProblems.Count), "*")
    ; history: two runs of an older order, one of this one
    try FileDelete(HISTORY_FILE)
    AddHistory("20261127100000", 3600, 3, 4000, 2160, 2, "Midas:0")
    AddHistory("20261127120000", 3600, 4, 4100, 3240, 3, "Midas:0")
    AddHistory("20261128100000", 3600, 5, 4200, 3360, 4, OrderKey())
    FileAppend("history: " OrderHistory() "`n", "*")
    try FileDelete(HISTORY_FILE)
    ; "Need 15 rebirths" button text -> cost
    for t in ["Need 15 rebiråls", "Need 1 rebirål", "Need l,2OO rebirths"]
        FileAppend(t " -> " (RegExMatch(t, "i)need\W{0,3}([0-9OoIl|SsB,.]{1,8})", &m) ? FixDigits(RegExReplace(m[1], "[,.]")) : "?") "`n", "*")
    CraftSelfTest()
    CaseSelfTest()
    ; every Extras switch off: back to the plain messages
    cfg.showEta := cfg.showDoing := cfg.showWeapon := cfg.showProblems := cfg.stopSummary := 0
    FileAppend(BuildPayload("status", false) "`n", "*")
    FileAppend(BuildPayload("stop", false) "`n", "*")
    FileAppend("message id: " MessageId('{"type":0,"content":"a {b} [c] \"q\"","attachments":[{"id":"111","filename":"x.png"}],'
        . '"embeds":[{"title":"T","fields":[{"name":"n","value":"}{"}]}],"author":{"id":"222","bot":true},"id":"333","channel_id":"444"}') "`n", "*")
}

; ================================================================ tree upgrades
; Each skill is a hexagon with a dark level box; the helper finds those boxes.
; Clicking a skill opens a popup (title = skill name, button = "Upgrade (-N RP)"
; or "MAXED"); each double click on Upgrade buys one level.

; Stored as "Midas:1|Godly Precision:3|Midas:0" (0 = MAX).
LoadOrder() => ParseOrder(IniRead(INI, "Upgrades", "Order", ""))

ParseOrder(s) {
    list := []
    for item in StrSplit(s, "|") {
        parts := StrSplit(item, ":")
        name := Trim(parts[1])
        if !IndexOf(SKILLS, name)
            continue
        lvl := parts.Length > 1 && IsInteger(parts[2]) ? Integer(parts[2]) : 0
        list.Push({name: name, lvl: lvl >= MaxLevel(name) ? 0 : Max(0, lvl)})
    }
    return list
}

MaxLevel(name) => MAX_LEVEL.Has(name) ? MAX_LEVEL[name] : 5
LevelText(lvl) => lvl = 0 ? "MAX" : "Lv " lvl

; Done when the skill is maxed, or known to be at (or past) the step's level.
StepDone(st) => maxed.Has(st.name) || (st.lvl && levels.Has(st.name) && levels[st.name] >= st.lvl)

; The last step for a skill (and its index), or "".
LastStep(name, &idx := 0) {
    i := order.Length
    while i >= 1 {
        if order[i].name = name {
            idx := i
            return order[i]
        }
        i--
    }
    return ""
}

InOrder(name) {
    for st in order
        if st.name = name
            return true
    return false
}

IndexOf(list, value) {
    for item in list
        if item = value
            return A_Index
    return 0
}

OrderChanged() {
    IniWrite(OrderKey(), INI, "Upgrades", "Order")
    if preset != ""
        IniWrite(OrderKey(), INI, "Presets", preset)
    ShowOrder()
    if IsObject(ed)
        RedrawTree()
}

; ---- presets: named buy orders, in the ini's [Presets] section as
; "name=Midas:1|Godly Precision:3". Edits go into the loaded one (preset).

PresetNames() {
    names := []
    for line in StrSplit(IniRead(INI, "Presets", , ""), "`n")
        if (p := InStr(line, "=")) > 1
            names.Push(SubStr(line, 1, p - 1))
    return names
}

LoadPreset() {
    name := IniRead(INI, "Upgrades", "Preset", "")
    return name != "" && IndexOf(PresetNames(), name) ? name : ""
}

; Loads a preset as the buy order ("" = keep the order, stop saving edits to a preset).
UsePreset(name, *) {
    global preset
    preset := name
    IniWrite(name, INI, "Upgrades", "Preset")
    if name != "" {
        list := ParseOrder(IniRead(INI, "Presets", name, ""))
        order.Length := 0
        for st in list
            order.Push(st)
        if IsObject(ed)
            ed.sel := 0, ed.scroll := 0
        SetStatus("Buy order: switched to the preset '" name "'")
    }
    OrderChanged()
}

; The Switch button: a menu of the presets.
PresetMenu(*) {
    m := Menu(), names := PresetNames()
    for n in names {
        m.Add(n, UsePreset.Bind(n))
        if n = preset
            m.Check(n)
    }
    if !names.Length {
        m.Add("No presets yet - press Save as new", (*) => 0)
        m.Disable("No presets yet - press Save as new")
    }
    if preset != "" {
        m.Add()
        m.Add("Stop saving edits to '" preset "'", UsePreset.Bind(""))
    }
    m.Show()
}

PresetSaveAs(ctrl, *) {
    global preset
    ctrl.Gui.Opt("+OwnDialogs")
    r := InputBox("A name for the buy order as it is now. Your edits after this go into it.", "Save as a new preset", "w340 h140", preset)
    if r.Result != "OK"
        return
    name := Trim(RegExReplace(r.Value, "[=\[\]\r\n]"))
    if name = ""
        return
    if name != preset && IndexOf(PresetNames(), name)
        && MsgBox("There's already a preset called '" name "'. Replace it with this order?", "Presets", "YesNo") != "Yes"
        return
    preset := name
    IniWrite(name, INI, "Upgrades", "Preset")
    OrderChanged()
}

PresetDelete(ctrl, *) {
    global preset
    ctrl.Gui.Opt("+OwnDialogs")
    if preset = "" {
        MsgBox("No preset is loaded. Pick one with Switch first.", "Presets")
        return
    }
    if MsgBox("Delete the preset '" preset "'? The buy order stays as it is now.", "Presets", "YesNo") != "Yes"
        return
    IniDelete(INI, "Presets", preset)
    preset := ""
    IniWrite("", INI, "Upgrades", "Preset")
    ShowOrder()
}

ShowPreset() {
    ui.presetText.Value := preset = "" ? "Preset: none" : "Preset: " preset
    if IsObject(ed)
        ed.presetText.Value := preset = "" ? "No preset loaded. Save as new keeps this order under a name."
            : "Preset: " preset "   (your edits save into it)"
}

ShowOrder() {
    ShowPreset()
    CaseShowCheck()                      ; (an empty order: no upgrades)
    if !order.Length {
        ui.orderText.Value := "Nothing picked yet. Press 'Edit order on the tree' and click the skills in the order you want them."
        return
    }
    s := ""
    for st in order
        s .= (A_Index > 1 ? "     " : "") A_Index ". " st.name " " Chr(0x2192) " " LevelText(st.lvl) (StepDone(st) ? " " Chr(0x2713) : "")
    ui.orderText.Value := s
}

ForgetTree() {
    global treeMap, btnOff, maxed, levels, layoutMap, fitCount
    treeMap := Map(), btnOff := Map(), maxed := Map(), levels := Map(), layoutMap := Map(), fitCount := 0
    ShowOrder()
    SetStatus("Forgot where the skills are - they'll be looked up again")
}

; One upgrade pass: buy levels in your order until something can't be afforded.
UpgradeStep() {
    global popupBtn, passTried, curNodes, layoutMap, upgradeState, waitingFor, revealTried, waitCost, lastPassAt
    sc := TraceScope("UpgradeStep", "levels " MapPairs(levels) "  maxed " MapKeys(maxed) "  known spots " MapKeys(treeMap))
    upgradeState := "wait", waitingFor := "", revealTried := false, waitCost := "", lastPassAt := A_TickCount
    todo := false, plan := ""
    for st in order {
        plan .= A_Index "." st.name " " LevelText(st.lvl) (StepDone(st) ? " (done)" : "") "  "
        if !StepDone(st)
            todo := true
    }
    Trace("order: " plan)
    if !todo {
        waitingFor := "(buy order done)"
        return sc.Ret("order done")
    }
    SetStatus("Upgrade: looking at the tree")
    if !EnsureAscTab() {
        upgradeState := "retry"
        return sc.Ret("retry: no ASCENSION tab")
    }
    curNodes := ScanTree()
    if !curNodes.Length && UnzoomTree("looking for skills to upgrade")
        curNodes := ScanTree()
    if !curNodes.Length {
        SetStatus("Upgrade: can't see any skills in the tree")
        DebugShot("no_skills")
        upgradeState := "retry"
        return sc.Ret("retry: no skills on screen")
    }
    ClosePopup(curNodes)
    popupBtn := ""                       ; the Ascension popup is closed now too
    curNodes := FitTree(ScanTree())
    layoutMap := FitLayout(curNodes)
    passTried := Map()
    before := upgrades
    for st in order {
        if aborting || !running
            break
        if StepDone(st)
            continue
        r := BuyWithPath(st.name, st.lvl)
        Trace(Format("step {} ({} {}): {}", A_Index, st.name, LevelText(st.lvl), r = "" ? "(hiccup - retry)" : r))
        if r = ""
            upgradeState := "retry"
        ; Not on screen (say, half under the game's bottom bar): look again soon,
        ; zooming out a step more, and don't start ascending meanwhile - a few
        ; times, then it counts as waiting (ascending allowed) so a skill that
        ; really can't be found doesn't hold everything up.
        if r = "hidden" && retries < 3
            upgradeState := "retry"
        if r = "maxed" || r = "reached" {
            Note("step" A_Index, Format("step {}: {} {} done", A_Index, st.name, LevelText(st.lvl)))
            continue
        }
        if r = "broke" && waitingFor = ""
            waitingFor := st.name " " LevelText(st.lvl), waitCost := brokeCost
        if cfg.skipBroke
            continue
        break                            ; wait: saving up, or not reachable yet
    }
    if upgrades > before
        upgradeState := "progress"
    ShowOrder()
    ClosePopup(curNodes)
    return sc.Ret(Format("state '{}', bought {} level(s), waiting for '{}' cost {}", upgradeState, upgrades - before, waitingFor, waitCost = "" ? "?" : waitCost))
}

; A skill on the tree, for the log: "512,300 grey box 40x18".
NodeStr(n) => IsObject(n) ? Format("{},{}{}{} box {}x{}", n.x, n.y, n.purple ? " PURPLE" : "", n.gray ? " grey" : "", n.bw, n.bh) : "-"

; Matches the skills on screen to the known tree layout. The purple Ascension
; node and Transcendence right below it fix the scale and position; every other
; skill is then where the layout puts it, give or take. Each match is still
; checked against the popup's title before anything is bought.
FitLayout(nodes) {
    global layoutMissed
    layoutMissed := Map()
    found := Map(), asc := "", tr := ""
    for n in nodes
        if n.purple
            asc := n
    if !asc {
        Trace("layout: no purple Ascension node among " nodes.Length " skills - can't match the layout")
        return found
    }
    for n in nodes
        if !n.purple && n.y > asc.y && Abs(n.x - asc.x) < (n.y - asc.y) * 0.35 && (!tr || n.y < tr.y)
            tr := n
    if !tr {
        Trace("layout: Ascension at " NodeStr(asc) " but nothing below it to take as Transcendence")
        return found
    }
    la := LayoutPos("Ascension"), lt := LayoutPos("Transcendence")
    s := (tr.y - asc.y) / (lt.y - la.y)
    found["Transcendence"] := tr
    used := Map(tr, true)
    missed := ""
    for nd in TREE_NODES {
        if nd[1] = "Ascension" || nd[1] = "Transcendence"
            continue
        px := asc.x + (nd[2] - la.x) * s, py := asc.y + (nd[3] - la.y) * s
        best := "", bestD := 45 * s      ; under half the gap between neighbours
        for n in nodes
            if !n.purple && !used.Has(n) && (d := Sqrt((n.x - px) ** 2 + (n.y - py) ** 2)) < bestD
                best := n, bestD := d
        if best
            found[nd[1]] := best, used[best] := true
        else {
            missed .= nd[1] " (expected " Round(px) "," Round(py) ")  "
            layoutMissed[nd[1]] := {x: Round(px), y: Round(py)}
        }
    }
    if cfg.trace {
        m := ""
        for name, n in found
            m .= name "=" n.x "," n.y (n.gray ? "g" : "") "  "
        extra := ""
        for n in nodes
            if !n.purple && !used.Has(n)
                extra .= NodeStr(n) "; "
        Trace(Format("layout: scale {:.3f}, Ascension {}, matched {}: {}", s, NodeStr(asc), found.Count, m))
        if missed != ""
            Trace("layout: not on screen: " missed)
        if extra != ""
            Trace("layout: on screen but matching no layout spot: " extra)
    }
    return found
}

LayoutPos(name) {
    for nd in TREE_NODES
        if nd[1] = name
            return {x: nd[2], y: nd[3]}
}

; Skills between `name` and the centre, centre first.
Ancestors(name) {
    chain := []
    loop {
        parent := ""
        for nd in TREE_NODES
            if nd[1] = name
                parent := nd[4]
        if parent = ""
            break
        chain.InsertAt(1, parent)
        name := parent
    }
    return chain
}

; The tree only opens outward: a skill can be bought once the one before it has
; a level. So first give 1 level to any not-yet-bought (grey) skill between
; `name` and the centre, centre first, then buy `name` up to level `lvl`
; (0 = MAX). Returns "reached", "maxed", "broke" (can't afford), "hidden"
; (not on screen) or "".
BuyWithPath(name, lvl) {
    global curNodes, layoutMap
    sc := TraceScope("BuyWithPath", name " to " LevelText(lvl) "  path: " Obj(Ancestors(name)))
    for a in Ancestors(name) {
        if maxed.Has(a) || (levels.Has(a) && levels[a] >= 1) {
            Trace("path: " a " already has a level (" (maxed.Has(a) ? "MAX" : levels[a]) ")")
            continue
        }
        p := LocateSkill(a, curNodes)
        if !p && !(p := RevealSkill(a)) {
            Missing(a)
            Trace("path skill " a " isn't on screen")
            return sc.Ret("hidden")
        }
        if !p.gray {
            Trace("path: " a " at " NodeStr(p) " isn't grey - taken as bought")
            continue
        }
        if PeekLevel(a, p) && (maxed.Has(a) || levels[a] >= 1) {
            Trace("path: " a " is grey but its level box says " (maxed.Has(a) ? "MAX" : levels[a]) " - taken as bought")
            continue
        }
        SetStatus("Upgrade: 1 level of " a " first (on the way to " name ")")
        r := UpgradeSkill(a, p, 1)
        if r != "reached" && r != "maxed" {
            if r = "broke"
                SetStatus("Saving up for " a " (on the way to " name ")")
            Trace("stopped at path skill " a ": " (r = "" ? "(hiccup)" : r))
            return sc.Ret(r)
        }
        ClosePopup(curNodes)             ; buying it shows the skills behind it
        curNodes := ScanTree()
        layoutMap := FitLayout(curNodes)
    }
    p := LocateSkill(name, curNodes)
    if !p && !(p := RevealSkill(name)) {
        Missing(name)
        return sc.Ret("hidden")
    }
    ; Already there? The level box on the tree says so without opening the skill.
    if PeekLevel(name, p) {
        if maxed.Has(name)
            return sc.Ret("maxed")
        if lvl && levels[name] >= lvl
            return sc.Ret("reached")
    }
    SetStatus("Upgrading " name " to " LevelText(lvl))
    r := UpgradeSkill(name, p, lvl)
    if r = "broke"
        SetStatus("Saving up for " name " (" LevelText(lvl) ")")
    return sc.Ret(r)
}

; A skill the pass needs isn't on screen: it can sit under the game's bottom bar
; (SKILLS / TECH / ASCENSION) when the tree is drawn low after an ascension, where
; no visible skill is near the edge to make FitTree zoom out. So zoom out once
; per pass (never so far that the level boxes get unreadable) and look again.
RevealSkill(name) {
    global treeMap, revealTried
    ; Once per pass when nothing says where it is. But when the layout puts it just
    ; off the screen it's worth zooming again: on 11/30 every rejoin zoomed out for
    ; Enlightenment, then gave up on Mobile Bank (one zoom further out) for a pass.
    why := HiddenSpot(name)
    if (revealTried && why = "") || aborting || !running || SmallestBox(curNodes) < 34 {
        Trace(Format("RevealSkill {}: not zooming ({})", name, revealTried && why = "" ? "already zoomed out once this pass"
            : SmallestBox(curNodes) < 34 ? "level boxes already small (" SmallestBox(curNodes) " px)" : "stopping"))
        return ""
    }
    if revealTried
        Trace("RevealSkill " name ": the layout has it " why " - zooming out again")
    revealTried := true
    if popupOpen
        ClosePopup(curNodes)
    ; Once, or again while the layout still puts it under the chat or off the
    ; screen (zooming draws the tree in towards the middle).
    loop 4 {
        PressKey("-")
        Sleep 400
        treeMap := Map(), btnOff.Clear()     ; zooming moves every skill
        Rescan()
        Log(Format("zoomed out to look for {}: {} skills on screen", name, curNodes.Length))
        if (n := LocateSkill(name, curNodes)) || A_Index = 4 || aborting || !running
            return n
        if (why := HiddenSpot(name)) = "" || SmallestBox(curNodes) < 34
            return ""
        Trace("RevealSkill " name ": still " why " - zooming out once more")
    }
}

; Why the last layout fit has `name` where no scan can see it ("" if it doesn't):
; under the chat, or outside the part of the screen the tree is scanned in.
; The scan finds skills by their level box, which hangs below the hexagon
; (2-3 box heights under the spot ScanTreeOnce gives), so it's the box that has
; to fit: on 11/30 Mobile Bank was "expected 1425,1318", inside the area (to
; 1324) by its centre but not by its box, and every skill got opened one by one.
HiddenSpot(name) {
    if !layoutMissed.Has(name)
        return ""
    p := layoutMissed[name]
    if ChatCovers(p.x, p.y)
        return Format("at {},{}, under the chat", p.x, p.y)
    bw := 0, bh := 0
    for n in IsObject(curNodes) ? curNodes : []
        bw := Max(bw, n.bw), bh := Max(bh, n.bh)
    if Area(NODE_AREA, &x, &y, &w, &h)
    && (p.x - bw / 2 < x || p.x + bw / 2 > x + w || p.y < y || p.y + 3 * bh > y + h)
        return Format("at {},{}, off the screen", p.x, p.y)
    return ""
}

; A skill the pass needs isn't on screen (or wouldn't open): say so, log what
; the scan saw, and keep a screenshot.
Missing(name) {
    SetStatus("Upgrade: can't find " name " in the tree")
    seen := ""
    for nm, n in layoutMap
        seen .= (seen = "" ? "" : ", ") nm
    NoteProblem(name, Format("upgrade {}: not found ({} skills on screen; layout matched: {})", name, curNodes.Length, seen = "" ? "none" : seen))
    DebugShot("missing_" StrReplace(name, " "))
}

; Skills on screen: [{x, y, purple, gray}] where x, y is a spot to click on the
; hexagon and gray means not bought yet.
; A scan that suddenly sees far fewer skills than the last one (a screen flash,
; e.g. when the game rebirths you) is retried after a moment.
ScanTree() {
    static last := 0
    sc := TraceScope("ScanTree", "last scan saw " last)
    loop 3 {
        nodes := ScanTreeOnce()
        if nodes.Length >= Max(1, last // 2) || aborting
            break
        Trace(Format("scan {}: only {} skills (last time {}) - a screen flash? looking again", A_Index, nodes.Length, last))
        Sleep 400
    }
    if nodes.Length
        last := nodes.Length
    if cfg.trace {
        s := ""
        for n in nodes
            s .= NodeStr(n) "; "
        Trace(nodes.Length " skills: " s)
    }
    sc.Ret(nodes.Length " skills")       ; (the log line only - the list is what's returned)
    return nodes
}

ScanTreeOnce() {
    nodes := []
    if !Area(NODE_AREA, &x, &y, &w, &h)
        return nodes
    loop parse Helper("nodes", x, y, w, h), "`n", "`r" {
        f := StrSplit(A_LoopField, "|")
        ; (nothing in the chat corner counts while the chat may be open: never click
        ; there then. Seen closed, the tree there is fair game - no zooming out for it.)
        if f.Length >= 6 && IsInteger(f[1]) && !ChatCovers(Integer(f[1]) + Integer(f[3]) // 2, Integer(f[2]))
            nodes.Push({x: Integer(f[1]) + Integer(f[3]) // 2, y: Integer(f[2]) - 2 * Integer(f[4])
                      , bx: Integer(f[1]), by: Integer(f[2]), bw: Integer(f[3]), bh: Integer(f[4])
                      , purple: f[5] = "1", gray: f[6] = "1"})
    }
    return nodes
}

; Reads the level box under a skill on the tree ("1/5", "MAX") without opening
; it, and remembers what it says. True when it could be read.
PeekLevel(name, n) {
    raw := Helper("lv", n.bx, n.by, n.bw, n.bh)
    t := StrReplace(raw, "S", "5")
    if InStr(t, "MAX") {
        maxed[name] := true
        Trace("PeekLevel " name ": MAX (box read '" Trim(raw, "`r`n ") "')")
        return true
    }
    ; (the slash can come back doubled: "1//5" 34 times on 11/30, each one unread)
    if RegExMatch(t, "(\d+)\s*/{1,2}\s*(\d+)", &m) && Integer(m[1]) <= Integer(m[2]) {
        levels[name] := Integer(m[1])
        if Integer(m[1]) >= Integer(m[2])
            maxed[name] := true
        Trace(Format("PeekLevel {}: level {}/{} (box read '{}'){}", name, m[1], m[2], Trim(raw, "`r`n "), Integer(m[1]) >= Integer(m[2]) ? " = MAXED" : ""))
        return true
    }
    Trace("PeekLevel " name ": unreadable (box read '" Trim(raw, "`r`n ") "')")
    return false
}

; Looks at the tree again: skills further down a branch only appear once the
; skill before them has a level, so after buying one the old scan is out of date.
Rescan() {
    global curNodes, layoutMap
    if popupOpen
        ClosePopup(curNodes)
    curNodes := ScanTree()
    layoutMap := FitLayout(curNodes)
}

; Zooms out (the game's "-" key) while skills sit at the edge of the screen,
; i.e. more of the tree may be hiding past it. Stops when zooming shows no
; more, and remembers that, so later passes don't keep shrinking the tree
; (only a newly revealed skill makes it try again). Never zooms so far that the
; level boxes get too small to read.
; And the other way ("=", user 11/29): a zoom-out that showed nothing new is
; undone, and a small tree with room around it is zoomed in. Without that the
; tree only ever shrank: level boxes 79 px wide at 13:00 on 11/29, 42 px by
; 16:03, until after an ascension its skills were too small to find.
FitTree(nodes) {
    global treeMap, fitCount
    static inStopped := -1               ; skills on screen when zooming in last went too far
    out := false
    if nodes.Length && SmallestBox(nodes) > 100 && UnzoomTree("level boxes " SmallestBox(nodes) " px wide, 60 is the usual")
        nodes := ScanTree()
    loop 4 {
        if !nodes.Length || aborting || nodes.Length <= fitCount || !NearEdge(nodes) || SmallestBox(nodes) < 34
            break
        PressKey("-")
        Sleep 400
        more := ScanTree()
        treeMap := Map(), btnOff.Clear()  ; zooming moves every skill
        Log(Format("zoomed out: {} -> {} skills on screen", nodes.Length, more.Length))
        if more.Length > nodes.Length {
            nodes := more, out := true
            continue
        }
        fitCount := more.Length
        ZoomIn()                         ; (it showed nothing new: back to where it was)
        Sleep 400
        nodes := ScanTree()
        Log(Format("zoomed back in: zooming out showed nothing new ({} skills on screen)", nodes.Length))
        break
    }
    if out || nodes.Length = inStopped
        return nodes
    tries := 0
    loop 6 {
        b := SmallestBox(nodes)
        if !nodes.Length || aborting || b >= 50 || NearEdge(nodes)     ; (60 px wide is the usual size)
            break
        way := ZoomIn()
        Sleep 400
        more := ScanTree()
        treeMap := Map(), btnOff.Clear()
        if more.Length < nodes.Length || NearEdge(more) {
            n0 := nodes.Length
            PressKey("-")                ; (a skill went off the edge or out of sight: one step back, and leave it)
            Sleep 400
            nodes := ScanTree(), inStopped := nodes.Length
            Log(Format("zoom in: one step too far ({} -> {} skills{}) - back out", n0, more.Length, NearEdge(more) ? ", one at the edge" : ""))
            break
        }
        if SmallestBox(more) <= b {
            nodes := more
            ; that way did nothing: the next one (= / + key, numpad +, scroll wheel), each once
            if ++tries < ZoomWays().Length && ZoomIn(true) != way {
                Log("zoom in: " way " didn't make the tree any bigger - trying " ZoomIn("which"))
                continue
            }
            inStopped := nodes.Length
            Log("zoom in: none of " ZoomWaysText() " made the tree any bigger (level boxes " b " px wide) - leaving it")
            break
        }
        Log(Format("zoomed in with {}: level boxes {} -> {} px wide ({} skills on screen)", way, b, SmallestBox(more), more.Length))
        nodes := more
    }
    return nodes
}

; Zooming in on the tree (the "+" key: user 11/29; the scroll wheel does it too).
; Roblox sees the main keyboard's +/= key as "=", so that first; if it ever does
; nothing, the numpad +, then the wheel over the middle of the tree. The one that
; worked is used from then on. ZoomIn() zooms and returns which way it used;
; ZoomIn(true) moves on to the next way; ZoomIn("which") names the current one.
ZoomWays() => ["=", "NumpadAdd", "WheelUp"]
ZoomWaysText() => "the +/= key, numpad + or the scroll wheel"
ZoomIn(arg := "") {
    static i := 1
    if arg = true {
        i := Mod(i, ZoomWays().Length) + 1
        return ZoomWays()[i]
    }
    way := ZoomWays()[i]
    if arg = "which"
        return way
    if way = "WheelUp" {
        if Area(NODE_AREA, &x, &y, &w, &h) {
            MouseMove x + w // 2, y + h // 2, 0
            Nudge()
        }
        if cfg.trace
            Trace("WHEEL up  from " Caller())
        Send "{WheelUp}"
    } else
        PressKey(way)
    return way
}

; The tree zoomed in so far that its level boxes are too big for the skill finder
; (it takes up to 140 px wide; 11/29 19:57 they were ~180 and it saw no skills at
; all, so nothing was bought or ascended): zoom out ("-") until skills show at a
; size it reads well (90 px or less; 60 is the usual), up to 10 steps. Only with
; the tree open on ASCENSION. True if it zoomed and skills are showing now.
UnzoomTree(why) {
    global treeMap
    static lastAt := 0
    if A_TickCount - lastAt < 20000 || !FindAscTab()     ; (not over and over; and only on the tree)
        return false
    lastAt := A_TickCount
    nodes := ScanTreeOnce(), steps := 0
    while steps < 10 && !aborting && running && !(nodes.Length && SmallestBox(nodes) <= 90) {
        PressKey("-")
        Sleep 400
        steps++
        nodes := ScanTreeOnce()
    }
    if !steps
        return false
    treeMap := Map(), btnOff.Clear()       ; zooming moves every skill
    if nodes.Length {
        Log(Format("zoomed out {} step{} ({}): the tree was zoomed in too far to see its skills - {} on screen now, level boxes {} px"
            , steps, steps = 1 ? "" : "s", why, nodes.Length, SmallestBox(nodes)))
        return true
    }
    ; Zooming out never showed a skill: too far in wasn't the trouble (something over
    ; the tree, or already zoomed far out). Put the zoom back as it was, or each
    ; try (every 20 s) would shrink the tree further until nothing could ever show.
    DebugShot("unzoom_no_skills")
    loop steps {
        ZoomIn()
        Sleep 250
    }
    Log(Format("zoomed out {} steps ({}) but no skills showed - zoomed back in, not a zoom problem", steps, why))
    lastAt := A_TickCount + 100000       ; (no trying again for 2 minutes: 20 key presses every 20 s otherwise)
    return false
}

SmallestBox(nodes) {
    m := 999
    for n in nodes
        m := Min(m, n.bw)
    return m
}

; True when a tree skill (one that fits the tree layout, so not some box on the
; game's HUD) sits at the edge of the screen.
NearEdge(nodes) {
    if !Area(NODE_AREA, &x, &y, &w, &h)
        return false
    mx := w * 0.03, my := h * 0.04
    fit := FitLayout(nodes)
    check := fit.Count ? [] : nodes
    for name, n in fit
        check.Push(n)
    for n in check
        if n.bx < x + mx || n.bx + n.bw > x + w - mx || n.y - 40 < y + my || n.by + 20 > y + h - my
            return true
    return false
}

; Clicks empty space, as far from every skill as possible, to close a popup.
; Stays out of the top-left corner where Roblox's chat is.
ClosePopup(nodes) {
    global popupOpen
    popupOpen := false
    if !Area(NODE_AREA, &x, &y, &w, &h)
        return
    best := "", bestD := -1
    for fx in [0.2, 0.4, 0.6, 0.8] {
        for fy in [0.1, 0.35, 0.6, 0.85] {
            px := x + Round(w * fx), py := y + Round(h * fy), d := 100000
            for n in nodes
                d := Min(d, Sqrt((n.x - px) ** 2 + (n.y - py) ** 2))
            if d > bestD
                bestD := d, best := [px, py]
        }
    }
    Trace(Format("ClosePopup: clicking empty space at {},{} ({} px from the nearest skill)", best[1], best[2], Round(bestD)))
    ClickAt(best[1], best[2])
    Sleep 250
}

; Where `name` is on screen: a spot already confirmed by its popup title, else
; where the layout predicts it (unless that spot turned out to be another
; skill), else open unknown skills until it turns up.
LocateSkill(name, nodes) {
    global treeMap
    sc := TraceScope("LocateSkill", name)
    if treeMap.Has(name) {
        m := treeMap[name]
        for n in nodes
            if Abs(n.x - m.x) < 20 && Abs(n.y - m.y) < 20 {
                Trace("at its confirmed spot " m.x "," m.y)
                return sc.Out(NodeStr(n), n)
            }
        Trace("not at its confirmed spot " m.x "," m.y " any more - forgotten")
        treeMap.Delete(name)             ; it moved (or the tree reset)
    }
    if n := FromLayout(name) {
        Trace("where the layout puts it")
        return sc.Out(NodeStr(n), n)
    }
    ; Not in this scan: it may have only just appeared (its parent was bought
    ; since), so look again before opening skills one by one.
    Trace("not in the layout match - rescanning")
    Rescan()
    nodes := curNodes
    if n := FromLayout(name) {
        Trace("in the layout after the rescan")
        return sc.Out(NodeStr(n), n)
    }
    ; The layout puts it under the chat (where the scan ignores every skill) or off
    ; the screen: opening the other skills one by one can't find it, zooming out
    ; can (11/29 13:00: Phoenix under the chat, 6 s of clicking every skill, twice).
    if (why := HiddenSpot(name)) != "" {
        Trace("the layout puts " name " " why " - not opening skills one by one")
        return sc.Out("not found (" why ")", "")
    }
    Trace("still not matched - opening unknown skills one by one")
    for n in nodes {
        if n.purple || Known(n)
            continue
        if aborting || !running
            return sc.Out("aborted", "")
        if (got := IdentifySkill(n)) = name
            return sc.Out("identified at " NodeStr(n), n)
        Trace("  " NodeStr(n) " is '" got "'")
    }
    return sc.Out("not found", "")
}

; Where the layout puts `name`, unless that spot turned out to be another skill.
FromLayout(name) {
    if !layoutMap.Has(name)
        return ""
    n := layoutMap[name]
    for nm, m in treeMap
        if nm != name && Abs(n.x - m.x) < 20 && Abs(n.y - m.y) < 20 {
            Trace("the layout puts " name " at " n.x "," n.y ", but a popup there said '" nm "'")
            return ""
        }
    return n
}

Known(n) {
    if passTried.Has(n.x "," n.y)
        return true
    for name, m in treeMap
        if Abs(n.x - m.x) < 20 && Abs(n.y - m.y) < 20
            return true
    return false
}

; Opens a skill and reads its name off the popup.
IdentifySkill(n) {
    global popupOpen
    passTried[n.x "," n.y] := true
    if popupOpen
        ClosePopup(curNodes)
    ClickAt(n.x, n.y)
    popupOpen := true
    Sleep 250
    btn := OpenedPopupButton(n, "")
    if !btn {
        Trace("IdentifySkill " NodeStr(n) ": no popup opened")
        return ""
    }
    info := ReadSkillPopup(btn)
    if !info || info.name = "" {
        Trace("IdentifySkill " NodeStr(n) ": popup title unreadable")
        return ""
    }
    treeMap[info.name] := {x: n.x, y: n.y}
    btnOff[info.name] := {dx: btn.x - n.x, dy: btn.y - n.y}
    if info.maxed
        maxed[info.name] := true
    if info.lv != ""
        levels[info.name] := info.lv
    return info.name
}

; Buys levels of one skill until it reaches level `target` (0 = until MAXED).
; The level is read off the popup's "LV a/b" box. Returns "reached", "maxed",
; "broke" (a double click didn't buy anything: can't afford it yet) or "" when
; something went wrong.
UpgradeSkill(name, p, target) {
    sc := TraceScope("UpgradeSkill", Format("{} to {} at {}  (known level {}{})", name, target ? "level " target : "MAX", NodeStr(p)
        , levels.Has(name) ? levels[name] : "?", maxed.Has(name) ? ", MAXED" : ""))
    return sc.Ret(UpgradeSkillBody(name, p, target))
}

; A popup read, for the log.
InfoStr(i) => IsObject(i) ? Format("title='{}' LV {}/{} maxed={} need={} cost={} now='{}'"
    , i.name, i.lv = "" ? "?" : i.lv, i.max = "" ? "?" : i.max, i.maxed, i.need, i.cost = "" ? "-" : i.cost, i.now) : "(no popup)"

UpgradeSkillBody(name, p, target) {
    global upgrades, popupOpen, brokeCost
    brokeCost := ""
    if popupOpen
        ClosePopup(curNodes)
    ClickAt(p.x, p.y)
    popupOpen := true
    Sleep 250
    btn := OpenedPopupButton(p, name)
    if !btn {
        NoteProblem(name, Format("upgrade {}: clicked it at {},{} but no popup showed up", name, p.x, p.y))
        DebugShot("no_popup_" StrReplace(name, " "))
        return ""
    }
    info := ReadSkillPopup(btn)
    Trace("popup: " InfoStr(info) "  button " btn.x "," btn.y)
    if !info {
        NoteProblem(name, "upgrade " name ": couldn't read its popup")
        DebugShot("unreadable_" StrReplace(name, " "))
        return ""
    }
    ; An unreadable title (something drawn over it, an odd font render) is fine
    ; when the tree layout or an earlier popup already put this skill here.
    trusted := treeMap.Has(name) || (layoutMap.Has(name) && layoutMap[name] = p)
    if info.name = "" && trusted
        NoteProblem(name "title", "upgrade " name ": title unreadable, going by its place in the tree")
    else if info.name != name {          ; that spot holds another skill
        NoteProblem(name, Format("upgrade {}: the skill at {},{} turned out to be '{}'", name, p.x, p.y, info.name = "" ? "(title unreadable)" : info.name))
        if info.name = ""
            DebugShot("title_" StrReplace(name, " "))
        if treeMap.Has(name)
            treeMap.Delete(name)
        if info.name != ""
            treeMap[info.name] := {x: p.x, y: p.y}
        return ""
    }
    treeMap[name] := {x: p.x, y: p.y}    ; confirmed
    ; If the level box can't be read, fall back on what we knew and count.
    cur := info.lv != "" ? info.lv : (levels.Has(name) ? levels[name] : (p.gray ? 0 : 1))
    Trace(Format("starting level {} ({})", cur, info.lv != "" ? "read off the popup"
        : levels.Has(name) ? "LV box unreadable - using the level remembered from before" : "LV box unreadable - guessed from the node being " (p.gray ? "grey" : "coloured")))
    loop 30 {
        levels[name] := cur
        if info.maxed || (info.max != "" && cur >= info.max) {
            maxed[name] := true
            return "maxed"
        }
        if target && cur >= target
            return "reached"
        if info.need {                   ; grey "Need N rebirths": no point clicking
            brokeCost := info.cost
            Note(name, Format("can't afford {} level {} yet (the game says it needs {} rebirths)"
                , name, cur + 1, info.cost = "" ? "more" : info.cost))
            return "broke"
        }
        if aborting || !running
            return ""
        SetStatus(Format("Upgrading {}: level {} -> {}", name, cur, cur + 1))
        ; Rebirths pay for levels, so the count dropping proves a buy when the
        ; level box can't be read (when it can, it says so by itself, faster).
        rebBefore := info.lv = "" && (c := ReadCounts()) ? c.reb : ""
        if info.lv = ""
            Trace("LV box unreadable: judging the buy by the rebirth count (" (rebBefore = "" ? "also unreadable!" : rebBefore) ")")
        after := ""
        bought := TryBuy(&btn, info, rebBefore, &after, p)
        if !bought && after {
            ; Nothing changed: either it can't be afforded, or the game missed
            ; the click. One more try settles which.
            Trace("no change after the double click - trying once more")
            bought := TryBuy(&btn, info, rebBefore, &after, p)
        }
        if !after {
            ; The popup closed after the click (TryBuy already looked for it
            ; elsewhere): open the skill again and let its level box say.
            ; (11/29 13:32 twice: a red flash over the popup spot for over a second
            ; after the buy, the popup back and a level up 3 s later; so a second
            ; look after a pause)
            loop 2 {
                if A_Index = 2 {
                    Trace("still no popup - waiting a moment (a screen flash?) and opening " name " once more")
                    Sleep 1200
                    ClosePopup(curNodes)
                } else
                    Trace("the popup is gone after the click - opening " name " again to check")
                ClickAt(p.x, p.y)
                popupOpen := true
                Sleep 250
                if (nb := OpenedPopupButton(p, name)) && (after := ReadSkillPopup(nb, true)) {
                    btn := nb
                    bought := after.lv != "" && info.lv != "" ? after.lv > info.lv : after.maxed && !info.maxed
                    Trace("reopened: " InfoStr(after) " -> bought=" bought)
                    break
                }
                if aborting || !running
                    break
            }
        }
        if !after {
            DebugShot("popup_gone")
            NoteProblem(name, "upgrade " name ": its popup closed or changed while buying")
            return ""
        }
        if !bought {
            Note(name, Format("can't afford {} level {} yet (tried twice, LV box {})", name, cur + 1, info.lv = "" ? "unreadable" : "read"))
            return "broke"
        }
        upgrades++
        was := cur
        cur := after.lv != "" ? after.lv : cur + 1
        if cur - was != 1 {
            ; One double click is one level. Anything else is a misread or a double buy.
            Trace(Format("!! LEVEL JUMP: {} went {} -> {} on one double click (before: {}; after: {})", name, was, cur, InfoStr(info), InfoStr(after)))
            DebugShot("level_jump_" StrReplace(name, " "))
        }
        ShowCounts()
        Log(Format("upgraded {} to level {}", name, cur))
        info := after
    }
    Trace("!! gave up after 30 buys in a row")
    return ""
}

; Double-clicks Upgrade once and says whether a level was bought, judged by the
; level box (or the effect line), else by the rebirth count going down. Waits
; up to ~1.5 s for the game to answer. `after` gets the popup read afterwards
; ("" if the popup is gone). After a buy the game can redraw the popup somewhere
; else (it jumped from beside Phoenix to the top-left corner once it was MAXED),
; so when it isn't where it was, it's looked for again near the skill at p and
; `btn` moves with it.
TryBuy(&btn, info, rebBefore, &after, p := "") {
    sc := TraceScope("TryBuy", "button " btn.x "," btn.y "  before: " InfoStr(info))
    sums := LvSums(btn), at := btn
    DoubleClickAt(btn.x, btn.y)
    Sleep 300
    loop 3 {
        after := ReadSkillPopup(btn, true)
        if !after && IsObject(p) && (nb := FindSkillPopup(p)) && (after := ReadSkillPopup(nb, true)) {
            Log(Format("  the popup moved after the click: button now at {},{}", nb.x, nb.y))
            btn := nb
        }
        Trace("look " A_Index ": " InfoStr(after))
        if !after
            return sc.Out("popup gone", false)
        ; Right after a buy the LV box can read as garbage, and then nothing else
        ; here proves the buy (11/28: "can't afford Mobile Bank level 1 (tried
        ; twice)", then "upgraded to level 3"): did the box itself change?
        if after.lv = "" && btn == at && (why := LvBoxChanged(btn, sums)) != ""
            return sc.Out("bought: " why, true)
        if after.lv != "" && info.lv != "" {
            if after.lv > info.lv
                return sc.Out("bought: LV " info.lv " -> " after.lv, true)
        } else if after.now != "" && after.now != info.now && (info.now != "" || info.lv = 0) {
            ; (at level 0 there's no "Now:" line yet: one showing up is the buy)
            return sc.Out("bought: effect line " (info.now = "" ? "appeared" : "changed"), true)
        }
        if after.maxed && !info.maxed
            return sc.Out("bought: now MAXED", true)
        if rebBefore != "" && (c := ReadCounts()) && c.reb < rebBefore
            return sc.Out("bought: rebirths " rebBefore " -> " c.reb, true)
        Sleep 400
    }
    return sc.Out("no change seen in 3 looks", false)
}

; Pixel checksums of a skill popup's "LV a/b" box (where ReadSkillPopup reads it)
; and of a plain stretch of its teal title bar, as a control: ["", ""] if the
; helper didn't answer.
LvSums(btn) {
    s := StrSplit(Trim(Helper("sum", btn.x + 45, btn.y - 174, 110, 22, btn.x + 100, btn.y - 203, 50, 12), " `r`n"), " ")
    return s.Length = 2 ? s : ["", ""]
}

; Why the LV box counts as changed since `before` (LvSums), or "". A tint over
; the whole screen (the red rebirth flash) changes the title bar too: not a buy.
; The new picture must also hold for 300 ms: a flicker that goes back isn't one.
LvBoxChanged(btn, before) {
    if before[1] = ""
        return ""
    s1 := LvSums(btn)
    if s1[1] = "" || s1[1] = before[1] || s1[2] != before[2]
        return ""
    Sleep 300
    s2 := LvSums(btn)
    if s2[1] != s1[1] || s2[2] != before[2]
        return ""
    return "LV box changed (checksum " before[1] " -> " s1[1] ", unreadable as text)"
}

; Logs `msg` unless it's what was last logged about `topic` (no repeats every pass).
Note(topic, msg, asProblem := false) {    ; (not "problem": that would hide Problem())
    if noted.Has(topic) && noted[topic] == msg
        return
    noted[topic] := msg
    if asProblem
        Problem(msg)
    else
        Log(msg)
}
NoteProblem(topic, msg) => Note(topic, msg, true)

; The debug screenshots to delete to make room for one more of `reason`. names: the
; files there, oldest first. One problem keeps its newest SHOTS_KIND, so a repeating one
; can't push out the rest (12/02: 31 of one kind, and no picture of the stuck box left);
; over SHOTS_MAX the oldest go. Marked problems go last of all.
ShotsToDelete(names, reason) {
    kind := ShotKind(reason), same := 0, total := names.Length + 1
    for n in names
        same += ShotKind(n) = kind
    out := []
    for n in names
        if kind != "mark" && ShotKind(n) = kind && same >= SHOTS_KIND
            out.Push(n), same--, total--
    gone := Map()
    for n in out
        gone[n] := true
    for marks in [false, true]
        for n in names
            if total > SHOTS_MAX && !gone.Has(n) && (ShotKind(n) = "mark") = marks
                out.Push(n), gone[n] := true, total--
    return out
}

; "1202_095243_memory_repository_9.png", "memory_repository_9" -> "memory_repository"; "mark2" -> "mark"
ShotKind(s) => RegExReplace(RegExReplace(s, "^\d{4}_\d{6}_|\.png$"), "_?\d+$")

; Saves a screenshot of Roblox to the debug folder next to the script, for
; working out what went wrong. At most one per reason every 2 minutes, and
; only the newest 100 are kept, 10 of one problem (ShotsToDelete).
DebugShot(reason) {
    if lastShot.Has(reason) && A_TickCount - lastShot[reason] < 120000
        return
    if !Client(&cx, &cy, &cw, &ch)
        return
    lastShot[reason] := A_TickCount
    dir := DEBUG_DIR
    DirCreate(dir)
    list := ""                           ; (by time, not by name: the names have no year)
    loop files dir "\*.png"
        list .= A_LoopFileTimeModified "|" A_LoopFileName "`n"
    names := []
    loop parse Sort(RTrim(list, "`n")), "`n"
        if A_LoopField != ""
            names.Push(SubStr(A_LoopField, 16))
    for n in ShotsToDelete(names, reason)
        try FileDelete(dir "\" n)
    name := FormatTime(, "MMdd_HHmmss") "_" reason ".png"     ; (once: the log named the next second's file on 11/29)
    file := dir "\" name
    if InStr(Helper("shot", cx, cy, cw, ch, file), "OK") = 1 {
        global lastDebug := "data\debug\" name    ; (named in the next status update)
        Log("  saved " lastDebug)
    }
}

; The popup's button (green "Upgrade" or grey "MAXED") under a teal title bar.
; Checked left of the button text, and the title bar 197 px above.
SkillButtonShown(b) => SkillPopupKind(PopupPixels(b)) != ""

; "green" / "gray" when PopupPixels show an open skill popup, else "". A white
; button (the grey one in the daytime look) is also what empty sky looks like, and
; a bought skill's cyan passes for the title's teal: then two title spots must be teal.
SkillPopupKind(c) {
    if (k := ButtonKind(c[1])) != ""
        return TealTitle(c) ? k : ""
    return PopupButtonKind(c[1]) = "gray" && TealCount(c) >= 2 ? "gray" : ""
}

; The teal title bar 197 px above the button, checked on its right side (the
; skill's name is on the left and could be in the way).
PopupTitleAt(b) => TealTitle(PopupPixels(b))

; [left of the button, title bar at +110, +140, +30, +150]. The game's FPS counter
; (a dark box 113 px wide, always at ~803-915,100-126 at 1440p) can sit on the
; title bar: on 11/30 07:03 it covered +110 and +140 on Soul Harvest's popup and the
; popup wasn't recognised for 2 minutes. The four spots span 120 px: one stays clear.
; (+30 is right of the longest name, Memory Expansion, which ends near +10; the
; bar's right end is at about +162.)
PopupPixels(b) => Pixels(b.x - 120, b.y, b.x + 110, b.y - 197, b.x + 140, b.y - 197
    , b.x + 30, b.y - 197, b.x + 150, b.y - 197)
TealCount(c) => IsTeal(c[2]) + IsTeal(c[3]) + IsTeal(c[4]) + IsTeal(c[5])
TealTitle(c) => TealCount(c) >= 1

; A popup title's teal: 61AFBF, or as Windows Auto HDR shows it (more saturated,
; 4ADEF3 read through the HDR capture; 96FFFF in a washed-out plain capture).
IsTeal(c) {
    if Near(c, POPUP_TEAL, 45)
        return true
    r := c >> 16 & 0xFF, g := c >> 8 & 0xFF, b := c & 0xFF
    return r <= 0xB4 && g >= 0xA0 && b >= 0xC0 && b - r >= 0x50 && g - r >= 0x40 && b + 8 >= g
}

; The Ascension popup's / node's purple: C973EA, any clear purple-magenta (Auto
; HDR shifts it), or the pale pink a washed-out plain capture makes of it (FFCEFF).
IsPurple(c) {
    if Near(c, PURPLE_NODE, 50)
        return true
    r := c >> 16 & 0xFF, g := c >> 8 & 0xFF, b := c & 0xFF
    ; (the red rebirth flash tints it toward red: C562B3)
    return r >= 0x90 && b >= 0xA0 && g + 0x30 <= r && g + 0x30 <= b
        || r >= 0xE6 && b >= 0xE6 && g >= 0x90 && g <= 0xE0 && r - g >= 0x18
}

; ButtonKind for a popup's button (its title already checked): the game's daytime
; look (and a washed-out HDR capture) turns the grey button white, so white is grey here.
PopupButtonKind(c) {
    if (k := ButtonKind(c)) != ""
        return k
    return Min(c >> 16 & 0xFF, c >> 8 & 0xFF, c & 0xFF) >= 0xE6 ? "gray" : ""
}

; What a popup button pixel is: "green" (Upgrade), "gray" (MAXED) or "". Judged
; by colour family, not one exact colour: the button goes darker while the
; mouse is on it (#216F37 instead of #2F9E4F, as right after a double click),
; and effects like the red rebirth/bleed tint shift every colour a bit.
ButtonKind(c) {
    r := c >> 16 & 0xFF, g := c >> 8 & 0xFF, b := c & 0xFF
    if g - Max(r, b) >= 25 && g >= 80
        return "green"
    ; (the red tint turns grey C9C5BC into C7AEA6..C5918C: red on top, spread up to 0x40)
    spread := Max(r, g, b) - Min(r, g, b)
    if (spread <= 40 || r = Max(r, g, b) && spread <= 0x40 && g >= b - 4) && r >= 120 && r <= 235
        return "gray"
    return ""
}

; The button of the popup that just opened for the skill at p: where it was for
; this skill before, else found by the helper from the popup's teal title bar
; (any button: Upgrade, MAXED or "Need 1 rebirth"). Never by reading text, so
; nothing else on screen (like the chat) can pass for a popup.
OpenedPopupButton(p, name) {
    if name != "" && btnOff.Has(name) {
        b := {x: p.x + btnOff[name].dx, y: p.y + btnOff[name].dy}
        if SkillButtonShown(b) {
            Trace("popup button where it was for " name " last time: " b.x "," b.y)
            return b
        }
        Trace("popup button not at its remembered offset for " name " (" b.x "," b.y ") - searching")
    }
    b := ""
    loop 3 {                             ; it may still be opening
        if b := FindSkillPopup(p)
            break
        Sleep 150
    }
    Trace("popup search near " p.x "," p.y ": " (b ? "button at " b.x "," b.y : "NO POPUP after 3 looks"))
    if b && name != ""
        btnOff[name] := {dx: b.x - p.x, dy: b.y - p.y}
    return b
}

; Asks the helper for a skill popup within 500 px of p: {x, y} of its button.
FindSkillPopup(p) {
    if !Client(&cx, &cy, &cw, &ch)
        return ""
    x1 := Max(cx, p.x - 500), y1 := Max(cy, p.y - 500)
    x2 := Min(cx + cw, p.x + 500), y2 := Min(cy + ch, p.y + 500)
    f := StrSplit(Trim(Helper("popup", x1, y1, x2 - x1, y2 - y1), " `r`n"), "|")
    if f.Length >= 3 && IsInteger(f[1]) && IsInteger(f[2])
        return {x: Integer(f[1]), y: Integer(f[2])}
    return ""
}

; Reads the popup around its button. The layout is fixed: the title sits about
; 197 px above and 151 px left of the button's centre, the "LV a/b" box 173 px
; above and right of it. `now` is the effect line ("Now: +9% money..."), which
; changes with every level bought.
; Quick: only the button colour (green = can buy, grey = MAXED or "Need N
; rebirths") and the level box; with `quick` off it also reads the title. The
; effect line ("Now: ...") is read only when the level box can't be.
; need = the button is grey because you can't afford the next level yet.
ReadSkillPopup(btn, quick := false) {
    info := {name: "", now: "", maxed: false, need: false, lv: "", max: "", cost: ""}
    pc := PopupPixels(btn)
    kind := SkillPopupKind(pc)
    if kind = "" {
        if cfg.trace
            Trace(Format("ReadSkillPopup {},{}: no popup (button pixel {} = {}, title pixels {} / {} / {} / {}, want teal {})", btn.x, btn.y
                , Hex(pc[1]), PopupButtonKind(pc[1]) = "" ? "neither green nor grey" : PopupButtonKind(pc[1])
                , Hex(pc[2]), Hex(pc[3]), Hex(pc[4]), Hex(pc[5]), Hex(POPUP_TEAL)))
        return ""                        ; no popup there
    }
    if !quick
        for scale in [2, 3]
            for l in Ocr(btn.x - 170, btn.y - 213, 300, 32, "light", scale)
                if info.name = ""
                    info.name := MatchSkill(l.text)
    ; "LV 1/5" (the pixel font's 5 can come back as S)
    lvText := StrReplace(RegExReplace(Helper("lv", btn.x + 45, btn.y - 174, 110, 22), "i)^\s*LV\s*"), "S", "5")
    if RegExMatch(lvText, "(\d+)\s*/{1,2}\s*(\d+)", &m)
        info.lv := Integer(m[1]), info.max := Integer(m[2])
    else
        for l in Ocr(btn.x - 175, btn.y - 170, 350, 140, "light", 2)
            if info.now = "" && RegExMatch(l.text, "i)^\W*(now|next)\b")
                info.now := RegExReplace(StrLower(l.text), "[^a-z0-9%]")
    ; A grey button is either MAXED or "Need 1 rebirth": the level box says
    ; which (LV 0/5 = not maxed), else the button's own words.
    if kind = "gray" {
        btnText := ""
        if info.lv != "" && info.max != ""
            info.maxed := info.lv >= info.max
        else {
            btnText := OcrText(btn.x - 150, btn.y - 22, 300, 44, "light", 2)
            info.maxed := SaysMaxed(btnText)
        }
        info.need := !info.maxed
        ; "Need 15 rebirths": what the next level costs, so the macro can wait for
        ; the rebirth count instead of opening the skill again and again
        if info.need && !quick {
            if btnText = ""
                btnText := OcrText(btn.x - 150, btn.y - 22, 300, 44, "light", 2)
            if RegExMatch(btnText, "i)need\W{0,3}([0-9OoIl|SsB,.]{1,8})", &m)
                && (n := FixDigits(RegExReplace(m[1], "[,.]"))) != ""
                info.cost := Integer(n)
        }
        if cfg.trace && btnText != ""
            Trace("grey button reads '" Trim(btnText, "`r`n ") "'")
    }
    if cfg.trace
        Trace(Format("ReadSkillPopup {},{}{}: {} button ({}), LV box read '{}' -> {}", btn.x, btn.y, quick ? " (quick)" : ""
            , kind, Hex(pc[1]), Trim(lvText, "`r`n "), InfoStr(info)))
    return info
}

; The grey button's own words, with the level box unreadable: MAXED only if they say so.
; Nothing readable (a tint over it) used to count as MAXED: on 12/02 15:26 that left Aegis
; at level 2 of 5 for the whole ascension. Now it waits, and the next pass (30 s) reads the
; level off the tree.
SaysMaxed(text) => RegExMatch(text, "i)max|axed") && !RegExMatch(text, "i)need|rebirth") ? true : false

; OCR'd title -> the skill's real name (OCR mangles some letters: "Forwne•s Favor").
MatchSkill(text) {
    t := RegExReplace(StrLower(text), "[^a-z]")
    if StrLen(t) < 3
        return ""
    best := "", bestD := 99
    for s in SKILLS {
        d := Lev(t, RegExReplace(StrLower(s), "[^a-z]"))
        if d < bestD
            bestD := d, best := s
    }
    return bestD <= Max(2, StrLen(t) * 0.3) ? best : ""
}

; Edit distance between two strings.
Lev(a, b) {
    la := StrLen(a), lb := StrLen(b)
    if !la
        return lb
    if !lb
        return la
    prev := []
    loop lb + 1
        prev.Push(A_Index - 1)
    loop la {
        ca := SubStr(a, A_Index, 1)
        cur := [A_Index]
        loop lb
            cur.Push(Min(prev[A_Index + 1] + 1, cur[A_Index] + 1, prev[A_Index] + (ca == SubStr(b, A_Index, 1) ? 0 : 1)))
        prev := cur
    }
    return prev[lb + 1]
}

; ================================================================ order editor
; A drawing of the ascension tree: click skills in the order to buy them.

OpenTreeEditor() {
    global ed
    if IsObject(ed) {
        ShowPreset()
        RedrawTree()
        ed.win.Show()
        return
    }
    ; sel = the selected step (new steps go in after it; 0 = at the end), scroll =
    ; steps hidden above the list, drag = a step being dragged
    ed := {sel: 0, scroll: 0, drag: ""}
    win := Gui("+Owner" ui.win.Hwnd, "Upgrade order")
    win.BackColor := "14171C"
    win.MarginX := 14, win.MarginY := 12
    win.SetFont("s10 cD8DEE6", "Segoe UI")
    ed.win := win
    ; the tree on the left, the list of steps on the right
    ed.tw := Round(560 * A_ScreenDPI / 96), ed.w := Round(880 * A_ScreenDPI / 96), ed.h := Round(600 * A_ScreenDPI / 96)
    ed.layout := TreeLayout(ed.tw, ed.h)
    ed.pic := win.Add("Picture", "xm ym w880 h600")
    ed.pic.OnEvent("Click", TreeClick)
    ed.pic.OnEvent("DoubleClick", TreeClick)
    win.OnEvent("ContextMenu", TreeRightClick)
    win.OnEvent("Close", (*) => win.Hide())
    OnMessage(0x020A, TreeWheel)          ; WM_MOUSEWHEEL
    OnMessage(0x0201, StepMouseDown)      ; WM_LBUTTONDOWN
    OnMessage(0x0203, StepMouseDown)      ; WM_LBUTTONDBLCLK (quick clicks on - / +)
    OnMessage(0x0100, StepKey)            ; WM_KEYDOWN
    win.Add("Text", "xm y+10 w880 h58 Background" TH.bg
        , "Tree: click a skill to add a step (each click = its next level), scroll on it to change its last step, right-click to remove that. "
        . "Skills on the way to it that no earlier step levels get a Lv 1 step added before it.`n"
        . "Steps: drag one to move it. Click one to select it: - / + change its level, x (or Del) removes it, and skills you click "
        . "go in after it. Esc or a click below the list = add at the end again. Ctrl+Up/Down moves the selected step.").SetFont("s9 c" TH.dim)
    EdBtn(opts, text, fn, accent := false) {
        b := win.Add("Text", opts " Center 0x200 Background" (accent ? TH.accent : TH.line), text)
        b.SetFont(accent ? "s10 bold c" TH.onAccent : "s10 c" TH.text)
        b.OnEvent("Click", fn)
    }
    ed.presetText := win.Add("Text", "xm y+10 w420 h36 0x200 Background" TH.bg)
    ed.presetText.SetFont("s10 bold c" TH.text)
    EdBtn("x+10 yp w140 h36", "Switch preset", PresetMenu)
    EdBtn("x+10 yp w150 h36", "Save as new", PresetSaveAs)
    EdBtn("x+10 yp w140 h36", "Delete preset", PresetDelete)
    EdBtn("xm y+10 w140 h36", "Undo last", (*) => (order.Length && order.Pop(), OrderChanged()))
    EdBtn("x+10 yp w140 h36", "Clear all", ClearOrder)
    EdBtn("x+440 yp w150 h36", "Done", (*) => win.Hide(), true)
    ShowPreset()
    RedrawTree()
    win.Show()
}

ClearOrder(*) {
    if order.Length && MsgBox("Clear the whole order?", "Upgrade order", "YesNo Owner" ed.win.Hwnd) = "Yes" {
        order.Length := 0
        OrderChanged()
    }
}

; Click: a new step for that skill, one level past its steps before it. It goes
; in after the selected step (and becomes the selected one), or at the end.
TreeClick(ctrl, *) {
    name := TreeHit(ctrl)
    if name = "" || name = "Ascension"
        return
    pos := ed.sel ? ed.sel + 1 : order.Length + 1
    hi := LevelBefore(name, pos, &at), top := MaxLevel(name)
    if hi >= top {
        ToolTip(name " already goes to MAX in step " at " - scroll on it or select that step to lower it")
        SetTimer(() => ToolTip(), -2200)
        return
    }
    ; skills on the way to it that no step before here gives a level: Lv 1 first
    ; (a skill can be bought once the one it hangs off has a level)
    added := ""
    for a in Ancestors(name)
        if LevelBefore(a, pos) < 1 {
            order.InsertAt(pos++, {name: a, lvl: MaxLevel(a) <= 1 ? 0 : 1})
            added .= (added = "" ? "" : ", ") a
        }
    order.InsertAt(pos, {name: name, lvl: hi + 1 >= top ? 0 : hi + 1})
    if ed.sel
        ed.sel := pos
    ShowStep(pos)
    OrderChanged()
    if added != "" {
        ToolTip("Added " added " Lv 1 first - " name " needs " (InStr(added, ",") ? "them" : "it"))
        SetTimer(() => ToolTip(), -2500)
    }
}

; Right-click: on the tree, remove that skill's last step; on the list, that step.
TreeRightClick(gui, ctrl, *) {
    if !IsObject(ed) || ctrl != ed.pic
        return
    p := PicCursor(), g := StepGeom(), i := 0
    if p.x >= g.x0
        i := StepAt(g, p.y)
    else
        LastStep(TreeHit(ctrl), &i)
    if i
        DeleteStep(i)
}

; Scroll on a skill: change the level of its last step, between one past its
; earlier steps and MAX. Scroll on the list: scroll it.
TreeWheel(wParam, lParam, msg, hwnd) {
    if !IsObject(ed) || !WinActive("ahk_id " ed.win.Hwnd)
        return
    up := !((wParam >> 16) & 0x8000)
    p := PicCursor(), g := StepGeom()
    if p.x >= g.x0 && p.x < g.W && p.y >= 0 && p.y < g.H {
        ed.scroll += up ? -1 : 1
        RedrawTree()
        return 0
    }
    name := TreeHit(ed.pic), idx := 0
    if name = "" || !LastStep(name, &idx)
        return
    StepLevel(idx, up ? 1 : -1)
    return 0
}

; The mouse position in the editor's picture.
PicCursor() {
    pt := Buffer(8)
    DllCall("GetCursorPos", "ptr", pt)
    DllCall("ScreenToClient", "ptr", ed.pic.Hwnd, "ptr", pt)
    return {x: NumGet(pt, 0, "int"), y: NumGet(pt, 4, "int")}
}

; The skill under the mouse, in the editor's picture.
TreeHit(ctrl) {
    p := PicCursor()
    for name, q in ed.layout.pos
        if (p.x - q.x) ** 2 + (p.y - q.y) ** 2 <= ed.layout.r ** 2
            return name
    return ""
}

; How far the steps before position pos take a skill (MAX = its top level), and
; the step that does it (0 = none).
LevelBefore(name, pos, &at := 0) {
    hi := 0, at := 0, top := MaxLevel(name)
    loop Min(pos - 1, order.Length)
        if order[A_Index].name = name {
            v := order[A_Index].lvl = 0 ? top : order[A_Index].lvl
            if v >= hi
                hi := v, at := A_Index
        }
    return hi
}

; A step that does nothing: an earlier step already takes the skill that far.
StepRedundant(i) {
    st := order[i], hi := LevelBefore(st.name, i)
    return st.lvl = 0 ? hi >= MaxLevel(st.name) : hi >= st.lvl
}

; Step i one level up (d = 1) or down (d = -1), between one past its earlier
; steps and MAX.
StepLevel(i, d) {
    st := order[i], top := MaxLevel(st.name)
    lo := Min(LevelBefore(st.name, i) + 1, top)
    v := Max(Min((st.lvl = 0 ? top : st.lvl) + d, top), lo)
    nv := v >= top ? 0 : v
    if nv != st.lvl {
        st.lvl := nv
        OrderChanged()
    }
}

DeleteStep(i) {
    order.RemoveAt(i)
    if ed.sel = i
        ed.sel := Min(i, order.Length)        ; the next step gets selected
    else if ed.sel > i
        ed.sel -= 1
    OrderChanged()
}

; Scrolls the list so step i shows.
ShowStep(i) {
    g := StepGeom()
    if i <= ed.scroll
        ed.scroll := i - 1
    else if i > ed.scroll + g.room
        ed.scroll := i - g.room
}

; Where things are in the step list (picture pixels).
StepGeom() {
    r := ed.layout.r
    g := {r: r, x0: ed.tw, W: ed.w, H: ed.h, pad: Round(r * 0.45), rowH: Round(r * 0.78), y0: Round(r * 1.35), btn: Round(r * 0.62)}
    g.room := Max(1, (g.H - g.y0 - Round(r * 0.2)) // g.rowH)    ; rows that fit
    g.lw := g.W - g.x0 - 2 * g.pad
    ; the selected step's buttons, right to left: x, gap, +, level, -
    g.delX := g.W - g.pad - g.btn
    g.plusX := g.delX - Round(r * 0.3) - g.btn
    g.lvW := Round(r * 1.15)
    g.minusX := g.plusX - g.lvW - g.btn
    return g
}

; The step (index into order) on the list row at y, or 0.
StepAt(g, y) {
    if y < g.y0
        return 0
    i := (y - g.y0) // g.rowH + 1
    return i <= g.room && ed.scroll + i <= order.Length ? ed.scroll + i : 0
}

; Mouse down on the list: the selected step's buttons, or select a step and
; maybe start dragging it (StepDrag follows the mouse until it's let go).
StepMouseDown(wParam, lParam, msg, hwnd) {
    if !IsObject(ed) || (hwnd != ed.pic.Hwnd && hwnd != ed.win.Hwnd)
        return
    p := PicCursor(), g := StepGeom()
    if p.x < g.x0 || p.x >= g.W || p.y < 0 || p.y >= g.H
        return                                ; the tree: TreeClick has it
    i := StepAt(g, p.y)
    if i && i = ed.sel && p.x >= g.minusX {
        if p.x >= g.delX
            DeleteStep(i)
        else if p.x >= g.plusX && p.x < g.plusX + g.btn
            StepLevel(i, 1)
        else if p.x < g.minusX + g.btn
            StepLevel(i, -1)
        return 0
    }
    if !i {                                   ; below the steps: add at the end again
        ed.sel := 0
        RedrawTree()
        return 0
    }
    ed.drag := {from: i, y: p.y, gap: -1, was: ed.sel = i, scrolledAt: 0}
    ed.sel := i
    RedrawTree()
    SetTimer(StepDrag, 30)
    return 0
}

StepDrag() {
    d := ed.drag
    if !IsObject(d) {
        SetTimer(StepDrag, 0)
        return
    }
    if !GetKeyState("LButton", "P") {         ; let go
        SetTimer(StepDrag, 0)
        ed.drag := ""
        if d.gap >= 0 {                       ; gap k = between step k and k+1
            to := d.gap >= d.from ? d.gap : d.gap + 1
            if to != d.from {
                order.InsertAt(to, order.RemoveAt(d.from))
                ed.sel := to
                OrderChanged()
                return
            }
        } else if d.was
            ed.sel := 0                       ; a plain click on the selected step unselects it
        RedrawTree()
        return
    }
    g := StepGeom(), p := PicCursor()
    if d.gap < 0 && Abs(p.y - d.y) < g.rowH // 3
        return                                ; not moved far enough to be a drag
    scrolled := false
    if A_TickCount - d.scrolledAt > 150 {     ; held above / below the list: scroll it
        if p.y < g.y0 && ed.scroll > 0
            ed.scroll -= 1, scrolled := true
        else if p.y > g.y0 + g.room * g.rowH && ed.scroll < order.Length - g.room
            ed.scroll += 1, scrolled := true
        if scrolled
            d.scrolledAt := A_TickCount
    }
    gap := Max(0, Min(order.Length, ed.scroll + Round((p.y - g.y0) / g.rowH)))
    if gap != d.gap || scrolled {
        d.gap := gap
        RedrawTree()
    }
}

; Keys in the editor: Up / Down select, Ctrl+Up / Down move the selected step,
; Del removes it, Esc unselects.
StepKey(wParam, lParam, msg, hwnd) {
    if !IsObject(ed) || !WinActive("ahk_id " ed.win.Hwnd)
        return
    n := order.Length, i := ed.sel
    switch wParam {
    case 0x1B:
        ed.sel := 0
    case 0x2E:
        if !i
            return
        DeleteStep(i)
        return 0
    case 0x26, 0x28:
        if !n
            return
        d := wParam = 0x26 ? -1 : 1
        if GetKeyState("Ctrl") {
            if !i || i + d < 1 || i + d > n
                return 0
            order.InsertAt(i + d, order.RemoveAt(i))
            ed.sel := i + d
            ShowStep(ed.sel)
            OrderChanged()
            return 0
        }
        ed.sel := !i ? (d > 0 ? 1 : n) : Max(1, Min(n, i + d))
        ShowStep(ed.sel)
    default:
        return
    }
    RedrawTree()
    return 0
}

; Step numbers for a skill, e.g. "1,4".
StepNumbers(name) {
    s := ""
    for st in order
        if st.name = name
            s .= (s = "" ? "" : ",") A_Index
    return s
}

; Fits the game's layout into a w x h picture.
TreeLayout(w, h) {
    x1 := 99999, y1 := 99999, x2 := 0, y2 := 0
    for nd in TREE_NODES
        x1 := Min(x1, nd[2]), y1 := Min(y1, nd[3]), x2 := Max(x2, nd[2]), y2 := Max(y2, nd[3])
    r := Round(w * 0.054), top := Round(h * 0.07), m := r + 10
    s := Min((w - 2 * m) / (x2 - x1), (h - top - 2 * m) / (y2 - y1))
    ox := (w - (x2 - x1) * s) / 2, oy := top + m
    pos := Map()
    for nd in TREE_NODES
        pos[nd[1]] := {x: Round(ox + (nd[2] - x1) * s), y: Round(oy + (nd[3] - y1) * s)}
    return {pos: pos, r: r}
}

RedrawTree() {
    if ed.sel > order.Length
        ed.sel := 0
    ed.scroll := Max(0, Min(ed.scroll, order.Length - StepGeom().room))
    ed.pic.Value := "HBITMAP:" DrawTree()
}

DrawTree() {
    W := ed.w, H := ed.h, L := ed.layout, r := L.r
    sdc := DllCall("GetDC", "ptr", 0, "ptr")
    hdc := DllCall("CreateCompatibleDC", "ptr", sdc, "ptr")
    hbm := DllCall("CreateCompatibleBitmap", "ptr", sdc, "int", W, "int", H, "ptr")
    DllCall("ReleaseDC", "ptr", 0, "ptr", sdc)
    obm := DllCall("SelectObject", "ptr", hdc, "ptr", hbm, "ptr")
    DllCall("SetBkMode", "ptr", hdc, "int", 1)
    FillBox(hdc, 0, 0, W, H, 0x14171C)

    titleFont := MakeFont(Round(r * 0.5), 700)
    nameFont  := MakeFont(Round(r * 0.32), 600)
    smallFont := MakeFont(Round(r * 0.26), 600)
    badgeFont := MakeFont(Round(r * 0.42), 800)
    levelFont := MakeFont(Round(r * 0.3), 800)
    DrawLabel(hdc, titleFont, "ASCENSION TREE", Round(ed.tw * 0.5), Round(r * 0.75), ed.tw, 0xD8DEE6)

    needed := Map()                       ; not picked, but on the way to a picked skill
    for st in order
        for a in Ancestors(st.name)
            if !InOrder(a)
                needed[a] := true
    for nd in TREE_NODES {                ; connections first, under the hexagons
        if nd[4] = ""
            continue
        a := L.pos[nd[1]], b := L.pos[nd[4]]
        lit := InOrder(nd[1]) || needed.Has(nd[1]) || nd[1] = "Ascension"
        pen := DllCall("CreatePen", "int", 0, "int", Max(3, r // 7), "uint", BGR(lit ? 0x4FB3CC : 0x34434E), "ptr")
        op := DllCall("SelectObject", "ptr", hdc, "ptr", pen, "ptr")
        DllCall("MoveToEx", "ptr", hdc, "int", a.x, "int", a.y, "ptr", 0)
        DllCall("LineTo", "ptr", hdc, "int", b.x, "int", b.y)
        DllCall("SelectObject", "ptr", hdc, "ptr", op)
        DllCall("DeleteObject", "ptr", pen)
    }
    for nd in TREE_NODES {
        p := L.pos[nd[1]], last := LastStep(nd[1])
        if nd[1] = "Ascension"
            fill := 0xC973EA, edge := 0xF2D27A, txt := 0xFFFFFF
        else if last
            fill := StepDone(last) ? 0xF2D27A : 0x76DAEF, edge := 0xEAF9FD, txt := 0x0B1820
        else if needed.Has(nd[1])
            fill := 0x24505C, edge := 0x4FB3CC, txt := 0xD8F4FA
        else
            fill := 0x27303A, edge := 0x56636F, txt := 0xAEB8C2
        picked := ed.sel && order[ed.sel].name = nd[1]   ; the selected step's skill: a thick white edge
        Hexagon(hdc, p.x, p.y, r, fill, picked ? 0xFFFFFF : edge, picked ? Max(4, r // 6) : Max(2, r // 12))
        long := false
        for word in StrSplit(nd[1], " ")
            long := long || StrLen(word) > 9
        if last {
            DrawLabel(hdc, long ? smallFont : nameFont, nd[1], p.x, p.y - Round(r * 0.16), r * 2 - 8, txt)
            DrawLabel(hdc, levelFont, LevelText(last.lvl), p.x, p.y + Round(r * 0.5), r * 2, 0x0B4A5C)
            nums := StepNumbers(nd[1])          ; gold badge with its step number(s)
            bh := Round(r * 0.36), bw := Max(bh * 2, StrLen(nums) * Round(r * 0.24) + bh)
            bx := p.x + Round(r * 0.72), by := p.y - Round(r * 0.72)
            Pill(hdc, bx - bw // 2, by - bh, bw, bh * 2, 0xF2B33D, 0x14171C)
            DrawLabel(hdc, badgeFont, nums, bx, by, bw + 10, 0x1A1205)
        } else
            DrawLabel(hdc, long ? smallFont : nameFont, nd[1], p.x, p.y, r * 2 - 8, txt)
    }
    DrawSteps(hdc, StepGeom())
    for f in [titleFont, nameFont, smallFont, badgeFont, levelFont]
        DllCall("DeleteObject", "ptr", f)
    DllCall("SelectObject", "ptr", hdc, "ptr", obm)
    DllCall("DeleteDC", "ptr", hdc)
    return hbm
}

; The step list beside the tree.
DrawSteps(hdc, g) {
    x0 := g.x0, W := g.W, H := g.H, r := g.r, pad := g.pad, rowH := g.rowH, lw := g.lw
    FillBox(hdc, x0, 0, W - x0, H, 0x181C22)
    FillBox(hdc, x0, 0, 2, H, 0x262C35)
    head := MakeFont(Round(r * 0.36), 700), row := MakeFont(Round(r * 0.34), 600), num := MakeFont(Round(r * 0.3), 800)
    small := MakeFont(Round(r * 0.28), 600), btn := MakeFont(Round(r * 0.42), 700)
    DrawText(hdc, head, "BUY STEPS", x0 + pad, Round(r * 0.55), lw, 0x7D8794)
    if ed.sel
        DrawText(hdc, small, "new steps go after step " ed.sel, x0 + pad + Round(r * 2.6), Round(r * 0.6), lw - Round(r * 2.6), 0x4FB3CC)
    if !order.Length
        DrawText(hdc, row, "Click a skill on the tree to add the first step.", x0 + pad, g.y0, lw, 0x7D8794, true)
    loop Min(g.room, order.Length - ed.scroll) {
        i := ed.scroll + A_Index, st := order[i]
        y := g.y0 + (A_Index - 1) * rowH, cy := y + rowH // 2
        done := StepDone(st), idle := StepRedundant(i), sel := i = ed.sel, grey := done || idle
        if sel {
            FillBox(hdc, x0 + pad // 2, y + 2, W - x0 - pad, rowH - 4, 0x26313C)
            FillBox(hdc, x0 + pad // 2, y + 2, 3, rowH - 4, 0x4FB3CC)
        }
        Circle(hdc, x0 + pad + Round(r * 0.28), cy, Round(r * 0.28), grey ? 0x3A4250 : 0xF2B33D, sel ? 0x26313C : 0x181C22, 1)
        DrawLabel(hdc, num, i, x0 + pad + Round(r * 0.28), cy, Round(r * 0.8), grey ? 0x9AA4AE : 0x1A1205)
        tx := x0 + pad + Round(r * 0.75), ty := cy - Round(r * 0.2)
        if sel {
            DrawText(hdc, row, st.name, tx, ty, g.minusX - tx - Round(r * 0.15), 0xFFFFFF)
            top := MaxLevel(st.name), lo := Min(LevelBefore(st.name, i) + 1, top), cur := st.lvl = 0 ? top : st.lvl
            StepButton(hdc, btn, g.minusX, cy, g.btn, Chr(0x2212), cur > lo)
            DrawLabel(hdc, row, LevelText(st.lvl), g.minusX + g.btn + g.lvW // 2, cy, g.lvW, 0x76DAEF)
            StepButton(hdc, btn, g.plusX, cy, g.btn, "+", cur < top)
            StepButton(hdc, btn, g.delX, cy, g.btn, Chr(0x2715), true, 0xFF6B6B)
        } else {
            lvW := Round(r * 1.9)
            DrawText(hdc, row, st.name, tx, ty, W - pad - lvW - tx - 4, grey ? 0x6B7480 : 0xD8DEE6)
            DrawText(hdc, row, idle ? "no effect" : (done ? Chr(0x2713) " " : "") LevelText(st.lvl), W - pad - lvW, ty, lvW, grey ? 0x6B7480 : 0x76DAEF)
        }
    }
    d := ed.drag                              ; where a dragged step would land
    if IsObject(d) && d.gap >= 0 && (d.gap >= d.from ? d.gap : d.gap + 1) != d.from
        && d.gap >= ed.scroll && d.gap <= ed.scroll + g.room
        FillBox(hdc, x0 + pad, g.y0 + (d.gap - ed.scroll) * rowH - 2, lw, 4, 0x4FB3CC)
    if order.Length > g.room {                ; scroll bar
        trackH := g.room * rowH, bh := Max(Round(trackH * g.room / order.Length), Round(r * 0.5))
        FillBox(hdc, W - Round(pad * 0.45), g.y0, 3, trackH, 0x262C35)
        FillBox(hdc, W - Round(pad * 0.45), g.y0 + Round((trackH - bh) * ed.scroll / (order.Length - g.room)), 3, bh, 0x6B7480)
    }
    for f in [head, row, num, small, btn]
        DllCall("DeleteObject", "ptr", f)
}

; A round button on the selected step's row.
StepButton(hdc, font, x, cy, s, text, on, color := 0xD8DEE6) {
    Pill(hdc, x, cy - s // 2, s, s, on ? 0x3A4757 : 0x222830, 0x26313C)
    DrawLabel(hdc, font, text, x + s // 2, cy, s + 10, on ? color : 0x4A535E)
}

; Left-aligned single-line text at (x, y).
DrawText(hdc, font, text, x, y, w, color, wrap := false) {
    of := DllCall("SelectObject", "ptr", hdc, "ptr", font, "ptr")
    DllCall("SetTextColor", "ptr", hdc, "uint", BGR(color))
    rc := Buffer(16)
    NumPut("int", x, "int", y, "int", x + w, "int", y + 200, rc)
    DllCall("DrawText", "ptr", hdc, "str", String(text), "int", -1, "ptr", rc, "uint", wrap ? 0x10 : (0x20 | 0x8000))   ; wordbreak, or single line + end ellipsis
    DllCall("SelectObject", "ptr", hdc, "ptr", of)
}

Pill(hdc, x, y, w, h, fill, edge) {
    br := DllCall("CreateSolidBrush", "uint", BGR(fill), "ptr")
    pen := DllCall("CreatePen", "int", 0, "int", 2, "uint", BGR(edge), "ptr")
    ob := DllCall("SelectObject", "ptr", hdc, "ptr", br, "ptr")
    op := DllCall("SelectObject", "ptr", hdc, "ptr", pen, "ptr")
    DllCall("RoundRect", "ptr", hdc, "int", x, "int", y, "int", x + w, "int", y + h, "int", h, "int", h)
    DllCall("SelectObject", "ptr", hdc, "ptr", ob)
    DllCall("SelectObject", "ptr", hdc, "ptr", op)
    DllCall("DeleteObject", "ptr", br)
    DllCall("DeleteObject", "ptr", pen)
}

BGR(c) => ((c & 0xFF) << 16) | (c & 0xFF00) | ((c >> 16) & 0xFF)

MakeFont(px, weight) => DllCall("CreateFont", "int", -px, "int", 0, "int", 0, "int", 0, "int", weight
    , "uint", 0, "uint", 0, "uint", 0, "uint", 1, "uint", 0, "uint", 0, "uint", 5, "uint", 0, "str", "Segoe UI", "ptr")

FillBox(hdc, x, y, w, h, color) {
    rc := Buffer(16)
    NumPut("int", x, "int", y, "int", x + w, "int", y + h, rc)
    br := DllCall("CreateSolidBrush", "uint", BGR(color), "ptr")
    DllCall("FillRect", "ptr", hdc, "ptr", rc, "ptr", br)
    DllCall("DeleteObject", "ptr", br)
}

; Flat-topped hexagon, like the game's.
Hexagon(hdc, cx, cy, r, fill, edge, width) {
    pts := Buffer(48)
    loop 6 {
        a := (A_Index - 1) * 3.14159265 / 3
        NumPut("int", Round(cx + r * Cos(a)), "int", Round(cy + r * Sin(a) * 0.9), pts, (A_Index - 1) * 8)
    }
    br := DllCall("CreateSolidBrush", "uint", BGR(fill), "ptr")
    pen := DllCall("CreatePen", "int", 0, "int", width, "uint", BGR(edge), "ptr")
    ob := DllCall("SelectObject", "ptr", hdc, "ptr", br, "ptr")
    op := DllCall("SelectObject", "ptr", hdc, "ptr", pen, "ptr")
    DllCall("Polygon", "ptr", hdc, "ptr", pts, "int", 6)
    DllCall("SelectObject", "ptr", hdc, "ptr", ob)
    DllCall("SelectObject", "ptr", hdc, "ptr", op)
    DllCall("DeleteObject", "ptr", br)
    DllCall("DeleteObject", "ptr", pen)
}

Circle(hdc, cx, cy, r, fill, edge, width) {
    br := DllCall("CreateSolidBrush", "uint", BGR(fill), "ptr")
    pen := DllCall("CreatePen", "int", 0, "int", width, "uint", BGR(edge), "ptr")
    ob := DllCall("SelectObject", "ptr", hdc, "ptr", br, "ptr")
    op := DllCall("SelectObject", "ptr", hdc, "ptr", pen, "ptr")
    DllCall("Ellipse", "ptr", hdc, "int", cx - r, "int", cy - r, "int", cx + r, "int", cy + r)
    DllCall("SelectObject", "ptr", hdc, "ptr", ob)
    DllCall("SelectObject", "ptr", hdc, "ptr", op)
    DllCall("DeleteObject", "ptr", br)
    DllCall("DeleteObject", "ptr", pen)
}

; Text centred on (cx, cy), wrapped to width w.
DrawLabel(hdc, font, text, cx, cy, w, color) {
    text := String(text)
    of := DllCall("SelectObject", "ptr", hdc, "ptr", font, "ptr")
    DllCall("SetTextColor", "ptr", hdc, "uint", BGR(color))
    rc := Buffer(16)
    NumPut("int", cx - w // 2, "int", 0, "int", cx + w // 2, "int", 0, rc)
    DllCall("DrawText", "ptr", hdc, "str", text, "int", -1, "ptr", rc, "uint", 0x1 | 0x10 | 0x400)   ; measure
    th := NumGet(rc, 12, "int") - NumGet(rc, 4, "int")
    NumPut("int", cx - w // 2, "int", cy - th // 2, "int", cx + w // 2, "int", cy - th // 2 + th, rc)
    DllCall("DrawText", "ptr", hdc, "str", text, "int", -1, "ptr", rc, "uint", 0x1 | 0x10 | 0x100)
    DllCall("SelectObject", "ptr", hdc, "ptr", of)
}
