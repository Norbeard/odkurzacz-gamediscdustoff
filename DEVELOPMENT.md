# Development notes

Notes for later work on this tool. Playing a game does not need this file. The supported games are listed in `README.md`.

## Adding a new game

1. Scan the disc. The engine decides the route; the publisher is only information.
2. A known engine uses its route. For a new one, look at the program with `dev\Inspect-Exe.ps1`, then add detection to
   `Scan-Disc.ps1` and a route to `Install-Game.ps1`.
3. Install. Fixes for an engine come first, then those for one game in `fixes`. Keep the original files.
4. Play it and note what looks wrong.
5. Read the log, fix, and play again until it is good.
6. Try the other games with the same route again, add the game to the table in `README.md`, and commit.

Engine helpers live in `src\He.ps1` and `src\Steam.ps1`. A later game of the same kind should reuse those, not copy them.

### Director 4, 16-bit Windows

What My Favorite Monster showed, for the next disc of this kind:

- The publisher is on the disc, often in the opening movie (`OPMOV.DIR`) or the first movie (`IPL.DIR`). Macromedia made Director; it is not the publisher.
- The program is a 16-bit Director projector. 64-bit Windows cannot start it. winevdm runs the original program.
- The movie refuses to start unless Windows reports 256 colours. winevdm does that when the program has the `256COLOR` compatibility entry, and `DIBPalette=1` keeps the palette.
- `640X480` keeps a small window. The window starts maximized. Restoring or shrinking it can freeze a palette fade, so PLAY leaves it maximized and sets Magpie's `allowScalingMaximized`.
- Director 4 places the 512x384 stage as if the window were 640x480, and puts it back after a scene change. A window the size of the picture then clips the stage, and a clipped fade can freeze. Moving the stage can freeze it too. PLAY measures the leftover frame on the maximized window, and Magpie crops it.
- Magpie's default Graphics Capture can stall a Director 4 palette fade half way. PLAY uses Magpie's GDI capture for these 16-bit windows.
- Some of these programs open files by a drive letter, here `D:\MONSTER\IPL.DIR`. If that letter is free, PLAY points it at the mounted disc.
- winevdm prefixes the window class, so Magpie reads the class from the live window. The window belongs to `otvdm.exe`, not to the game folder.

### DreamFactory 5.0

What My Disney Kitchen showed, for the next disc of this kind:

- The program names itself `DreamFactory 5.0`, and the disc has a `bootfile.boot`. The game is the program next to that bootfile, or one folder above it.
- The runtime looks for `bootfile.boot` and the game's `.ini` next to the program. On the disc they sit in `Assets`, so the installer copies them up.
- The game asks to run in a small window when the desktop is not 640x480. PLAY answers Yes. The window stays maximized, and the picture is drawn in the middle of the black client. Shrinking the window turns the picture black.
- DirectDraw wrappers do not work with this game: cnc-ddraw fails the 16/32-bit colour check, and dgVoodoo fails the DirectX check. Magpie enlarges the maximized window. PLAY waits until the game is in front, measures the picture, and Magpie crops the black frame. A window on top of the game makes that measurement too large, and the picture then stays small in a corner.
- Magpie's crop is measured from the client. The picture sits on the `MDIClient`, above the status bar, so the leftover frame is not the same on every side.
- The cursor has to stay on the picture. Leaving the small unscaled window shows a scripting error. Magpie keeps the pointer on the enlarged picture.
- The game keeps the mouse for its own cursor. Releasing that capture stops clicks and keys, so PLAY leaves it alone.

### Motivate

What Disney's Mickey Saves the Day showed, for the next disc of this kind:

