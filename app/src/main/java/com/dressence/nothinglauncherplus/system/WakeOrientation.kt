package com.dressence.nothinglauncherplus.system

import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import com.dressence.nothinglauncherplus.xposed.ConfigStore
import com.dressence.nothinglauncherplus.xposed.Hooks
import de.robv.android.xposed.XC_MethodHook
import de.robv.android.xposed.XposedBridge
import de.robv.android.xposed.XposedHelpers
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * "Turn with the phone as the screen comes on": the screen starts in the orientation the phone
 * is held in, without waiting for it to be moved.
 *
 * How it was found: the window manager's rotation sensor on the CMF Phone 1 is MediaTek's
 * device orientation sensor (`dev_orient`, type 27), an "on-change" sensor. Android's sensor
 * rules say such a sensor reports its current value as soon as it is switched on; this one
 * reports only changes. The window manager switches it on as the screen comes on
 * (WindowOrientationListener.enable), and then learns nothing until the phone moves. DebuG23:
 * woken at 55.97 s, the screen stayed in landscape until the sensor's first report at 57.27 s.
 * The check runs for any rotation sensor of type 27, not only MediaTek's: the Phone (2) has one
 * too ("Device Orientation Non-wakeup", a tester's debug report, 2026-11-28).
 *
 * What it does: right after that switch-on, it watches the accelerometer for a moment and, if
 * the phone is held still and clearly upright or on its side (not lying flat, not at an angle
 * between two sides), hands that rotation to Android's own judge
 * (OrientationSensorJudge.onSensorChanged) in the form a `dev_orient` report has: Android's
 * rules then decide as for any report (auto-rotate, apps' orientation, the lock screen). The
 * accelerometer is read once and switched off again.
 *
 * Unlocking checks again: the sensor is already on then, so no switch-on comes, and a phone
 * turned while the lock screen showed it portrait (the lock screen does not turn unless
 * "Lock screen rotation" is on) gave no new report either. The window manager hears of the
 * unlock in KeyguardController.setKeyguardShown (the lock screen no longer showing on the
 * phone's own display, as the log line wm_set_keyguard_shown [0,0,…] shows).
 *
 * When it cannot tell (moving, lying flat, between two sides, no readings in time, the
 * accelerometer refused), it clears the sensor's earlier reading, as Android does each time it
 * switches the sensor on (`resetLocked(true)`, read in the phone's services.jar): Android then
 * keeps the screen as it is until the sensor reports, the way a phone without the module
 * behaves. Every outcome is logged.
 *
 * Mistakes recorded (0.70.70, Dr.Essence's log of 17:12 on 29 November):
 * - The check gave up without a word: on the unlocks at 17:05:27 and 17:07:17 nothing was
 *   logged, so the sensor's reading from minutes before (17:02:20 and 17:06:33, the phone on
 *   its side) stayed. When an app switched auto-rotate on for a moment two seconds later (the
 *   log shows "user rotation mode 0" between two "1"; the module never writes that setting),
 *   Android turned the screen to that old reading and back, the phone upright in the hand.
 *   It read on the window manager's own thread (android.ui), busy during an unlock, and gave
 *   up after 400 ms; now it reads on a thread of its own, waits up to [TIMEOUT_MS], and an old
 *   reading it cannot replace is cleared.
 * - Three readings 40 ms apart could not tell a phone being picked up from one held still: at
 *   16:50:16 it read angle 79, tilt 39 (on its side) and told rotation 1; the sensor itself
 *   reported 0 (upright) 0.7 s later. Now the phone is watched for [WATCH_MS], and it counts
 *   as still only if gravity's direction stays within [MAX_SPREAD] degrees of where it points
 *   on average: Android's own judge calls a tilt change of 20 degrees within 300 ms a swing
 *   (AccelSensorJudge.SWING_AWAY_ANGLE_DELTA and SWING_TIME_NANOS, read in the CMF Phone 1's
 *   services.jar), so here no two readings may be more than about 20 degrees apart.
 */
internal object WakeOrientation {

    private const val LISTENER = "com.android.server.wm.WindowOrientationListener"
    private const val JUDGE = "$LISTENER\$OrientationSensorJudge"
    private const val KEYGUARD = "com.android.server.wm.KeyguardController"
    private const val TYPE_DEVICE_ORIENTATION = 27

    /** How long the phone is watched (Android's swing time), and the longest the check lasts. */
    private const val WATCH_MS = 300L
    private const val TIMEOUT_MS = 1_000L
    /** How far gravity's direction may stray from its average while watched, in degrees. */
    private const val MAX_SPREAD = 10.0
    /**
     * Gravity's size in m/s² for a phone not being pushed or swung: Android's own limits
     * (AccelSensorJudge.MIN_ACCELERATION_MAGNITUDE and MAX_ACCELERATION_MAGNITUDE, standard
     * gravity ± 4, read in the CMF Phone 1's services.jar). Until 0.70.70: 7 and 12.5, with no
     * source.
     */
    private const val STILL_MIN = 5.80665f
    private const val STILL_MAX = 13.80665f
    /**
     * How far the phone may lean back (screen towards the sky, a positive tilt) and still
     * count, in degrees, for rotation 0, 1, 2 and 3: the limits of Android's own accelerometer
     * judge (WindowOrientationListener.AccelSensorJudge.mTiltToleranceConfig, read in the CMF
     * Phone 1's services.jar from DebuG26): 70° upright, 65° on either side, 60° upside down.
     * That judge is not the one in use when this check runs (it runs only with a device
     * orientation sensor, type 27), so the phone's own setting for it is not read; its
     * defaults are the measure of "clearly held this way".
     *
     * Mistake recorded (0.70.64, DebuG26): one limit of 60° for every side. Both unlocks in
     * the log were held upright (angle 350° and 11°) leaning back 66° and 67°, the usual way
     * a phone is looked down at, and were turned away as "lying flat", so a turn the sensor
     * had kept from before stayed on screen (10:42:50: landscape, upright in the hand, for
     * 1.4 s until the sensor itself reported portrait).
     */
    private val leanBackLimits = intArrayOf(70, 65, 60, 65)
    /**
     * How far the phone may lean forward (screen towards the ground, a negative tilt), as
     * before 0.70.64: no report against it, so kept (Android's judge stops at 25°, which
     * would leave out a phone held above the face in bed).
     */
    private const val MAX_LEAN_FORWARD = 60
    /** How far from straight up / sideways the phone may be held and still count. */
    private const val MAX_OFF_AXIS = 30

    /** Checks logged without diagnostic logging, so the first ones confirm it works. */
    @Volatile private var logged = 0
    /** The window manager's rotation listener, once switched on. */
    @Volatile private var lastListener = java.lang.ref.WeakReference<Any>(null)
    /**
     * Reports the rotation sensor itself made (not this check's), counted on the sensor's own
     * thread: one made while the check watched is newer than the check, and is kept.
     */
    @Volatile private var sensorReports = 0
    /** True while this check hands its rotation to the judge (on the sensor's thread). */
    private var injecting = false
    /** The check's own thread: the accelerometer's readings arrive and are judged here. */
    private val reader by lazy {
        Handler(HandlerThread("nlplus-wake-orientation").apply { start() }.looper)
    }

    @JvmStatic
    fun install(cl: ClassLoader, store: ConfigStore) {
        XposedHelpers.findAndHookMethod(XposedHelpers.findClass(LISTENER, cl), "enable",
            Boolean::class.javaPrimitiveType, object : XC_MethodHook() {
                override fun afterHookedMethod(param: MethodHookParam) {
                    lastListener = java.lang.ref.WeakReference(param.thisObject)
                    try {
                        if (store.get().wakeOrientation) check(param.thisObject, store, "screen on")
                    } catch (t: Throwable) {
                        Hooks.log("wake orientation: $t")
                    }
                }
            })
        XposedHelpers.findClassIfExists(JUDGE, cl)?.let { judge ->
            XposedBridge.hookAllMethods(judge, "onSensorChanged", object : XC_MethodHook() {
                override fun beforeHookedMethod(param: MethodHookParam) {
                    if (!injecting) sensorReports++
                }
            })
        }
        XposedHelpers.findAndHookMethod(XposedHelpers.findClass(KEYGUARD, cl), "setKeyguardShown",
            Int::class.javaPrimitiveType, Boolean::class.javaPrimitiveType,
            Boolean::class.javaPrimitiveType, object : XC_MethodHook() {
                override fun beforeHookedMethod(param: MethodHookParam) {
                    try {
                        if (param.args[0] != 0 || param.args[1] == true) return
                        val state = XposedHelpers.callMethod(param.thisObject, "getDisplayState", 0)
                        if (XposedHelpers.getBooleanField(state, "mKeyguardShowing")) {
                            param.setObjectExtra("nlplus.unlocked", true)
                        }
                    } catch (t: Throwable) {
                        Hooks.log("wake orientation: $t")
                    }
                }

                override fun afterHookedMethod(param: MethodHookParam) {
                    if (param.getObjectExtra("nlplus.unlocked") == null) return
                    // Called under the window manager's lock: everything else on the check's
                    // own thread, the settings read again there too (a file read).
                    val listener = lastListener.get() ?: return
                    guarded {
                        reader.post {
                            guarded {
                                store.reloadIfChanged()
                                if (store.get().wakeOrientation) check(listener, store, "unlock")
                            }
                        }
                    }
                }
            })
        Hooks.log("wake orientation: ready")
    }

    /** Watches how the phone is held and tells the judge, once, for this screen on or unlock. */
    private fun check(listener: Any, store: ConfigStore, why: String) {
        val sensor = XposedHelpers.getObjectField(listener, "mSensor") as? Sensor ?: return
        if (sensor.type != TYPE_DEVICE_ORIENTATION) return // another sensor reports at once
        val judge = XposedHelpers.getObjectField(listener, "mOrientationJudge") ?: return
        if (judge.javaClass.simpleName != "OrientationSensorJudge") return
        if (!XposedHelpers.getBooleanField(listener, "mEnabled")) {
            log(store, why, "the rotation sensor is off, nothing to tell")
            return
        }
        val manager = XposedHelpers.getObjectField(listener, "mSensorManager") as SensorManager
        val accel = manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) ?: return
        val reportsAtStart = sensorReports

        val samples = ArrayList<FloatArray>()
        var firstAt = 0L
        var done = false
        lateinit var watcher: SensorEventListener
        // Everything below runs on the check's own thread, a thread of system_server: each part
        // is guarded, since an exception there would restart the phone's system.
        val timeout = Runnable {
            guarded {
                if (done) return@guarded
                done = true
                manager.unregisterListener(watcher)
                finish(listener, judge, sensor, null, reportsAtStart, store, why,
                    "${samples.size} readings in $TIMEOUT_MS ms, too few to tell")
            }
        }
        watcher = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) = guarded {
                if (done) return@guarded
                if (samples.isEmpty()) firstAt = event.timestamp
                samples.add(event.values.copyOf(3))
                if ((event.timestamp - firstAt) / 1_000_000L < WATCH_MS) return@guarded
                done = true
                reader.removeCallbacks(timeout)
                manager.unregisterListener(this)
                judgeHeld(listener, judge, sensor, samples, reportsAtStart, store, why)
            }

            override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) {}
        }
        // Started from the check's own thread, so the readings arrive there too.
        reader.post {
            guarded {
                if (manager.registerListener(watcher, accel, SensorManager.SENSOR_DELAY_GAME,
                        reader)) {
                    reader.postDelayed(timeout, TIMEOUT_MS)
                } else {
                    // Refused: no reading will come, so it is said at once rather than after
                    // the timeout. Android refuses only while its sensor service is in
                    // restricted mode (`dumpsys sensorservice restrict <package>`): then
                    // SensorService::enable refuses every app but that one, the system included
                    // (INVALID_OPERATION, read in AOSP's SensorService.cpp), and registerListener
                    // returns false. Sensors switched off another way are not refused: with
                    // EnforceDoze turning the sensors off while the screen is off, Android took
                    // the request and sent nothing until the unlock, which the timeout logs as
                    // "0 readings" (Dr.Essence's logs of 30 November, never a refusal; 0.70.71
                    // had put that down to a refusal, wrongly).
                    done = true
                    finish(listener, judge, sensor, null, reportsAtStart, store, why,
                        "Android refused the accelerometer (sensors restricted)")
                }
            }
        }
    }

    /**
     * The rotation for the readings (x, y, z in the phone's own axes), worked out as Android's
     * own accelerometer judge does (AccelSensorJudge: the angle of gravity around the screen and
     * the tilt out of it), or why there is none.
     */
    private fun judgeHeld(listener: Any, judge: Any, sensor: Sensor, samples: List<FloatArray>,
                          reportsAtStart: Int, store: ConfigStore, why: String) {
        val mean = FloatArray(3)
        for (s in samples) for (i in 0..2) mean[i] += s[i] / samples.size
        val (x, y, z) = mean.toList()
        val size = sqrt(x * x + y * y + z * z)
        // No gravity at all (falling, or a faulty reading) counts as moving below, never as NaN.
        val tilt = if (size == 0f) 0
        else Math.toDegrees(asin((z / size).coerceIn(-1f, 1f).toDouble())).roundToInt()
        var angle = Math.toDegrees(-atan2(-x, y).toDouble()).roundToInt()
        if (angle < 0) angle += 360
        val rotation = ((angle + 45) / 90) % 4
        val offAxis = abs(angle - rotation * 90).let { if (it > 180) 360 - it else it }
        val pushed = size == 0f || samples.any { magnitude(it) !in STILL_MIN..STILL_MAX }
        val spread = samples.maxOf { degreesBetween(it, mean) }.roundToInt()
        val reason = when {
            pushed -> "moving"
            spread > MAX_SPREAD -> "turning"
            tilt > leanBackLimits[rotation] || tilt < -MAX_LEAN_FORWARD -> "lying flat"
            offAxis > MAX_OFF_AXIS -> "between two sides"
            else -> null
        }
        finish(listener, judge, sensor, if (reason == null) rotation else null, reportsAtStart,
            store, why, "held at angle $angle, tilt $tilt, within $spread° over " +
                "${samples.size} readings" + if (reason == null) "" else ", $reason")
    }

    /**
     * Tells the judge the rotation (or clears its earlier reading if there is none), on the
     * sensor's own thread, as a report of the sensor would arrive; left alone if the screen went
     * off again, or the sensor reported itself while the check watched (its report is newer).
     */
    private fun finish(listener: Any, judge: Any, sensor: Sensor, rotation: Int?,
                       reportsAtStart: Int, store: ConfigStore, why: String, seen: String) {
        val handler = XposedHelpers.getObjectField(listener, "mHandler") as Handler
        handler.post {
            guarded {
                val outcome = when {
                    !XposedHelpers.getBooleanField(listener, "mEnabled") ->
                        "screen off again, nothing told"
                    sensorReports != reportsAtStart -> "the sensor reported meanwhile, its report kept"
                    rotation != null -> {
                        tell(judge, sensor, rotation)
                        "rotation $rotation told to the window manager"
                    }
                    else -> {
                        clear(listener, judge)
                        "the sensor's earlier reading cleared"
                    }
                }
                log(store, why, "$seen -> $outcome")
            }
        }
    }

    /** The rotation as dev_orient reports it: in values[0], now. */
    private fun tell(judge: Any, sensor: Sensor, rotation: Int) {
        val report = SensorEvent::class.java.getConstructor(Sensor::class.java,
            Int::class.javaPrimitiveType, Long::class.javaPrimitiveType,
            FloatArray::class.java).newInstance(sensor, SensorManager.SENSOR_STATUS_ACCURACY_HIGH,
            SystemClock.elapsedRealtimeNanos(), floatArrayOf(rotation.toFloat()))
        injecting = true
        try {
            (judge as SensorEventListener).onSensorChanged(report)
        } finally {
            injecting = false
        }
    }

    /**
     * Android's own reset as the sensor is switched on (enable(true) calls resetLocked(true)
     * under the listener's lock): no proposed rotation, so the screen stays as it is until the
     * sensor reports.
     */
    private fun clear(listener: Any, judge: Any) {
        synchronized(XposedHelpers.getObjectField(listener, "mLock")) {
            XposedHelpers.callMethod(judge, "resetLocked", true)
        }
    }

    private fun magnitude(v: FloatArray) = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])

    /** The angle between two directions, in degrees (180 if either has no length). */
    private fun degreesBetween(a: FloatArray, b: FloatArray): Double {
        val lengths = magnitude(a) * magnitude(b)
        if (lengths == 0f) return 180.0
        val dot = a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
        val cos = (dot / lengths).toDouble().coerceIn(-1.0, 1.0)
        return Math.toDegrees(acos(cos))
    }

    /** Runs [block], logging instead of throwing: the hooks and threads here are system_server's. */
    private inline fun guarded(block: () -> Unit) {
        try {
            block()
        } catch (t: Throwable) {
            Hooks.log("wake orientation: $t")
        }
    }

    private fun log(store: ConfigStore, why: String, line: String) {
        if (store.get().diagnosticLogging || logged < 3) {
            logged++
            Hooks.log("wake orientation ($why): $line")
        }
    }
}
