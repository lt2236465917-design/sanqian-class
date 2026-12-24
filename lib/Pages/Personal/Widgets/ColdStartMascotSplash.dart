import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

class ColdStartMascotSplash extends StatefulWidget {
  final Widget child;
  final VoidCallback? onNativeSplashReady;
  final bool enabled;
  final bool sound;

  const ColdStartMascotSplash({
    super.key,
    required this.child,
    this.onNativeSplashReady,
    this.enabled = true,
    this.sound = true,
  });

  @override
  State<ColdStartMascotSplash> createState() => _ColdStartMascotSplashState();
}

class _ColdStartMascotSplashState extends State<ColdStartMascotSplash>
    with WidgetsBindingObserver {
  static const _videoAsset = 'res/mascot/cold-start-splash.mp4';
  static const _posterAsset = 'res/mascot/cold-start-splash-poster.png';
  static const _posterHold = Duration(milliseconds: 500);

  VideoPlayerController? _videoController;

  Timer? _finishTimer;
  Timer? _posterHoldTimer;
  bool _showSplash = true;
  bool _videoReady = false;
  bool _posterHoldElapsed = false;
  bool _showVideo = false;
  bool _playbackStartScheduled = false;
  bool _playbackStarted = false;
  bool _hasBeenResumed = false;
  bool _nativeSplashRemoved = false;
  bool _animationFailed = false;
  bool _playbackFinished = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _hasBeenResumed =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _removeNativeSplash();
      if (!_showSplash) return;
      _posterHoldTimer = Timer(_posterHold, () {
        _posterHoldElapsed = true;
        _revealVideoIfReady();
      });
    });
  }

  Future<void> _initializeVideo(VideoPlayerController controller) async {
    try {
      await controller.initialize().timeout(const Duration(seconds: 4));
      if (!mounted || !_showSplash) return;
      await controller.setVolume(widget.sound ? 1 : 0);
      if (!mounted || !_showSplash) return;
      controller.addListener(_onVideoValueChanged);

      setState(() => _videoReady = true);
      _revealVideoIfReady();
    } catch (error, stackTrace) {
      _onAnimationError(error, stackTrace);
    }
  }

  Future<void> _startVideoPlayback() async {
    try {
      final controller = _videoController!;
      final playback = controller.play();
      _playbackStarted = true;
      final duration = controller.value.duration;
      if (duration > Duration.zero) {
        _finishTimer = Timer(duration + const Duration(milliseconds: 300), () {
          if (mounted) _finishAnimation();
        });
      } else {
        _finishTimer = Timer(const Duration(seconds: 4), _dismiss);
      }
      _removeNativeSplash();
      await playback;
    } catch (error, stackTrace) {
      _onAnimationError(error, stackTrace);
    }
  }

  void _revealVideoIfReady() {
    if (!mounted || !_showSplash || _showVideo) return;
    if (!_posterHoldElapsed || !_videoReady) return;
    setState(() => _showVideo = true);
    _schedulePlaybackAfterVideoLayerMounts();
  }

  void _schedulePlaybackAfterVideoLayerMounts() {
    if (_playbackStartScheduled) return;
    _playbackStartScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_showSplash) return;
      unawaited(_startVideoPlayback());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) {
      _showSplash = false;
      _stopVideo();
    } else if (_showSplash && _videoController == null) {
      final controller = VideoPlayerController.asset(
        _videoAsset,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _videoController = controller;
      unawaited(_initializeVideo(controller));
    }
  }

  @override
  void didUpdateWidget(ColdStartMascotSplash oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _showSplash) {
      _showSplash = false;
      _stopVideo();
    }
  }

  void _onVideoValueChanged() {
    if (!_showSplash || !_playbackStarted || _playbackFinished) return;
    final value = _videoController!.value;
    if (value.hasError) {
      _onAnimationError(value.errorDescription ?? 'Video error', null);
      return;
    }
    if (!value.isInitialized || value.isBuffering) return;

    final duration = value.duration;
    final endThreshold = duration - const Duration(milliseconds: 80);
    if (duration > Duration.zero && value.position >= endThreshold) {
      _playbackFinished = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _finishAnimation();
      });
    }
  }

  void _onAnimationError(Object error, StackTrace? stackTrace) {
    if (_animationFailed || !mounted || !_showSplash) return;
    _animationFailed = true;
    debugPrint('Unable to play cold-start splash animation: $error');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _dismiss();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _finishAnimation() => _dismiss();

  void _removeNativeSplash() {
    if (_nativeSplashRemoved) return;
    _nativeSplashRemoved = true;
    widget.onNativeSplashReady?.call();
  }

  void _stopVideo() {
    _posterHoldTimer?.cancel();
    _finishTimer?.cancel();
    final controller = _videoController;
    _videoController = null;
    if (controller == null) return;
    controller.removeListener(_onVideoValueChanged);
    unawaited(controller.dispose().catchError((Object _) {}));
  }

  void _dismiss() {
    if (!mounted || !_showSplash) return;
    _removeNativeSplash();
    setState(() => _showSplash = false);
    _stopVideo();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _hasBeenResumed = true;
      return;
    }

    if (_hasBeenResumed &&
        (state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached)) {
      _dismiss();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopVideo();
    super.dispose();
  }

  Widget _square(Widget child) => Positioned.fill(
    child: Center(child: AspectRatio(aspectRatio: 1, child: child)),
  );

  Widget _poster() => _square(
    Image.asset(
      _posterAsset,
      key: const ValueKey('cold-start-mascot-poster'),
      fit: BoxFit.contain,
      gaplessPlayback: true,
    ),
  );

  Widget _video() => _square(
    VideoPlayer(
      _videoController!,
      key: const ValueKey('cold-start-mascot-video'),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(excluding: _showSplash, child: widget.child),
        if (_showSplash)
          Positioned.fill(
            key: const ValueKey('cold-start-mascot-splash'),
            child: Semantics(
              button: true,
              label: '跳过开屏动画',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _dismiss,
                child: ColoredBox(
                  color: Colors.white,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _poster(),
                      if (_showVideo && _videoReady) _video(),
                      SafeArea(
                        child: Align(
                          alignment: Alignment.topRight,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4, right: 8),
                            child: TextButton(
                              key: const ValueKey('skip-cold-start-splash'),
                              onPressed: _dismiss,
                              child: const Text('跳过'),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
