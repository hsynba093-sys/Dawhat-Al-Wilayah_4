/// أوضاع تكرار التلاوة.
enum RecitationRepeatMode { off, ayah, range }

/// حالة تشغيل التلاوة.
enum RecitationPlaybackStatus { idle, loading, playing, paused, error }

/// حالة تنزيل سورة حسب الطلب.
enum RecitationDownloadStatus {
  notDownloaded,
  downloading,
  paused,
  downloaded,
  error,
}

/// تصنيف أخطاء التلاوة والتنزيل بشكل آمن للواجهة دون كشف تفاصيل تقنية.
enum RecitationErrorKind {
  none,
  sourceUnavailable,
  networkUnavailable,
  storageFull,
  corruptedFile,
  unknown,
}

/// استثناء معياري قابل للتمييز لتعامل المشغل مع الأعطال دون انهيار.
class RecitationException implements Exception {
  const RecitationException(this.kind, [this.message]);

  final RecitationErrorKind kind;
  final String? message;

  @override
  String toString() => 'RecitationException($kind)';
}

/// بيانات مقطع تلاوة منطقي بدون أي روابط أو ملفات صوت مضمنة.
class RecitationTrack {
  const RecitationTrack({
    required this.surahNumber,
    required this.ayahNumber,
    this.expectedSizeBytes = 0,
    this.integrityTag,
  });

  final int surahNumber;
  final int ayahNumber;
  final int expectedSizeBytes;
  final String? integrityTag;

  String get id => '${surahNumber}_$ayahNumber';
}

/// معلومات مصدر التلاوة المعروض للمستخدم.
class RecitationSourceInfo {
  const RecitationSourceInfo({
    required this.id,
    required this.displayName,
    required this.isEnabled,
    this.disabledReason,
  });

  final String id;
  final String displayName;
  final bool isEnabled;
  final String? disabledReason;
}

/// حالة تنزيل ملفات التلاوة لسورة محددة.
class RecitationDownloadState {
  const RecitationDownloadState({
    required this.status,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.errorKind = RecitationErrorKind.none,
  });

  static const RecitationDownloadState empty = RecitationDownloadState(
    status: RecitationDownloadStatus.notDownloaded,
  );

  final RecitationDownloadStatus status;
  final int downloadedBytes;
  final int totalBytes;
  final RecitationErrorKind errorKind;

  double get progress {
    if (status == RecitationDownloadStatus.downloaded) {
      return 1.0;
    }
    if (totalBytes <= 0) {
      return 0.0;
    }
    final ratio = downloadedBytes / totalBytes;
    if (ratio < 0.0) {
      return 0.0;
    }
    if (ratio > 1.0) {
      return 1.0;
    }
    return ratio;
  }

  bool get isActive => status == RecitationDownloadStatus.downloading;

  bool get canResume =>
      status == RecitationDownloadStatus.paused ||
      (status == RecitationDownloadStatus.error &&
          errorKind == RecitationErrorKind.networkUnavailable &&
          downloadedBytes > 0);

  bool get canDelete =>
      downloadedBytes > 0 ||
      status == RecitationDownloadStatus.downloaded ||
      (status == RecitationDownloadStatus.error &&
          errorKind == RecitationErrorKind.corruptedFile);

  RecitationDownloadState copyWith({
    RecitationDownloadStatus? status,
    int? downloadedBytes,
    int? totalBytes,
    RecitationErrorKind? errorKind,
  }) {
    return RecitationDownloadState(
      status: status ?? this.status,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      errorKind: errorKind ?? this.errorKind,
    );
  }
}

/// حالة التشغيل الحالية في مشغل التلاوة.
class RecitationPlaybackState {
  const RecitationPlaybackState({
    this.status = RecitationPlaybackStatus.idle,
    this.currentAyah = 1,
    this.repeatMode = RecitationRepeatMode.off,
    this.rangeStartAyah = 1,
    this.rangeEndAyah = 1,
    this.speed = 1.0,
    this.errorKind = RecitationErrorKind.none,
  });

  final RecitationPlaybackStatus status;
  final int currentAyah;
  final RecitationRepeatMode repeatMode;
  final int rangeStartAyah;
  final int rangeEndAyah;
  final double speed;
  final RecitationErrorKind errorKind;

  bool get isPlaying => status == RecitationPlaybackStatus.playing;

