import 'dart:async';

import 'package:dawhat_alwilayah/core/theme/app_theme.dart';
import 'package:dawhat_alwilayah/features/quran/quran_recitation_contracts.dart';
import 'package:dawhat_alwilayah/features/quran/quran_recitation_controller.dart';
import 'package:dawhat_alwilayah/features/quran/quran_recitation_sheet.dart';
import 'package:dawhat_alwilayah/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeRecitationSource implements QuranRecitationSource {
  _FakeRecitationSource({
    this.enabled = true,
    this.ready = true,
    this.name = 'مصدر اختبار وهمي',
    this.bytesPerAyah = 2048,
  });

  final bool enabled;
  final bool ready;
  final String name;
  final int bytesPerAyah;

  @override
  RecitationSourceInfo get info => RecitationSourceInfo(
        id: 'fake_source',
        displayName: name,
        isEnabled: enabled,
        disabledReason: enabled ? null : 'مصدر معطل للاختبار.',
      );

  @override
  Future<bool> get isReady async => ready;

  @override
  List<RecitationTrack> tracksForSurah(int surahNumber, int ayahCount) {
    return List<RecitationTrack>.generate(
      ayahCount,
      (index) => RecitationTrack(
        surahNumber: surahNumber,
        ayahNumber: index + 1,
        expectedSizeBytes: bytesPerAyah,
        integrityTag: 'tag_${surahNumber}_${index + 1}',
      ),
    );
  }
}

class _FakeAudioEngine implements QuranAudioEngine {
  final List<int> loadedAyahs = <int>[];
  double lastSpeed = 1.0;
  int playCalls = 0;
  int pauseCalls = 0;
  int stopCalls = 0;
  bool disposed = false;
  RecitationException? errorOnLoad;
  void Function()? _onCompleted;

  @override
  set onTrackCompleted(void Function()? callback) {
    _onCompleted = callback;
  }

  void triggerComplete() {
    _onCompleted?.call();
  }

  @override
  Future<void> loadTrack(RecitationTrack track) async {
    final err = errorOnLoad;
    if (err != null) {
      throw err;
    }
    loadedAyahs.add(track.ayahNumber);
  }

  @override
  Future<void> play() async {
    playCalls += 1;
  }

  @override
  Future<void> pause() async {
    pauseCalls += 1;
  }

  @override
  Future<void> stop() async {
    stopCalls += 1;
  }

