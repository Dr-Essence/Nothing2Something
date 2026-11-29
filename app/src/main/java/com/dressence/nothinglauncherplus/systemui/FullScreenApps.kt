package com.dressence.nothinglauncherplus.systemui

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.ViewGroup
import android.view.Window
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import com.dressence.nothinglauncherplus.Config
import com.dressence.nothinglauncherplus.xposed.ConfigStore
import com.dressence.nothinglauncherplus.xposed.Hooks
import de.robv.android.xposed.XC_MethodHook
import de.robv.android.xposed.XposedHelpers
import java.util.WeakHashMap

/**
 * Full-screen apps: picked apps hide the status bar and use its space, either always or while
 * the OLED saver has faded the bar out ([StatusBarSaver]). A swipe from the top shows the bar
 * for a moment, as in a game. Each app either stays below the camera or may draw beside it
 * (Camera area, 0.70.67).
 *
 * How (and why this way): Android lets every app do exactly this itself, with
 * `WindowInsetsController.hide(statusBars())` and "show transient bars by swipe" (immersive
 * mode). The module does that on the app's behalf, inside the app (so the app has to be in the
 * module's LSPosed scope, like the 120 fps games). It was checked first whether the window
 * manager could hide the bar for an app from outside (`InsetsPolicy`, phone's services.jar):
 * the window that controls the bar also has to slide its surface away and report it, and only
 * the app's own side does that; faking it inside system_server would mean running Android's
 * insets machinery there by hand, so it was not done.
 *
 * The camera: in portrait the status bar is almost exactly the camera's strip (113 px against
 * 106 px on the CMF Phone 1). Read in the phone's framework.jar (Nothing OS 4.1):
 * - `WindowLayout.computeFrames` keeps a window with the default cutout mode out of that strip
 *   once the bar is gone, and lets SHORT_EDGES and ALWAYS windows into it.
 * - `ViewRootImpl.adjustLayoutInDisplayCutoutMode` makes every window of an app built for
 *   Android 15 or newer (edge to edge, PhoneWindow's PRIVATE_FLAG_EDGE_TO_EDGE_ENFORCED) ALWAYS,
 *   whatever mode it asks for, as long as the window covers the screen and fits no insets
 *   itself (`getFitInsetsTypes() == 0`, `getFitInsetsSides() == 0`).
 * - `computeFrames` first takes away from a window what its fit-insets types cover, the
 *   camera's strip too with `WindowInsets.Type.displayCutout()`.
 *
 * So, while the bar is hidden:
 * - **Beside the camera** (the app is in Camera area): a window left at the default mode asks
 *   for SHORT_EDGES, Android's mode for drawing beside a camera on the short edges; an app
 *   that chose a mode itself, or an app built for Android 15+, already draws there.
 * - **Below it** (every other app, the default since 0.70.67): the window fits the camera's
 *   strip (`fitInsetsTypes` = displayCutout), so Android lays it out below the camera and the
 *   strip stays black, as for an older app at the default mode. Only a window that covers the
 *   screen and fits nothing itself is changed: that is the window Android would otherwise
 *   make ALWAYS. Mistake recorded (0.58.0 to 0.70.66): every app was let beside the camera,
 *   and apps that never expected the bar to go put their buttons behind it (Dr.Essence's
 *   report, 29 November). A cutout mode alone cannot keep an app built for Android 15 or
 *   newer below it: Android turns its mode into ALWAYS.
 * Both are put back as they were when the bar comes back.
 *
 * The OLED saver lives in System UI. It sends [ACTION_STATE] when it fades the bar out or
 * brings it back; apps accept it only from a sender holding the status bar permission (System
 * UI), and ask for the current state with [ACTION_QUERY] when they start.
 *
 * A change of the settings reaches an open app at once (0.70.67): the framework sends each save
 * to the app ([ConfigStore.addPushListener], modern API) and the app's windows are set again,
 * not only when it next comes to the front. An app just added to the scope has none of this
 * until it starts again (system/ScopeRestart).
 *
 * The state goes to each picked app by name, only in the "while the saver hides it" mode, and
 * only when it changes. Mistake recorded (up to 0.65.2): it went to every app listening, on
 * every fade and every tap, even with no app picked, and Android logged "Sending
 * non-protected broadcast ... STATUS_BAR_FADED from system" each time (System UI is a system
 * process). Android's own check (`BroadcastController.checkBroadcastFromSystem`, phone's
 * services.jar) stays quiet for a broadcast sent to one package whose receivers all require a
 * permission, which the apps' receiver does ([SENDER_PERMISSION]).
 */
internal object FullScreenApps {

