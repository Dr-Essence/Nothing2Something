package com.dressence.nothinglauncherplus.ui

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Handler
import android.os.Looper
import android.widget.Toast
import com.dressence.nothinglauncherplus.Broadcasts
import com.dressence.nothinglauncherplus.Config
import com.dressence.nothinglauncherplus.R
import com.dressence.nothinglauncherplus.system.ScopeRestart
import com.dressence.nothinglauncherplus.xposed.Hooks
import io.github.libxposed.service.XposedService
import io.github.libxposed.service.XposedServiceHelper
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors

/**
 * The settings app's link to the Xposed framework that loaded the module (0.70.35).
 *
 * - **Modern API** (LSPosed 2, Vector): the framework hands this app its service through the
 *   service library's provider (io.github.libxposed.service.XposedProvider, merged into the
 *   manifest), a moment after the app starts. Through it the settings are copied into the
 *   framework's own store ([publish]), from which the hooked apps get them.
 * - **Old API**: there is no service; the framework hooks [isLegacyActive] instead
 *   (xposed/LegacyEntry), and the settings are shared through a file (SettingsStore).
 *
 * When the service first connects after an update from a version that used the file, the
 * settings in that file are moved over once ([OldSettings]), so nothing set before is lost.
 */
object ModuleService {

    /** True when the old Xposed API loaded the module: xposed/LegacyEntry makes it return true. */
    @JvmStatic
    fun isLegacyActive(): Boolean = false

    @Volatile
    private var service: XposedService? = null
    private var appContext: Context? = null
    /** Why the settings from before the update could not be moved; null when nothing is wrong. */
    @Volatile
    @JvmStatic
    var moveProblem: String? = null
        private set

    /** One thread for everything that talks to the framework, so the saves keep their order. */
    private val worker = Executors.newSingleThreadExecutor { Thread(it, "nlplus-module-service") }
    private val main = Handler(Looper.getMainLooper())
    private val changeListeners = CopyOnWriteArrayList<Runnable>()
    /** Apps to ask the framework to add to the module's scope once its service connects. */
    private val scopeWanted: MutableSet<String> = java.util.concurrent.ConcurrentHashMap.newKeySet()
    /** Apps to take out of the module's scope once its service connects. */
    private val scopeUnwanted: MutableSet<String> =
        java.util.concurrent.ConcurrentHashMap.newKeySet()

    /** True once the modern API's service is connected. */
    @JvmStatic
    fun connected(): Boolean = service != null

    /** Starts listening for the framework's service; called by every SettingsStore, once is enough. */
    @JvmStatic
    @Synchronized
    fun start(context: Context) {
        if (appContext != null) {
            return
        }
        appContext = context.applicationContext
        XposedServiceHelper.registerListener(object : XposedServiceHelper.OnServiceListener {
            override fun onServiceBind(bound: XposedService) {
                service = bound
                worker.execute { onConnected(bound) }
            }

            override fun onServiceDied(dead: XposedService) {
                if (service === dead) {
                    service = null
                }
            }
        })
    }

    /** Runs [listener] on the main thread when the service connects or the settings are moved. */
    @JvmStatic
    fun addChangeListener(listener: Runnable) {
        changeListeners.add(listener)
    }

    @JvmStatic
    fun removeChangeListener(listener: Runnable) {
        changeListeners.remove(listener)
    }

    /** Copies [local] (the app's settings file) into the framework's store, off the main thread. */
    @JvmStatic
    fun publish(local: SharedPreferences) {
        val bound = service ?: return // Sent in full when the service connects (onConnected).
        val snapshot = HashMap(local.all)
        worker.execute { copy(bound, snapshot) }
    }

    private fun onConnected(bound: XposedService) {
        val context = appContext ?: return
        val local = context.getSharedPreferences(Config.PREFS_NAME, Context.MODE_PRIVATE)
        moveProblem = OldSettings.moveInto(context, local)
        if (copy(bound, HashMap(local.all))) {
            OldSettings.removeOldFiles(context)
        }
        askForScope(bound) // Apps picked before the service connected.
        leaveScope(bound) // Apps taken off before it connected.
        main.post { changeListeners.forEach(Runnable::run) }
    }

    /**
     * Asks the framework to add [packages] to the module's scope (0.70.66, Full-screen apps):
     * the part of a feature that runs inside an app loads only in apps in the scope, and until
     * now each picked app had to be ticked in LSPosed by hand.
     *
     * Only the modern API offers this (XposedService.requestScope, LSPosed 2 and Vector): the
     * framework asks the user itself, with its own notification, and nothing changes unless
     * they allow it. Apps already in the scope are not asked for again. On the old API there is
     * no service, and the app is ticked in LSPosed by hand, as before. Checked first in
     * 0.58.0, when the module had only the old API, and left out for that reason.
     */
    @JvmStatic
    fun requestScope(packages: Collection<String>) {
        if (packages.isEmpty()) {
            return
        }
        scopeUnwanted.removeAll(packages.toSet())
        scopeWanted.addAll(packages)
        val bound = service ?: return // Asked as soon as the service connects (onConnected).
        worker.execute { askForScope(bound) }
    }

    /** On the worker: asks for the wanted apps that are not in the scope yet. */
    private fun askForScope(bound: XposedService) {
        val wanted = scopeWanted.toList()
        if (wanted.isEmpty()) {
            return
        }
        try {
            val missing = wanted - bound.scope.toSet()
            scopeWanted.removeAll(wanted.toSet())
            if (missing.isEmpty()) {
                return
            }
            bound.requestScope(missing, object : XposedService.OnScopeEventListener {
                override fun onScopeRequestApproved(approved: List<String>) {
                    main.post { startAgain(approved) }
                }

                override fun onScopeRequestFailed(message: String) {
                    tell("Not added to the module's scope ($message): tick it in LSPosed")
                }
            })
        } catch (t: Throwable) {
            Hooks.log("scope request failed: $t")
        }
    }

