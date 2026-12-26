# Odkurzacz-GameDiscDustoff

Runs old Windows games from their disc images (`.iso`) on modern Windows, with a sharper full-screen picture.

You need your own disc image of the game. No games are included.

## Install a game

1. Put this folder where your games should live, for example `C:\Games\Odkurzacz-GameDiscDustoff`. Games are installed next to it.
2. Put the `.iso` somewhere permanent. It is needed every time you play.
3. Double-click `Odkurzacz-GameDiscDustoff.cmd` and choose the folder with your disc images.
4. Select the game and press **INSTALL**, then **PLAY**. Installing also puts a shortcut on the desktop.

**UNINSTALL** moves a game with its saved games to the Recycle Bin. The disc image is not touched.

The flag in the bottom right corner switches between Polish (the default) and English.

The first time, this downloads [Magpie](https://github.com/Blinue/Magpie),
[cnc-ddraw](https://github.com/FunkyFr3sh/cnc-ddraw) and [dgVoodoo2](https://github.com/dege-diosg/dgVoodoo2), and installs [7-Zip](https://www.7-zip.org) if it is missing.

## Supported games

| Game | Engine | Picture | Notes |
|---|---|---|---|
| [Reksio i Skarb Piratow](https://www.myabandonware.com/game/reksio-i-skarb-piratow-sab) | Piklib / BlooMoo | cnc-ddraw | tested with the AI look |
| [Kubusiowe Przedszkole - Sredniaki](https://archive.org/details/kubusiowe-przedszkole-sredniaki) | Macromedia Director | Magpie | fixes for black screens and a script error are applied by the installer |
| [Koziolek Matolek idzie do szkoly](https://www.myabandonware.com/game/koziolek-matolek-idzie-do-szkoly-saa) | AIDEM, before Piklib (.ann) | cnc-ddraw | works; the music is copied from the disc with the game; tested with the AI look |
| [ABC z Reksiem](https://archive.org/details/abc-z-reksiem) | Piklib | cnc-ddraw | brief test on 26 December 2026: works; tested with the AI look |

Tested on Windows 11. Other games with these engines may work.

`AI` is the best look: games that use cnc-ddraw stay in a small window, and Magpie enlarges it with a filter that calms the grain of older pictures. Those games also offer `Smooth`, `Sharp`, `Soft` and `Original`. Director games also offer `Smooth`, `Sharp`, `Soft` and `Original`.
Direct3D 8 games offer `HD` and `Original`.

## Games on hold

These can be installed, but are not playable yet.

### Zabawa z Kubusiem Puchatkiem

Own engine, Direct3D 8, picture through dgVoodoo2 (look `HD`). Tested once, on 25 December 2026.

- Works: installing, the game's settings window, starting, full screen after the videos, the title screen.
- Open: the opening videos play in a small window in the top left corner instead of full screen.
- Open: right after the title screen the game stops with a message that there are no saved games. The cause is not known.
- Not checked: everything after the title screen, and the look `Original`.
## Without the window

    powershell -ExecutionPolicy Bypass -File .\Install-Game.ps1 -Iso "D:\game.iso" -Name "Game name"
    powershell -ExecutionPolicy Bypass -File .\Install-Game.ps1 -Name "Game name" -Preset Sharp

To see what a disc holds without installing it (publisher, engine, graphics):

    powershell -ExecutionPolicy Bypass -File .\Scan-Disc.ps1 -Iso "D:\game.iso"

## Adding a new game

1. Scan the disc. The engine decides the route; the publisher is only information.
2. A known engine uses its route. For a new one, look at the program with `dev\Inspect-Exe.ps1`, then add detection to
   `Scan-Disc.ps1` and a route to `Install-Game.ps1`.
3. Install. Fixes for an engine come first, then those for one game in `fixes`. Keep the original files.
4. Play it and note what looks wrong.
5. Read the log, fix, and play again until it is good.
6. Try the other games with the same route again, add the game to the table above, and commit.

### Direct3D 8 games

What Zabawa z Kubusiem Puchatkiem showed, for the next game of this kind:

- `Scan-Disc.ps1` takes the biggest program that uses `d3d8.dll`. If another one next to it mentions its name, that is the
  game's own settings window, and the game is started through it.
- `Set-DgVoodoo` in `Install-Game.ps1` sets up the picture. If it is wrong, compare the looks `HD` and `Original` first.
- A game may refuse to start without a registry entry from its setup program. Disney's setup lists them in `install.ini`
  under `[REGISTRY KEYS]`; `Set-GameRegistry` writes them without administrator rights. For other publishers, find the name
  with `dev\Inspect-Exe.ps1`.
- The data stays on the disc. The game looks for a CD drive with a certain file (here `Datas\INI\Menu.ini`), and the
  mounted image is enough.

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
| `Uninstall-Game.ps1` | removes an installed game |
| `Setup-Helpers.ps1` | gets the helper programs |
| `Start-Game.ps1` | what the shortcuts run: mounts the disc, starts the game, cleans up afterwards |
| `src` | parts of the window and its texts (`src\lang`), picture repair and logging while a Director game runs |
| `fixes` | corrections for single games; each keeps the original files |
| `dev` | tools for examining games that do not work yet; `Inspect-Exe.ps1` reads what a program needs without running it |

## License

MIT. See `LICENSE`. The games themselves are not included and keep their own rights.
