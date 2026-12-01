package com.dressence.nothinglauncherplus.launcher

import com.dressence.nothinglauncherplus.Config
import com.dressence.nothinglauncherplus.xposed.Hooks
import de.robv.android.xposed.XC_MethodHook
import de.robv.android.xposed.XposedBridge
import de.robv.android.xposed.XposedHelpers

/**
 * A folder open while the home screen turns closes at once, without its animation (0.70.74,
 * DebuG27).
 *
 * The bug: with a folder open, a turn left the home screen showing the wallpaper alone (no
 * icons, widgets, dock or page dots) until the next state change, 14 seconds in DebuG27
 * (1 December). Read in the phone's launcher (tools/firmware-inspect.sh, rounds 21 to 23):
 *
 * 1. Nothing Launcher handles a turn itself (Launcher.onHandleConfigurationChanged). It saves
 *    its state there (Launcher.onSaveInstanceState), and the save closes whatever floats over
 *    the home screen, the open folder included, with its animation while the launcher is on
 *    screen.
 * 2. Nothing's folder animation also carries the launcher from its Folder state (pages, dock
 *    and page dots hidden) back to Normal, and Normal's look is applied only when that
 *    animation ends (Folder.animateClosed, StateManager.createAnimationToNewWorkspace). From
 *    its start, the launcher counts itself in Normal.
 * 3. The turn then binds the pages again. The bind's first step closes floating views at once
 *    while the launcher is not settled in Normal (ModelCallbacks.startBinding), folders still
 *    closing included, which cancels that animation half way (Folder.cancelAnimController).
 *    The folder's instant close asks for Normal, but the launcher already counts itself in
 *    Normal, so nothing applies Normal's look (StateManager.goToState returns at once).
 *
 * The fix switches off the one piece not needed there: during the turn the save closes without
 * animation, as Nothing closes when the launcher is not on screen. Nothing's instant close then
 * moves the launcher from Folder to Normal itself (Folder.handleClose(false), then
 * StateManager.goToState(NORMAL, false): look applied at once), and the bind finds nothing left
 * to close. The animation would not have been seen: drawing is held for the turn
 * (LandscapeGrid's rotation hold).
 *
 * Not covered: a folder already closing when the turn comes (closed less than about half a
 * second before the launcher turns). Nothing's instant close cancels that animation the same
 * way, with or without this change; test F19 checks it.
 */
internal object TurnFolderClose {

    private const val FLOATING_VIEW = "com.android.launcher3.AbstractFloatingView"

    /**
     * How many turns Nothing is handling right now: 1 during a turn, 0 otherwise (a count
     * rather than true or false, so a turn handled inside another could not end the first
     * one early). Read and written on the main thread only.
     */
    private var turns = 0

    @JvmStatic
    fun install(cl: ClassLoader) {
        // What changes: every close of floating views goes through closeOpenViews
        // (closeAllOpenViews and closeAllOpenViewsExcept call it), with whether to animate as
        // its second argument (activity, animate, types). Hooked by name, and the argument
        // checked by its type, so the hook does not depend on the type of the argument after
        // it (a long on Nothing OS 4.1, read in the phone's launcher). Installed first: on a
        // launcher without it, nothing is installed at all.
        val closes = XposedBridge.hookAllMethods(XposedHelpers.findClass(FLOATING_VIEW, cl),
            "closeOpenViews", object : XC_MethodHook() {
                override fun beforeHookedMethod(param: MethodHookParam) {
                    if (turns > 0 && param.args.size > 1 && param.args[1] is Boolean) {
                        param.args[1] = false
                    }
                }
            })
        if (closes.isEmpty()) {
            Hooks.skipped("folder closed at a turn", "AbstractFloatingView.closeOpenViews not found")
            return
        }
        // When: from the start to the end of Nothing's own handling of a turn.
        XposedHelpers.findAndHookMethod(Config.CLS_LAUNCHER, cl, "onHandleConfigurationChanged",
            object : XC_MethodHook() {
                override fun beforeHookedMethod(param: MethodHookParam) {
                    turns++
                }

                // Runs even when the method throws, so the count always comes back to 0.
                override fun afterHookedMethod(param: MethodHookParam) {
                    turns--
                }
            })
    }
}
