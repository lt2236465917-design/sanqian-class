import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:scoped_model/scoped_model.dart';

import 'generated/l10n.dart';
import 'Models/PersonalSchedule.dart';
import 'Models/WidgetLaunchTarget.dart';
import 'Pages/Personal/PersonalHomeView.dart';
import 'Pages/Personal/Widgets/ColdStartMascotSplash.dart';
import 'Resources/Constant.dart';
import 'Resources/PersonalTheme.dart';
import 'Utils/States/MainState.dart';
import 'Utils/InitUtil.dart';

void main() {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  // Android keeps the launch screen until the first frame is allowed.
  // iOS must draw immediately: deferring the frame holds the white system card.
  if (Platform.isAndroid) {
    FlutterNativeSplash.preserve(widgetsBinding: binding);
  }
  final startupInitialization = InitUtil.initialize();
  if (Platform.isAndroid) {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        systemNavigationBarColor: Colors.transparent,
        statusBarColor: Colors.transparent,
      ),
    );
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
  runApp(
    MyApp(
      0,
      Constant.themeModeList[0],
      '',
      startupInitialization: startupInitialization,
    ),
  );
}

class MyApp extends StatefulWidget {
  final int themeIndex;
  final ThemeMode themeMode;
  final String themeCustom;
  final Future<PersonalSchedule> Function()? scheduleLoader;
  final DateTime Function()? clock;
  final Future<void>? startupInitialization;

  const MyApp(
    this.themeIndex,
    this.themeMode,
    this.themeCustom, {
    super.key,
    this.scheduleLoader,
    this.clock,
    this.startupInitialization,
  });

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final MainStateModel _model;
  final _navigatorKey = GlobalKey<NavigatorState>();
  static const _widgetChannel = MethodChannel('sanqian/widget');
  static const _mascotSplashChannel = MethodChannel('sanqian/mascot_splash');
  bool _startupReady = false;
  bool _launchReady = false;
  bool _fromWidget = false;
  final _widgetTarget = ValueNotifier<WidgetLaunchTarget?>(null);

  @override
  void initState() {
    super.initState();
    _model = MainStateModel();
    final themeReady = _model.initThemeState().catchError((Object _) {
      // A preference failure must not prevent the timetable from opening.
    });
    final initialization = widget.startupInitialization;
    if (initialization == null) {
      _startupReady = true;
    } else {
      initialization.then<void>(
        (_) {
          if (mounted) setState(() => _startupReady = true);
        },
        onError: (Object error, StackTrace stackTrace) {
          debugPrint('App startup initialization failed: $error');
          if (mounted) setState(() => _startupReady = true);
        },
      );
    }
    if (Platform.isIOS) {
      _mascotSplashChannel.setMethodCallHandler((call) async {
        if (call.method == 'releaseFirstFrame') {
          FlutterNativeSplash.remove();
        }
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_startNativeMascotPlayback());
      });
      // Native dismiss also releases the frame. This only covers a missed call.
      unawaited(
        Future<void>.delayed(
          const Duration(seconds: 12),
          FlutterNativeSplash.remove,
        ),
      );
    }
    if (Platform.isAndroid || Platform.isIOS) {
      _widgetChannel.setMethodCallHandler((call) async {
        if (call.method == 'openSchedule') _receiveWidgetTarget(call.arguments);
      });
      unawaited(_prepareLaunch(themeReady));
    }
  }

  Future<void> _prepareLaunch(Future<void> themeReady) async {
    try {
      final target = await _widgetChannel
          .invokeMethod<String>('getInitialTarget')
          .timeout(const Duration(seconds: 2));
      if (mounted && target != null) _receiveWidgetTarget(target);
      await themeReady.timeout(const Duration(seconds: 2));
    } catch (_) {
      // A missing or delayed bridge should never leave the launch poster up.
    } finally {
      if (mounted && Platform.isAndroid) setState(() => _launchReady = true);
    }
  }

  Future<void> _removeAndroidPoster() async {
    FlutterNativeSplash.remove();
    try {
      await const MethodChannel(
        'sanqian/mascot_bridge',
      ).invokeMethod<void>('flutterPosterReady');
    } on PlatformException {
      // The native overlay has its own timeout.
    } on MissingPluginException {
      // No native overlay.
    }
  }

  void _receiveWidgetTarget(Object? raw) {
    final target = WidgetLaunchTarget.parse(raw ?? 'ncs://schedule');
    if (!mounted || target == null) return;
    if (!_fromWidget) setState(() => _fromWidget = true);
    // Never discard a draft or dismiss an in-flight write on a widget tap.
    var blocked = false;
    _navigatorKey.currentState?.popUntil((route) {
      if (route.isFirst) return true;
      blocked = route.popDisposition == RoutePopDisposition.doNotPop;
      return blocked;
    });
    if (blocked) return;
    _widgetTarget.value = target;
  }

  Future<void> _startNativeMascotPlayback() async {
    try {
      await _mascotSplashChannel.invokeMethod<void>('startPlayback');
    } catch (error) {
      debugPrint('Unable to start native mascot splash: $error');
      FlutterNativeSplash.remove();
    }
  }

  @override
  void dispose() {
    if (Platform.isAndroid || Platform.isIOS) {
      _widgetChannel.setMethodCallHandler(null);
    }
    if (Platform.isIOS) _mascotSplashChannel.setMethodCallHandler(null);
    _widgetTarget.dispose();
    super.dispose();
  }

  Widget _home(MainStateModel model) {
    const loading = Scaffold(
      body: Center(child: CircularProgressIndicator.adaptive()),
    );
    final page = _startupReady
        ? PersonalHomeView(
            cardBackground: model.cardBackground,
            widgetTarget: _widgetTarget,
            loader: widget.scheduleLoader,
            clock: widget.clock,
          )
        : loading;
    if (!Platform.isAndroid || widget.startupInitialization == null) {
      return page;
    }
    if (!_launchReady) return loading;
    return ColdStartMascotSplash(
      enabled: model.launchAnimation && !_fromWidget,
      sound: model.launchSound,
      onNativeSplashReady: _removeAndroidPoster,
      child: page,
    );
  }

  @override
  Widget build(BuildContext context) => ScopedModel<MainStateModel>(
    model: _model,
    child: ScopedModelDescendant<MainStateModel>(
      builder: (context, child, model) => MaterialApp(
        navigatorKey: _navigatorKey,
        debugShowCheckedModeBanner: false,
        title: personalAppName,
        locale: const Locale('zh', 'CN'),
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        theme: personalTheme(Brightness.light),
        darkTheme: personalTheme(Brightness.dark),
        themeMode: model.themeMode ?? widget.themeMode,
        home: _home(model),
      ),
    ),
  );
}
