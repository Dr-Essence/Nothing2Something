# Stability test plan

The module is in a **stability phase**: no new features until everything below has been tested on
the phone and every failure found has been fixed. This file is the list. Work through it in order,
one part at a time, and report each result by its id (for example `A3 pass`, `D2 fail`).

## For Nothing OS 5 users

Only a few things to check. You do not need the rest of this file.

**1. Before you start**
- Make a backup in the module first: *Backup → Export*.
- Turn **Launcher only** on. It is the safest mode on Nothing OS 5.

**2. Send these three things**
- A screenshot of *Diagnostics → Hook health*.
- Your phone and Nothing OS version (*Settings → About phone*).
- The module version.

**3. Check these, one at a time**

| Id | What to do | Should happen |
|---|---|---|
| N1 | Restart the phone | It starts normally; the launcher opens |
| N2 | Make a drawer folder, add apps, open it | The folder shows in the app drawer and opens |
| N3 | Drawer background slider | The wallpaper shows through as you set it |
| N4 | Long-press an app icon | The menu opens fully on screen |
| N5 | Pick the *Dot matrix* icon pack (Customisation → Icon Pack) | Icons turn into dots (new since 0.70.61, not yet confirmed on Nothing OS 5) |
| N6 | Turn the module off in LSPosed and restart | Everything looks and works as before the module |

Write `N1 pass` or `N3 fail`. For a fail, add a screen recording.

**4. Do not report these: they are off on Nothing OS 5 on purpose**

Nothing OS 5 changed these parts of the launcher and System UI, so the module turns them off
until they are rebuilt for it:
- the module's glass (Nothing OS 5 has its own frosted glass);
- landscape home screen, landscape widget picker;
- Ndot status bar clock, dual status bar, OLED saver;
- green and amber quick settings;
- lock screen rotation, landscape fingerprint, landscape shade.

---

## Order

Easier parts first; the drawer folders and covers last.

1. **A** safety (always first: it protects the phone and the data)
2. **M** diagnostics, **H** system, **I** sound
3. **G** status bar and quick settings, **D** dot icons
4. **E** glass, **F** rotation and landscape
5. **J** keyboard and controller, **K** performance, **L** Gaming Space
6. **B** drawer folders, later
7. **C** emoji covers: only checked for crashes and battery use (C2, C3, C8). Their look
   and animations are not tested in detail, because the Nothing Dot Matrix Display Engine will
   replace them (see the Roadmap). That engine is built after this stability phase.

## How to test

1. **Use only CI builds.** Install the build from GitHub Actions, not a local one. Write down the
   module version and the Nothing OS build (Settings → About phone).
2. **Start clean.** Launcher only is **off**, Diagnostic logging is **on**, and every other
   LSPosed module is noted down (Nothing Glass especially). If a result looks strange, test it
   again with the other modules turned off.
3. **Change one thing at a time.** Turn one setting on or off, test it, write the result, then
   go on. Two changes at once make a failure impossible to place.
4. **Every test has an expected result.** Anything else is a fail, even if it is small or only
   happens once. Note how often it happens (always, sometimes, once).
5. **What to send for a fail:**
   - a screen recording of it happening (from before the problem starts);
   - the Debug report (Diagnostics → Capture debug report), or the LSPosed log;
   - send logs **privately only**, never in a public issue: they contain account details.

## Scenarios

Most features are tested in several situations. The codes below are listed under each test.

| Code | Scenario |
|---|---|
| **P / L** | Portrait, then landscape (turn the phone while the feature is on screen) |
| **RL** | After *Restart Nothing Launcher* |
| **RB** | After a reboot |
| **SV** | Battery saver on |
| **DK** | Dark theme, then light theme |
| **OFF** | Turned off again: Nothing's own look comes back fully, nothing left over |
| **SUI** | After a System UI restart |

---

## A. Safety first

These come before everything else, because they protect the phone and the user's data.

