import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'quran_recitation_contracts.dart';

/// متحكّم تشغيل التلاوة عبر الإنترنت (سورة كاملة لكل ملف، بدون تنزيل).
class QuranRecitationController extends ChangeNotifier {
  QuranRecitationController({
    required int surahNumber,
    String surahName = '',
    QuranRecitationSource? source,
    QuranAudioEngine? engine,
    this.onChangeSurah,
  })  : _surahNumber = surahNumber.clamp(1, 114),
        _surahName = surahName,
        _source = source ?? const QuranFoundationRecitationSource(),
        _engine = engine ?? const NoOpAudioEngine() {
    _positionSub = _engine.onPositionChanged.listen(_handlePositionChanged);
    _durationSub = _engine.onDurationChanged.listen(_handleDurationChanged);
    _completeSub = _engine.onComplete.listen((_) => _handleComplete());
  }

  final QuranRecitationSource _source;
  final QuranAudioEngine _engine;

  /// رد نداء اختياري لمزامنة السورة المعروضة عند ضغط السابقة/التالية داخل المشغّل.
  /// يُعيد اسم السورة إن وُجد لتحديث العنوان داخل المشغّل.
  final Future<String?> Function(int surahNumber)? onChangeSurah;

  final Map<int, String> _urlCache = <int, String>{};
  int _surahNumber;
  String _surahName;
  RecitationPlaybackState _playback = RecitationPlaybackState.initial;
  bool _hasLoadedCurrentUrl = false;
  int _loadOpId = 0;
  bool _disposed = false;

  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<void>? _completeSub;

  int get surahNumber => _surahNumber;
  String get surahName => _surahName;
  QuranRecitationSource get source => _source;
  RecitationPlaybackState get playback => _playback;

  bool get isSourceEnabled => _source.info.isEnabled;
  bool get isPlaying => _playback.status == RecitationPlaybackStatus.playing;
  bool get isLoading => _playback.status == RecitationPlaybackStatus.loading;
  bool get canGoPrevious => _surahNumber > 1;
  bool get canGoNext => _surahNumber < 114;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _handlePositionChanged(Duration position) {
    if (_disposed || _playback.status == RecitationPlaybackStatus.error) {
      return;
    }
    final clamped = position < Duration.zero ? Duration.zero : position;
    if (clamped == _playback.position) {
      return;
    }
    _playback = _playback.copyWith(position: clamped);
    _safeNotify();
  }

  void _handleDurationChanged(Duration duration) {
    if (_disposed) {
      return;
    }
    final clamped = duration < Duration.zero ? Duration.zero : duration;
    if (clamped == _playback.duration) {
      return;
    }
    _playback = _playback.copyWith(duration: clamped);
    _safeNotify();
  }

  void _handleComplete() {
    if (_disposed) {
      return;
    }
    _hasLoadedCurrentUrl = false;
    _playback = _playback.copyWith(
      status: RecitationPlaybackStatus.idle,
      position: Duration.zero,
      errorKind: RecitationErrorKind.none,
    );
    _safeNotify();
  }

  RecitationErrorKind _classifyError(Object error) {
    if (error is RecitationException) {
      return error.kind;
    }
    if (error is SocketException ||
        error is HandshakeException ||
        error is HttpException ||
        error is TimeoutException) {
      return RecitationErrorKind.networkUnavailable;
    }
    return RecitationErrorKind.unknown;
  }