  RecitationPlaybackState copyWith({
    RecitationPlaybackStatus? status,
    int? currentAyah,
    RecitationRepeatMode? repeatMode,
    int? rangeStartAyah,
    int? rangeEndAyah,
    double? speed,
    RecitationErrorKind? errorKind,
  }) {
    return RecitationPlaybackState(
      status: status ?? this.status,
      currentAyah: currentAyah ?? this.currentAyah,
      repeatMode: repeatMode ?? this.repeatMode,
      rangeStartAyah: rangeStartAyah ?? this.rangeStartAyah,
      rangeEndAyah: rangeEndAyah ?? this.rangeEndAyah,
      speed: speed ?? this.speed,
      errorKind: errorKind ?? this.errorKind,
    );
  }
}

/// تنسيق حجم الملفات بوحدات واضحة (B / KB / MB).
String formatByteSize(int bytes) {
  if (bytes <= 0) {
    return '0 B';
  }
  if (bytes < 1024) {
    return '$bytes B';
  }
  final kb = bytes / 1024.0;
  if (kb < 1024.0) {
    return '${kb.toStringAsFixed(1)} KB';
  }
  final mb = kb / 1024.0;
  return '${mb.toStringAsFixed(1)} MB';
}

/// واجهة مصدر التلاوة القابلة للتبديل دون ربط التطبيق بأي مزوّد محدد.
abstract interface class QuranRecitationSource {
  RecitationSourceInfo get info;

  Future<bool> get isReady;

  List<RecitationTrack> tracksForSurah(int surahNumber, int ayahCount);
}

/// واجهة محرك الصوت القابلة للحقن والاستبدال لاحقاً عند اعتماد مصدر مرخّص.
abstract interface class QuranAudioEngine {
  Future<void> loadTrack(RecitationTrack track);

  Future<void> play();

  Future<void> pause();

  Future<void> stop();

  Future<void> setSpeed(double speed);

  set onTrackCompleted(void Function()? callback);

  Future<void> dispose();
}

/// واجهة إدارة تنزيل التلاوات حسب الطلب مع الاستئناف والإلغاء والحذف والفحص.
abstract interface class QuranRecitationDownloader {
  Future<RecitationDownloadState> getState(int surahNumber);

  Stream<RecitationDownloadState> startOrResume(
    int surahNumber,
    List<RecitationTrack> tracks,
  );

  Future<RecitationDownloadState> cancel(int surahNumber);

  Future<RecitationDownloadState> delete(int surahNumber);

  Future<bool> verifyIntegrity(
    int surahNumber,
    List<RecitationTrack> tracks,
  );
}

/// المصدر الافتراضي المعطّل حتى يتم توفير مصدر صوتي مرخّص ومعتمد.
class DisabledRecitationSource implements QuranRecitationSource {
  const DisabledRecitationSource({this.disabledReason});

  final String? disabledReason;

  @override
  RecitationSourceInfo get info => RecitationSourceInfo(
        id: 'disabled',
        displayName: '',
        isEnabled: false,
        disabledReason: disabledReason,
      );

  @override
  Future<bool> get isReady async => false;

  @override
  List<RecitationTrack> tracksForSurah(int surahNumber, int ayahCount) {
    return const <RecitationTrack>[];
  }
}

/// محرك صوت فارغ آمن للاستخدام طالما لا يوجد مصدر مفعّل.
class NoOpAudioEngine implements QuranAudioEngine {
  const NoOpAudioEngine();

  @override
  set onTrackCompleted(void Function()? callback) {}

  @override
  Future<void> loadTrack(RecitationTrack track) async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> dispose() async {}
}

/// منزّل معطّل يعيد حالة عدم توفر المصدر دون أي اتصال أو أخطاء.
class DisabledRecitationDownloader implements QuranRecitationDownloader {
  const DisabledRecitationDownloader();

  @override
  Future<RecitationDownloadState> getState(int surahNumber) async {
    return RecitationDownloadState.empty;
  }

  @override
  Stream<RecitationDownloadState> startOrResume(
    int surahNumber,
    List<RecitationTrack> tracks,
  ) {
    return Stream<RecitationDownloadState>.value(
      const RecitationDownloadState(
        status: RecitationDownloadStatus.error,
        errorKind: RecitationErrorKind.sourceUnavailable,
      ),
    );
  }

  @override
  Future<RecitationDownloadState> cancel(int surahNumber) async {
    return RecitationDownloadState.empty;
  }

  @override
  Future<RecitationDownloadState> delete(int surahNumber) async {
    return RecitationDownloadState.empty;
  }

  @override
  Future<bool> verifyIntegrity(
    int surahNumber,
    List<RecitationTrack> tracks,
  ) async {
    return false;
  }
}
