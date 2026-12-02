# Unsungfield Macro

An AutoHotkey v2 macro for the Roblox game **Unsungfield**. It ascends for you, buys
ascension-tree upgrades in the order you choose, keeps your weapon attacking, and
reports to Discord.

It reads the game screen with the OCR built into Windows. It doesn't touch game
files or memory: it only presses keys and clicks the way you would.

## Features

- **Auto ascend.** Opens the tech tree on the ASCENSION tab and keeps confirming the
  Ascension node as soon as the game allows it.
- **Auto upgrade.** Buys tree skills in your order, for example "Midas to level 1,
  then Godly Precision to 3, then Midas to MAX". You set the order by clicking skills
  on a drawing of the tree. While saving up, it reads the price ("Need 15 rebirths")
  and waits for your rebirth count, without opening the tree again and again.
- **Auto attack.** Finds your weapon on the hotbar by name, wherever it sits, and
  equips it. It then holds the mouse on the game and lets go over the Remote Shop
  button, so the weapon keeps swinging. This is redone every few minutes, and sooner
  if the weapon gets put away.
- **Discord webhook:**
  - Status updates, as one live message that edits itself.
  - An ascension message, with an optional ping.
  - Rebirth and ascension rates, with a chart. The chart shades day (no spawns),
    night (Blitzkrieg nights in red) and eclipse, names each night's type, marks each
    new in-game day, and lists rebirths per minute in each kind of phase.
- **Graphs window.** The Graphs button (Ascend and Status updates pages, or the chart
  icon on the dashboard while running) opens it:
  - This run: the rate chart Discord gets, for this run or the last one.
  - Rebirths: per day, and per hour for each run.
  - Ascensions: how long each one took, with the average; resets to day 1 in between
    are marked.
  - Day progress: the in-game day through a chosen date, with resets, deaths, rejoins
    and ascensions marked.
  - History: ascensions and hours run per day.
  The daily logs keep 7 days, so the graphs that read them go back that far.
  - The day number and whether it's day or night, read off the panel on the left.
- **Low-day restart.** On a day below the rejoin start day, it waits for the day (or
  an eclipse), presses MAIN MENU and walks the menus into a new room at the start day.
  - The time left to 100 ascensions.
  - What it's doing right now, and the problems it hit.
  - A session summary when you stop.
  - A message if the macro closes while it's running (quit, restarted, Windows
    shutting down), so a silent stop doesn't go unnoticed.
  - How a rejoin went: back in the game after how long, or where it gave up.
  - Screenshots are sent as JPEG, so uploads are small and quick.
  - Works with a webhook that posts into a thread (`?thread_id=` at the end of the URL).
- **Alerts.** A pinged message if rebirths stop coming in, an ascension is long
  overdue, Roblox shows its "Disconnected" box, or the Roblox window closes. A "Back
  to normal" message follows when it's fixed.
