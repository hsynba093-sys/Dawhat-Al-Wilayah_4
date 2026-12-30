import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import 'quran_recitation_contracts.dart';
import 'quran_recitation_controller.dart';
import 'quran_service.dart';

/// لوحة هيكل مشغل التلاوة القابل للتبديل.
/// لا تحتوي على أي ملفات صوت أو روابط، وتعرض رسالة واضحة عندما يكون المصدر معطلاً.
class RecitationPlayerSheet extends StatelessWidget {
  const RecitationPlayerSheet({
    super.key,
    required this.controller,
  });

  final QuranRecitationController controller;

  String _errorMessage(AppStrings l10n, RecitationErrorKind kind) {
    switch (kind) {
      case RecitationErrorKind.sourceUnavailable:
        return l10n.quranRecitationErrorNoSource;
      case RecitationErrorKind.networkUnavailable:
        return l10n.quranRecitationErrorNetwork;
      case RecitationErrorKind.storageFull:
        return l10n.quranRecitationErrorStorageFull;
      case RecitationErrorKind.corruptedFile:
        return l10n.quranRecitationErrorCorrupted;
      case RecitationErrorKind.unknown:
        return l10n.quranRecitationErrorUnknown;
      case RecitationErrorKind.none:
        return '';
    }
  }

  String _downloadStatusLabel(
    AppStrings l10n,
    RecitationDownloadStatus status,
  ) {
    switch (status) {
      case RecitationDownloadStatus.notDownloaded:
        return l10n.quranRecitationNotDownloaded;
      case RecitationDownloadStatus.downloading:
        return l10n.quranRecitationDownloading;
      case RecitationDownloadStatus.paused:
        return l10n.quranRecitationDownloadPaused;
      case RecitationDownloadStatus.downloaded:
        return l10n.quranRecitationDownloaded;
      case RecitationDownloadStatus.error:
        return l10n.quranRecitationDownloadPaused;
    }
  }

