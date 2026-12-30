import 'dart:async';

import 'package:flutter/foundation.dart';

import 'quran_recitation_contracts.dart';

/// متحكم هيكل مشغل التلاوة: يدير تبديل المصدر، التشغيل، التكرار، السرعة،
/// التنزيل حسب الطلب، والتعامل الآمن مع الأعطال دون انهيار.
class QuranRecitationController extends ChangeNotifier {
  QuranRecitationController({
    required int surahNumber,
    required int ayahCount,
    QuranRecitationSource? source,
    QuranAudioEngine? engine,
    QuranRecitationDownloader? downloader,
  })  : _surahNumber = surahNumber < 1 ? 1 : surahNumber,
        _ayahCount = ayahCount < 1 ? 1 : ayahCount,
        _source = source ?? const DisabledRecitationSource(),
        _engine = engine ?? const NoOpAudioEngine(),
        _downloader = downloader ?? const DisabledRecitationDownloader() {
    _playback = RecitationPlaybackState(
      currentAyah: 1,
      rangeStartAyah: 1,
      rangeEndAyah: _ayahCount,
    );
    _tracks = _source.info.isEnabled
        ? _source.tracksForSurah(_surahNumber, _ayahCount)
        : const <RecitationTrack>[];
    _engine.onTrackCompleted = handleTrackCompleted;
  }

  static const double minSpeed = 0.5;
  static const double maxSpeed = 2.0;
  static const List<double> allowedSpeeds = <double>[
    0.75,
    1.0,
    1.25,
    1.5,
    2.0,
  ];

  int _surahNumber;
  int _ayahCount;
  QuranRecitationSource _source;
  final QuranAudioEngine _engine;
  final QuranRecitationDownloader _downloader;

  late RecitationPlaybackState _playback;
  RecitationDownloadState _download = RecitationDownloadState.empty;
  List<RecitationTrack> _tracks = const <RecitationTrack>[];
  bool _hasLoadedTrack = false;
  bool _lastVerifySucceeded = false;
  bool _disposed = false;
  int _downloadOpId = 0;
  StreamSubscription<RecitationDownloadState>? _downloadSub;

  int get surahNumber => _surahNumber;
  int get ayahCount => _ayahCount;
  QuranRecitationSource get source => _source;
  bool get isSourceEnabled => _source.info.isEnabled;
  RecitationPlaybackState get playback => _playback;
  RecitationDownloadState get download => _download;
  List<RecitationTrack> get tracks => List<RecitationTrack>.unmodifiable(_tracks);
  bool get isPlaying => _playback.isPlaying;
  bool get lastVerifySucceeded => _lastVerifySucceeded;

