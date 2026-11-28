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
  - Rebirth and ascension rates, with a chart.
  - The time left to 100 ascensions.
  - What it's doing right now, and the problems it hit.
  - A session summary when you stop.
- **Alerts.** A pinged message if rebirths stop coming in, an ascension is long
  overdue, Roblox shows its "Disconnected" box, or the Roblox window closes. A "Back
  to normal" message follows when it's fixed. It can also click Reconnect for you.
- **Pause and resume.** F3 pauses. If you quit and restart within 10 minutes (for
  example to load an update), it carries on the same session, with the same runtime,
  rates and chart.
- **History.** Each run is saved to a CSV file, so you can see which buy order
  ascends fastest.
- **A dark settings window**, and a small bar over Roblox that shows what it's doing.

## Requirements

- Windows 10 or 11, with the English OCR language. It's installed with English
  Windows.
- [AutoHotkey v2](https://www.autohotkey.com/). It won't run on v1.
- Windows PowerShell 5.1 and `curl.exe`. Both come with Windows.
- The Roblox desktop app.

It has been used at 2560×1440 with 125% scaling. Other resolutions should work,
because positions are found on screen rather than hard-coded. If something is missed,
check the `debug` folder (see [Troubleshooting](#troubleshooting)).

## Setup

1. Download `unsungfield_macro.ahk` and `unsungfield_helper.ps1` and **keep them in
   the same folder**.
2. Double-click `unsungfield_macro.ahk` to open the settings window.
3. Join the game.
4. Set up the tabs you want to use (see [Settings](#settings)). Changes save
   automatically.
5. Click into Roblox and press **F1**.

The first OCR read can take a few seconds while Windows loads its OCR engine.

## Hotkeys

| Key | What it does |
| --- | --- |
| F1 | Start / stop. Stopping ends the session and sends the summary. |
| F2 | Quit. Start again within 10 minutes to carry on the same session. |
| F3 | Pause / carry on. Paused time doesn't count against your rates. |
| F4 | Send a Discord status update now. |
| F6 | Save a position, after pressing a "Set" button in the window. |

## Settings

- **Main.** Your rebirths and ascensions, the session so far, runtime, and auto
  ascend on/off.
- **Upgrades.** Auto upgrade on/off, and **Edit order on the tree** to pick skills
  and levels in order.
- **Attack.** Auto attack, the weapon names (first = preferred, separated by commas),
  how often to redo the attack and check the weapon, and the Remote Shop position.
  For the position, press Set, hover over Remote Shop in Roblox, then press F6.
- **Webhook.** Your Discord webhook URL, your Discord user ID (for pings), which
  messages to send, and how often to send status updates.
- **Extras.** Each alert, and each part of the status update, can be switched on or
  off here.
- **Settings.** The tech tree key (default `k`), the delay after each click, how
  often to read the counts, and manual positions if auto-detection ever misses.

To get a webhook URL in Discord, open your channel's settings, go to Integrations,
then Webhooks, and create a new webhook. To get your user ID, turn on Developer Mode,
right-click your name and choose Copy User ID.

## Files it creates

All of these are created next to the script and stay on your PC. The `.gitignore`
keeps them out of the repository.

| File | What it is |
| --- | --- |
| `unsungfield_macro.ini` | Your settings. **It holds your webhook URL, so don't share it.** |
| `unsungfield_macro.log` | Today's log. Older days move to `logs\`, and the last 7 days are kept. |
| `debug\` | Screenshots taken when something goes wrong. The newest 30 are kept. |
| `unsungfield_session.txt` | The running session, so a restart can carry on. |
| `unsungfield_history.csv` | One line per run, used for the buy order comparison. |

## Troubleshooting

- **Something isn't clicked or found.** The log says what went wrong, and `debug\`
  has a screenshot from that moment. The game's red rebirth/bleed flash and the
  player list (Tab) are both handled, but new UI changes in the game can break the
  detection.
- **The counts read wrong.** They come from the top-right "Ascension" panel, so keep
  the tech tree reachable with your tree key.
- **Nothing happens on F1.** Roblox has to be open. The macro waits while another
  window is active.
- **After a disconnect,** it clicks Reconnect, but it can't click through the game's
  menu after rejoining yet. You'll get the "No new rebirths" alert so you know to
  step in.

## Disclaimer

Use it at your own risk. Automating gameplay may be against the game's or Roblox's
rules.

## License

[MIT](LICENSE)