- **Reconnect, relaunch and rejoin.** After a disconnect it clicks Reconnect, then
  clicks through the game's menus into a new code-only Dawn of the Armageddon room
  starting on day 15, and deploys. Because the save has to be loaded first, it takes
  this route: STAY HERE, PLAY, slot 1 PLAY, BACK, SERVERS, NEW GAME, Dawn, CONTINUE,
  CODE ONLY, day 15, START GAME, PLAY, slot 1 PLAY, DEPLOY. It also does this whenever
  it finds itself on those menus while rebirths have stopped. Set the start day on the
  Alerts page, and the spot to deploy at ("Deploy at spot": type 1 to 9, or 0 for
  whichever one the game shows first). With a spot set, it reads the big number over
  "OF 9" and
  clicks `<` or `>` the short way round until that spot shows, then DEPLOY.
  - If Roblox closes or crashes, it opens the game again a minute later (from
    [its page's](https://www.roblox.com/games/94376490993311/Unsungfield) link) and
    walks the menus the same way. Up to 5 tries, 5 minutes apart.
  - If the Roblox app is on its Home page (or another of its pages) instead of in
    the game, it opens Unsungfield right away and walks the menus. It waits until
    you've stopped using the mouse and keyboard, and tries again 90 s later if the game
    didn't open. It tells the app from the game by reading Roblox's own log
    (`%LOCALAPPDATA%\Roblox\logs`). In a different game it only waits and clicks nothing.
  - If the server shuts down and the box has no Reconnect button, it clicks Leave
    and relaunches.
  - If Roblox freezes ("Not Responding") for 2 minutes, if Reconnect keeps failing
    for 5 minutes, or if the menus get nowhere for 10 minutes, it closes Roblox and
    relaunches.
- **Pause and resume.** F3 pauses. If you quit and restart within 10 minutes (for
  example to load an update), it carries on the same session, with the same runtime,
  rates and chart.
- **Rates on screen.** While it runs, a small card in Roblox's bottom-right corner
  shows rebirths per minute and per hour, time per ascension, the next ascension,
  the time to 100 and this session's gains. Clicks go through it. F8 or a switch on
  the Status updates page turns it off.
- **History.** Each run is saved to a CSV file, so you can see which buy order
  ascends fastest.
- **Gets out of your way.** Move the mouse or type in Roblox and it stops what it's
  doing, and waits until you've left them alone for 5 seconds before it carries on.
- **Stays awake.** While it runs, Windows won't sleep or turn the screen off (a
  dark or locked screen can't be read).
- **A dark settings window** with a sidebar of pages. While it runs, a compact
  dashboard takes its place: counts, rates, the next ascension, what it's doing, and
  Stop / Pause (the gear opens the settings). The tray icon brings it back, and a
  small bar over Roblox shows what it's doing.

## Requirements

- Windows 10 or 11, with the English OCR language. It's installed with English
  Windows.
- [AutoHotkey v2](https://www.autohotkey.com/). It won't run on v1.
- Windows PowerShell 5.1 and `curl.exe`. Both come with Windows.
- The Roblox desktop app.

It has been used and tuned at 2560×1440 with 125% scaling, with Roblox fullscreen.
The menus, the tree, the hotbar and the counts are found on screen, but the checks
for the skill and Ascension popups use distances measured at 1440p, so at other
resolutions (or with Roblox in a smaller window) those may be missed. The positions
you set with F6 are saved as a share of the Roblox window, so they stay right if the
window moves. If something is missed, check the `data\debug` folder (see [Troubleshooting](#troubleshooting)).

**Windows HDR** works too. With HDR on, an ordinary screen capture of the game comes
out washed out (several times too bright, clipped to white), which breaks every
colour check and makes Discord screenshots look bleached. So while HDR is on, the
helper reads the screen through DXGI Desktop Duplication in 16-bit float, divides by
your "SDR content brightness" level and converts back to normal colours, the way
capture tools like OBS do. The detectors also accept the brightened colours, as a
fallback if that capture ever fails.

## Setup

1. Download `unsungfield_macro.ahk` and `unsungfield_helper.ps1` and **keep them in
   the same folder**.
2. Double-click `unsungfield_macro.ahk` (or a `Start Unsungfield Macro` shortcut to it)
   to open the settings window.
3. Join the game.
4. Set up the tabs you want to use (see [Settings](#settings)). Changes save
   automatically.
5. Click into Roblox and press **F1**.

The first OCR read can take a few seconds while Windows loads its OCR engine.

### Control it from your phone (Discord bot)

With a bot instead of a plain webhook, the messages come with buttons you can tap on
your phone: **Start / Resume** (start it, or carry on if it's paused), **Status** (a
status update now), **Screenshot** (only while Roblox is the window in front),
**New room** (MAIN MENU, then a new room at the start day; in the day only),
**Reload Roblox** (close it and relaunch into a new room) and **Weapon trick** (redo
the auto attack now, then a screenshot with what it found: the weapon, the drag, the
hotbar as read, the rebirths in the 2 minutes before; and 2 minutes later the rebirths
since). **Mark problem** does what F7 does: it flags this moment in the log and saves a
screenshot, for when you see something wrong from your phone. It asks for a short note
first (you can leave it empty) and posts the screenshot back. New room and Reload Roblox
ask "are you sure?" first. The same seven are slash commands: `/start`, `/status`,
`/screenshot`, `/weapon`, `/newroom`, `/reloadroblox`, `/mark`.
Only your Discord user IDs (Discord page) are obeyed, and
only while the macro is open on your PC (stopped is fine: Start works then).

1. Go to https://discord.com/developers/applications, **New Application**, any name.
2. **Bot** page: **Reset Token**, copy it, and paste it into the macro's Discord page
   ("Bot token"). It's kept in `data\` on your PC only.
3. In the macro, click **Copy the bot's invite link**, open it in a browser and pick
   your server.
4. In Discord, right-click the channel the messages should go to, **Copy Channel ID**
   (Developer Mode on), and paste it into "Channel ID". Fill in your user ID too.
5. The line under the token says `Bot: connected as <name>` when it's working.

With a bot set, it posts every message; the webhook is only used without one.

## Hotkeys

| Key | What it does |
| --- | --- |
| F1 | Start / stop. If Roblox isn't open, starting opens Unsungfield (and, with "Reconnect, relaunch and rejoin" on, walks the menus into a room). Stopping ends the session and sends the summary. |
| F2 | Quit (while Roblox or the macro's window is active). Start again within 10 minutes to carry on the same session. |
| F3 | Pause / carry on. Paused time doesn't count against your rates. |
| F4 | Send a Discord status update now. |
| F6 | Save a position, after pressing a "Set" button in the window. |
| F7 | Mark "something just went wrong" in the detailed log, with a screenshot. |
| F8 | Show / hide the rates card in Roblox's bottom-right corner. |

## Settings

The pages in the sidebar:

- **Ascend.** Your rebirths and ascensions, the session so far, runtime, and auto
  ascend on/off.
- **Upgrades.** Auto upgrade on/off, and **Edit order on the tree** to pick skills
  and levels in order. In the step list beside the tree, drag a step to move it, or
  click one to change its level (− / +) or remove it (✕ or Del). While a step is
  selected, skills you click on the tree go in right after it. Clicking a skill further
  down a branch also adds Lv 1 of each skill on the way to it that has no step yet. Steps
  an earlier step already covers show "no effect".
  **Presets** keep several orders: **Save as** stores the current order under a name,
  **Switch** loads another one, **Delete** removes the loaded one. While a preset is
  loaded, your edits save into it. The buttons are on the Upgrades page and in the editor.
- **Attack.** Auto attack, the weapon names (first = preferred, separated by commas),
  how often to redo the attack and check the weapon, and the Remote Shop position.
  For the position, press Set, hover over Remote Shop in Roblox, then press F6.
- **Discord.** The bot and the webhook, each with its own ON/OFF (off keeps the
  token or URL saved), your Discord user ID (for pings), and which messages to send.
- **Status updates.** How often, one live message or new ones, the screenshot and
  chart, what they show, and the rates card on screen.
- **Alerts.** Each alert, and recovery: reconnect, relaunch and rejoin, with the
  start day of the new room and the spot to deploy at. With the "Disconnected" alert on, you also get a
  message after each rejoin.
- **Advanced.** The tech tree key (default `k`), the delay after each click, how
  often to read the counts, manual positions if auto-detection ever misses, and
  the detailed debug log.

To get a webhook URL in Discord, open your channel's settings, go to Integrations,
then Webhooks, and create a new webhook. To get your user ID, turn on Developer Mode,
right-click your name and choose Copy User ID. To post into a thread, add
`?thread_id=<the thread's ID>` to the end of the webhook URL.

## Files it creates

All of these go in a `data\` folder next to the script and stay on your PC (up to
v1.9.3 they sat next to the script; the first start moves them over). The
`.gitignore` keeps them out of the repository.

| File | What it is |
| --- | --- |
| `data\unsungfield_macro.ini` | Your settings. **It holds your webhook URL, so don't share it.** |
| `data\unsungfield_macro.log` | Today's log. Older days move to `data\logs\`, and the last 7 days are kept. |
| `data\unsungfield_trace.log` | The detailed debug log (Settings tab): every decision, click, key press, pixel check and screen read, to the millisecond. At 100 MB (about 13 hours) it moves to `unsungfield_trace.old.log`. The webhook token, your user ID, your Windows user folder, server / room codes and the chat corner's text are blanked out. Other text read off the screen (such as names in the player list) is still in it, so look it over before sharing it publicly. |
| `data\debug\` | Screenshots taken when something goes wrong. The newest 100 are kept, at most 10 of one problem. They show the screen as it was, server code and chat included. |
| `data\unsungfield_session.txt` | The running session, so a restart can carry on. |
| `data\unsungfield_history.csv` | One line per run, used for the buy order comparison. |

## Troubleshooting

- **Something isn't clicked or found.** The log says what went wrong, and `data\debug\`
  has a screenshot from that moment. For the full story, turn on the detailed
  debug log, press F7 (or tap Mark problem in Discord) the moment you see the
  problem, and look around the
  `MARK` line in `data\unsungfield_trace.log`. The game's red rebirth/bleed flash and the
  player list (Tab) are both handled, but new UI changes in the game can break the
  detection.
- **The counts read wrong.** They come from the top-right "Ascension" panel, so keep
  the tech tree reachable with your tree key.
- **Nothing happens on F1.** Roblox has to be open. The macro waits while another
  window is active.
- **Rejoining gets stuck on a menu.** Each step is in the log (`rejoin: title -> PLAY
  (public server)` and so on). If a screen doesn't move on after 6 tries, a screenshot
  goes to `data\debug\`. After 10 minutes it stops that walk (with a screenshot), and starts
  over the next time it sees the menus while rebirths have stopped. The "No new
  rebirths" alert tells you to step in. To check what it would click on your own screenshots, run
  `AutoHotkey64.exe unsungfield_macro.ahk /menutest 1.png 2.png ...`, giving the
  screenshots in the order the screens come up.

## Checking changes

If you change the script, `dev\tests\selftest.ps1` runs its self test (`/test`) and
compares the output with `dev\tests\selftest.expected.txt`:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File dev\tests\selftest.ps1          # check
powershell -NoProfile -ExecutionPolicy Bypass -File dev\tests\selftest.ps1 -Update  # accept a change you meant
```

The self test starts the macro script, which closes a running copy of it (single
instance). `dev\tests\screens.ps1` doesn't: it runs every screen detector (tree skills,
skill popup, hotbar, counts, tree tabs, day panel, MAIN MENU, full-screen reads) over
the screenshots in `data\testshots\` and compares the reads with the last accepted run
(`-Update` accepts). The screenshots stay on your PC (they show chat and room codes).

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File dev\tests\screens.ps1
```

`dev\tests\menus.ps1` checks the rejoin menu walk the same way: what it would click on
each screenshot in `data\testshots\menus\` (`-Update` accepts). During a rejoin the
macro saves one screenshot of each menu screen it hasn't got there yet, so the set
fills itself. It runs a copy of the macro from `%TEMP%`, so it's safe while the macro
runs. Options for a screenshot go in `<name>.args.txt` beside it (default `day=65`).

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File dev\tests\menus.ps1
```

## Disclaimer

Use it at your own risk. Automating gameplay may be against the game's or Roblox's
rules.

## License

[MIT](LICENSE)