  @override
  Future<void> setSpeed(double speed) async {
    lastSpeed = speed;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class _FakeRecitationDownloader implements QuranRecitationDownloader {
  RecitationDownloadState state = RecitationDownloadState.empty;
  RecitationException? errorDuringDownload;
  bool emitPartialBeforeError = false;
  bool verifyResult = true;
  RecitationException? errorOnVerify;
  int startCalls = 0;
  int cancelCalls = 0;
  int deleteCalls = 0;
  int verifyCalls = 0;

  @override
  Future<RecitationDownloadState> getState(int surahNumber) async => state;

  @override
  Stream<RecitationDownloadState> startOrResume(
    int surahNumber,
    List<RecitationTrack> tracks,
  ) {
    startCalls += 1;
    final total = tracks.fold<int>(0, (sum, t) => sum + t.expectedSizeBytes);
    final controller = StreamController<RecitationDownloadState>();

    Future<void>.microtask(() {
      if (controller.isClosed) {
        return;
      }
      final err = errorDuringDownload;
      if (err != null) {
        if (emitPartialBeforeError) {
          final partial = state.downloadedBytes > 0
              ? state.downloadedBytes
              : (total ~/ 2);
          state = RecitationDownloadState(
            status: RecitationDownloadStatus.downloading,
            downloadedBytes: partial,
            totalBytes: total,
          );
          controller.add(state);
        }
        state = RecitationDownloadState(
          status: RecitationDownloadStatus.error,
          downloadedBytes: state.downloadedBytes,
          totalBytes: total,
          errorKind: err.kind,
        );
        controller.addError(err);
        controller.close();
        return;
      }

      final startBytes = state.downloadedBytes;
      final midBytes =
          startBytes == 0 ? total ~/ 2 : ((startBytes + total) ~/ 2);
      state = RecitationDownloadState(
        status: RecitationDownloadStatus.downloading,
        downloadedBytes: midBytes,
        totalBytes: total,
      );
      controller.add(state);

      state = RecitationDownloadState(
        status: RecitationDownloadStatus.downloaded,
        downloadedBytes: total,
        totalBytes: total,
      );
      controller.add(state);
      controller.close();
    });

    return controller.stream;
  }

  @override
  Future<RecitationDownloadState> cancel(int surahNumber) async {
    cancelCalls += 1;
    state = state.copyWith(
      status: RecitationDownloadStatus.paused,
      errorKind: RecitationErrorKind.none,
    );
    return state;
  }

  @override
  Future<RecitationDownloadState> delete(int surahNumber) async {
    deleteCalls += 1;
    state = RecitationDownloadState.empty;
    return state;
  }

  @override
  Future<bool> verifyIntegrity(
    int surahNumber,
    List<RecitationTrack> tracks,
  ) async {
    verifyCalls += 1;
    final err = errorOnVerify;
    if (err != null) {
      throw err;
    }
    return verifyResult;
  }
}

Widget _wrapRtl(Widget child) {
  return MaterialApp(
    locale: const Locale('ar'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: AppTheme.light(),
    home: Scaffold(body: child),
  );
}

void main() {
  group('هيكل مشغل التلاوة (بيانات وهمية بدون صوت أو روابط)', () {
    test('المصدر الافتراضي معطّل ويحمي من التشغيل والتنزيل دون انهيار',
        () async {
      final controller = QuranRecitationController(
        surahNumber: 1,
        ayahCount: 7,
      );
      addTearDown(controller.dispose);

      expect(controller.isSourceEnabled, isFalse);
      await controller.play();
      expect(controller.playback.status, RecitationPlaybackStatus.error);
      expect(
        controller.playback.errorKind,
        RecitationErrorKind.sourceUnavailable,
      );

      await controller.startOrResumeDownload();
      expect(controller.download.status, RecitationDownloadStatus.error);
      expect(
        controller.download.errorKind,
        RecitationErrorKind.sourceUnavailable,
      );

      final verified = await controller.verifyFile();
      expect(verified, isFalse);
    });

    test('تبديل المصدر يعيد ضبط الحالة بأمان بين معطّل ومفعّل', () async {
      final engine = _FakeAudioEngine();
      final downloader = _FakeRecitationDownloader();
      final controller = QuranRecitationController(
        surahNumber: 1,
        ayahCount: 5,
        engine: engine,
        downloader: downloader,
      );
      addTearDown(controller.dispose);

      await controller.play();
      expect(
        controller.playback.errorKind,
        RecitationErrorKind.sourceUnavailable,
      );

      await controller.setSource(_FakeRecitationSource());
      expect(controller.isSourceEnabled, isTrue);
      expect(controller.playback.errorKind, RecitationErrorKind.none);

      await controller.play();
      expect(controller.playback.isPlaying, isTrue);

      await controller.setSource(const DisabledRecitationSource());
      expect(controller.isSourceEnabled, isFalse);
      expect(controller.playback.isPlaying, isFalse);
      expect(engine.stopCalls, greaterThan(0));
    });

    test('التحكم بالتشغيل والسابق والتالي والتكرار والسرعة', () async {
      final engine = _FakeAudioEngine();
      final controller = QuranRecitationController(
        surahNumber: 1,
        ayahCount: 5,
        source: _FakeRecitationSource(),
        engine: engine,
        downloader: _FakeRecitationDownloader(),
      );
      addTearDown(controller.dispose);

      await controller.play();
      expect(controller.playback.isPlaying, isTrue);
      expect(controller.playback.currentAyah, 1);

      await controller.previous();
      expect(controller.playback.currentAyah, 1);

      await controller.next();
      expect(controller.playback.currentAyah, 2);

      await controller.setSpeed(5.0);
      expect(controller.playback.speed, QuranRecitationController.maxSpeed);
      expect(engine.lastSpeed, QuranRecitationController.maxSpeed);

      await controller.setSpeed(0.1);
      expect(controller.playback.speed, QuranRecitationController.minSpeed);

      // تكرار الآية الواحدة
      controller.setRepeatMode(RecitationRepeatMode.ayah);
      await controller.handleTrackCompleted();
      expect(controller.playback.currentAyah, 2);

      // رفض النطاق غير الصحيح
      expect(controller.setRange(4, 2), isFalse);
      expect(controller.setRange(0, 3), isFalse);
      expect(controller.setRange(1, 9), isFalse);

      // تكرار مقطع صالح
      expect(controller.setRange(2, 3), isTrue);
      await controller.handleTrackCompleted();
      expect(controller.playback.currentAyah, 3);
      await controller.handleTrackCompleted();
      expect(controller.playback.currentAyah, 2);

      // إيقاف مؤقت ثم إكمال بدون تكرار حتى النهاية
      await controller.pause();
      expect(controller.playback.status, RecitationPlaybackStatus.paused);

      controller.setRepeatMode(RecitationRepeatMode.off);
      await controller.selectAyah(5);
      await controller.handleTrackCompleted();
      expect(controller.playback.status, RecitationPlaybackStatus.idle);
    });

    test('التنزيل حسب الطلب مع الإلغاء والاستئناف والحذف وعرض الحجم',
        () async {
      final downloader = _FakeRecitationDownloader();
      final controller = QuranRecitationController(
        surahNumber: 1,
        ayahCount: 4,
        source: _FakeRecitationSource(bytesPerAyah: 1024),
        engine: _FakeAudioEngine(),
        downloader: downloader,
      );
      addTearDown(controller.dispose);

      expect(formatByteSize(0), '0 B');
      expect(formatByteSize(512), '512 B');
      expect(formatByteSize(2048), '2.0 KB');
      expect(formatByteSize(2 * 1024 * 1024), '2.0 MB');
      expect(controller.totalExpectedBytes, 4096);

      // انقطاع الإنترنت يبقي الجزء المنزّل لإتاحة الاستئناف
      downloader.emitPartialBeforeError = true;
      downloader.errorDuringDownload =
          const RecitationException(RecitationErrorKind.networkUnavailable);
      await controller.startOrResumeDownload();
      await Future<void>.delayed(Duration.zero);
      expect(
        controller.download.errorKind,
        RecitationErrorKind.networkUnavailable,
      );
      expect(controller.download.downloadedBytes, 2048);
      expect(controller.download.canResume, isTrue);

      // الاستئناف بعد عودة الاتصال يكمل التنزيل
      downloader.errorDuringDownload = null;
      await controller.startOrResumeDownload();
      await Future<void>.delayed(Duration.zero);
      expect(
        controller.download.status,
        RecitationDownloadStatus.downloaded,
      );
      expect(controller.download.downloadedBytes, 4096);
      expect(await controller.verifyFile(), isTrue);
      expect(controller.lastVerifySucceeded, isTrue);

      // الإلغاء والحذف
      await controller.cancelDownload();
      expect(controller.download.status, RecitationDownloadStatus.paused);
      expect(downloader.cancelCalls, 1);

      await controller.deleteDownload();
      expect(
        controller.download.status,
        RecitationDownloadStatus.notDownloaded,
      );
      expect(controller.download.downloadedBytes, 0);
      expect(downloader.deleteCalls, 1);
    });

    test('معالجة امتلاء الذاكرة والملف التالف دون انهيار', () async {
      final downloader = _FakeRecitationDownloader();
      final engine = _FakeAudioEngine();
      final controller = QuranRecitationController(
        surahNumber: 2,
        ayahCount: 3,
        source: _FakeRecitationSource(bytesPerAyah: 1500),
        engine: engine,
        downloader: downloader,
      );
      addTearDown(controller.dispose);

      // امتلاء الذاكرة
      downloader.errorDuringDownload =
          const RecitationException(RecitationErrorKind.storageFull);
      await controller.startOrResumeDownload();
      await Future<void>.delayed(Duration.zero);
      expect(controller.download.errorKind, RecitationErrorKind.storageFull);

      // ملف تالف أثناء الفحص
      downloader.errorDuringDownload = null;
      downloader.verifyResult = false;
      expect(await controller.verifyFile(), isFalse);
      expect(controller.download.errorKind, RecitationErrorKind.corruptedFile);
      expect(controller.download.canDelete, isTrue);

      // يمنع تشغيل الملف التالف ويعيد خطأ مفهوماً
      await controller.play();
      expect(controller.playback.errorKind, RecitationErrorKind.corruptedFile);

      // خطأ ملف تالف من المحرك أثناء التحميل
      await controller.deleteDownload();
      engine.errorOnLoad =
          const RecitationException(RecitationErrorKind.corruptedFile);
      await controller.play();
      expect(controller.playback.errorKind, RecitationErrorKind.corruptedFile);
      expect(controller.download.errorKind, RecitationErrorKind.corruptedFile);
    });

    testWidgets('واجهة المشغل تعرض رسالة التعطيل افتراضياً وأزراراً بقياس لمس مناسب',
        (tester) async {
      final controller = QuranRecitationController(
        surahNumber: 1,
        ayahCount: 7,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapRtl(RecitationPlayerSheet(controller: controller)),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'التلاوة غير مفعّلة حالياً حتى تتم إضافة مصدر صوتي مرخّص ومعتمد.',
        ),
        findsOneWidget,
      );

      final playButton = find.byTooltip('تشغيل');
      expect(playButton, findsOneWidget);
      final size = tester.getSize(playButton);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    });

    testWidgets('واجهة المشغل مع مصدر وهمي تدعم التشغيل والتكرار والسرعة والتنزيل',
        (tester) async {
      final engine = _FakeAudioEngine();
      final downloader = _FakeRecitationDownloader();
      final controller = QuranRecitationController(
        surahNumber: 1,
        ayahCount: 5,
        source: _FakeRecitationSource(bytesPerAyah: 1024),
        engine: engine,
        downloader: downloader,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapRtl(RecitationPlayerSheet(controller: controller)),
      );
      await tester.pumpAndSettle();

      // تشغيل ثم التالي
      await tester.ensureVisible(find.byTooltip('تشغيل'));
      await tester.tap(find.byTooltip('تشغيل'));
      await tester.pumpAndSettle();
      expect(controller.isPlaying, isTrue);

      await tester.ensureVisible(find.byTooltip('التالي'));
      await tester.tap(find.byTooltip('التالي'));
      await tester.pumpAndSettle();
      expect(controller.playback.currentAyah, 2);

      // اختيار تكرار مقطع مع أرقام عربية ورفض نطاق خاطئ
      await tester.ensureVisible(find.text('مقطع'));
      await tester.tap(find.text('مقطع'));
      await tester.pumpAndSettle();

      final fromField = find.widgetWithText(TextField, 'من آية');
      final toField = find.widgetWithText(TextField, 'إلى آية');
      await tester.ensureVisible(fromField);
      await tester.enterText(fromField, '٤');
      await tester.enterText(toField, '٢');
      await tester.ensureVisible(find.text('تطبيق'));
      await tester.tap(find.text('تطبيق'));
      await tester.pumpAndSettle();
      expect(find.text('نطاق الآيات غير صحيح.'), findsOneWidget);

      await tester.enterText(fromField, '٢');
      await tester.enterText(toField, '٤');
      await tester.tap(find.text('تطبيق'));
      await tester.pumpAndSettle();
      expect(find.text('نطاق الآيات غير صحيح.'), findsNothing);
      expect(controller.playback.rangeStartAyah, 2);
      expect(controller.playback.rangeEndAyah, 4);

      // سرعة 1.5x
      await tester.ensureVisible(find.text('1.5x'));
      await tester.tap(find.text('1.5x'));
      await tester.pumpAndSettle();
      expect(controller.playback.speed, 1.5);

      // التنزيل ثم عرض الحجم والحذف
      await tester.ensureVisible(find.text('تنزيل السورة'));
      await tester.tap(find.text('تنزيل السورة'));
      await tester.pumpAndSettle();
      expect(find.text('تم التنزيل'), findsOneWidget);
      expect(find.textContaining('4.0 KB'), findsOneWidget);

      await tester.ensureVisible(find.text('حذف'));
      await tester.tap(find.text('حذف'));
      await tester.pumpAndSettle();
      expect(find.text('غير منزّل'), findsOneWidget);
    });
  });
}