    const val ACTION_STATE = "com.dressence.nothinglauncherplus.STATUS_BAR_FADED"
    const val ACTION_QUERY = "com.dressence.nothinglauncherplus.STATUS_BAR_QUERY"
    const val EXTRA_FADED = "faded"
    /** In a query: the asking app, so the answer goes to it alone. */
    const val EXTRA_PACKAGE = "package"
    /** Held by System UI: only it can tell apps the bar faded out. */
    const val SENDER_PERMISSION = "android.permission.STATUS_BAR_SERVICE"

    /** What a window was before the module hid its bar, to put back. */
    private class Saved(val cutoutMode: Int, val behavior: Int, val fitTypes: Int,
                        val fitSides: Int)

    private lateinit var store: ConfigStore
    private lateinit var pkg: String
    /** Activities on screen now (resumed); main thread only. */
    private val resumed = WeakHashMap<Activity, Boolean>()
    /** Windows whose bar the module hid; main thread only. */
    private val hidden = WeakHashMap<Window, Saved>()
    /** The OLED saver's state, from System UI. */
    @Volatile private var faded = false
    private var listening = false
    private val main = Handler(Looper.getMainLooper())
    /** A push from the framework is waiting on the main thread (one for a burst of them). */
    @Volatile private var pushPending = false

