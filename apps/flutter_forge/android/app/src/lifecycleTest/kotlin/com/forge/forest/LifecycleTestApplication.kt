package com.forge.forest

import android.app.Activity
import android.app.AlertDialog
import android.app.Application
import android.content.BroadcastReceiver
import android.content.Intent
import android.content.IntentFilter
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.ViewTreeObserver
import io.flutter.embedding.android.FlutterFragment
import io.flutter.plugin.common.MethodChannel

// Opt-in integration fixture. The real MainActivity and battery plugin stay unchanged.
class LifecycleTestApplication : Application(), Application.ActivityLifecycleCallbacks {
    internal val resourcesTest = ResourceFixture()

    // Count only successful dynamic registrations, not sticky reads (null receiver).
    override fun registerReceiver(receiver: BroadcastReceiver?, filter: IntentFilter,
        permission: String?, scheduler: Handler?, flags: Int): Intent? =
        super.registerReceiver(receiver, filter, permission, scheduler, flags).also {
            resourcesTest.registered(receiver, filter)
        }

    override fun registerReceiver(receiver: BroadcastReceiver?, filter: IntentFilter,
        permission: String?, scheduler: Handler?): Intent? =
        super.registerReceiver(receiver, filter, permission, scheduler).also {
            resourcesTest.registered(receiver, filter)
        }

    override fun unregisterReceiver(receiver: BroadcastReceiver) {
        super.unregisterReceiver(receiver)
        resourcesTest.released(receiver)
    }

    private val clockStart = SystemClock.elapsedRealtime()
    private val history = ArrayDeque<String>()
    private var host: MainActivity? = null
    private var channel: MethodChannel? = null
    private var engineId: Int? = null
    private var dialog: AlertDialog? = null
    private val handler = Handler(Looper.getMainLooper())
    private val dismiss = Runnable { dialog?.dismiss(); dialog = null }
    private val focus = ViewTreeObserver.OnWindowFocusChangeListener {
        record(if (it) "focus+" else "focus-")
    }

    override fun onCreate() {
        super.onCreate()
        registerActivityLifecycleCallbacks(this)
    }

    private fun record(event: String) {
        val row = "${SystemClock.elapsedRealtime() - clockStart}:$event"
        if (history.size == 64) history.removeFirst()
        history.addLast(row)
        Log.i("ForgeHostTest", row)
    }

    override fun onActivityCreated(activity: Activity, state: Bundle?) {
        if (activity !is MainActivity) return
        host = activity
        activity.window.decorView.viewTreeObserver.addOnWindowFocusChangeListener(focus)
        record("create")
    }

    override fun onActivityStarted(activity: Activity) {
        if (activity === host) record("start")
    }

    override fun onActivityResumed(activity: Activity) {
        if (activity !== host || activity !is MainActivity) return
        record("resume")
        val engine = activity.supportFragmentManager.fragments
            .filterIsInstance<FlutterFragment>().single().flutterEngine ?: return
        if (channel != null && engineId == System.identityHashCode(engine)) return
        channel?.setMethodCallHandler(null)
        engineId = System.identityHashCode(engine)
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "forge.test/lifecycle").also { port ->
            port.setMethodCallHandler { call, result ->
                when (call.method) {
                    "resources" -> resourcesTest.command(activity, call, result)
                    "snapshot" -> result.success(mapOf(
                        "activity" to System.identityHashCode(activity),
                        "engine" to engineId,
                        "focused" to activity.hasWindowFocus(),
                        "events" to history.toList()
                    ))
                    "begin" -> {
                        if (!activity.hasWindowFocus() || activity.isFinishing) {
                            result.error("NOT_FOCUSED", "Host is not ready", null)
                            return@setMethodCallHandler
                        }
                        history.clear()
                        when (call.arguments) {
                            "dialog" -> {
                                dialog = AlertDialog.Builder(activity).setTitle("Focus control").show()
                                handler.postDelayed(dismiss, 1500)
                            }
                            "visible" -> activity.startActivity(Intent(activity, VisibleCover::class.java))
                            "opaque" -> activity.startActivity(Intent(activity, OpaqueCover::class.java))
                            "home" -> record("awaitHome")
                            else -> { result.notImplemented(); return@setMethodCallHandler }
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onActivityPaused(activity: Activity) {
        if (activity === host) record("pause")
    }

    override fun onActivityStopped(activity: Activity) {
        if (activity === host) record("stop")
    }

    override fun onActivityDestroyed(activity: Activity) {
        if (activity !== host) return
        record("destroy")
        resourcesTest.dispose()
        activity.window.decorView.viewTreeObserver.removeOnWindowFocusChangeListener(focus)
        handler.removeCallbacks(dismiss)
        dismiss.run()
        channel?.setMethodCallHandler(null)
        channel = null
        engineId = null
        host = null
    }

    override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) = Unit
}

abstract class TemporaryCover : Activity() {
    private val close = Runnable { finish() }
    override fun onResume() {
        super.onResume()
        window.decorView.postDelayed(close, 1800)
    }
    override fun onPause() {
        window.decorView.removeCallbacks(close)
        super.onPause()
    }
}

class VisibleCover : TemporaryCover()
class OpaqueCover : TemporaryCover()
