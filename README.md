# Odkurzacz-GameDiscDustoff

Runs old Windows games from their disc images (`.iso`) on modern Windows, with a sharper full-screen picture.

You need your own disc image of the game. No games are included.

## Install a game

1. Put this folder where your games should live, for example `C:\Games\Odkurzacz-GameDiscDustoff`. Games are installed next to it.
2. Put the `.iso` somewhere permanent. It is needed every time you play.
3. Double-click `Odkurzacz-GameDiscDustoff.cmd` and choose the folder with your disc images.
4. Select the game and press **INSTALL**, then **PLAY**. Installing also puts a shortcut on the desktop.

The flag in the bottom right corner switches between Polish (the default) and English.

The first time, this downloads [Magpie](https://github.com/Blinue/Magpie),
[cnc-ddraw](https://github.com/FunkyFr3sh/cnc-ddraw) and [dgVoodoo2](https://github.com/dege-diosg/dgVoodoo2), and installs [7-Zip](https://www.7-zip.org) if it is missing.

## Supported games

| Game | Engine | Picture | Notes |
|---|---|---|---|
| Reksio i Skarb Piratow | Piklib / BlooMoo | cnc-ddraw | |
| Kubusiowe Przedszkole - Sredniaki | Macromedia Director | Magpie | fixes for black screens and a script error are applied by the installer |
| Zabawa z Kubusiem Puchatkiem | its own, Direct3D 8 | dgVoodoo2 | not tested yet; starts with the game's own settings window |

Tested on Windows 11. Other games with these engines may work.

`AI` is the best look for most Director games; Piklib games offer `Smooth`, `Sharp`, `Soft` and `Original`;
Direct3D 8 games offer `HD` and `Original`.

## Without the window

    powershell -ExecutionPolicy Bypass -File .\Install-Game.ps1 -Iso "D:\game.iso" -Name "Game name"
    powershell -ExecutionPolicy Bypass -File .\Install-Game.ps1 -Name "Game name" -Preset Sharp

To see what a disc holds without installing it (publisher, engine, graphics):

    powershell -ExecutionPolicy Bypass -File .\Scan-Disc.ps1 -Iso "D:\game.iso"

## Adding a new game

1. Scan the disc. The engine decides the route; the publisher is only information.
2. A known engine uses its route. For a new one, add detection to `Scan-Disc.ps1` and a route to `Install-Game.ps1`.
3. Install. Fixes for an engine come first, then those for one game in `fixes`. Keep the original files.
4. Play it and note what looks wrong.
5. Read the log, fix, and play again until it is good.
6. Try the other games with the same route again, add the game to the table above, and commit.

## When something goes wrong

Each session writes `logs\launcher.log`; earlier ones are kept next to it. Error messages of Director games are
saved there with a screenshot.

To take back the fixes of one game:

    powershell -ExecutionPolicy Bypass -File ".\fixes\Kubusiowe-Przedszkole-Sredniaki.ps1" -GameDir "..\Kubusiowe Przedszkole - Sredniaki" -Undo

## What is in here

| Path | Purpose |
|---|---|
| `Odkurzacz-GameDiscDustoff.cmd`, `Launcher.ps1` | the window |
| `Scan-Disc.ps1` | tells what is on a disc |
| `Install-Game.ps1` | installs a game or changes its look |
| `Setup-Helpers.ps1` | gets the helper programs |
| `Start-Game.ps1` | what the shortcuts run: mounts the disc, starts the game, cleans up afterwards |
| `src` | parts of the window and its texts (`src\lang`), picture repair and logging while a Director game runs |
| `fixes` | corrections for single games; each keeps the original files |
| `dev` | tools for examining games that do not work yet |
