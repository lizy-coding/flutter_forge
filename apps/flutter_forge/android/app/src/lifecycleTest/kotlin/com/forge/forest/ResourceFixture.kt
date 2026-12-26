package com.forge.forest

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Handler
import android.os.Looper
import com.example.flutter_battery.FlutterBatteryPlugin
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.FlutterCallbackInformation
import java.util.WeakHashMap

// A separate host owns only its view. Never destroy the integration runner's Engine.
class ResourceHost : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine =
        checkNotNull((application as LifecycleTestApplication).resourcesTest.engine)

    override fun shouldDestroyEngineWithHost() = false
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) = Unit
}

// Loaded only by the lifecycle test Application. The client and owner operate
// on Android's main thread; a weak key must not prolong a receiver's lifetime.
internal class ResourceFixture : FlutterPlugin, ActivityAware {
    private val receivers = WeakHashMap<BroadcastReceiver, Boolean>()
    private var registrations = 0
    private var releases = 0
    private var peak = 0
    private var host: Activity? = null
    private var aborting = false
    private var worker: MethodChannel? = null
    private var delivery: EventChannel? = null
    private var isolated = false
    private var firstLevel: Int? = null
    private var latestLevel: Int? = null
    private var failure: String? = null
    private val events = mutableListOf<String>()
    var engine: FlutterEngine? = null
        private set

    fun registered(receiver: BroadcastReceiver?, filter: IntentFilter) {
        if (receiver == null || !filter.hasAction(Intent.ACTION_BATTERY_CHANGED)) return
        registrations++
        receivers[receiver] = true
        peak = maxOf(peak, receivers.size)
    }

    fun released(receiver: BroadcastReceiver) {
        if (receivers.remove(receiver) != null) releases++
    }

    private fun attach(binding: ActivityPluginBinding, name: String) {
        host = binding.activity
        events.add(name)
        if (aborting) binding.activity.finish()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) = attach(binding, "attach")
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        attach(binding, "reattach")

    override fun onDetachedFromActivityForConfigChanges() {
        host = null
        events.add("configDetach")
    }

    override fun onDetachedFromActivity() {
        host = null
        events.add("detach")
        // Do not mutate the plugin registry during its detach iteration.
        if (aborting) Handler(Looper.getMainLooper()).post { dispose() }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        events.add("engineAttach")
        delivery = EventChannel(binding.binaryMessenger, "forge.test/stale").also {
            it.setStreamHandler(DelayedSinkControl())
        }
        worker = MethodChannel(binding.binaryMessenger, "forge.test/owner").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "level" -> {
                        latestLevel = call.arguments as Int
                        if (firstLevel == null) firstLevel = latestLevel
                    }
                    "isolated" -> isolated = true
                    "failure" -> failure = call.arguments as String
                    else -> { result.notImplemented(); return@setMethodCallHandler }
                }
                result.success(null)
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        delivery?.setStreamHandler(null)
        delivery = null
        worker?.setMethodCallHandler(null)
        worker = null
        events.add("engineDetach")
    }

    private fun launch(main: MainActivity, handle: Long) {
        check(engine == null)
        aborting = false
        events.clear()
        isolated = false
        firstLevel = null
        latestLevel = null
        failure = null
        val info = checkNotNull(FlutterCallbackInformation.lookupCallbackInformation(handle))
        val child = FlutterEngine(main.applicationContext, null, false)
        engine = child
        child.plugins.add(FlutterBatteryPlugin())
        child.plugins.add(this)
        val bundle = FlutterInjector.instance().flutterLoader().findAppBundlePath()
        child.dartExecutor.executeDartCallback(DartExecutor.DartCallback(main.assets, bundle, info))
        main.startActivity(Intent(main, ResourceHost::class.java))
    }

    fun command(main: MainActivity, call: MethodCall, result: MethodChannel.Result) {
        when (call.argument<String>("op")) {
            "launch" -> launch(main, checkNotNull(call.argument<Number>("handle")).toLong())
            "recreate" -> checkNotNull(host).recreate()
            "finish" -> checkNotNull(host).finish()
            "abort" -> dispose()
            "destroy" -> {
                check(host == null)
                checkNotNull(engine).destroy()
                engine = null
            }
            "read" -> Unit
            else -> { result.notImplemented(); return }
        }
        result.success(mapOf(
            "active" to receivers.size,
            "opens" to registrations,
            "closes" to releases,
            "peak" to peak,
            "activity" to host?.let { System.identityHashCode(it) },
            "focused" to (host?.hasWindowFocus() == true),
            "mainFocused" to main.hasWindowFocus(),
            "engine" to engine?.let { System.identityHashCode(it) },
            "events" to events.toList(),
            "initial" to firstLevel,
            "level" to latestLevel,
            "isolated" to isolated,
            "failure" to failure
        ))
    }

    fun dispose() {
        aborting = true
        val activity = host
        if (activity != null) {
            activity.finish()
        } else {
            val child = engine
            engine = null
            child?.destroy()
        }
    }
}

// Synthetic transport control, separate from the real battery channel.
// Deliberately retain the first sink until its replacement starts listening.
private class DelayedSinkControl : EventChannel.StreamHandler {
    private var previous: EventChannel.EventSink? = null
    private var cancelled = false

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        if (arguments == "old") {
            previous = events
            events.success("ready")
            return
        }
        check(cancelled && arguments == "new")
        val old = checkNotNull(previous)
        previous = null
        old.success("stale")
        old.error("STALE", "late error", null)
        old.endOfStream()
        events.success("fresh")
    }

    override fun onCancel(arguments: Any?) {
        cancelled = true
    }
}
