# Odkurzacz-GameDiscDustoff

Runs old Windows games on modern Windows, with a sharper full-screen picture. Most games are started from their disc images (`.iso`). A Humongous game that Steam already installed can be started from its Steam folder.

You need your own disc image, or your own Steam install. No games are included.

## Install a game

1. Put this folder where your games should live, for example `C:\Games\Odkurzacz-GameDiscDustoff`. Games from a disc image are installed next to it.
2. Put the `.iso` somewhere permanent. A game installed from a disc image needs it every time you play.
3. Double-click `Odkurzacz-GameDiscDustoff.exe` and choose the folder with your disc images. `Odkurzacz-GameDiscDustoff.cmd` starts the same window.
4. Select the game and press **INSTALL**, then **PLAY**. Installing also puts a shortcut on the desktop.
5. **Refresh** reads the image folder again, after you add or replace a disc image. It also looks again for Steam games.

**UNINSTALL** moves a game with its saved games to the Recycle Bin. The disc image is not touched.

The flag in the bottom right corner switches between Polish (the default) and English. **Restore mouse speed** puts the pointer back to the speed Windows has saved, if a game left it slower.

The **Steam** tab lists Humongous games that Steam already installed with ScummVM. The Steam folder is found automatically, and **Browse** can choose another folder. The same game can appear on both tabs, each with its own folder. **PLAY** starts the Steam game in a window at the game's own size, and Magpie enlarges that window. The Steam folder, its settings and its saved games stay where they are. **UNINSTALL** in this window does not remove a Steam game. The look chosen for a Steam game is kept by this tool, not in the Steam folder.

The first time, this downloads [Magpie](https://github.com/Blinue/Magpie),
[cnc-ddraw](https://github.com/FunkyFr3sh/cnc-ddraw), [dgVoodoo2](https://github.com/dege-diosg/dgVoodoo2) and [winevdm](https://github.com/otya128/winevdm), and installs [7-Zip](https://www.7-zip.org) if it is missing.

## Supported games

| Game | Engine | Picture | Notes |
|---|---|---|---|
| [Reksio i Skarb Piratow](https://www.myabandonware.com/game/reksio-i-skarb-piratow-sab) | Piklib / BlooMoo | cnc-ddraw | tested with the AI look |
| [Kubusiowe Przedszkole - Sredniaki](https://archive.org/details/kubusiowe-przedszkole-sredniaki) | Macromedia Director | Magpie | fixes for black screens and a script error are applied by the installer |
| [My Favorite Monster](https://www.myabandonware.com/game/my-favorite-monster-fvy) | Macromedia Director | Magpie | 16-bit; winevdm runs the original program; the installer sets the 256-colour compatibility |
| [Koziolek Matolek idzie do szkoly](https://www.myabandonware.com/game/koziolek-matolek-idzie-do-szkoly-saa) | AIDEM, before Piklib (.ann) | cnc-ddraw | works; the music is copied from the disc with the game; tested with the AI look |
| [ABC z Reksiem](https://archive.org/details/abc-z-reksiem) | Piklib | cnc-ddraw | brief test on 26 December 2026: works; tested with the AI look |
| [Putt-Putt Goes to the Moon](https://archive.org/details/PUTTMOON) | Humongous Entertainment | Magpie | disc image; saves and sound work, checked in a longer session; fades redraw the picture; starts with Smooth-AI |
| [Putt-Putt Enters the Race](https://archive.org/download/putt-putt-race-infogrames/PUTTRACE.ISO) | Humongous Entertainment | Magpie | disc image; 640x480 picture; starts with Smooth-AI; the desktop resolution is put back when the game closes |
| [Putt-Putt Joins the Parade](https://store.steampowered.com/app/283920/PuttPutt_Joins_the_Parade/) | Humongous Entertainment | Magpie | Steam folder; saves and sound work, checked in a longer session; starts with Smooth-AI |
| [My Disney Kitchen](https://www.myabandonware.com/game/my-disney-kitchen-h13) | DreamFactory 5.0 | Magpie | the installer copies the bootfile next to the program; Magpie enlarges the 640x480 picture |
| [Disney's Mickey Saves the Day 3D Adventure](https://www.myabandonware.com/game/disney-s-mickey-saves-the-day-3d-adventure-rpr) | Motivate | dgVoodoo2 | the installer copies the program and its settings; the scenes stay on the disc; a camera script fix is applied; the pointer follows the hand; Escape, Space or Enter skips the credits |

Tested on Windows 11. Other games with these engines may work.

Another Humongous game from a disc image, or from Steam, can be started by this tool. It stays out of the table until it has been checked.

`AI` is usually the best look: games that use cnc-ddraw stay in a small window, and Magpie enlarges it with a filter that calms the grain of older pictures. Those games also offer `Smooth`, `Sharp`, `Soft` and `Original`. Magpie games also offer `Smooth-AI`, `Smooth`, `Sharp`, `Soft` and `Original`.
`Smooth-AI` smooths the picture first, then applies a pass that keeps more of the drawing. Putt-Putt games start with `Smooth-AI`. A very small original picture also starts with `Smooth-AI`.
dgVoodoo2 games offer `HD` and `Original`.

Notes for adding a game are in `DEVELOPMENT.md`.

## Without the window

    powershell -ExecutionPolicy Bypass -File .\Install-Game.ps1 -Iso "D:\game.iso" -Name "Game name"
    powershell -ExecutionPolicy Bypass -File .\Install-Game.ps1 -Name "Game name" -Preset Sharp

To see what a disc holds without installing it (publisher, engine, graphics):

    powershell -ExecutionPolicy Bypass -File .\Scan-Disc.ps1 -Iso "D:\game.iso"

A Steam game is started by its Steam name:

    powershell -ExecutionPolicy Bypass -File .\Start-Game.ps1 -Name "Game name" -Steam

## When something goes wrong

Each session writes `logs\launcher.log`; earlier ones are kept next to it. Error messages of Director games are
saved there with a screenshot.

To take back the fixes of one game:

    powershell -ExecutionPolicy Bypass -File ".\fixes\Kubusiowe-Przedszkole-Sredniaki.ps1" -GameDir "..\Kubusiowe Przedszkole - Sredniaki" -Undo

## What is in here

| Path | Purpose |
|---|---|
| `Odkurzacz-GameDiscDustoff.exe`, `Odkurzacz-GameDiscDustoff.cmd`, `Launcher.ps1` | the window |
| `Odkurzacz-GameDiscDustoff.ico` | the disc icon of the start program and the window |
| `Scan-Disc.ps1` | tells what is on a disc |
| `Install-Game.ps1` | installs a game or changes its look |
| `Uninstall-Game.ps1` | removes an installed game |
| `Setup-Helpers.ps1` | gets the helper programs |
| `Start-Game.ps1` | what the shortcuts run: mounts the disc when the game needs it, starts the game, cleans up afterwards |
| `src` | parts of the window and its texts (`src\lang`), picture repair and logging while a Director game runs, and the Humongous and Steam helpers |
| `DEVELOPMENT.md` | notes for adding a game |
| `fixes` | corrections for single games; each keeps the original files |
| `dev` | tools for examining games that do not work yet; `Inspect-Exe.ps1` reads what a program needs without running it |

## License

MIT. See `LICENSE`. The games themselves are not included and keep their own rights.