- The disc has `Steamboat.exe` and `MBEngine.dll`. The program uses DirectDraw and Direct3D 7. dgVoodoo2 draws both, from `DDraw.dll` and `D3DImm.dll`.
- The setup program copies `setup\hd\binaries` to the game folder, `setup\hd\resources` to `resources`, and the INI files from `resources\universal\ini` into the game folder. The scene archives stay on the disc under `setup\cd`.
- The runtime reads its folders from `HKCU\Software\MotionFactory\Steamboat\PATHS`: `MFDATAPATH` is `resources\universal\mofa`, and `MFCONTENT` is `resources`. PLAY writes those again, in case the folder moved.
- Two camera actors name the camera node `Camera`, while their scripts look up `camera`. The menu then has no characters. The installer changes those scripts and removes the compiled copies so the engine builds them again.
- The game reads the mouse with GetCursorPos and then subtracts the window origin. dgVoodoo draws the 640x480 picture in a 4:3 area in the middle of the desktop, and the game window is the whole desktop. With dgVoodoo's default mouse, the pointer is pulled back to the corner of a 640x480 box. The installer sets `FreeMouse = true` and maps the pointer onto the picture inside `MBEngine.dll`.
- Clicks use the window message coordinates, not GetCursorPos. The handler turns them into screen coordinates, and the game subtracts the window origin. Those clicks are mapped onto the picture in `Steamboat.exe`.
- The credits ignore the keyboard. Escape, Space and Enter end them after a change in `SteamboatApp.dll`. The movies already stop on Escape.

### Direct3D 8 games

What one Direct3D 8 game showed, for the next game of this kind:

- `Scan-Disc.ps1` takes the biggest program that uses `d3d8.dll`. If another one next to it mentions its name, that is the
  game's own settings window, and the game is started through it.
- `Set-DgVoodoo` in `Install-Game.ps1` sets up the picture. If it is wrong, compare the looks `HD` and `Original` first.
- A game may refuse to start without a registry entry from its setup program. Disney's setup lists them in `install.ini`
  under `[REGISTRY KEYS]`; `Set-GameRegistry` writes them without administrator rights. For other publishers, find the name
  with `dev\Inspect-Exe.ps1`.
- The data stays on the disc. The game looks for a CD drive with a certain file (here `Datas\INI\Menu.ini`), and the
  mounted image is enough.

### Humongous games from a disc image

- The `.EXE` on the disc is a 16-bit launcher. The game itself is the `.W32`, drawn with WinG. The installer copies that program over the launcher name.
- Later discs, such as Putt-Putt Enters the Race, keep a loader in the `.W32` and the engine in a `.A32`. Those programs call Windows from many places, and the `.A32` may be moved when it loads, so the window fix follows every screen-size call, including `mov ebp, [GetSystemMetrics]`, and updates the relocation table. Putt-Putt games start with `Smooth-AI`, including this 640 by 480 picture.
- On a screen that is not 256 colours, the `.A32` opens the Video Warning dialog from the display module before the game starts. The picture does not need that mode, so the warning is skipped.
- Later engines can switch the monitor to 640 by 480 and leave that mode after the game closes. PLAY puts the desktop back, including after a Magpie start.
- WinG 1.0 refuses to start unless its files sit in the Windows folder. The copy of `WING32.DLL` in the game folder is changed instead, so the Windows folder is left alone.
- The game reads `hegames.ini` from the Windows folder. Without administrator rights that write lands in the VirtualStore. Saves go to `C:\hegames`.
- Later discs list required hard-drive files in the game `.INF`, such as `PuttRace.(b)` for `DISK2FILE`. On first start the game asks to copy them. Its installer refuses the game folder, because that file is already there. The game looks for those files in the installation folder, so the installer writes that path into `hegames.ini`. The first-run check then opens that same file twice and fails unless the program is allowed to read it twice.
- The window fix rewrites the relocation table of the `.A32`. The relocation section must keep its original virtual size. A smaller size makes Windows refuse to start the program.
- The installer also repairs the palette read on exit, the window size, and the sound output. Sound follows the speakers Windows is using.
- On a screen with no palette, changing the game palette does not recolour pixels already drawn. The game redraws only when Windows says the palette changed, and that answer is zero here. PLAY draws the picture again after each palette change. Without that, a planet description in Putt-Putt Goes to the Moon leaves dark patches, and a constellation picture stays faint until its animation draws it again.
- Some of these games draw each picture pixel as a 2x2 block. Magpie undoes that first, so the look works on the real pixels.
- Putt-Putt games start with `Smooth-AI`. Other pictures no larger than 640 by 400 also start with `Smooth-AI`. A larger picture starts with `AI`.

### Humongous games from Steam

- The window looks in the Steam libraries for a folder that has the Humongous data files and ScummVM. The original program is usually not in that folder.
- ScummVM is started in a window at the game's own size, with its own settings file left alone. Magpie enlarges that window.
- A Steam settings value with a space in the path is not written back into the Steam folder. The launch uses a separate settings file.
- This route starts with `Smooth-AI`, for the same very small pictures. A look chosen later is kept in `steam.json`.
