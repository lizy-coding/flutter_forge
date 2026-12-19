package com.forge.appinfo;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

public final class ForgeStoreUpdatePlugin implements FlutterPlugin, ActivityAware,
        MethodChannel.MethodCallHandler {
    private Activity activity;
    private MethodChannel channel;

    @Override public void onAttachedToEngine(FlutterPluginBinding binding) {
        channel = new MethodChannel(binding.getBinaryMessenger(), "forge_app_info/store_update");
        channel.setMethodCallHandler(this);
    }

    @Override public void onDetachedFromEngine(FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
        channel = null;
        activity = null;
    }

    @Override public void onAttachedToActivity(ActivityPluginBinding binding) {
        activity = binding.getActivity();
    }

    @Override public void onDetachedFromActivity() { activity = null; }
    @Override public void onDetachedFromActivityForConfigChanges() { activity = null; }
    @Override public void onReattachedToActivityForConfigChanges(ActivityPluginBinding binding) {
        onAttachedToActivity(binding);
    }

    @Override public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        boolean open = "openUpdate".equals(call.method);
        if (!open && !"canUpdate".equals(call.method)) {
            result.notImplemented();
            return;
        }
        Activity host = activity;
        if (host == null || host.isFinishing() || host.isDestroyed()
                || !("vivo".equalsIgnoreCase(Build.MANUFACTURER)
                || "vivo".equalsIgnoreCase(Build.BRAND) || "iQOO".equalsIgnoreCase(Build.BRAND))) {
            result.success(false);
            return;
        }
        // Full release only. The store owns confirmation and installation.
        Uri uri = new Uri.Builder().scheme("market").authority("details")
                .appendQueryParameter("id", host.getPackageName())
                .appendQueryParameter("th_name", "self_update")
                .appendQueryParameter("th_update_half", "1")
                .appendQueryParameter("th_update_delay", "1").build();
        Intent intent = new Intent(Intent.ACTION_VIEW, uri).setPackage("com.bbk.appstore");
        try {
            if (intent.resolveActivity(host.getPackageManager()) == null) {
                result.success(false);
                return;
            }
            if (open) host.startActivity(intent);
        } catch (RuntimeException unavailable) {
            result.success(false);
            return;
        }
        result.success(true);
    }
}
