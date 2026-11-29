package com.dressence.nothinglauncherplus.launcher

import com.dressence.nothinglauncherplus.xposed.ConfigStore
import com.dressence.nothinglauncherplus.xposed.Hooks
import de.robv.android.xposed.XC_MethodHook
import de.robv.android.xposed.XposedBridge
import de.robv.android.xposed.XposedHelpers
import java.util.concurrent.atomic.AtomicInteger

/**
 * A diagnostic (0.70.66), to be removed once it has named the cause: with Diagnostic logging
 * on, logs what asks Nothing Launcher to reload its widget list
 * (LauncherModel.refreshAndBindWidgetsAndShortcuts). It only logs; nothing is changed.
 *
 * Why: in DebuG26 (29 November) that reload ran every 5 s on the launcher's model thread, 19
 * times in two minutes, each time loading every app's widgets. The same thread fills the home
 * screen pages that are out of view after each bind, and pages 2 and 3 stayed empty: they were
 * filled 6 times in four minutes and the work was cancelled 47 times ("markCompleted:
 * executing tasks" against "ViewOnDrawExecutor: Cancelling tasks"). DebuG23 (8 November) has
 * the reload twice in 26 minutes, and the pages were filled 17 times. The module never asks
 * for it. Nothing OS 4.1's launcher asks for it when the system reports that widget providers
 * changed (Launcher.lambda$new$21, NTLauncher.notifyWidgetProvidersChanged), when a long-press
 * menu or the widget picker opens, and when one app is updated (read with
 * tools/firmware-inspect.sh). The log does not say which of them ran; this line does, with
 * the calls that led to it.
 */
internal object WidgetRefreshProbe {

    private const val MODEL = "com.android.launcher3.LauncherModel"
    /** Lines per launcher process at most, so the log never fills with it. */
    private const val MAX_LINES = 40
    /** Callers shown, nearest first. */
    private const val DEPTH = 8

    private val lines = AtomicInteger()

    @JvmStatic
    fun install(cl: ClassLoader, store: ConfigStore) {
        XposedBridge.hookAllMethods(XposedHelpers.findClass(MODEL, cl),
            "refreshAndBindWidgetsAndShortcuts", object : XC_MethodHook() {
                override fun beforeHookedMethod(param: MethodHookParam) {
                    try {
                        if (!store.get().diagnosticLogging ||
                            lines.incrementAndGet() > MAX_LINES) {
                            return
                        }
                        val which = param.args.getOrNull(0) ?: "every app"
                        Hooks.log("widget list reload ($which) asked by " + callers())
                    } catch (t: Throwable) {
                        // A diagnostic: never in the launcher's way.
                    }
                }
            })
    }

    /** The calls that led here, nearest first, without Java's, Android's and Xposed's own. */
    private fun callers(): String = Thread.currentThread().stackTrace
        .map { "${it.className}.${it.methodName}" }
        .filter { frame ->
            listOf("java.", "dalvik.", "de.robv.", "org.lsposed.", "LSPHooker", "kotlin.",
                "android.os.", "com.android.internal.os.", WidgetRefreshProbe::class.java.name)
                .none { frame.startsWith(it) } && !frame.contains("refreshAndBindWidgetsAndShortcuts")
        }
        .take(DEPTH)
        .joinToString(" < ")
}
