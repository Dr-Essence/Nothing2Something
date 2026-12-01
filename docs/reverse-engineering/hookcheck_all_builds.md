# Hook check on every Nothing OS build (2026-11-14)

**Run 5 (2026-12-01, 0.70.74, run 46746038074; run 6, 46759193004, for 8 of its builds):** 237
builds, 1269 references each. GitHub's server failed to send 8 builds in run 5 (HTTP 500), and
run 6 checked those 8 alone. Per Nothing OS version: 4.1, 50 builds, 0 breaks; 5.0, 13 builds,
54; 4.0: 0 from February 2026 on, 24 to 26 before; 3.5, 40; 3.0 to 3.2, 46; 2.5 and 2.6, 109 to
111 (all unchanged); 2.0, 147; 1.5, 158. 0.70.74's new references (launcher/TurnFolderClose.kt:
`AbstractFloatingView`, its `closeOpenViews`, and `Launcher.onHandleConfigurationChanged`) break
on no build from 2.5 on. `Launcher.onHandleConfigurationChanged`, which launcher/Launcher.java
already hooks (the lifecycle after a turn), is missing on 1.5 and 2.0 (18 builds) as before:
that is the one more break there. 0.70.73 removed two names from systemui/LockScreenTurn.java
(`keyguardUpdateMonitor`, `isGoingToSleep`), which broke on no build. The two runs' summary file
could not be downloaded in the development session (its storage host is not reachable there):
these results are each build's count from the job logs, compared with run 4's list of names.
Every build's count matches: 2 more references checked, and its breaks unchanged except one more
on each 1.5 and 2.0 build.

**Run 4 (2026-11-30, 0.70.72, run 46326083237):** 237 builds, 1267 references each. Per Nothing
OS version: 4.1, 50 builds, 0 breaks; 5.0, 13 builds, 54; 4.0: 0 from February 2026 on, 24 to 26
before (unchanged); 3.5, 40; 3.0 to 3.2, 46 (both unchanged); 2.5 and 2.6, 109 to 111; 2.0, 146;
1.5, 157. 0.70.72's new references: the pill beside the clock (systemui/DualStatusBarPill.kt:
`LinearLayout.onMeasure` and the pill's ids) breaks on no build; quick settings editing in
landscape (systemui/QsEditLandscape.kt) is complete on every 3.x, 4.0 and 4.1 build.
`QSFooterViewController`, its `mQsPanelController` and `NTQSCustomizerController`'s and
`QSTilesBottomSheetController`'s classes are missing on 5.0 (13 builds), where quick settings is
left out by design; the two classes also on 2.5 and 2.6 (23 builds); `shouldHideEditButton`,
`hideIfNeeded` and `adjustBottomSheetHeight` on 5.0 and 1.5 to 2.6 (81); `mRetailModeInteractor`
on 5.0, 1.5 and 2.0 (31).

**Run 3 (2026-11-29, 0.70.71, run 46302600318):** 237 builds (all could be downloaded), 1252
references each. Per Nothing OS version: 4.1, 50 builds, 0 breaks; 5.0, 13 builds, 48; 4.0, 31
builds: 0 from February 2026 on, 24 to 26 before (unchanged); 3.5, 40; 3.0 to 3.2, 46; 2.5 and
2.6, 104 to 107; 2.0, 142; 1.5, 153. 0.70.71's new references are the tile colours applied at once
(systemui/QuickSettings.java): `QSTileViewImpl` itself, `setAllColors` and
`getChevronColorForState` are missing on 5.0 only (13 builds), where quick settings is left out
by design; `lastDisabledByPolicy` also on 1.5 and 2.0 (31 builds); `getOverlayColorForState` and
`isNTStyle` on 5.0 and 1.5 to 2.6 (81 builds); `setIconContainerColor` and
`getIconContainerBackgroundColorFromState` on every build but 4.0 and 4.1 (156). Each tile's
refresh is guarded: where a name is missing that tile keeps its colours until its state changes,
as before 0.70.71.

**Run 2 (2026-11-29, 0.70.70, run 46290234723):** 236 builds (one, Metroid_V3.5-250923-1421,
could not be downloaded), 1238 references each, 191 distinct breaks in 31 files. Per Nothing OS
version: 4.1, 50 builds, 0 breaks; 5.0, 13 builds, 39 (run 1: 41-42; the dot icon pack's class
is found under its 5.0 name since 0.70.61, the rest as listed below); 4.0, 31 builds: 0 on the
builds from February 2026 on (Nothing Launcher 4.0.10), 24 to 26 on those from September 2025
to January 2026 (launcher 4.0.2 to 4.0.9); 3.5, 38; 3.0 to 3.2, 44; 2.5 and 2.6, 100 to 103;
2.0, 137; 1.5, 148. 0.70.70's new references (System UI's
CommandQueue.onSystemBarAttributesChanged, the window manager's
OrientationSensorJudge.onSensorChanged) break on no build.

