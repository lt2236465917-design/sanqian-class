package love.sanqian.schedule;

import android.animation.ValueAnimator;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.ViewGroup;
import android.widget.ImageView;
import androidx.annotation.NonNull;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.FlutterEngineCache;
import io.flutter.plugin.common.MethodChannel;


public class MainActivity extends FlutterActivity {
    private static final String ENGINE_ID = "sanqian.main";
    private static final String MASCOT_BRIDGE_CHANNEL = "sanqian/mascot_bridge";
    /** Set once the opening poster has been removed. A later Activity recreate must not cover the UI with it. */
    private static boolean openingPosterDismissed;
    private MethodChannel mascotBridgeChannel;
    private MethodChannel scheduleWidgetChannel;
    private static boolean widgetBridgeReady;
    private MethodChannel settingsChannel;
    private ImageView mascotBridge;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // The platform splash icon is a fixed circle and cannot match the
            // video. Drop it as soon as this window can draw the large logo.
            getSplashScreen().setOnExitAnimationListener(view -> view.remove());
        }
        final boolean fromWidget = widgetTarget(getIntent()) != null;
        super.onCreate(savedInstanceState);
        if (widgetBridgeReady) deliverWidgetTarget();
        if (!openingPosterDismissed && !fromWidget && shouldShowPoster()) {
            installMascotBridge();
        }
    }

    @Override
    protected void onDestroy() {
        removeMascotBridge();
        if (mascotBridgeChannel != null) mascotBridgeChannel.setMethodCallHandler(null);
        if (scheduleWidgetChannel != null) scheduleWidgetChannel.setMethodCallHandler(null);
        if (settingsChannel != null) settingsChannel.setMethodCallHandler(null);
        super.onDestroy();
    }

    /**
     * The school portal sits on top of this Activity. Android can destroy the
     * stopped host while that page is open. Reuse the engine so returning from
     * 「读取并识别」does not rerun Dart and replay the opening animation.
     */
    @Override
    public FlutterEngine provideFlutterEngine(@NonNull Context context) {
        return FlutterEngineCache.getInstance().get(ENGINE_ID);
    }

    @Override
    public boolean shouldDestroyEngineWithHost() {
        return false;
    }

    @Override
    public boolean shouldRestoreAndSaveState() {
        // Restoration would push the saved snapshot into the still-running
        // isolate and replace the page that is waiting for the timetable.
        return false;
    }

    @Override
    protected void onNewIntent(@NonNull Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        if (widgetTarget(intent) != null) removeMascotBridge();
        if (widgetBridgeReady) deliverWidgetTarget();
    }

    private static String widgetTarget(Intent intent) {
        if (intent == null) return null;
        android.net.Uri uri = intent.getData();
        boolean widgetUrl = uri != null && "ncs".equals(uri.getScheme()) && "schedule".equals(uri.getHost());
        if (widgetUrl) return uri.toString();
        return intent.getBooleanExtra(ScheduleWidgetUpdater.EXTRA_OPEN_SCHEDULE, false)
                ? "ncs://schedule" : null;
    }

    private String consumeWidgetTarget() {
        Intent intent = getIntent();
        String target = widgetTarget(intent);
        if (target == null) return null;
        intent.removeExtra(ScheduleWidgetUpdater.EXTRA_OPEN_SCHEDULE);
        intent.setData(null);
        return target;
    }

    private void deliverWidgetTarget() {
        if (scheduleWidgetChannel == null) return;
        String target = consumeWidgetTarget();
        if (target != null) scheduleWidgetChannel.invokeMethod("openSchedule", target);
    }

    private boolean shouldShowPoster() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !ValueAnimator.areAnimatorsEnabled()) {
            return false;
        }
        // Same legacy shared_preferences store used by ThemeStateModel.
        try {
            return getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
                    .getBoolean("flutter.showLaunchAnimation", true);
        } catch (ClassCastException invalidPreference) {
            return false;
        }
    }

    private void installMascotBridge() {
        // Fit the source once. A scaled window background would retain another
        // full-width bitmap for the entire lifetime of the activity.
        ImageView poster = new ImageView(this);
        poster.setBackgroundColor(Color.WHITE);
        poster.setScaleType(ImageView.ScaleType.FIT_CENTER);
        poster.setImageResource(R.drawable.mascot_splash_icon);
        ((ViewGroup) getWindow().getDecorView()).addView(
                poster,
                new ViewGroup.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT));
        mascotBridge = poster;
        mainHandler.postDelayed(this::removeMascotBridge, 12000);
    }

    private void removeMascotBridge() {
        openingPosterDismissed = true;
        mainHandler.removeCallbacksAndMessages(null);
        if (mascotBridge == null) return;
        ViewGroup parent = (ViewGroup) mascotBridge.getParent();
        if (parent != null) parent.removeView(mascotBridge);
        mascotBridge.setImageDrawable(null);
        mascotBridge = null;
    }

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        FlutterEngineCache.getInstance().put(ENGINE_ID, flutterEngine);
        mascotBridgeChannel = new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), MASCOT_BRIDGE_CHANNEL);
        mascotBridgeChannel.setMethodCallHandler((call, result) -> {
            if ("flutterPosterReady".equals(call.method)) {
                removeMascotBridge();
                result.success(null);
            } else {
                result.notImplemented();
            }
        });
        if (!flutterEngine.getPlugins().has(ScheduleImportPlugin.class)) {
            flutterEngine.getPlugins().add(new ScheduleImportPlugin());
        }
        scheduleWidgetChannel = new MethodChannel(
            flutterEngine.getDartExecutor().getBinaryMessenger(),
            "sanqian/widget"
        );
        scheduleWidgetChannel.setMethodCallHandler((call, result) -> {
            if ("getInitialTarget".equals(call.method)) {
                widgetBridgeReady = true;
                result.success(consumeWidgetTarget());
            } else { result.notImplemented(); }
        });
        settingsChannel = new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), "sanqian/settings");
        settingsChannel.setMethodCallHandler((call, result) -> {
            if (call.method.equals("openAppSettings")) {
                try {
                    startActivity(new android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        android.net.Uri.parse("package:" + getPackageName())));
                    result.success(true);
                } catch (Exception error) { result.success(false); }
            } else { result.notImplemented(); }
        });
    }

//    @Override
//    public void configureFlutterEngine(FlutterEngine flutterEngine) {
//        GeneratedPluginRegistrant.registerWith(flutterEngine);
//    }
//
//    @Override
//    protected void onCreate(Bundle savedInstanceState) {
//        super.onCreate(savedInstanceState);
//        android.util.Log.i("UMLog", "onCreate@MainActivity");
//    }
//
//    @Override
//    protected void onPause() {
//        super.onPause();
//        MobclickAgent.onPause(this);
//        android.util.Log.i("UMLog", "onPause@MainActivity");
//    }
//
//    @Override
//    protected void onResume() {
//        super.onResume();
//        MobclickAgent.onResume(this);
//        android.util.Log.i("UMLog", "onResume@MainActivity");
//    }
}