    /**
     * Asks the system to start [approved] again (apps LSPosed has just added to the scope), so
     * the module is in them the next time they open, and says which ones need reopening
     * (0.70.67: Dr.Essence had to force stop each one by hand). LSPosed puts a module into an
     * app only as the app's process starts, and allowing a scope request does not restart the
     * app (LSPosed 2.2.2's daemon, read with dexdump). The system ends the app's process only
     * if all of it is in the background, as Android does to free memory (system/ScopeRestart).
     * With no answer (a system without that part), the app is to be reopened, as before.
     */
    private fun startAgain(approved: List<String>) {
        val context = appContext ?: return
        // Carrying who sent it: the system acts only for this app (Broadcasts).
        context.sendOrderedBroadcast(Intent(Config.ACTION_RESTART_FOR_SCOPE)
            .setPackage("android")
            .putStringArrayListExtra(Config.EXTRA_PACKAGES, ArrayList(approved)),
            null, Broadcasts.withIdentity(), object : BroadcastReceiver() {
                override fun onReceive(c: Context, intent: Intent) {
                    val answer = getResultExtras(false)
                    val ready = answer?.getStringArrayList(ScopeRestart.STARTS_AGAIN).orEmpty()
                    val reopen = approved - ready.toSet()
                    val said = ArrayList<String>()
                    if (ready.isNotEmpty()) {
                        said += "full screen is ready in ${names(ready)}"
                    }
                    if (reopen.isNotEmpty()) {
                        said += "close ${names(reopen)} in Recents and open " +
                            (if (reopen.size == 1) "it" else "them") + " again for full screen"
                    }
                    tell("Added to the module's scope: " + said.joinToString("; "))
                }
            }, main, Activity.RESULT_CANCELED, null, null)
    }

    /**
     * Takes [packages] (apps just taken off the Full-screen list) out of the module's scope
     * again (0.70.67: until now each had to be unticked in LSPosed by hand, Dr.Essence).
     *
     * Never taken out: the apps the module names in its own scope list (res/values/arrays.xml:
     * the launcher, System UI, the keyboard and the others it changes), the games picked for
     * the 120 fps unlock, which runs in the same apps ([Config.unlockGames]), and the module
     * itself. LSPosed only takes the app off its list (LSPosed 2.2.2's daemon: nothing is
     * stopped); an app still open keeps the module until it closes and shows its status bar
     * again as it comes back (FullScreenApps reads the list each time).
     */
    @JvmStatic
    fun removeScope(context: Context, packages: Collection<String>, config: Config) {
        val fixed = context.resources.getStringArray(R.array.xposed_scope).toSet()
        val leaving = packages.filter {
            it !in fixed && it !in config.unlockGames && it != Config.MODULE_PKG
        }
        if (leaving.isEmpty()) {
            return
        }
        scopeWanted.removeAll(leaving.toSet())
        scopeUnwanted.addAll(leaving)
        val bound = service ?: return // Done as soon as the service connects (onConnected).
        worker.execute { leaveScope(bound) }
    }

    /** On the worker: takes the unwanted apps that are in the scope out of it. */
    private fun leaveScope(bound: XposedService) {
        val unwanted = scopeUnwanted.toList()
        if (unwanted.isEmpty()) {
            return
        }
        try {
            val inScope = bound.scope.toSet()
            scopeUnwanted.removeAll(unwanted.toSet())
            val leaving = unwanted.filter { it in inScope }
            if (leaving.isEmpty()) {
                return
            }
            bound.removeScope(leaving)
            tell("Taken out of the module's scope: ${names(leaving)}")
        } catch (t: Throwable) {
            Hooks.log("scope removal failed: $t")
        }
    }

    /** The apps' names for a short message, or their packages if a name cannot be read. */
    private fun names(packages: List<String>): String {
        val pm = appContext?.packageManager ?: return packages.joinToString()
        return packages.joinToString { pkg ->
            try {
                pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
            } catch (e: Exception) {
                pkg
            }
        }
    }

    private fun tell(message: String) {
        val context = appContext ?: return
        main.post { Toast.makeText(context, message, Toast.LENGTH_LONG).show() }
    }

    /**
     * Makes the framework's copy equal to [wanted]: only the keys that differ are sent, so the
     * hooked apps never see the settings half gone in between. True if it is equal now.
     */
    private fun copy(bound: XposedService, wanted: Map<String, Any?>): Boolean {
        return try {
            val remote = bound.getRemotePreferences(Config.PREFS_NAME)
            val current = remote.all
            val editor = remote.edit()
            val gone = current.keys - wanted.keys
            val differ = wanted.filter { (key, value) -> current[key] != value }
            gone.forEach { editor.remove(it) }
            differ.forEach { (key, value) -> putValue(editor, key, value) }
            gone.isEmpty() && differ.isEmpty() || editor.commit()
        } catch (t: Throwable) {
            Hooks.log("settings: copying to the framework failed: $t")
            false
        }
    }
}

/** Puts [value] under [key] with the editor call for its type (a settings file's types). */
@Suppress("UNCHECKED_CAST")
internal fun putValue(editor: SharedPreferences.Editor, key: String, value: Any?) {
    when (value) {
        is Boolean -> editor.putBoolean(key, value)
        is Int -> editor.putInt(key, value)
        is Long -> editor.putLong(key, value)
        is Float -> editor.putFloat(key, value)
        is String -> editor.putString(key, value)
        is Set<*> -> editor.putStringSet(key, value as Set<String>)
        else -> editor.remove(key)
    }
}