The early 4.0 builds lack, in the launcher: `com.nothing.cardhost.CardWidgetHostView` and its
`onParseFinished`, `com.nothing.launcher.card.NavigableCardWidgetHostView` and
`BaseLauncherCardHostView` (FocusRing, FrostedSurfaces, LandscapeGrid);
`com.nothing.launcher.popup.NTArrowPopup` with `closeComplete`, `showForView` and
`populateAndShowForView`, and `addDeepShortcutEntries` / `addSystemShortcutEntries`
(Gamepad, PopupLandscape); DrawerBackground's `updateCustomColor` and `foregroundPaint`;
FolderSheetLandscape's `appsList`, `matchedDeviceProfile` and `titleContainer`;
`NTLauncher.handleConfigurationChanged` (Landscape); WidgetPickerLandscape's
`isInPickerDetails`, `animationPageIndicatorByState` and `resetPageIndicator`. In System UI:
`com.android.systemui.flags.FeatureFlagsClassicDebug` (LandscapeBouncer). The tables below are
run 1's.

`.github/workflows/hookcheck-all.yml`, run 43595792525, module at commit 00452b0 (0.70.54's
hooks). Every build in github.com/spike0en/nothing_archive (232 builds of 13 phones) was
unpacked in GitHub Actions, the apps the module hooks and Android's framework indexed, and
every class, method, field and resource the module names (1237 references that resolve on the
CMF Phone 1's Nothing OS 4.1, Tetris_B4.1-260928-1140) looked up in its own app
(`tools/hookcheck.py report`). A break: the baseline has it and that build does not. No build
failed to unpack.

Not covered: names built at run time, methods found by their shape (xposed/Symbols.kt,
LauncherSymbols.kt: DexKit), and behaviour that changed under the same names.

## By phone and Nothing OS version (newest build of each)

| Phone (codename) | 2.x | 3.x | 4.0 | 4.1 | 5.0 |
|---|---|---|---|---|---|
| Phone (1) (Spacewar) | 102-150 | 44 | - | - | - |
| Phone (2) (Pong) | 102-137 | 44 | 1 | **0** | - |
| Phone (2a) (Pacman) | 100 | 44 | 1 | **0** | 41 |
| Phone (2a) Plus (PacmanPro) | 100 | 44 | 1 | **0** | 41 |
| Phone (3a) / (3a) Pro (Asteroids) | - | 44 | 1 | **0** | 42 |
| CMF Phone 1 (Tetris) | 100 | 44 | 1 | **0** (baseline) | - |
| CMF Phone 2 Pro (Galaga) | - | 44 | 1 | **0** | - |
| Phone (3) (Metroid) | - | 38 | 1 | **0** | 41 |
| Galaxian | - | 38 | 1 | **0** | - |
| Frogger, FroggerPro, SuperContra | - | - | - | **0** (older builds 1) | 42 |

(Models by codename as widely known; Galaxian, Frogger, FroggerPro and SuperContra are
newer phones whose model names are not confirmed here. A dash: no such build in the archive.)

## The breaks

- **Nothing OS 4.0 (newest builds) and the older 4.1 builds of Frogger, FroggerPro and
  SuperContra:** one, `launcher/WidgetPickerLandscape.java` names the launcher's obfuscated
  profile class `za.a0`, which those launcher builds (4.0.10, early 4.0.2x) name otherwise.
  It is installed inside `Hooks.install`, so only the landscape widget picker is left out
  there, with its reason in Hook health. Fixed in 0.70.60: in the 4.0 launcher (4.0.10, read
  from Tetris_B4.0-260225-1904 by tools/firmware-inspect.sh) the class is `ya.a0`, with every
  field and method under the same name and type; the module takes the first of `za.a0`,
  `ya.a0` whose fields pass its shape check.
- **Nothing OS 5.0 (41-42):** the launcher 5.0.6's renames: the widget picker
  (NtWidgetsFullSheet, WidgetsFullSheet), the landscape profile fields (hotseat and folder
  sizes, updateIconSize, updateHotseatSizes), the landscape grid's `mMaxHSpan` and
  `updateItemInfoProps`, the loader's `awaitLocked`, folder menu `addAndBindAddedWorkspace
  Items`, dot and live icons' `mBitmapInfo`/`setNonPendingIcon`, the dot icon pack class
  `k7.b`, `BaseDepthController` (the drawer's live blur; the glass is left to Nothing on
  5.0 anyway), and in System UI `QSTileViewImpl` (green tiles) and the tile editor's
  `ivApp`. Each is installed apart, so each feature is left out on its own; a Nothing OS 5
  port needs these found again (docs/reverse-engineering/nos5_port.md).
- **Nothing OS 3.x and older (Android 15 and before):** 38 to 150, as expected: the module is
  made for Nothing OS 4 (Android 16).
