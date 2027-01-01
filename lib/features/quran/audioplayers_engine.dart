import 'package:audioplayers/audioplayers.dart';

import 'quran_recitation_contracts.dart';

/// تنفيذ محرّك الصوت باستخدام حزمة audioplayers (تشغيل عبر الإنترنت فقط).
class AudioplayersQuranEngine implements QuranAudioEngine {
  AudioplayersQuranEngine({AudioPlayer? player})
      : _player = player ?? AudioPlayer();

  final AudioPlayer _player;
  bool _disposed = false;

  @override
  Stream<Duration> get onPositionChanged => _player.onPositionChanged;

  @override
  Stream<Duration> get onDurationChanged => _player.onDurationChanged;

  @override
  Stream<void> get onComplete => _player.onPlayerComplete;

  @override
  Future<void> playUrl(String httpsUrl) async {
    if (_disposed) {
      return;
    }
    final validated = validateHttpsAudioUrl(httpsUrl);
    if (validated == null) {
      throw const RecitationException(
        RecitationErrorKind.invalidAudioUrl,
        'Rejected non-HTTPS or invalid audio URL',
      );
    }
    await _player.play(UrlSource(validated));
  }

  @override
  Future<void> resume() async {
    if (_disposed) {
      return;
    }
    await _player.resume();
  }

  @override
  Future<void> pause() async {
    if (_disposed) {
      return;
    }
    await _player.pause();
  }

  @override
  Future<void> stop() async {
    if (_disposed) {
      return;
    }
    await _player.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_disposed) {
      return;
    }
    await _player.seek(position < Duration.zero ? Duration.zero : position);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    try {
      await _player.stop();
    } catch (_) {
      // تجاهل أخطاء الإيقاف أثناء التخلص من المشغّل.
    }
    try {
      await _player.dispose();
    } catch (_) {
      // تجاهل أخطاء التحرير أثناء إغلاق الشاشة.
    }
  }
}