    /**
     * In an app's process (every app in the module's scope): the list is checked each time an
     * activity comes to the front, so an app picked later only needs to be opened again.
     */
    fun install(packageName: String, configStore: ConfigStore) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        store = configStore
        pkg = packageName
        XposedHelpers.findAndHookMethod(Activity::class.java, "onResume", object : XC_MethodHook() {
            override fun afterHookedMethod(param: MethodHookParam) = guarded {
                val activity = param.thisObject as Activity
                resumed[activity] = true
                store.reloadIfChanged() // the mode and list are read again when an app returns
                if (store.get().fullScreenApps.contains(pkg)) listen(activity.applicationContext)
                apply(activity)
            }
        })
        XposedHelpers.findAndHookMethod(Activity::class.java, "onPause", object : XC_MethodHook() {
            override fun afterHookedMethod(param: MethodHookParam) = guarded {
                resumed.remove(param.thisObject)
            }
        })
        // An app that shows its bar again by itself (on focus, after a dialog) is hidden again.
        XposedHelpers.findAndHookMethod(Activity::class.java, "onWindowFocusChanged",
            Boolean::class.javaPrimitiveType, object : XC_MethodHook() {
                override fun afterHookedMethod(param: MethodHookParam) = guarded {
                    if (param.args[0] == true) apply(param.thisObject as Activity)
                }
            })
        // A change made in the settings reaches the app now, also while it is on screen (split
        // screen, a pop-up window), not only when it next comes to the front.
        configStore.addPushListener {
            if (pushPending) return@addPushListener
            pushPending = true
            main.post {
                pushPending = false
                guarded {
                    store.reloadIfChanged()
                    val shown = resumed.keys.toList()
                    if (store.get().fullScreenApps.contains(pkg)) {
                        shown.firstOrNull()?.let { listen(it.applicationContext) }
                    }
                    shown.forEach { apply(it) }
                }
            }
        }
        if (configStore.get().fullScreenApps.contains(packageName)) {
            Hooks.log("full-screen apps: $packageName")
        }
    }

    /** Listens to the OLED saver (once per process) and asks System UI where it is now. */
    private fun listen(context: Context) {
        if (listening) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context, intent: Intent) = guarded {
                val now = intent.getBooleanExtra(EXTRA_FADED, false)
                if (now == faded) return@guarded
                faded = now
                resumed.keys.toList().forEach { apply(it) }
            }
        }
        context.registerReceiver(receiver, IntentFilter(ACTION_STATE), SENDER_PERMISSION, null,
            Context.RECEIVER_EXPORTED)
        listening = true // only once registered: a failure is tried again on the next resume
        context.sendBroadcast(Intent(ACTION_QUERY).setPackage(Config.SYSTEMUI_PKG)
            .putExtra(EXTRA_PACKAGE, context.packageName))
    }

    /** Hides or shows this activity's status bar as the setting and the saver say now. */
    private fun apply(activity: Activity) {
        val config = store.get()
        val want = config.fullScreenApps.contains(pkg) && when (config.fullScreenMode) {
            Config.FULL_SCREEN_ALWAYS -> true
            Config.FULL_SCREEN_SAVER -> faded
            else -> false
        }
        val window = activity.window ?: return
        val saved = hidden[window]
        if (!want && saved == null) return // not picked, or already as the app left it
        val controller = window.insetsController ?: return
        if (want) {
            val kept = saved ?: window.attributes.let {
                Saved(it.layoutInDisplayCutoutMode, controller.systemBarsBehavior,
                    it.fitInsetsTypes, it.fitInsetsSides).also { s -> hidden[window] = s }
            }
            if (config.fullScreenCameraApps.contains(pkg)) besideCamera(window, kept)
            else belowCamera(window, kept)
            controller.systemBarsBehavior =
                WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(WindowInsets.Type.statusBars())
        } else if (saved != null) {
            hidden.remove(window)
            layOut(window, saved.cutoutMode, saved.fitTypes, saved.fitSides)
            controller.systemBarsBehavior = saved.behavior
            controller.show(WindowInsets.Type.statusBars())
        }
    }

    /** Camera area: a window left at the default mode draws beside the camera too. */
    private fun besideCamera(window: Window, saved: Saved) {
        val mode = if (saved.cutoutMode ==
            WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_DEFAULT) {
            WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        } else saved.cutoutMode
        layOut(window, mode, saved.fitTypes, saved.fitSides)
    }

    /**
     * Not in Camera area: the window stays below the camera. A window that covers the screen
     * and fits no insets itself (the one Android would make ALWAYS) fits the camera's strip;
     * any other window keeps what it had, and Android already keeps it below the camera.
     */
    private fun belowCamera(window: Window, saved: Saved) {
        val attrs = window.attributes
        val whole = attrs.width == ViewGroup.LayoutParams.MATCH_PARENT &&
            attrs.height == ViewGroup.LayoutParams.MATCH_PARENT
        if (whole && saved.fitTypes == 0 && saved.fitSides == 0) {
            layOut(window, saved.cutoutMode, WindowInsets.Type.displayCutout(),
                WindowInsets.Side.all())
        } else {
            layOut(window, saved.cutoutMode, saved.fitTypes, saved.fitSides)
        }
    }

    /** Sets what differs, and lays the window out again only if something did. */
    private fun layOut(window: Window, cutoutMode: Int, fitTypes: Int, fitSides: Int) {
        val attrs = window.attributes
        var changed = false
        if (attrs.layoutInDisplayCutoutMode != cutoutMode) {
            attrs.layoutInDisplayCutoutMode = cutoutMode
            changed = true
        }
        if (attrs.fitInsetsTypes != fitTypes) {
            attrs.fitInsetsTypes = fitTypes
            changed = true
        }
        if (attrs.fitInsetsSides != fitSides) {
            attrs.fitInsetsSides = fitSides
            changed = true
        }
        if (changed) window.attributes = attrs
    }

    private inline fun guarded(block: () -> Unit) {
        try {
            block()
        } catch (t: Throwable) {
            Hooks.log("full-screen apps: $t")
        }
    }

    // ---------------------------------------------------------------------------------------
    // System UI side, called by the OLED saver
    // ---------------------------------------------------------------------------------------

    @Volatile private var sysuiFaded = false
    private var answering = false
    private var sysuiStore: ConfigStore? = null

    /**
     * The apps to tell, read again if the settings changed (a file check, only on a fade): the
     * picked ones, and none unless they follow the saver.
     */
    private fun listeners(): Set<String> {
        val store = sysuiStore ?: return emptySet()
        store.reloadIfChanged()
        val config = store.get()
        return if (config.fullScreenMode == Config.FULL_SCREEN_SAVER) config.fullScreenApps
        else emptySet()
    }

    /** In System UI: tells the picked apps the bar faded out (true) or came back (false). */
    fun barFaded(context: Context, now: Boolean) = guarded {
        if (now == sysuiFaded) return@guarded
        sysuiFaded = now
        for (app in listeners()) send(context, app)
    }

    /** In System UI: answers a picked app that starts and asks where the saver is. */
    fun answerQueries(context: Context, store: ConfigStore) {
        if (answering) return
        answering = true
        sysuiStore = store
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context, intent: Intent) = guarded {
                val app = intent.getStringExtra(EXTRA_PACKAGE) ?: return@guarded
                if (app in listeners()) send(c, app)
            }
        }
        context.registerReceiver(receiver, IntentFilter(ACTION_QUERY), Context.RECEIVER_EXPORTED)
        // A new System UI starts with the bar shown: the picked apps hear it once. An app the
        // previous System UI had told "faded" (a restart from the module, a crash) went on
        // hiding its bar until the next full fade (0.70.16 audit).
        for (app in listeners()) send(context, app)
    }

    private fun send(context: Context, app: String) {
        context.sendBroadcast(Intent(ACTION_STATE).setPackage(app)
            .putExtra(EXTRA_FADED, sysuiFaded).addFlags(Intent.FLAG_RECEIVER_REGISTERED_ONLY))
    }
}
