# Odkurzacz-GameDiscDustoff

Runs old Windows games on modern Windows, with a sharper full-screen picture. Most games are started from their disc images (`.iso`). A Humongous game that Steam already installed can be started from its Steam folder.

You need your own disc image, or your own Steam install. No games are included.

## Rights

This tool does not include any game. Use it only with a game you own, or that you otherwise have the right to use: your own disc, your own disc image of that disc, or a Steam install from an account that owns the game. A game that is hard to buy is still protected by copyright. This project does not provide games, disc images, or permission to download them.

Game names, characters, and logos belong to their owners. This project is not affiliated with Disney, Humongous Entertainment, Tommo, Nightdive Studios, Aidem Media, Valve, or the authors of the helper programs.

INSTALL may change files in the copy installed on your computer so the game can run on current Windows. Original files are kept, and the fix can be undone. That change does not give you any right in the game.

The Steam tab starts Humongous games that Steam already installed. Steam's own terms still apply.

Logs, error screenshots, and folder paths stay on this computer.

To narzędzie nie zawiera żadnej gry. Używaj go tylko z grą, którą posiadasz albo do której masz prawo: z własną płytą, z własnym obrazem tej płyty albo z instalacją Steam na koncie, które tę grę posiada. Gra, którą trudno dziś kupić, nadal jest chroniona prawem autorskim. Ten projekt nie udostępnia gier, obrazów płyt ani zgody na ich pobieranie.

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
[cnc-ddraw](https://github.com/FunkyFr3sh/cnc-ddraw), [dgVoodoo2](https://github.com/dege-diosg/dgVoodoo2) and [winevdm](https://github.com/otya128/winevdm), and installs [7-Zip](https://www.7-zip.org) if it is missing. Those programs keep their own licenses; see **Helper programs** below.

## Supported games

| Game | Engine | Picture | Notes |
|---|---|---|---|
| [Reksio i Skarb Piratow](https://www.gry-online.pl/gry/reksio-i-skarb-piratow/zc15f0) | Piklib / BlooMoo | cnc-ddraw | tested with the AI look |
| [Kubusiowe Przedszkole - Sredniaki](https://www.gry-online.pl/gry/winnie-the-pooh-preschool-deluxe/zb20b7) | Macromedia Director | Magpie | fixes for black screens and a script error are applied by the installer |
| [My Favorite Monster](https://www.mobygames.com/game/230024/my-favorite-monster/) | Macromedia Director | Magpie | 16-bit; winevdm runs the original program; the installer sets the 256-colour compatibility |
| [Koziolek Matolek idzie do szkoly](https://www.gry-online.pl/gry/matolek-the-goat-goes-to-school/z812a4) | AIDEM, before Piklib (.ann) | cnc-ddraw | works; the music is copied from the disc with the game; tested with the AI look |
| [ABC z Reksiem](https://www.gry-online.pl/gry/abc-with-reksio/zf129c) | Piklib | cnc-ddraw | brief test on 26 December 2026: works; tested with the AI look |
| [Putt-Putt Goes to the Moon](https://store.steampowered.com/app/294650/PuttPutt_Goes_to_the_Moon/) | Humongous Entertainment | Magpie | disc image; saves and sound work, checked in a longer session; fades redraw the picture; starts with Smooth-AI |
| [Putt-Putt Enters the Race](https://store.steampowered.com/app/294680/PuttPutt_Enters_the_Race/) | Humongous Entertainment | Magpie | disc image; 640x480 picture; starts with Smooth-AI; the desktop resolution is put back when the game closes |
| [Putt-Putt Joins the Parade](https://store.steampowered.com/app/283920/PuttPutt_Joins_the_Parade/) | Humongous Entertainment | Magpie | Steam folder; saves and sound work, checked in a longer session; starts with Smooth-AI |
| [My Disney Kitchen](https://en.wikipedia.org/wiki/My_Disney_Kitchen) | DreamFactory 5.0 | Magpie | the installer copies the bootfile next to the program; Magpie enlarges the 640x480 picture |
| [Disney's Mickey Saves the Day 3D Adventure](https://en.wikipedia.org/wiki/Disney%27s_Mickey_Saves_The_Day_3D_Adventure) | Motivate | dgVoodoo2 | the installer copies the program and its settings; the scenes stay on the disc; a camera script fix is applied; the pointer follows the hand; Escape, Space or Enter skips the credits |

The names above identify the games that were checked. Each link opens a catalogue or store page for that title. Those pages are not download links. Some of these games are still sold, for example in the Steam store. Catalogue sites such as GRYOnline, MobyGames and Wikipedia can identify a title. Use a copy you own.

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

## Helper programs

The first run downloads these programs if they are missing. They keep their own licenses. This project does not replace those licenses.

| Program | License | Home page |
|---|---|---|
| [Magpie](https://github.com/Blinue/Magpie) | GPL-3.0 | GitHub |
| [cnc-ddraw](https://github.com/FunkyFr3sh/cnc-ddraw) | MIT | GitHub |
| [dgVoodoo2](https://github.com/dege-diosg/dgVoodoo2) | Dege's own terms | GitHub and Dege's dgVoodoo pages |
| [winevdm](https://github.com/otya128/winevdm) | GPL-2.0 | GitHub |
| [7-Zip](https://www.7-zip.org) | LGPL, with an unRAR restriction on the RAR code | 7-zip.org |

## License

MIT. See `LICENSE`. That license covers this tool only. The games keep their own rights. The software is provided as is. Old games can fail, change the mouse speed, write user registry keys, or change the picture until PLAY puts the desktop back.