  String _formatSpeedLabel(double speed) {
    if (speed == speed.roundToDouble()) {
      return '${speed.toInt()}x';
    }
    final text = speed.toStringAsFixed(2);
    return text.endsWith('0')
        ? '${text.substring(0, text.length - 1)}x'
        : '${text}x';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (ctx, _) {
        final l10n = ctx.l10n;
        final palette = ctx.palette;
        final playback = controller.playback;
        final download = controller.download;
        final enabled = controller.isSourceEnabled;
        final sourceName = controller.source.info.displayName.trim();
        final resolvedSourceName = enabled && sourceName.isNotEmpty
            ? sourceName
            : l10n.quranRecitationNoSource;
        final totalBytes = controller.totalExpectedBytes;
        final sizeText = totalBytes > 0
            ? '${formatByteSize(download.downloadedBytes)} / ${formatByteSize(totalBytes)}'
            : formatByteSize(download.downloadedBytes);

        return SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.only(
              left: AppSpacing.lg,
              right: AppSpacing.lg,
              top: AppSpacing.lg,
              bottom: AppSpacing.lg + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // رأس المشغل
                Row(
                  children: [
                    Icon(Icons.headphones_rounded, color: palette.primary),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        l10n.quranRecitationTitle,
                        style: Theme.of(ctx).textTheme.titleMedium,
                      ),
                    ),
                    Semantics(
                      button: true,
                      label: l10n.tasbeehCancel,
                      child: IconButton(
                        tooltip: l10n.tasbeehCancel,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                // اسم المصدر الحالي
                Text(
                  '${l10n.quranRecitationSourceLabel}: $resolvedSourceName',
                  style: Theme.of(ctx)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: palette.textSecondary),
                ),
                if (!enabled) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _NoticeBanner(
                    icon: Icons.info_outline_rounded,
                    message: controller.source.info.disabledReason ??
                        l10n.quranRecitationDisabledMessage,
                    background: palette.accentSoft,
                    borderColor: palette.accent.withAlpha(115),
                    foreground: palette.textPrimary,
                    iconColor: palette.accent,
                  ),
                ],
                if (enabled && playback.errorKind != RecitationErrorKind.none) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _NoticeBanner(
                    icon: Icons.error_outline_rounded,
                    message: _errorMessage(l10n, playback.errorKind),
                    background: palette.danger.withAlpha(26),
                    borderColor: palette.danger.withAlpha(102),
                    foreground: palette.textPrimary,
                    iconColor: palette.danger,
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                // الآية الحالية وأزرار التشغيل
                Text(
                  '${l10n.quranRecitationCurrentAyah}: ${playback.currentAyah} / ${controller.ayahCount}',
                  textAlign: TextAlign.center,
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Semantics(
                      button: true,
                      enabled: enabled && playback.currentAyah > 1,
                      label: l10n.quranRecitationPrev,
                      child: IconButton(
                        tooltip: l10n.quranRecitationPrev,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: enabled && playback.currentAyah > 1
                            ? controller.previous
                            : null,
                        icon: const Icon(Icons.skip_previous_rounded, size: 28),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Semantics(
                      button: true,
                      enabled: enabled,
                      label: playback.isPlaying
                          ? l10n.quranRecitationPause
                          : l10n.quranRecitationPlay,
                      child: IconButton.filled(
                        tooltip: playback.isPlaying
                            ? l10n.quranRecitationPause
                            : l10n.quranRecitationPlay,
                        constraints: const BoxConstraints(
                          minWidth: 56,
                          minHeight: 56,
                        ),
                        onPressed: enabled ? controller.togglePlayPause : null,
                        icon: Icon(
                          playback.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 30,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Semantics(
                      button: true,
                      enabled:
                          enabled && playback.currentAyah < controller.ayahCount,
                      label: l10n.quranRecitationNext,
                      child: IconButton(
                        tooltip: l10n.quranRecitationNext,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: enabled &&
                                playback.currentAyah < controller.ayahCount
                            ? controller.next
                            : null,
                        icon: const Icon(Icons.skip_next_rounded, size: 28),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                // وضع التكرار: بدون / آية / مقطع
                Text(
                  l10n.quranRecitationRepeatLabel,
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    ChoiceChip(
                      label: Text(l10n.quranRecitationRepeatOff),
                      selected: playback.repeatMode == RecitationRepeatMode.off,
                      onSelected: (_) =>
                          controller.setRepeatMode(RecitationRepeatMode.off),
                    ),
                    ChoiceChip(
                      label: Text(l10n.quranRecitationRepeatAyah),
                      selected:
                          playback.repeatMode == RecitationRepeatMode.ayah,
                      onSelected: (_) =>
                          controller.setRepeatMode(RecitationRepeatMode.ayah),
                    ),
                    ChoiceChip(
                      label: Text(l10n.quranRecitationRepeatRange),
                      selected:
                          playback.repeatMode == RecitationRepeatMode.range,
                      onSelected: (_) =>
                          controller.setRepeatMode(RecitationRepeatMode.range),
                    ),
                  ],
                ),
                if (playback.repeatMode == RecitationRepeatMode.range) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _RecitationRangeFields(
                    rangeStart: playback.rangeStartAyah,
                    rangeEnd: playback.rangeEndAyah,
                    maxAyah: controller.ayahCount,
                    onApply: controller.setRange,
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                // سرعة التشغيل
                Text(
                  '${l10n.quranRecitationSpeedLabel}: ${_formatSpeedLabel(playback.speed)}',
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final speed in QuranRecitationController.allowedSpeeds)
                      ChoiceChip(
                        label: Text(_formatSpeedLabel(speed)),
                        selected: (playback.speed - speed).abs() < 0.01,
                        onSelected: (_) => controller.setSpeed(speed),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                // إدارة التنزيل حسب الطلب وعرض الحجم
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: palette.surfaceMuted,
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                    border: Border.all(color: palette.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          Text(
                            _downloadStatusLabel(l10n, download.status),
                            style: Theme.of(ctx).textTheme.bodyMedium,
                          ),
                          Text(
                            '${l10n.quranRecitationSizeLabel}: $sizeText',
                            style: Theme.of(ctx)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: palette.textSecondary),
                          ),
                        ],
                      ),
                      if (download.isActive ||
                          (download.canResume && totalBytes > 0)) ...[
                        const SizedBox(height: AppSpacing.sm),
                        LinearProgressIndicator(value: download.progress),
                      ],
                      if (enabled &&
                          download.status == RecitationDownloadStatus.error &&
                          download.errorKind != RecitationErrorKind.none) ...[
                        const SizedBox(height: AppSpacing.sm),
                        _NoticeBanner(
                          icon: Icons.warning_amber_rounded,
                          message: _errorMessage(l10n, download.errorKind),
                          background: palette.danger.withAlpha(26),
                          borderColor: palette.danger.withAlpha(102),
                          foreground: palette.textPrimary,
                          iconColor: palette.danger,
                        ),
                      ],
                      if (enabled && controller.lastVerifySucceeded) ...[
                        const SizedBox(height: AppSpacing.sm),
                        _NoticeBanner(
                          icon: Icons.verified_outlined,
                          message: l10n.quranRecitationVerifyOk,
                          background: palette.primarySoft,
                          borderColor: palette.primary.withAlpha(90),
                          foreground: palette.textPrimary,
                          iconColor: palette.primary,
                        ),
                      ],
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: enabled &&
                                    !download.isActive &&
                                    download.status !=
                                        RecitationDownloadStatus.downloaded
                                ? controller.startOrResumeDownload
                                : null,
                            icon: Icon(
                              download.canResume
                                  ? Icons.play_for_work_rounded
                                  : Icons.download_rounded,
                            ),
                            label: Text(
                              download.canResume
                                  ? l10n.quranRecitationResume
                                  : l10n.quranRecitationDownload,
                            ),
                          ),
                          if (download.isActive)
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed: controller.cancelDownload,
                              icon: const Icon(Icons.stop_circle_outlined),
                              label: Text(l10n.quranRecitationCancel),
                            ),
                          if (download.canDelete)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                                foregroundColor: palette.danger,
                              ),
                              onPressed: controller.deleteDownload,
                              icon: const Icon(Icons.delete_outline_rounded),
                              label: Text(l10n.quranRecitationDelete),
                            ),
                          if (enabled &&
                              download.status ==
                                  RecitationDownloadStatus.downloaded)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed: controller.verifyFile,
                              icon: const Icon(Icons.verified_user_outlined),
                              label: Text(l10n.quranRecitationVerify),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({
    required this.icon,
    required this.message,
    required this.background,
    required this.borderColor,
    required this.foreground,
    required this.iconColor,
  });

  final IconData icon;
  final String message;
  final Color background;
  final Color borderColor;
  final Color foreground;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadii.sm),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecitationRangeFields extends StatefulWidget {
  const _RecitationRangeFields({
    required this.rangeStart,
    required this.rangeEnd,
    required this.maxAyah,
    required this.onApply,
  });

  final int rangeStart;
  final int rangeEnd;
  final int maxAyah;
  final bool Function(int startAyah, int endAyah) onApply;

  @override
  State<_RecitationRangeFields> createState() => _RecitationRangeFieldsState();
}

class _RecitationRangeFieldsState extends State<_RecitationRangeFields> {
  late final TextEditingController _fromController;
  late final TextEditingController _toController;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _fromController = TextEditingController(text: '${widget.rangeStart}');
    _toController = TextEditingController(text: '${widget.rangeEnd}');
  }

  @override
  void didUpdateWidget(covariant _RecitationRangeFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rangeStart != widget.rangeStart) {
      _fromController.text = '${widget.rangeStart}';
    }
    if (oldWidget.rangeEnd != widget.rangeEnd) {
      _toController.text = '${widget.rangeEnd}';
    }
  }

  @override
  void dispose() {
    _fromController.dispose();
    _toController.dispose();
    super.dispose();
  }

  void _applyRange(AppStrings l10n) {
    final start = QuranService.parseArabicOrAsciiInt(_fromController.text);
    final end = QuranService.parseArabicOrAsciiInt(_toController.text);
    if (start == null || end == null || !widget.onApply(start, end)) {
      setState(() {
        _errorText = l10n.quranRecitationRangeInvalid;
      });
      return;
    }
    setState(() {
      _errorText = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _fromController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: l10n.quranRecitationRangeFrom,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: TextField(
                controller: _toController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: l10n.quranRecitationRangeTo,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
              ),
              onPressed: () => _applyRange(l10n),
              child: Text(l10n.quranRecitationRangeApply),
            ),
          ],
        ),
        if (_errorText != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            _errorText!,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: palette.danger),
          ),
        ],
      ],
    );
  }
}
