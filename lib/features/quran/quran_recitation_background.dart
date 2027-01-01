import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';

import 'audioplayers_engine.dart';
import 'quran_models.dart';
import 'quran_recitation_contracts.dart';
import 'quran_recitation_controller.dart';

/// معالج الوسائط في الخلفية وعلى شاشة القفل مع إشعار الوسائط وأزرار السماعة.
class QuranRecitationAudioHandler extends BaseAudioHandler with SeekHandler {
  QuranRecitationAudioHandler(this.controller) {
    controller.addListener(_syncFromController);
    _syncFromController();
  }

  final QuranRecitationController controller;
  int? _lastMediaSurah;
  String? _lastMediaTitle;
  Duration? _lastMediaDuration;

  void _syncFromController() {
    final surahNum = controller.surahNumber;
    final rawName = controller.surahName.trim();
    final title =
        'سورة ${rawName.isNotEmpty ? rawName : QuranSurahNames.nameFor(surahNum)}';
    final state = controller.playback;
    final duration = state.duration > Duration.zero ? state.duration : null;

    if (_lastMediaSurah != surahNum ||
        _lastMediaTitle != title ||
        _lastMediaDuration != duration) {
      _lastMediaSurah = surahNum;
      _lastMediaTitle = title;
      _lastMediaDuration = duration;
      mediaItem.add(
        MediaItem(
          id: 'surah_$surahNum',
          title: title,
          artist: QuranFoundationRecitationSource.reciterShortName,
          album: 'القرآن الكريم',
          duration: duration,
        ),
      );
    }

    final isPlaying = state.status == RecitationPlaybackStatus.playing;
    final isLoading = state.status == RecitationPlaybackStatus.loading;
    final processingState = switch (state.status) {
      RecitationPlaybackStatus.loading => AudioProcessingState.loading,
      RecitationPlaybackStatus.playing ||
      RecitationPlaybackStatus.paused =>
        AudioProcessingState.ready,
      RecitationPlaybackStatus.error => AudioProcessingState.error,
      RecitationPlaybackStatus.idle => AudioProcessingState.idle,
    };

    playbackState.add(
      PlaybackState(
        controls: <MediaControl>[
          MediaControl.skipToPrevious,
          if (isPlaying || isLoading) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: const <MediaAction>{
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.playPause,
          MediaAction.play,
          MediaAction.pause,
          MediaAction.stop,
          MediaAction.skipToPrevious,
          MediaAction.skipToNext,
        },
        androidCompactActionIndices: const <int>[0, 1, 2],
        processingState: processingState,
        playing: isPlaying,
        updatePosition: state.position,
        bufferedPosition: state.position,
        speed: 1.0,
      ),
    );
  }

  @override
  Future<void> play() => controller.play();

  @override
  Future<void> pause() => controller.pause();

  @override
  Future<void> stop() async {
    await controller.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => controller.seek(position);

  @override
  Future<void> skipToPrevious() => controller.previousSurah();

  @override
  Future<void> skipToNext() => controller.nextSurah();

  @override
  Future<void> onTaskRemoved() async {
    if (!controller.isPlaying) {
      await stop();
    }
  }

  void detach() {
    controller.removeListener(_syncFromController);
  }
}

/// خدمة مشتركة على مستوى التطبيق لإدارة مشغّل التلاوة في الخلفية وجلسة الصوت.
class QuranRecitationService {
  QuranRecitationService._();

  static final QuranRecitationService instance = QuranRecitationService._();

  QuranRecitationController? _controller;
  QuranRecitationAudioHandler? _handler;
  Future<QuranRecitationController>? _initFuture;
  AudioSession? _audioSession;
  StreamSubscription<void>? _noisySub;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;

  QuranRecitationController? get activeController => _controller;

  Future<QuranRecitationController> ensureController({
    required int initialSurahNumber,
    required String initialSurahName,
  }) async {
    final existing = _controller;
    if (existing != null) {
      if (!existing.isActive) {
        await existing.switchSurah(
          initialSurahNumber,
          surahName: initialSurahName,
        );
      }
      return existing;
    }

    final pending = _initFuture;
    if (pending != null) {
      return pending;
    }

    final future = _initialize(
      initialSurahNumber: initialSurahNumber,
      initialSurahName: initialSurahName,
    );
    _initFuture = future;
    try {
      return await future;
    } finally {
      _initFuture = null;
    }
  }

  Future<void> _setupAudioSession(QuranRecitationController controller) async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      _audioSession = session;
      await _noisySub?.cancel();
      await _interruptionSub?.cancel();
      _noisySub = session.becomingNoisyEventStream.listen((_) {
        unawaited(controller.handleBecomingNoisy());
      });
      _interruptionSub = session.interruptionEventStream.listen((event) {
        unawaited(
          controller.handleAudioInterruption(
            begin: event.begin,
            duck: event.type == AudioInterruptionType.duck,
          ),
        );
      });
    } catch (_) {
      // في بيئات الاختبار أو المنصات غير المدعومة يستمر التشغيل بدون audio_session.
    }
  }

  Future<QuranRecitationController> _initialize({
    required int initialSurahNumber,
    required String initialSurahName,
  }) async {
    final controller = QuranRecitationController(
      surahNumber: initialSurahNumber,
      surahName: initialSurahName,
      source: const QuranFoundationRecitationSource(),
      engine: AudioplayersQuranEngine(),
      onBeforePlay: () async {
        await _audioSession?.setActive(true);
      },
      onAfterStop: () async {
        await _audioSession?.setActive(false);
      },
    );

    await _setupAudioSession(controller);

    try {
      final handler = await AudioService.init(
        builder: () => QuranRecitationAudioHandler(controller),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.dawhatalwilayah.recitation',
          androidNotificationChannelName: 'تلاوة القرآن الكريم',
          androidNotificationChannelDescription:
              'التحكم في تشغيل التلاوة في الخلفية وعلى شاشة القفل',
          androidNotificationIcon: 'mipmap/ic_launcher',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
        ),
      );
      _handler = handler;
    } catch (_) {
      // Fallback آمن إذا لم تكن خدمة الخلفية متاحة (مثل اختبارات الويدجت أو سطح المكتب).
      _handler = null;
    }

    _controller = controller;
    return controller;
  }

  Future<void> stopAndRelease() async {
    final handler = _handler;
    final controller = _controller;
    _handler = null;
    _controller = null;
    handler?.detach();
    await _noisySub?.cancel();
    _noisySub = null;
    await _interruptionSub?.cancel();
    _interruptionSub = null;
    if (handler != null) {
      await handler.stop();
    } else if (controller != null) {
      await controller.stop();
    }
    controller?.dispose();
  }
}