  Future<void> togglePlayPause() async {
    if (_playback.status == RecitationPlaybackStatus.playing ||
        _playback.status == RecitationPlaybackStatus.loading) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> play() async {
    if (_disposed) {
      return;
    }
    if (!isSourceEnabled) {
      _playback = _playback.copyWith(
        status: RecitationPlaybackStatus.error,
        errorKind: RecitationErrorKind.sourceUnavailable,
      );
      _safeNotify();
      return;
    }

    if (_playback.status == RecitationPlaybackStatus.playing) {
      return;
    }

    if (_playback.status == RecitationPlaybackStatus.paused &&
        _hasLoadedCurrentUrl) {
      final opId = ++_loadOpId;
      try {
        await _engine.resume();
        if (_disposed || opId != _loadOpId) {
          return;
        }
        _playback = _playback.copyWith(
          status: RecitationPlaybackStatus.playing,
          errorKind: RecitationErrorKind.none,
        );
        _safeNotify();
      } catch (e) {
        if (_disposed || opId != _loadOpId) {
          return;
        }
        _hasLoadedCurrentUrl = false;
        _playback = _playback.copyWith(
          status: RecitationPlaybackStatus.error,
          errorKind: _classifyError(e),
        );
        _safeNotify();
      }
      return;
    }

    await _loadAndPlayCurrentSurah();
  }

  Future<void> retry() async {
    if (_disposed) {
      return;
    }
    _urlCache.remove(_surahNumber);
    _hasLoadedCurrentUrl = false;
    await _loadAndPlayCurrentSurah();
  }

  Future<void> _loadAndPlayCurrentSurah() async {
    final targetSurah = _surahNumber;
    final opId = ++_loadOpId;
    _playback = _playback.copyWith(
      status: RecitationPlaybackStatus.loading,
      errorKind: RecitationErrorKind.none,
    );
    _safeNotify();

    try {
      var url = _urlCache[targetSurah];
      if (url == null) {
        url = await _source.resolveAudioUrl(targetSurah);
        if (_disposed || opId != _loadOpId || _surahNumber != targetSurah) {
          return;
        }
        final validated = validateHttpsAudioUrl(url);
        if (validated == null) {
          throw const RecitationException(
            RecitationErrorKind.invalidAudioUrl,
            'Non-HTTPS audio URL rejected',
          );
        }
        url = validated;
        _urlCache[targetSurah] = url;
      }

      await _engine.playUrl(url);
      if (_disposed || opId != _loadOpId || _surahNumber != targetSurah) {
        return;
      }
      _hasLoadedCurrentUrl = true;
      _playback = _playback.copyWith(
        status: RecitationPlaybackStatus.playing,
        errorKind: RecitationErrorKind.none,
      );
      _safeNotify();
    } catch (e) {
      if (_disposed || opId != _loadOpId) {
        return;
      }
      _urlCache.remove(targetSurah);
      _hasLoadedCurrentUrl = false;
      _playback = _playback.copyWith(
        status: RecitationPlaybackStatus.error,
        errorKind: _classifyError(e),
      );
      _safeNotify();
    }
  }

  Future<void> pause() async {
    if (_disposed) {
      return;
    }
    final wasLoading = _playback.status == RecitationPlaybackStatus.loading;
    final opId = ++_loadOpId;
    if (wasLoading) {
      _hasLoadedCurrentUrl = false;
      _playback = _playback.copyWith(
        status: RecitationPlaybackStatus.idle,
        errorKind: RecitationErrorKind.none,
      );
      _safeNotify();
      try {
        await _engine.stop();
      } catch (_) {
        // تجاهل أخطاء الإيقاف عند إلغاء التحميل.
      }
      return;
    }

    if (_playback.status != RecitationPlaybackStatus.playing) {
      return;
    }
    try {
      await _engine.pause();
      if (_disposed || opId != _loadOpId) {
        return;
      }
      _playback = _playback.copyWith(
        status: RecitationPlaybackStatus.paused,
        errorKind: RecitationErrorKind.none,
      );
      _safeNotify();
    } catch (e) {
      if (_disposed || opId != _loadOpId) {
        return;
      }
      _playback = _playback.copyWith(
        status: RecitationPlaybackStatus.error,
        errorKind: _classifyError(e),
      );
      _safeNotify();
    }
  }

  Future<void> stop() async {
    if (_disposed) {
      return;
    }
    ++_loadOpId;
    _hasLoadedCurrentUrl = false;
    _playback = RecitationPlaybackState.initial;
    _safeNotify();
    try {
      await _engine.stop();
    } catch (_) {
      // تجاهل أخطاء الإيقاف عند إغلاق الشاشة.
    }
  }

  Future<void> seek(Duration position) async {
    if (_disposed || !_hasLoadedCurrentUrl) {
      return;
    }
    var target = position < Duration.zero ? Duration.zero : position;
    if (_playback.duration > Duration.zero && target > _playback.duration) {
      target = _playback.duration;
    }
    _playback = _playback.copyWith(position: target);
    _safeNotify();
    try {
      await _engine.seek(target);
    } catch (e) {
      if (_disposed) {
        return;
      }
      _playback = _playback.copyWith(
        status: RecitationPlaybackStatus.error,
        errorKind: _classifyError(e),
      );
      _safeNotify();
    }
  }

  Future<void> previousSurah() async {
    if (!canGoPrevious || _disposed) {
      return;
    }
    final target = _surahNumber - 1;
    final opId = ++_loadOpId;
    final resolvedName = await onChangeSurah?.call(target);
    if (_disposed || opId != _loadOpId) {
      return;
    }
    await switchSurah(
      target,
      surahName: resolvedName ?? '',
      autoPlay: true,
    );
  }

  Future<void> nextSurah() async {
    if (!canGoNext || _disposed) {
      return;
    }
    final target = _surahNumber + 1;
    final opId = ++_loadOpId;
    final resolvedName = await onChangeSurah?.call(target);
    if (_disposed || opId != _loadOpId) {
      return;
    }
    await switchSurah(
      target,
      surahName: resolvedName ?? '',
      autoPlay: true,
    );
  }

  Future<void> switchSurah(
    int newSurahNumber, {
    String? surahName,
    bool autoPlay = false,
  }) async {
    if (_disposed) {
      return;
    }
    final clamped = newSurahNumber.clamp(1, 114);
    ++_loadOpId;
    _surahNumber = clamped;
    if (surahName != null) {
      _surahName = surahName;
    }
    _hasLoadedCurrentUrl = false;
    _playback = RecitationPlaybackState.initial;
    _safeNotify();
    try {
      await _engine.stop();
    } catch (_) {
      // تجاهل أخطاء الإيقاف عند تبديل السورة.
    }
    if (autoPlay && !_disposed) {
      await play();
    }
  }

  @override
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    ++_loadOpId;
    unawaited(_positionSub?.cancel());
    unawaited(_durationSub?.cancel());
    unawaited(_completeSub?.cancel());
    unawaited(_engine.dispose());
    super.dispose();
  }
}
