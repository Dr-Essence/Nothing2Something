package com.dressence.nothinglauncherplus.system

import android.app.ActivityManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Binder
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import com.dressence.nothinglauncherplus.Config
import com.dressence.nothinglauncherplus.xposed.ConfigStore
import com.dressence.nothinglauncherplus.xposed.Hooks
import de.robv.android.xposed.XC_MethodHook
import de.robv.android.xposed.XposedHelpers

/**
 * Starts the Full-screen apps that LSPosed has just added to the module's scope again, so the
 * module is in them the next time they open, without a force stop (0.70.67). The settings app
 * asks for it once LSPosed answers that the user allowed them (ui/ModuleService).
 *
 * Why it is needed: LSPosed puts a module into an app only as the app's process starts. In
 * LSPosed 2.2.2's daemon (read with dexdump), allowing a scope request only adds the app to
 * LSPosed's list and tells the module; LSPosed's only two force stops belong to its own
 * manager (its "Force stop" button, and reopening the manager). So an app that was open went
 * on without the module, and Dr.Essence had to force stop it by hand.
 *
 * How: Android's own call, ActivityManager.killBackgroundProcesses, which the system may make
 * for any app (read in the phone's services.jar: it ends only the package's processes at
 * adjustment 500 or above, logged as "kill background"). It is made only if every process of
 * the app is cached, the state in which Android itself ends apps to free memory: the app keeps
 * its alarms, jobs and notifications (a force stop cancels them), its card stays in Recents,
 * and it opens again where it was, from its saved state. An app on screen, playing or working
 * in the background is left alone, and the settings app says to reopen it instead.
 *
 * Who may ask: only the module app (the broadcast carries its sender, Broadcasts.withIdentity),
 * and only for apps on the Full-screen list as this process last received it (every save
 * comes with ACTION_RELOAD, SettingsReload).
 */
internal object ScopeRestart {

    private const val CLS_POLICY = "com.android.server.policy.PhoneWindowManager"
    /** In the answer: apps that start again with the module (now, or were not running). */
    const val STARTS_AGAIN = "starts_again"
    /** In the answer: apps still in use, left running. */
    const val IN_USE = "in_use"

    @JvmStatic
    fun install(cl: ClassLoader, store: ConfigStore) {
        // At systemReady: the first moment the window manager's context can register receivers.
        XposedHelpers.findAndHookMethod(CLS_POLICY, cl, "systemReady", object : XC_MethodHook() {
            override fun afterHookedMethod(param: MethodHookParam) {
                Hooks.guard("scope restart start") {
                    val context = XposedHelpers.getObjectField(param.thisObject, "mContext")
                        as Context
                    listen(context, store)
                }.run()
            }
        })
    }

    private fun listen(context: Context, store: ConfigStore) {
        // Off system_server's main thread: it reads the process list.
        val thread = HandlerThread("nlplus-scope-restart").apply { start() }
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context, intent: Intent) {
                if (sentFromPackage != Config.MODULE_PKG) {
                    Hooks.log("scope restart: refused, not asked by the module app")
                    return
                }
                Hooks.guard("scope restart") {
                    val asked = intent.getStringArrayListExtra(Config.EXTRA_PACKAGES)
                        ?: return@guard
                    val answer = restart(context, asked, store.get().fullScreenApps)
                    if (isOrderedBroadcast) setResultExtras(answer)
                }.run()
            }
        }
        context.registerReceiver(receiver, IntentFilter(Config.ACTION_RESTART_FOR_SCOPE), null,
            Handler(thread.looper), Context.RECEIVER_EXPORTED)
    }

    /** Ends the background processes of the [asked] apps that are on the [picked] list. */
    private fun restart(context: Context, asked: List<String>, picked: Set<String>): Bundle {
        val manager = context.getSystemService(ActivityManager::class.java)
        val startsAgain = ArrayList<String>()
        val inUse = ArrayList<String>()
        val identity = Binder.clearCallingIdentity()
        try {
            val running = manager.runningAppProcesses.orEmpty()
            for (pkg in asked) {
                if (pkg !in picked) {
                    continue // Only Full-screen apps: nothing else is ever ended this way.
                }
                val processes = running.filter { it.pkgList?.contains(pkg) == true }
                when {
                    processes.isEmpty() -> startsAgain.add(pkg) // Not running: next start.
                    processes.any {
                        it.importance < ActivityManager.RunningAppProcessInfo.IMPORTANCE_CACHED
                    } -> inUse.add(pkg)
                    else -> {
                        manager.killBackgroundProcesses(pkg)
                        startsAgain.add(pkg)
                    }
                }
            }
        } finally {
            Binder.restoreCallingIdentity(identity)
        }
        Hooks.log("scope restart: starts again $startsAgain, in use $inUse")
        return Bundle().apply {
            putStringArrayList(STARTS_AGAIN, startsAgain)
            putStringArrayList(IN_USE, inUse)
        }
    }
}