| Id | Test | Expected |
|---|---|---|
| A1 | Install the CI build over the previous one, reboot | The phone boots normally; the launcher opens; folders and settings are kept |
| A2 | Turn the module off in LSPosed, reboot | Nothing Launcher, System UI and Settings look and work exactly as stock |
| A3 | Turn it back on, reboot | Everything comes back as it was set, no folders lost |
| A4 | Launcher only on, reboot (the system's part follows only after a reboot); afterwards off again, reboot | With it on, only the launcher and widgets change; status bar, quick settings, lock screen, fonts are stock. Off again, everything comes back |
| A5 | Backup → Export, then change a folder, then Import the file | The setup returns exactly as exported, covers included |
| A6 | Restore missing home items | Missing icons come back; nothing is duplicated, nothing is removed |
| A7 | Diagnostics → Hook health | All hooks report as working; note any that do not |
| A8 | Show app icon off, reboot, then on | The icon leaves the drawer and home screen, the module still opens from LSPosed and Settings; it comes back when turned on |

## B. App drawer folders

| Id | Test | Scenarios | Expected |
|---|---|---|---|
| B1 | Create a folder, add apps, rename it, delete it | RL, RB | The drawer shows the change at once and keeps it after a restart |
| B2 | Reorder folders, and apps inside a folder, by dragging | RL | The drawer order matches the module's list |
| B3 | Custom folders first | OFF | Your folders come before Nothing's categories |
| B4 | Hide automatic categories | OFF | Apps without a folder go to Others; no app disappears |
| B5 | Apps without a folder as icons | OFF | Others is replaced by plain icons; every app is still reachable |
| B6 | Install and uninstall an app | | A new app appears; an uninstalled one leaves its folder without errors |
| B7 | Drawer background opacity slider at 0, 50, 100 | DK | The wallpaper shows through as set; search area matches, no black bar |
| B8 | Drawer search | P / L | Search works, results open, the search sheet matches the drawer |
| B9 | Folder cover image: set, change, remove | RL, RB | The image shows square and sharp; removing it brings back the apps |
| B10 | Create a new folder, pick an emoji for it, then look at every other folder in the drawer **and** in the module's folder list | RL | Only the new folder has that emoji; every other folder keeps its own (reported once on 0.70.61: "Files" showed the new folder's emoji until its own emoji was picked again) |

## C. Covers and dot matrix (beta)

For now only C2, C3 and C8 (crashes and battery). The rest waits for the dot matrix engine.

| Id | Test | Scenarios | Expected |
|---|---|---|---|
| C1 | Emoji covers on, pick an emoji for a folder | RL, RB | The emoji shows on that folder only |
| C2 | Animate emoji covers on and off | SV | Moves when on, still when off; no stutter scrolling the drawer |
| C3 | No emoji covers in battery saver | SV | Folders show their apps while saver is on, emoji when it is off |
| C4 | Dot-matrix emoji on, Green dot screen on | OFF | Covers turn into dots; green only when green is on |
| C5 | Each Dot screen style (Classic, 3 × LED, VFD) | | Each looks as its name says; details visible in VFD |
| C6 | Touch a folder | | The emoji reacts at once, then the folder opens |
| C7 | Animation test, play ten different emoji | | Each plays without cut-off edges or freezes |
| C8 | Leave the drawer open 10 minutes | | The phone does not warm up more than normal; no slowdown |

## D. Dot icons

| Id | Test | Scenarios | Expected |
|---|---|---|---|
| D1 | Pick the dot icon pack in Customisation → Icon Pack | RL, RB | Every icon on home, dock and drawer turns into dots |
| D2 | Each Dot icon style | | Each style applies to all icons |
| D3 | Install a new app | | Its icon also turns into dots |
| D4 | Switch back to Nothing's icons | OFF | All icons return to normal |

## E. Glass

