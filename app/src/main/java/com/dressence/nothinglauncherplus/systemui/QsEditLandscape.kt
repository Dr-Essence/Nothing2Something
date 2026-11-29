package com.dressence.nothinglauncherplus.systemui

import android.content.Context
import android.content.res.Configuration
import android.view.View
import com.dressence.nothinglauncherplus.xposed.Hooks
import de.robv.android.xposed.XC_MethodHook
import de.robv.android.xposed.XposedHelpers
import java.util.WeakHashMap

/**
 * Quick settings can be edited in landscape too: a gap in Nothing's own System UI, filled at
 * Dr.Essence's request (2026-11-29: "quick settings should be editable also in landscape").
 *
 * Nothing keeps its tile editor to portrait in two places, read in the phone's System UI with
 * tools/firmware-inspect.sh (runs 14 and 16); nothing else on the way checks the orientation
 * (the edit button's click, QSPanelController.showEdit and NTQSCustomizerController.show do
 * not, and the editor's Launcher3 workspace handles both orientations):
 * 1. QSFooterViewController.shouldHideEditButton hides the edit button when the screen is not
 *    portrait, in retail mode, and while editing. Only the orientation is taken out of it here:
 *    retail mode and editing still hide the button.
 * 2. NTQSCustomizerController.hideIfNeeded runs on every configuration change and closes the
 *    editor when the screen is not portrait. Its rule becomes "close the editor when the screen
 *    has turned since it opened". In portrait that is what it did already (a turn to landscape
 *    closed it, other changes left it open); an editor opened in landscape now stays open
 *    through other changes (dark mode coming on, a font) and closes when the screen turns either
 *    way, so it never carries its layout across a turn, which Nothing's editor was never made
 *    for.
 *
 * The editor itself is Nothing's own, unchanged: its sheet of tiles to add takes the room under
 * the quick settings footer (QSTilesBottomSheetController.adjustBottomSheetHeight). Each time it
 * opens in landscape, the room it got is logged, so the first test shows whether that is enough.
 */
internal object QsEditLandscape {

    private const val FOOTER = "com.android.systemui.qs.QSFooterViewController"
    private const val EDITOR = "com.nothing.systemui.qs.customize.NTQSCustomizerController"
    private const val SHEET = "com.nothing.systemui.qs.customize.QSTilesBottomSheetController"

    /** The orientation each editor opened in (Configuration.ORIENTATION_*). */
    private val openedIn = WeakHashMap<Any, Int>()

    @JvmStatic
    fun install(cl: ClassLoader) {
        // 1. The edit button: hidden in landscape only for Nothing's other reasons.
        XposedHelpers.findAndHookMethod(FOOTER, cl, "shouldHideEditButton", object : XC_MethodHook() {
            override fun afterHookedMethod(param: MethodHookParam) {
                if (param.result != true) return
                guarded("edit button") {
                    val footer = param.thisObject
                    val context = XposedHelpers.callMethod(footer, "getContext") as Context
                    if (!isLandscape(context)) return@guarded // portrait: Nothing's answer
                    val retail = XposedHelpers.callMethod(
                        XposedHelpers.getObjectField(footer, "mRetailModeInteractor"),
                        "isInRetailMode") == true
                    val editing = XposedHelpers.callMethod(
                        XposedHelpers.getObjectField(footer, "mQsPanelController"),
                        "isCustomizing") == true
                    if (!retail && !editing) param.result = false
                }
            }
        })

        // 2. The editor: closed when the screen turns, not for being in landscape.
        val editor = XposedHelpers.findClass(EDITOR, cl)
        XposedHelpers.findAndHookMethod(editor, "show", object : XC_MethodHook() {
            override fun afterHookedMethod(param: MethodHookParam) {
                guarded("editor opened") {
                    openedIn[param.thisObject] = orientation(context(param.thisObject))
                }
            }
        })
        XposedHelpers.findAndHookMethod(editor, "hideIfNeeded", object : XC_MethodHook() {
            override fun beforeHookedMethod(param: MethodHookParam) {
                val opened = openedIn[param.thisObject] ?: return // not seen open: Nothing's rule
                guarded("editor turned") {
                    val editorNow = param.thisObject
                    val turned = orientation(context(editorNow)) != opened
                    val editing = XposedHelpers.callMethod(editorNow, "isCustomizing") == true
                    // Read first: if reading fails, Nothing's own rule still runs.
                    param.result = null
                    if (turned && editing) XposedHelpers.callMethod(editorNow, "hide")
                }
            }
        })

        // The room the sheet of tiles to add gets in landscape, for the first test's log.
        val sheet = XposedHelpers.findClassIfExists(SHEET, cl)
        if (sheet != null) {
            XposedHelpers.findAndHookMethod(sheet, "adjustBottomSheetHeight", object : XC_MethodHook() {
                override fun afterHookedMethod(param: MethodHookParam) {
                    guarded("editor sheet") {
                        val view = XposedHelpers.getObjectField(param.thisObject, "view") as View
                        if (!isLandscape(view.context)) return@guarded
                        val parent = view.parent as? View
                        Hooks.log("quick settings editor in landscape: its sheet is " +
                            view.layoutParams.height + " px of " + (parent?.height ?: -1) +
                            " px (" + view.resources.displayMetrics.heightPixels + " px screen)")
                    }
                }
            })
        }
        Hooks.log("quick settings editing in landscape ready")
    }

    private fun context(editor: Any): Context =
        XposedHelpers.getObjectField(editor, "context") as Context

    private fun orientation(context: Context): Int = context.resources.configuration.orientation

    private fun isLandscape(context: Context): Boolean =
        orientation(context) == Configuration.ORIENTATION_LANDSCAPE

    /** What [block] throws is logged, never handed to System UI. */
    private inline fun guarded(what: String, block: () -> Unit) {
        try {
            block()
        } catch (t: Throwable) {
            Hooks.log("quick settings editing in landscape ($what): $t")
        }
    }
}