  int get totalExpectedBytes {
    if (_download.totalBytes > 0) {
      return _download.totalBytes;
    }
    return _tracks.fold<int>(0, (sum, track) => sum + track.expectedSizeBytes);
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  RecitationErrorKind _mapError(Object error) {
    if (error is RecitationException) {
      return error.kind;
    }
    return RecitationErrorKind.unknown;
  }

  RecitationTrack _trackForAyah(int ayahNumber) {
    for (final track in _tracks) {
      if (track.ayahNumber == ayahNumber) {
        return track;
      }
    }
    return RecitationTrack(
      surahNumber: _surahNumber,
      ayahNumber: ayahNumber,
    );
  }

  Future<void> _stopEngineSafely() async {
    _hasLoadedTrack = false;
    try {
      await _engine.stop();
    } catch (_) {
      // لا نسمح بانهيار الواجهة عند إيقاف محرك متعثر.
    }
  }

  Future<void> _cancelDownloadSub() async {
    final sub = _downloadSub;
    _downloadSub = null;
    if (sub != null) {
      await sub.cancel();
    }
  }

  /// تحميل حالة التنزيل الحالية للسورة دون رمي استثناءات.
  Future<void> loadDownloadState() async {
    final opId = ++_downloadOpId;
    if (!isSourceEnabled) {
      _lastVerifySucceeded = false;
      _download = RecitationDownloadState.empty;
      _safeNotify();
      return;
    }
    try {
      final loaded = await _downloader.getState(_surahNumber);
      if (_disposed || opId != _downloadOpId) {
        return;
      }
      _download = loaded;
    } catch (error) {
      if (_disposed || opId != _downloadOpId) {
        return;
      }
      _download = _download.copyWith(
        status: RecitationDownloadStatus.error,
        errorKind: _mapError(error),
      );
    }
    _safeNotify();
  }

  /// تبديل مصدر التلاوة بأمان مع إيقاف التشغيل وإعادة ضبط الحالة.
  Future<void> setSource(QuranRecitationSource nextSource) async {
    ++_downloadOpId;
    await _cancelDownloadSub();
    await _stopEngineSafely();
    if (_disposed) {
      return;
    }
    _source = nextSource;
    _lastVerifySucceeded = false;
    _tracks = _source.info.isEnabled
        ? _source.tracksForSurah(_surahNumber, _ayahCount)
        : const <RecitationTrack>[];
    _playback = RecitationPlaybackState(
      currentAyah: 1,
      repeatMode: _playback.repeatMode,
      rangeStartAyah: 1,
      rangeEndAyah: _ayahCount,
      speed: _playback.speed,
    );
    _download = RecitationDownloadState.empty;
    _safeNotify();
    if (isSourceEnabled) {
      await loadDownloadState();
    }
  }

  /// تحديث السورة الحالية داخل المشغل عند انتقال المستخدم لسورة أخرى.
  Future<void> switchSurah(int surahNumber, int ayahCount) async {
    final normalizedSurah = surahNumber < 1 ? 1 : surahNumber;
    final normalizedCount = ayahCount < 1 ? 1 : ayahCount;
    if (normalizedSurah == _surahNumber && normalizedCount == _ayahCount) {
      return;
    }
    ++_downloadOpId;
    await _cancelDownloadSub();
    await _stopEngineSafely();
    if (_disposed) {
      return;
    }
    _surahNumber = normalizedSurah;
    _ayahCount = normalizedCount;
    _lastVerifySucceeded = false;
    _tracks = isSourceEnabled
        ? _source.tracksForSurah(_surahNumber, _ayahCount)
        : const <RecitationTrack>[];
    _playback = RecitationPlaybackState(
      currentAyah: 1,
      repeatMode: _playback.repeatMode,
      rangeStartAyah: 1,
      rangeEndAyah: _ayahCount,
      speed: _playback.speed,
    );
    _download = RecitationDownloadState.empty;
    _safeNotify();
    if (isSourceEnabled) {
      await loadDownloadState();
    }
  }

  Future<void> togglePlayPause() async {
    if (_playback.isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> play() async {
    if (!isSourceEnabled) {
      _playback = _playback.copyWith(
        status: RecitationPlaybackStatus.error,
        errorKind: RecitationErrorKind.sourceUnavailable,
      );
      _safeNotify();
      return;
    }
    if (_download.status == RecitationDownloadStatus.error &&
        _download.errorKind == RecitationErrorKind.corruptedFile) {
      _playback = _playback.copyWith(
        status: RecitationPlaybackStatus.error,
        errorKind: RecitationErrorKind.corruptedFile,
      );
      _safeNotify();
      return;
    }
    if (_playback.status == RecitationPlaybackStatus.loading) {
      return;
    }
    _playback = _playback.copyWith(
      status: RecitationPlaybackStatus.loading,
      errorKind: RecitationErrorKind.none,
    );
    _safeNotify();
    try {
      final ready = await _source.isReady;
      if (_disposed) {
        return;
      }
      if (!ready) {
        _playback = _playback.copyWith(
          status: RecitationPlaybackStatus.error,
          errorKind: RecitationErrorKind.sourceUnavailable,
        );
        _safeNotify();
        return;
      }
      if (!_hasLoadedTrack) {
        await _engine.loadTrack(_trackForAyah(_playback.currentAyah));
        if (_disposed) {
          return;
        }
        await _engine.setSpeed(_playback.speed);
        if (_disposed) {
          return;
        }
        _hasLoadedTrack = true;
      }
      await _engine.play();
      if (_disposed) {
        return;
      }
      _playback = _playback.copyWith(
        status: RecitationPlaybackStatus.playing,
        errorKind: RecitationErrorKind.none,
      );
    } catch (error) {
      if (_disposed) {
        return;
      }
      _hasLoadedTrack = false;
      final kind = _mapError(error);
      _playback = _playback.copyWith(
        status: RecitationPlaybackStatus.error,
        errorKind: kind,
      );
      if (kind == RecitationErrorKind.corruptedFile) {
        _lastVerifySucceeded = false;
        _download = _download.copyWith(
          status: RecitationDownloadStatus.error,
          errorKind: RecitationErrorKind.corruptedFile,
        );
      }
    }
    _safeNotify();
  }

  Future<void> pause() async {
    if (!isSourceEnabled ||
        _playback.status == RecitationPlaybackStatus.idle ||
        _playback.status == RecitationPlaybackStatus.paused) {
      return;
    }
    try {
      await _engine.pause();
      if (_disposed) {
        return;
      }
      _playback = _playback.copyWith(
        status: RecitationPlaybackStatus.paused,
        errorKind: RecitationErrorKind.none,
      );
    } catch (error) {
      if (_disposed) {
        return;
      }
      _playback = _playback.copyWith(
        status: RecitationPlaybackStatus.error,
        errorKind: _mapError(error),
      );
    }
    _safeNotify();
  }

  Future<void> stop() async {
    await _stopEngineSafely();
    if (_disposed) {
      return;
    }
    _playback = _playback.copyWith(
      status: RecitationPlaybackStatus.idle,
      errorKind: RecitationErrorKind.none,
    );
    _safeNotify();
  }

  Future<void> selectAyah(int ayahNumber) async {
    final target = ayahNumber.clamp(1, _ayahCount);
    final wasPlaying = _playback.isPlaying;
    _hasLoadedTrack = false;
    _playback = _playback.copyWith(
      currentAyah: target,
      errorKind: isSourceEnabled
          ? RecitationErrorKind.none
          : RecitationErrorKind.sourceUnavailable,
      status: isSourceEnabled
          ? (wasPlaying
              ? RecitationPlaybackStatus.idle
              : _playback.status == RecitationPlaybackStatus.error
                  ? RecitationPlaybackStatus.idle
                  : _playback.status)
          : RecitationPlaybackStatus.error,
    );
    _safeNotify();
    if (isSourceEnabled && wasPlaying) {
      await play();
    }
  }

  Future<void> next() async {
    if (_playback.currentAyah >= _ayahCount) {
      return;
    }
    await selectAyah(_playback.currentAyah + 1);
  }

  Future<void> previous() async {
    if (_playback.currentAyah <= 1) {
      return;
    }
    await selectAyah(_playback.currentAyah - 1);
  }

  void setRepeatMode(RecitationRepeatMode mode) {
    if (_playback.repeatMode == mode) {
      return;
    }
    var start = _playback.rangeStartAyah.clamp(1, _ayahCount);
    var end = _playback.rangeEndAyah.clamp(start, _ayahCount);
    if (mode == RecitationRepeatMode.range &&
        start == 1 &&
        end == 1 &&
        _ayahCount > 1) {
      start = _playback.currentAyah.clamp(1, _ayahCount);
      end = _ayahCount;
    }
    _playback = _playback.copyWith(
      repeatMode: mode,
      rangeStartAyah: start,
      rangeEndAyah: end,
    );
    _safeNotify();
  }

  /// ضبط نطاق تكرار المقطع مع رفض أي أرقام غير صحيحة.
  bool setRange(int startAyah, int endAyah) {
    if (startAyah < 1 || endAyah < startAyah || endAyah > _ayahCount) {
      return false;
    }
    _playback = _playback.copyWith(
      repeatMode: RecitationRepeatMode.range,
      rangeStartAyah: startAyah,
      rangeEndAyah: endAyah,
    );
    _safeNotify();
    return true;
  }

  Future<void> setSpeed(double speed) async {
    final clamped = speed.clamp(minSpeed, maxSpeed);
    _playback = _playback.copyWith(speed: clamped);
    _safeNotify();
    if (!isSourceEnabled ||
        _playback.status == RecitationPlaybackStatus.idle) {
      return;
    }
    try {
      await _engine.setSpeed(clamped);
    } catch (error) {
      if (_disposed) {
        return;
      }
      _playback = _playback.copyWith(
        status: RecitationPlaybackStatus.error,
        errorKind: _mapError(error),
      );
      _safeNotify();
    }
  }

  /// يُستدعى عند انتهاء الآية الحالية لتطبيق منطق التكرار والانتقال التلقائي.
  Future<void> handleTrackCompleted() async {
    if (_disposed || !isSourceEnabled) {
      return;
    }
    switch (_playback.repeatMode) {
      case RecitationRepeatMode.ayah:
        _hasLoadedTrack = false;
        await play();
        return;
      case RecitationRepeatMode.range:
        final nextAyah = _playback.currentAyah < _playback.rangeStartAyah
            ? _playback.rangeStartAyah
            : _playback.currentAyah < _playback.rangeEndAyah
                ? _playback.currentAyah + 1
                : _playback.rangeStartAyah;
        _hasLoadedTrack = false;
        _playback = _playback.copyWith(
          currentAyah: nextAyah.clamp(1, _ayahCount),
        );
        _safeNotify();
        await play();
        return;
      case RecitationRepeatMode.off:
        if (_playback.currentAyah < _ayahCount) {
          _hasLoadedTrack = false;
          _playback = _playback.copyWith(
            currentAyah: _playback.currentAyah + 1,
          );
          _safeNotify();
          await play();
        } else {
          await stop();
        }
        return;
    }
  }

  /// بدء تنزيل السورة أو استئنافه من آخر نقطة محفوظة.
  Future<void> startOrResumeDownload() async {
    if (!isSourceEnabled) {
      _lastVerifySucceeded = false;
      _download = const RecitationDownloadState(
        status: RecitationDownloadStatus.error,
        errorKind: RecitationErrorKind.sourceUnavailable,
      );
      _safeNotify();
      return;
    }
    final opId = ++_downloadOpId;
    await _cancelDownloadSub();
    if (_disposed || opId != _downloadOpId) {
      return;
    }
    _lastVerifySucceeded = false;
    final expectedTotal = totalExpectedBytes;
    _download = _download.copyWith(
      status: RecitationDownloadStatus.downloading,
      totalBytes: expectedTotal,
      errorKind: RecitationErrorKind.none,
    );
    _safeNotify();

    try {
      final stream = _downloader.startOrResume(_surahNumber, _tracks);
      _downloadSub = stream.listen(
        (nextState) {
          if (_disposed || opId != _downloadOpId) {
            return;
          }
          _download = nextState;
          if (nextState.status == RecitationDownloadStatus.error &&
              nextState.errorKind == RecitationErrorKind.corruptedFile &&
              _playback.isPlaying) {
            unawaited(_stopEngineSafely());
            _playback = _playback.copyWith(
              status: RecitationPlaybackStatus.error,
              errorKind: RecitationErrorKind.corruptedFile,
            );
          }
          _safeNotify();
        },
        onError: (Object error) {
          if (_disposed || opId != _downloadOpId) {
            return;
          }
          final kind = _mapError(error);
          _download = _download.copyWith(
            status: RecitationDownloadStatus.error,
            errorKind: kind,
          );
          if (kind == RecitationErrorKind.corruptedFile) {
            unawaited(_stopEngineSafely());
            _playback = _playback.copyWith(
              status: RecitationPlaybackStatus.error,
              errorKind: RecitationErrorKind.corruptedFile,
            );
          }
          _safeNotify();
        },
        onDone: () {
          if (opId == _downloadOpId) {
            _downloadSub = null;
          }
        },
      );
    } catch (error) {
      if (_disposed || opId != _downloadOpId) {
        return;
      }
      _download = _download.copyWith(
        status: RecitationDownloadStatus.error,
        errorKind: _mapError(error),
      );
      _safeNotify();
    }
  }

  /// إلغاء التنزيل الحالي مع الاحتفاظ بالجزء المنزّل لإمكانية الاستئناف.
  Future<void> cancelDownload() async {
    final opId = ++_downloadOpId;
    await _cancelDownloadSub();
    if (!isSourceEnabled) {
      return;
    }
    try {
      final nextState = await _downloader.cancel(_surahNumber);
      if (_disposed || opId != _downloadOpId) {
        return;
      }
      _download = nextState;
    } catch (error) {
      if (_disposed || opId != _downloadOpId) {
        return;
      }
      _download = _download.copyWith(
        status: RecitationDownloadStatus.error,
        errorKind: _mapError(error),
      );
    }
    _safeNotify();
  }

  /// حذف ملفات السورة المنزّلة أو التالفة وتصفير حجمها.
  Future<void> deleteDownload() async {
    final opId = ++_downloadOpId;
    await _cancelDownloadSub();
    await _stopEngineSafely();
    _lastVerifySucceeded = false;
    if (!isSourceEnabled) {
      _download = RecitationDownloadState.empty;
      _safeNotify();
      return;
    }
    try {
      final nextState = await _downloader.delete(_surahNumber);
      if (_disposed || opId != _downloadOpId) {
        return;
      }
      _download = nextState;
      if (_playback.errorKind == RecitationErrorKind.corruptedFile) {
        _playback = _playback.copyWith(
          status: RecitationPlaybackStatus.idle,
          errorKind: RecitationErrorKind.none,
        );
      }
    } catch (error) {
      if (_disposed || opId != _downloadOpId) {
        return;
      }
      _download = _download.copyWith(
        status: RecitationDownloadStatus.error,
        errorKind: _mapError(error),
      );
    }
    _safeNotify();
  }

  /// فحص سلامة الملف المنزّل وكشف التلف دون انهيار.
  Future<bool> verifyFile() async {
    if (!isSourceEnabled) {
      _lastVerifySucceeded = false;
      _download = const RecitationDownloadState(
        status: RecitationDownloadStatus.error,
        errorKind: RecitationErrorKind.sourceUnavailable,
      );
      _safeNotify();
      return false;
    }
    try {
      final ok = await _downloader.verifyIntegrity(_surahNumber, _tracks);
      if (_disposed) {
        return false;
      }
      if (!ok) {
        _lastVerifySucceeded = false;
        await _stopEngineSafely();
        _download = _download.copyWith(
          status: RecitationDownloadStatus.error,
          errorKind: RecitationErrorKind.corruptedFile,
        );
        _playback = _playback.copyWith(
          status: RecitationPlaybackStatus.error,
          errorKind: RecitationErrorKind.corruptedFile,
        );
        _safeNotify();
        return false;
      }
      _lastVerifySucceeded = true;
      if (_download.errorKind == RecitationErrorKind.corruptedFile) {
        _download = _download.copyWith(
          status: RecitationDownloadStatus.downloaded,
          errorKind: RecitationErrorKind.none,
        );
      }
      _safeNotify();
      return true;
    } catch (error) {
      if (_disposed) {
        return false;
      }
      _lastVerifySucceeded = false;
      final kind = _mapError(error);
      _download = _download.copyWith(
        status: RecitationDownloadStatus.error,
        errorKind: kind == RecitationErrorKind.unknown
            ? RecitationErrorKind.corruptedFile
            : kind,
      );
      _safeNotify();
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_downloadOpId;
    _downloadSub?.cancel();
    _downloadSub = null;
    _engine.onTrackCompleted = null;
    unawaited(_engine.dispose().catchError((Object _) {}));
    super.dispose();
  }
}