| Id | Test | Scenarios | Expected |
|---|---|---|---|
| E1 | Glass open folders (home screen), tint slider | P / L, DK, OFF | The open folder shows the blurred wallpaper |
| E2 | Glass closed folders | DK, OFF | Folder icons on home and dock are glass; pressed state still visible |
| E3 | Glass search bar | OFF | The dock's search bar is glass |
| E4 | Glass widgets | RL, OFF | Nothing's widgets are glass and still respond to touch |
| E5 | Glass drawer background, look: Nothing OS 5 frosted | P / L, DK, RL, OFF | Frosted wallpaper behind the drawer, never solid black; bar icons readable (1 December, Phone (2), 0.70.72: black around the tiles; 2 December, CMF Phone 1, 0.70.74: black after switching from Live blur) |
| E6 | Glass drawer look: Live blur, battery saver off | SV, RL | The blur follows the drawer opening; after a restart it still works. In battery saver Android has no window blur: the tint alone is expected |
| E7 | Glass open drawer folders | OFF | An opened drawer folder shows the glass behind it |
| E8 | Glass settings screens (Module page) | DK, OFF | This app's screens are frosted at once, no force stop needed |
| E9 | Each glass option with a live wallpaper | | Works or falls back cleanly; no black or frozen picture |
| E10 | Glass widgets (or glass folders) on, Home screen rotation on: turn the phone to landscape and back five times, watching the glass right after each turn; with a still and with a live wallpaper | P / L | Right after a turn the glass shows the wallpaper that is behind it (the first turn each way may show the plain tint for a moment); never another part of the wallpaper (DebuG26 on 0.70.63: grass behind the battery widget where the sky is, for up to 1.8 s; fixed in 0.70.64, confirmed on the phone 2026-11-29) |
| E11 | Glass open folders on, a light still wallpaper, a screen recording running: open and close a folder whose icon is in the bottom rows or the dock, three times; then step through the recording frame by frame | P, DK | The glass follows Nothing's own shape all the way between the folder icon and the open folder, opening and closing; it never stops flat at the open folder's edge while the folder's icons are drawn beyond it (reported 3 December, Phone (2), 0.70.72: cut at the open folder's bottom edge in every frame) |

## F. Rotation and landscape

