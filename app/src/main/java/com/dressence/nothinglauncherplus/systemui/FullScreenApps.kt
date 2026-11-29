package com.dressence.nothinglauncherplus.systemui

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.os.Build
import android.os.Handler
import android.os.Looper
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
 * for a moment, as in a game. Apps ticked in Camera area may draw beside the camera too
 * (0.70.67).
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
 * 106 px on the CMF Phone 1). Read in the phone's Nothing OS 4.1:
 * - `WindowLayout.computeFrames` (framework.jar) keeps a window with the default cutout mode
 *   out of that strip once the bar is gone, and lets SHORT_EDGES and ALWAYS windows into it.
 * - `ViewRootImpl.adjustLayoutInDisplayCutoutMode` (framework.jar) makes every window of an
 *   app built for Android 15 or newer (edge to edge) ALWAYS, whatever mode it asks for.
 * - `DisplayPolicy.adjustWindowParamsLw` (services.jar) refuses an opaque activity's main
 *   window that tries to fit insets: the app closes with "Main window ... that isn't
 *   translucent trying to fit insets".
 *
 * So, while the bar is hidden:
 * - **Beside the camera** (the app is in Camera area): a window left at the default mode asks
 *   for SHORT_EDGES, Android's mode for drawing beside a camera on the short edges; an app
 *   that chose a mode itself, or an app built for Android 15+, already draws there.
 * - **Not in Camera area**: the window keeps its own mode. An app that leaves the camera to
 *   Android does not take the bar's space while the camera is in the bar's edge (portrait):
 *   System UI fades the bar's icons and the app keeps its place, its own colour around the
 *   camera ([keepsPlace]; in the saver's mode on the saver's timing, 0.70.69; with Always the
 *   whole time the app is open, 0.70.70). In landscape it takes the space (no camera at the top).
 * - **An app's own choice** (SHORT_EDGES or ALWAYS, a game): never changed.
 * Both are put back as they were when the bar comes back.
 *
 * Mistakes recorded:
 * - 0.58.0 to 0.70.66: every app was let beside the camera, and apps that never expected the
 *   bar to go put their buttons behind it (Dr.Essence's report, 29 November).
 * - 0.70.67: to keep apps built for Android 15+ below the camera, their window was made to fit
 *   the camera's strip (`fitInsetsTypes` = displayCutout). Only the app's side of Android was
 *   read (framework.jar); the window manager's own check (services.jar, above) refuses it, and
 *   every full-screen app left out of Camera area closed as it opened (Helium and IronFox,
 *   Dr.Essence's log of 14:52). Taken out in 0.70.68.
 * - 0.70.69 kept such an app below the camera only in the saver's mode: with Always (and the
 *   saver's hiding set to Never) Helium still hid its bar and Android drew it beside the camera
 *   (Dr.Essence's log of 17:12). Since 0.70.70 both modes keep its place.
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
    private class Saved(val cutoutMode: Int, val behavior: Int)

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
        // A turn the app handles itself (a browser is not recreated): portrait and landscape
        // differ (keepsPlace), so it is checked again once the turned screen is laid out.
        XposedHelpers.findAndHookMethod(Activity::class.java, "onConfigurationChanged",
            Configuration::class.java, object : XC_MethodHook() {
                override fun afterHookedMethod(param: MethodHookParam) = guarded {
                    val activity = param.thisObject as Activity
                    if (resumed.containsKey(activity)) {
                        activity.window?.decorView?.post { guarded { apply(activity) } }
                    }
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
            // Only while the saver may hide the bar at all (0.70.68). With its hiding set to
            // Never, System UI never tells the apps the bar is back (StatusBarSaver.attach
            // answers them only while it hides), so an app a previous System UI had told
            // "hidden" kept its bar hidden until it was closed (Dr.Essence's log of 14:57).
            Config.FULL_SCREEN_SAVER -> faded && config.statusBarHideMinutes >= 0
            else -> false
        }
        val window = activity.window ?: return
        val saved = hidden[window]
        if (!want && saved == null) return // not picked, or already as the app left it
        val controller = window.insetsController ?: return
        // The cutout mode the app asked for itself: kept while its bar is hidden, read now
        // otherwise. DEFAULT means it leaves the camera to Android; any other is its own choice
        // (a game, a video player), which the module never changes.
        val own = saved?.cutoutMode ?: window.attributes.layoutInDisplayCutoutMode
        val leftAtDefault = own == WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_DEFAULT
        val camera = config.fullScreenCameraApps.contains(pkg)
        val hide = want && !keepsPlace(activity, camera, leftAtDefault)
        if (hide) {
            val kept = saved ?: Saved(own, controller.systemBarsBehavior)
                .also { hidden[window] = it }
            // In Camera area, a window left at the default mode draws beside the camera too;
            // any other window keeps its own mode (see the class comment).
            setCutoutMode(window, if (camera && leftAtDefault) {
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            } else kept.cutoutMode)
            controller.systemBarsBehavior =
                WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(WindowInsets.Type.statusBars())
        } else if (saved != null) {
            hidden.remove(window)
            setCutoutMode(window, saved.cutoutMode)
            controller.systemBarsBehavior = saved.behavior
            controller.show(WindowInsets.Type.statusBars())
        }
    }

    /**
     * True when the app keeps its place under the status bar instead of taking the bar's space:
     * an app left out of Camera area that leaves the camera to Android, while the camera is in
     * the status bar's edge (portrait). There System UI fades the bar's icons instead
     * (StatusBarSaver fades only `status_bar_contents`, and Android never tells the app
     * anything): with the saver's mode on its own timing (0.70.69), with Always the whole time
     * that app is open (0.70.70). So the app does not move and its own colour shows around the
     * camera. Taking the bar's space there would bring its buttons next to the camera, and an app
     * built for Android 15 or newer is drawn there by Android whatever the module asks
     * (Dr.Essence: Helium, logs of 15:29 and 17:12). Telling such an app the camera's strip is
     * still taken was checked and left out: Android's public copy of an app's insets
     * (WindowInsets.Builder.build, phone's framework.jar) drops the legacy "system window" types,
     * the keyboard's room with them, and the exact copy needs a field Android blocks for apps
     * (mTypeInsetsMap, hiddenapi BLOCKED).
     */
    private fun keepsPlace(activity: Activity, camera: Boolean, leftAtDefault: Boolean): Boolean =
        !camera && leftAtDefault && (activity.display?.cutout?.safeInsetTop ?: 0) > 0

    /** Sets the window's cutout mode, laying the window out again only if it changes. */
    private fun setCutoutMode(window: Window, mode: Int) {
        val attrs = window.attributes
        if (attrs.layoutInDisplayCutoutMode != mode) {
            attrs.layoutInDisplayCutoutMode = mode
            window.attributes = attrs
        }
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