| Id | Test | Scenarios | Expected |
|---|---|---|---|
| F1 | Home screen rotation on, turn the phone | RL, RB | Home and drawer turn with auto-rotate; icons are not lost or moved |
| F2 | Turn back to portrait | | The portrait home screen is exactly as before |
| F3 | Long-press menus in landscape | | Menus open fully on screen, not cut off |
| F4 | Widget picker in landscape | | Opens and places a widget |
| F5 | Open a folder in landscape | | Opens whole and centred |
| F6 | Recents in landscape | | Turns properly |
| F7 | System screens in landscape | OFF | Nothing's portrait-only screens turn |
| F8 | Lock screen rotation (test), Always-on display rotation | RB | Lock screen and AOD turn; fingerprint and PIN still work |
| F9 | Check orientation on wake and unlock | | The screen opens in the way the phone is held. With an app that turns the sensors off while the screen is off (EnforceDoze's Disable motion sensors), the screen-on check may get no readings: "0 readings in 1000 ms … the sensor's earlier reading cleared". Only while Android's sensor service is in restricted mode does it refuse the accelerometer, logged at once as "Android refused the accelerometer (sensors restricted) -> the sensor's earlier reading cleared" (0.70.73; 0.70.71 put it down to another app) (log of 11:30, 30 November: 38 of 39 screen-on checks, never refused: EnforceDoze set to turn the sensors off while the screen is off), and the unlock check turns the screen instead |
| F10 | Living Worlds / Palette Cycle in landscape, each framing | | The chosen part of the scene shows; turning is smooth |
| F11 | Lock screen rotation (test) on: unlock with the fingerprint in portrait, then with the phone turned, both ways: (a) wake the phone upright and turn it on the lock screen; (b) lock and wake it while holding it sideways, so the lock screen comes up turned. Each side, with a debug report running | SUI, RB | Portrait unlocks as without the module, on every phone. Turned: unlocks on MediaTek phones (CMF Phone 1), in (a) and (b); the recording shows the white light dot under the lock icon (30 November, 0.70.72, EnforceDoze on: (b) not recognised on both sides; 1 December, 0.70.73, EnforceDoze off: (a) and (b) unlocked at the first touch, both sides; 1 December, Phone (2), 0.70.72: turned, no unlock). On Snapdragon phones Hook health lists *landscape fingerprint* as left out; report the turned result either way (0.70.61: on a Phone (2) the fingerprint failed in portrait too; fix in 0.70.62, not yet confirmed) |
| F12 | Wake the phone with the power button and enter the PIN, ten times: also after a double press of power, with the phone held turned, and from the always-on display; with Lock screen rotation (test) on, then off | RB | The PIN keys answer at once every time (reported 2026-11-28 on the CMF Phone 1: sometimes they ignored touches until quick settings were pulled down and a tile long-pressed; cause not known) |
| F13 | Check orientation on wake and unlock on: lock, then unlock held upright and leaning back as when looking down at it, ten times (also after the phone lay sideways or in a pocket, and with Home screen rotation on) | RB | The screen stays portrait through the unlock; it never turns to landscape and back (reported 2026-11-28 on the CMF Phone 1: almost every unlock; DebuG26 showed the unlock check taking a phone leaning back 66° to 67° for one lying flat; fix in 0.70.64; reported again on 0.70.69 with a second cause, see F17; fix in 0.70.70, not yet confirmed) |
| F14 | Home screen rotation on, the home screen in view: turn the phone to landscape and back ten times, to both sides | RL | The turned home screen shows its page complete (not stretched, not empty), with no frozen second before it. With Diagnostic logging on, the module's log shows "rotation hold: pages filled after …" (0.5 to 0.8 s on 8 November) rather than "let go after 1000 ms" (0.70.65 ended the hold earlier; taken back in 0.70.66) |
| F15 | Home screen rotation on: turn to landscape and look at every page, also one holding many widgets | RL | Icons and widgets are the same size as in portrait on every page (cells of 203 px on the CMF Phone 1, 9 × 4); the module's log never shows "a page holds more than portrait-size cells allow". On a page holding more than one landscape page fits, what has no room is shown over another item, never deleted (29 November on 0.70.63: every page with 168 px cells; fixed in 0.70.66, confirmed on the phone 2026-11-29) |
| F16 | Diagnostic logging on. Reboot, unlock, swipe to page 2 and 3; turn to landscape and back a few times, swiping to every page | RB | Every page shows its icons and widgets within a second or two, never empty for long (DebuG26: pages 2 and 3 empty for two minutes; cause not found yet). If a page is empty, capture a debug report at once: its log shows "widget list reload … asked by …" |
| F17 | Check orientation on wake and unlock on, auto-rotate off, Diagnostic logging on. Hold the phone on its side until its screen is off (power button), pick it up upright, unlock, then turn auto-rotate on in quick settings without turning the phone. Repeat holding it still and while moving it | RB | The screen stays portrait when auto-rotate goes on. The module's log has a line for every unlock: "wake orientation (unlock): held at angle …, within …° over … readings -> rotation 0 told to the window manager" (held still) or "… -> the sensor's earlier reading cleared" (moving); never no line (reported 2026-11-29 on 0.70.69, log of 17:12: two unlocks with no line, then an app switched auto-rotate on for a moment and the screen turned to the side the phone had lain on, and back; fix in 0.70.70, not yet confirmed) |
| F18 | Lock screen rotation (test) and Diagnostic logging on. Hold the phone sideways (an app that turns, such as the browser), lock it with the power button, touch the fingerprint sensor once while the screen is off, then wake it with the power button still sideways and touch the sensor again. Each side | SUI, RB | The fingerprint animation (the dots that circle the sensor while it reads) shows on the sensor, under the lock icon, both times; the module's log has `fingerprint: overlay window at 1909,340` (sensor on the right) or `91,340` (on the left), never `340,1909` while the screen is turned (reported 2026-11-30 on 0.70.72, log of 22:38: the animation in the lower left of the screen for a whole session, the sensor on the right; fix in 0.70.73, confirmed on the phone on 1 December, log of 19:22) |
| F19 | Home screen rotation on, with a screen recording running. Open a folder on the home screen and turn the phone to landscape with it open; open a folder in landscape and turn back to portrait. Five times each way, to both sides; then once more, closing the folder just as the phone turns | RL | At each turn the folder closes and the turned home screen shows at once with its icons, widgets, dock and page dots, never the wallpaper alone. If the wallpaper alone shows, start a debug report at once without touching the screen, and say whether the folder was open or already closing at the turn (reported 2026-12-01 on 0.70.73, DebuG27: 14 s of wallpaper alone after a turn with the Web folder open; fix in 0.70.74, not yet confirmed; a folder already closing when the phone turns is not covered by it) |

## G. Status bar and quick settings (System UI)

| Id | Test | Scenarios | Expected |
|---|---|---|---|
| G1 | Ndot status bar | SUI, RB, OFF | Clock in Ndot |
| G2 | Date in status bar | SUI | Date before the clock |
| G3 | Dual status bar, and in landscape, with each date option | P / L, SUI | Second row shows; month number, year and end positions as set |
| G4 | OLED saver: move the status bar (1 minute) | | The bar shifts slightly over time, never off screen |
| G5 | OLED saver: hide the status bar | | Hides after the time set, comes back on a pull-down |
| G6 | Full screen (Phone → Full screen since 0.70.67): each mode, pick two apps | OFF | Those apps go full screen as set; others do not |
| G7 | Green quick settings | SUI, OFF | Icons glow green; editing the tiles has no green blobs |
| G8 | Amber dashboard tiles | OFF | Tiles turn amber |
| G9 | Quick settings with Nothing Glass on, then off | SUI | The glass panel keeps working after a System UI restart |
| G10 | OLED saver: hide the status bar, with an app whose silent notification updates by itself (a standby clock, a weather or step counter) | SUI | The bar stays hidden while that notification updates; a new message still shows it (0.70.62: a standby clock's silent notification, updated every 10 s, brought the bar back for 5 s every 10 s on a Phone (2); fix in 0.70.63, not yet confirmed) |
| G11 | Full screen → Apps: pick an app that is not in the module's LSPosed scope, then save | | On LSPosed 2 and Vector, LSPosed shows its own notification asking to add the app; allowed, a message says full screen is ready in it (G14), and opened it goes full screen. With the old Xposed API nothing is asked: tick the app in LSPosed by hand, as before (new in 0.70.66) |
| G12 | Full screen → Camera area: pick a browser (Chromium- or Firefox-based) in Apps; mode *While the OLED saver hides the bar* with Hide the status bar set to Instantly, then mode Always; first leave it out of Camera area, then tick it there | P / L, OFF | Left out, saver's mode: in portrait the app keeps its place under the bar, the saver's fade hides the bar, its own colour shows around the camera and its address bar and buttons stay below it; in landscape it uses the bar's space. Left out, Always: the same in portrait, the bar's icons faded the whole time the app is open (a tap on the bar shows them); in landscape it uses the bar's space (reported on 0.70.69, log of 17:12: with Always an app built for Android 15 or newer was still drawn beside the camera; fix in 0.70.70, not yet confirmed). Ticked: the app draws beside the camera too. Taken off the list: the status bar comes back as before. The app never closes by itself (0.70.67: every app left out of Camera area closed as it opened, refused by Android's window manager) (reported 2026-11-29: apps put their buttons behind the camera; fix in 0.70.67, not yet confirmed) |
| G13 | Full screen → Apps: untick an app and save | | A message says it was taken out of the module's scope, and LSPosed shows it unticked. An app picked for the 120 fps unlock, and the apps the module needs anyway (Nothing Launcher, System UI, HeliBoard, Settings), stay ticked. If the app is open, its status bar is back when it comes to the front (reported 2026-11-29: the app had to be unticked in LSPosed by hand; fix in 0.70.67, not yet confirmed) |
| G14 | Full screen → Apps: open an app first, then come back and add it; allow LSPosed's notification | | The message says full screen is ready in the app; its card is still in Recents; opened from there it comes back where it was, in full screen, without a force stop. With the app on screen when allowing (split screen, or allowed from inside the app), the message says to close it in Recents and open it again (reported 2026-11-29: a force stop by hand was needed; fix in 0.70.67, not yet confirmed) |
| G15 | Full screen: with a full-screen app beside the module in split screen, change the mode, then its Camera area | | The app follows each change at once, without being reopened (new in 0.70.67) |
| G16 | Full screen mode *While the OLED saver hides the bar*: set Hide the status bar to Instantly, open a full-screen app and let the bar hide; then set Hide the status bar to Never and restart System UI | SUI | Back in the app, its status bar shows and stays shown (reported 2026-11-29: the bar stayed hidden until the app was closed; fix in 0.70.68, not yet confirmed) |
| G17 | Full screen: a game or app that draws beside the camera by itself (most games in landscape), left out of Camera area | P / L | It still draws where it chose: the module only hides the bar and never changes its own camera setting (Dr.Essence's rule, 2026-11-29) |
| G18 | Full screen, saver's mode, a browser left out of Camera area, its bar faded by the saver: turn the phone to landscape and back, without leaving the app | | Landscape: it uses the bar's space; back in portrait: it keeps its place under the bar again, nothing beside the camera (0.70.69) |
| G19 | Full screen Always, Hide the status bar Never, Diagnostic logging on: open an app left out of Camera area, in portrait; tap the bar; pull the shade down and back; lock and unlock; open another app and come back | SUI | In the app the bar's icons are faded and its own colour shows around the camera, nothing beside the camera; a tap shows the icons for 10 s; the shade, the lock screen and other apps show the bar as usual; back in the app the icons fade again. The log shows "status bar saver: kept faded while … is open" and "back to its own timing" (reported 2026-11-29 on 0.70.69, log of 17:12: the app drew beside the camera; fix in 0.70.70, not yet confirmed) |
| G20 | OLED saver, without restarting System UI: set Move the status bar, How far it moves and Hide the status bar (Never, then Instantly, then Never) in turn | | Each change shows on the bar within a second or two; with Diagnostic logging on the log shows "status bar saver settings applied: …" for each. With the old Xposed API a restart of System UI is still needed (new in 0.70.70, asked by Dr.Essence 2026-11-29) |
| G21 | Green quick settings on, then Amber dashboard tiles on: open the tile editor (the pencil), scroll the list of tiles to add to its end and back, slowly and fast, then hold and drag a tile into the panel | | The label "Tap or hold and drag to add, rearrange tiles" and the line under it stay clear: no tile is drawn over them or above the list; the list scrolls under the line as with both off (reported 2026-11-29: with green or amber tiles on, the list scrolled over the label; fix in 0.70.71, not yet confirmed) |
| G22 | Without restarting System UI: turn Green quick settings on, then Amber dashboard tiles on, then off, then Green quick settings off; after each change pull down quick settings, with some tiles on and some off | OFF | Each change shows at once: the tiles that are on turn green, amber, green, then Nothing's white again with Nothing's own icons and names (no name left green, no tile left green). With Diagnostic logging on the log shows "quick settings: tile colours applied at once (green / amber / off, … tiles)" for each. With the old Xposed API a restart of System UI is still needed (new in 0.70.71, asked by Dr.Essence 2026-11-29) |
| G23 | Dual status bar on, portrait: start a screen recording (or a stopwatch, a timer, a call) and look at the bar, then stop it; with the date at the start and at the end, Notifications at the end on and off | P / L, SUI | The pill sits beside the clock on the first row, centred on the clock's digits and a little smaller than Nothing's (on the CMF Phone 1 46 px instead of 57); the clock stays shown; the second row (date, notification icons) does not move when the pill comes or goes, and the pill never touches it; a tap on the pill does what Nothing's does. In landscape with the dual status bar's landscape option off, Nothing's own one-row pill (reported 2026-11-29: the pill reached the second row and the clock vanished; fix in 0.70.72, not yet confirmed) |
| G24 | Quick settings in landscape: pull the shade down, tap the edit button (pencil) in the footer; add a tile from the list, move one, remove one, close the editor. Then open it in landscape and turn the phone to portrait; open it in portrait and turn to landscape | | The pencil shows in landscape as in portrait, and Nothing's editor opens and works there (adding, moving, removing tiles). A turn of the phone closes the editor either way (Nothing's portrait editor already closed on a turn to landscape); in portrait everything is as before. The module's log has "quick settings editor in landscape: its sheet is … px" for each opening in landscape. Send a screen recording of the editor in landscape (new in 0.70.72, asked by Dr.Essence 2026-11-29) |

## H. System

| Id | Test | Scenarios | Expected |
|---|---|---|---|
| H1 | System font, each choice | RB, OFF | The font changes without reboot and stays after one |
| H2 | Full refresh rate in battery saver | SV | The screen keeps its full rate in saver |
| H3 | An app switches battery saver (e.g. EnforceDoze), then tap the saver tile | | The tile always works; never refused as "already on" |
| H4 | Memory in recents | | Free/total memory beside Screenshot; tapping opens it |
| H5 | Task manager in Running services | | CPU and temperatures show; nothing freezes |
| H6 | Running services shortcut | | The icon opens Running services |
| H7 | Open Recents (on LSPosed or Vector) | RB | Exactly one memory text beside Screenshot, never two (0.70.61 on Vector showed a second, squeezed one, "RA M"; fix in 0.70.62, not yet confirmed) |

## I. Sound

| Id | Test | Scenarios | Expected |
|---|---|---|---|
| I1 | Interface sounds | OFF | Chimes on drawer, folders and apps; silent when off or on silent mode |
| I2 | Background music, each style, volume slider | | Plays only while home or the drawer is in front, fades in and out, never pauses your own music, goes quiet during a call or other media |
| I3 | Living Worlds sounds, Palette Cycle sounds | | Play only while that wallpaper is visible |

## J. Keyboard and controller

| Id | Test | Scenarios | Expected |
|---|---|---|---|
| J1 | Game controller navigation on the home screen | | Moves over icons with a focus ring; A opens |
| J2 | Controller typing in HeliBoard | | Moves over keys and suggestions, types |
| J3 | HeliBoard across the whole width | P / L | Full width in landscape only |
| J4 | Gaming launcher with a controller | RB | With a controller connected, home (button, gesture, controller's PS/Xbox button) opens the chosen launcher; disconnecting returns Nothing Launcher |

## K. Performance (CMF Phone 1)

| Id | Test | Scenarios | Expected |
|---|---|---|---|
| K1 | Ndot overlay | P / L | Shows over apps, readable, can be closed |
| K2 | PerfMTK profile, each choice | | Applies; the phone stays stable |
| K3 | 120 fps unlock for games | | The game reports a higher rate; turning it off restores stock |

## L. Gaming Space (experimental demo)

Lowest priority: its look will be replaced. Tested only for crashes and data safety.

| Id | Test | Expected |
|---|---|---|
| L1 | Open Gaming Space, scroll, open a game | No crash, no freeze |
| L2 | Artwork, trailers, SteamGridDB key check | Loads or fails with a clear message, never a crash |

## M. Diagnostics

| Id | Test | Expected |
|---|---|---|
| M1 | Capture debug report, then stop | A report file is saved; inside it, logcat.txt is not empty (it was empty in a Phone (2) report on 0.70.61, cause not known yet) |
| M2 | Post test notifications, then clear | Each kind shows; clearing removes them |
| M3 | Diagnostic logging off | The detailed lines stop (orientation changes, lock screen layouts, fingerprint touches, portrait-only screens); the module's short status lines stay (what installed, the status bar saver showing the bar) |
| M4 | On Vector: reboot, then Diagnostics → Hook health | No feature listed as not installed that did install (0.70.61 listed 8 System UI features as not installed; fix in 0.70.62, not yet confirmed); the LSPosed log may show "reported ready again in this process" |
