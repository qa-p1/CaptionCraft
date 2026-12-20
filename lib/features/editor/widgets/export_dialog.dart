import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/audio_export_encoders.dart';
import '../../../core/utils/timeline_interchange_export.dart';
import '../../../core/utils/youtube_chapters.dart';
import '../models/export_settings.dart';
import '../models/timeline_models.dart';
import '../services/timeline_file_saver.dart';

/// What the export produces.
enum ExportOutputKind { video, audio, frame, timelineFile }

/// Text deliverables written from the timeline without rendering.
enum TimelineFileChoice { fcpxml, edl, youtubeChapters }

/// Professional delivery settings for the final timeline render.
class ExportDialog extends StatefulWidget {
  final ValueChanged<ExportSettings> onExport;
  final bool hasWorkArea;

  /// Decides which audio-only formats this device can encode.
  final AudioExportEncoders? audioEncoders;

  /// The playhead. When given, the dialog offers saving that frame as a PNG.
  final Duration? stillFramePosition;

  /// The edit. When given, the dialog offers FCPXML, EDL and YouTube
  /// chapters, written straight from it.
  final EditorTimeline? timeline;
  final String projectName;
  final TimelineFileSaver? timelineFileSaver;

  const ExportDialog({
    super.key,
    required this.onExport,
    this.hasWorkArea = false,
    this.audioEncoders,
    this.stillFramePosition,
    this.timeline,
    this.projectName = 'CaptionCraft',
    this.timelineFileSaver,
  });

  @override
  State<ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<ExportDialog> {
  late ExportSettings _settings;
  late ExportSettings _videoSettings;
  bool _isExporting = false;
  bool _customizing = false;
  ExportOutputKind _kind = ExportOutputKind.video;
  List<ExportFormat>? _audioFormats;
  TimelineFileChoice _fileChoice = TimelineFileChoice.fcpxml;
  String? _fileStatus;
  bool _fileStatusIsError = false;
  bool _savingFile = false;
  YouTubeChapterResult? _chapters;

  YouTubeChapterResult get _chapterResult =>
      _chapters ??= YouTubeChapters.build(
        widget.timeline?.markers ?? const [],
        timelineDuration: widget.timeline?.duration ?? Duration.zero,
      );

  bool get _supportsGallery => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    _settings = ExportSettings(saveToGallery: _supportsGallery);
    _videoSettings = _settings;
    (widget.audioEncoders ?? AudioExportEncoders.instance)
        .availableFormats()
        .then(
          (formats) {
            if (!mounted) return;
            setState(() {
              _audioFormats = formats;
              if (_kind == ExportOutputKind.audio &&
                  formats.isNotEmpty &&
                  !formats.contains(_settings.format)) {
                _settings = _settings.copyWith(format: formats.first);
              }
            });
          },
          onError: (Object _) {
            if (mounted) setState(() => _audioFormats = const []);
          },
        );
  }

  void _update(ExportSettings next) => setState(() => _settings = next);

  void _selectKind(ExportOutputKind kind) {
    if (kind == _kind) return;
    setState(() {
      final previous = _kind;
      if (previous == ExportOutputKind.video) _videoSettings = _settings;
      // A frame has no range, so leaving it keeps the range chosen before.
      final range = previous == ExportOutputKind.frame
          ? _videoSettings.range
          : _settings.range;
      _kind = kind;
      switch (kind) {
        case ExportOutputKind.video:
          _settings = _videoSettings.copyWith(range: range);
        case ExportOutputKind.audio:
          final formats = _audioFormats ?? const [];
          _settings = _videoSettings.copyWith(
            format: formats.isEmpty ? ExportFormat.audioAac : formats.first,
            quality: ExportQuality.high,
            range: range,
          );
        case ExportOutputKind.timelineFile:
          _settings = _videoSettings;
        case ExportOutputKind.frame:
          _settings = _videoSettings.copyWith(
            format: ExportFormat.framePng,
            resolution: ExportResolution.original,
            range: ExportRange.entireTimeline,
            stillFramePosition: widget.stillFramePosition ?? Duration.zero,
          );
      }
    });
  }

  bool get _canExport => switch (_kind) {
    ExportOutputKind.video || ExportOutputKind.frame => true,
    ExportOutputKind.timelineFile =>
      !_savingFile &&
          (_fileChoice != TimelineFileChoice.youtubeChapters ||
              _chapterResult.text.isNotEmpty),
    ExportOutputKind.audio =>
      _audioFormats?.contains(_settings.format) ?? false,
  };

  @override
  Widget build(BuildContext context) {
    final viewport = MediaQuery.sizeOf(context);
    final gif = _settings.isGif;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 540,
          maxHeight: viewport.height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeader(),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.hasWorkArea &&
                        _kind != ExportOutputKind.frame &&
                        _kind != ExportOutputKind.timelineFile) ...[
                      _sectionLabel('RANGE'),
                      const SizedBox(height: 8),
                      _choiceWrap<ExportRange>(
                        values: ExportRange.values,
                        selected: _settings.range,
                        label: (range) => range == ExportRange.workArea
                            ? 'Work area'
                            : 'Entire timeline',
                        onSelected: (range) =>
                            _update(_settings.copyWith(range: range)),
                      ),
                      const SizedBox(height: 18),
                    ],
                    _sectionLabel('OUTPUT'),
                    const SizedBox(height: 8),
                    _buildKindSelector(),
                    const SizedBox(height: 18),
                    if (_kind == ExportOutputKind.audio)
                      _buildAudioOptions()
                    else if (_kind == ExportOutputKind.frame)
                      _buildFrameOptions()
                    else if (_kind == ExportOutputKind.timelineFile)
                      _buildTimelineFileOptions()
                    else
                      ..._buildVideoOptions(gif),
                  ],
                ),
              ),
            ),
            _buildFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildKindSelector() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final kind in ExportOutputKind.values)
          if ((kind != ExportOutputKind.frame ||
                  widget.stillFramePosition != null) &&
              (kind != ExportOutputKind.timelineFile ||
                  widget.timeline != null))
            ChoiceChip(
              key: ValueKey('export_kind_${kind.name}'),
              avatar: Icon(
                switch (kind) {
                  ExportOutputKind.video => Icons.movie_creation_outlined,
                  ExportOutputKind.audio => Icons.graphic_eq_rounded,
                  ExportOutputKind.frame => Icons.image_outlined,
                  ExportOutputKind.timelineFile => Icons.account_tree_outlined,
                },
                size: 16,
                color: kind == _kind ? kAccent : kTextSecondary,
              ),
              label: Text(switch (kind) {
                ExportOutputKind.video => 'Video',
                ExportOutputKind.audio => 'Audio only',
                ExportOutputKind.frame => 'Frame (PNG)',
                ExportOutputKind.timelineFile => 'Timeline file',
              }),
              selected: kind == _kind,
              showCheckmark: false,
              side: BorderSide(color: kind == _kind ? kAccent : kBorder),
              labelStyle: TextStyle(
                color: kind == _kind ? kTextPrimary : kTextSecondary,
                fontSize: 13,
                fontWeight: kind == _kind ? FontWeight.w800 : FontWeight.w600,
              ),
              onSelected: _isExporting ? null : (_) => _selectKind(kind),
            ),
      ],
    );
  }

  Widget _buildAudioOptions() {
    final formats = _audioFormats;
    if (formats == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 10),
            Text(
              'Checking audio encoders…',
              style: TextStyle(color: kTextSecondary, fontSize: 12.5),
            ),
          ],
        ),
      );
    }
    if (formats.isEmpty) {
      return const Text(
        'No audio encoder is available on this device, so an audio-only '
        'export cannot be made here.',
        style: TextStyle(color: kTextSecondary, fontSize: 12.5),
      );
    }
    final lossy =
        _settings.format == ExportFormat.audioAac ||
        _settings.format == ExportFormat.audioMp3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel('AUDIO FORMAT'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final format in formats)
              KeyedSubtree(
                key: ValueKey('export_audio_${format.name}'),
                child: _choiceWrap<ExportFormat>(
                  values: [format],
                  selected: _settings.format,
                  label: (value) => switch (value) {
                    ExportFormat.audioAac => 'AAC (.m4a)',
                    ExportFormat.audioMp3 => 'MP3',
                    ExportFormat.audioWav => 'WAV',
                    ExportFormat.audioFlac => 'FLAC',
                    _ => value.name,
                  },
                  onSelected: (value) =>
                      _update(_settings.copyWith(format: value)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(switch (_settings.format) {
          ExportFormat.audioMp3 => 'Plays on every device and player.',
          ExportFormat.audioWav =>
            'Uncompressed 16-bit, 48 kHz. Largest file; best for further '
                'editing.',
          ExportFormat.audioFlac => 'Lossless and about half the size of WAV.',
          _ => 'Small and high quality. Plays on phones, Macs and PCs.',
        }, style: const TextStyle(color: kTextSecondary, fontSize: 12.5)),
        if (lossy) ...[
          const SizedBox(height: 16),
          _sectionLabel('BITRATE'),
          const SizedBox(height: 8),
          _choiceWrap<ExportQuality>(
            values: ExportQuality.values,
            selected: _settings.quality,
            label: (value) => switch (value) {
              ExportQuality.compact => '128 kbps',
              ExportQuality.balanced => '192 kbps',
              ExportQuality.high => '256 kbps',
              ExportQuality.maximum => '320 kbps',
            },
            onSelected: (value) => _update(_settings.copyWith(quality: value)),
          ),
        ],
        const SizedBox(height: 10),
        const Text(
          'The full mix: every track, fade, volume change, ducking and '
          'master effect, exactly as in the video export.',
          style: TextStyle(color: kTextSecondary, fontSize: 12),
        ),
      ],
    );
  }

  Widget _buildTimelineFileOptions() {
    final chapters = _chapterResult;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel('FILE'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final choice in TimelineFileChoice.values)
              KeyedSubtree(
                key: ValueKey('export_file_${choice.name}'),
                child: _choiceWrap<TimelineFileChoice>(
                  values: [choice],
                  selected: _fileChoice,
                  label: (value) => switch (value) {
                    TimelineFileChoice.fcpxml => 'Final Cut / Resolve XML',
                    TimelineFileChoice.edl => 'EDL',
                    TimelineFileChoice.youtubeChapters => 'YouTube chapters',
                  },
                  onSelected: (value) => setState(() {
                    _fileChoice = value;
                    _fileStatus = null;
                  }),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(switch (_fileChoice) {
          TimelineFileChoice.fcpxml =>
            'FCPXML 1.10 for Final Cut Pro and DaVinci Resolve: every clip on '
                'its track at frame-accurate positions, linked to your '
                'original media, with markers and chapters. Effects, titles, '
                'captions and speed changes stay in CaptionCraft.',
          TimelineFileChoice.edl =>
            'CMX3600 edit list of the base layer and up to four audio '
                'tracks, for conforming in Resolve, Premiere or Avid.',
          TimelineFileChoice.youtubeChapters =>
            'Paste these into the YouTube description to split the video '
                'into chapters.',
        }, style: const TextStyle(color: kTextSecondary, fontSize: 12.5)),
        if (_fileChoice == TimelineFileChoice.youtubeChapters) ...[
          const SizedBox(height: 14),
          if (chapters.text.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
              decoration: BoxDecoration(
                color: kSurfaceElevated,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kBorder),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SelectableText(
                      chapters.text.trimRight(),
                      style: const TextStyle(
                        fontFamily: 'Space Mono',
                        color: kTextPrimary,
                        fontSize: 12.5,
                        height: 1.5,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('export_copy_chapters'),
                    tooltip: 'Copy chapters',
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: chapters.text),
                      );
                      if (!mounted) return;
                      setState(() {
                        _fileStatus = 'Chapters copied.';
                        _fileStatusIsError = false;
                      });
                    },
                  ),
                ],
              ),
            ),
          for (final problem in chapters.problems)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    color: kWarning,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      problem,
                      style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
        if (_fileStatus != null) ...[
          const SizedBox(height: 12),
          Text(
            _fileStatus!,
            key: const ValueKey('export_file_status'),
            style: TextStyle(
              color: _fileStatusIsError ? kError : kSuccess,
              fontSize: 12.5,
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _saveTimelineFile() async {
    final timeline = widget.timeline;
    if (timeline == null || _savingFile) return;
    setState(() {
      _savingFile = true;
      _fileStatus = null;
    });
    try {
      final name = widget.projectName
          .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]+'), ' ')
          .trim();
      final baseName = name.isEmpty ? 'CaptionCraft' : name;
      final (fileName, extension, contents) = switch (_fileChoice) {
        TimelineFileChoice.fcpxml => (
          baseName,
          'fcpxml',
          TimelineInterchangeExport.buildFcpxml(
            timeline,
            projectName: baseName,
            format: TimelineInterchangeExport.formatFor(timeline),
          ),
        ),
        TimelineFileChoice.edl => (
          baseName,
          'edl',
          TimelineInterchangeExport.buildEdl(
            timeline,
            title: baseName,
            framesPerSecond: TimelineInterchangeExport.formatFor(
              timeline,
            ).framesPerSecond,
          ),
        ),
        TimelineFileChoice.youtubeChapters => (
          '$baseName chapters',
          'txt',
          _chapterResult.text,
        ),
      };
      if (extension == 'fcpxml') {
        final problem = checkXmlWellFormed(contents);
        if (problem != null) {
          throw StateError('The XML could not be built ($problem).');
        }
      }
      final saver = widget.timelineFileSaver ?? saveTimelineTextFile;
      final savedTo = await saver(
        fileName: fileName,
        extension: extension,
        contents: contents,
      );
      if (!mounted) return;
      setState(() {
        _fileStatus = savedTo == null ? null : 'Saved to $savedTo';
        _fileStatusIsError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _fileStatus =
            'Could not save: ${switch (error) {
              StateError(:final message) => message,
              FormatException(:final message) => message,
              _ => '$error'.replaceFirst('Exception: ', ''),
            }}';
        _fileStatusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _savingFile = false);
    }
  }

  Widget _buildFrameOptions() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: kSurfaceElevated,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kBorder),
          ),
          child: Row(
            children: [
              const Icon(Icons.image_outlined, color: kAccent, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Frame at ${formatStillFramePosition(_settings.stillFramePosition)}'
                  ' (playhead), with every effect, title and caption.',
                  key: const ValueKey('export_frame_position'),
                  style: const TextStyle(color: kTextPrimary, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _sectionLabel('RESOLUTION'),
        const SizedBox(height: 8),
        _choiceWrap<ExportResolution>(
          values: ExportResolution.values,
          selected: _settings.resolution,
          label: (value) => switch (value) {
            ExportResolution.original => 'Original',
            ExportResolution.p1080 => '1080p',
            ExportResolution.p720 => '720p',
            ExportResolution.p480 => '480p',
          },
          onSelected: (value) => _update(_settings.copyWith(resolution: value)),
        ),
        const SizedBox(height: 12),
        _buildToggleRow(
          key: const ValueKey('export_captions_toggle'),
          icon: Icons.closed_caption_rounded,
          label: 'Include captions',
          value: _settings.burnSubtitles,
          onChanged: (value) =>
              _update(_settings.copyWith(burnSubtitles: value)),
        ),
        if (_supportsGallery)
          _buildToggleRow(
            key: const ValueKey('export_gallery_toggle'),
            icon: Icons.photo_library_outlined,
            label: 'Copy to gallery',
            value: _settings.saveToGallery,
            onChanged: (value) =>
                _update(_settings.copyWith(saveToGallery: value)),
          ),
      ],
    );
  }

  List<Widget> _buildVideoOptions(bool gif) {
    return [
      _sectionLabel('EXPORT FOR'),
      const SizedBox(height: 10),
      _buildPresetGrid(),
      const SizedBox(height: 14),
      _buildToggleRow(
        key: const ValueKey('export_captions_toggle'),
        icon: Icons.closed_caption_rounded,
        label: 'Burn in captions',
        value: _settings.burnSubtitles,
        onChanged: (value) => _update(_settings.copyWith(burnSubtitles: value)),
      ),
      if (_supportsGallery)
        _buildToggleRow(
          key: const ValueKey('export_gallery_toggle'),
          icon: Icons.photo_library_outlined,
          label: 'Copy to gallery',
          value: _settings.saveToGallery,
          onChanged: (value) =>
              _update(_settings.copyWith(saveToGallery: value)),
        ),
      const SizedBox(height: 6),
      _buildCustomizeHeader(),
      AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: _customizing
            ? _buildCustomOptions(gif)
            : const SizedBox(width: double.infinity),
      ),
    ];
  }

  Widget _buildPresetGrid() {
    final selected = _settings.matchingPreset;
    final cards = [
      for (final preset in ExportPreset.values)
        _PresetCard(
          key: ValueKey('export_preset_${preset.name}'),
          preset: preset,
          selected: preset == selected,
          onTap: () => _update(_settings.applyPreset(preset)),
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 460 ? 4 : 2;
        const gap = 10.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final card in cards) SizedBox(width: width, child: card),
          ],
        );
      },
    );
  }

  Widget _buildCustomizeHeader() {
    final summary = [
      _settings.formatLabel,
      _settings.isGif
          ? '${_settings.targetHeight}p'
          : _settings.resolutionLabel,
      _settings.isGif ? '${_settings.targetFps} fps' : _settings.frameRateLabel,
      if (!_settings.isGif) _settings.qualityLabel,
    ].join(' · ');
    return InkWell(
      key: const ValueKey('export_customize'),
      borderRadius: BorderRadius.circular(10),
      onTap: () => setState(() => _customizing = !_customizing),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.tune_rounded, size: 18, color: kTextSecondary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Customize',
                    style: TextStyle(
                      color: kTextPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    summary,
                    key: const ValueKey('export_summary'),
                    style: const TextStyle(
                      color: kTextSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            AnimatedRotation(
              turns: _customizing ? 0.5 : 0,
              duration: const Duration(milliseconds: 180),
              child: const Icon(
                Icons.expand_more_rounded,
                color: kTextSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomOptions(bool gif) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel('FORMAT'),
          const SizedBox(height: 8),
          _choiceWrap<ExportFormat>(
            values: const [
              ExportFormat.mp4H264,
              ExportFormat.mp4Hevc,
              ExportFormat.gif,
            ],
            selected: _settings.format,
            label: (value) => switch (value) {
              ExportFormat.mp4H264 => 'MP4 (H.264)',
              ExportFormat.mp4Hevc => 'MP4 (HEVC)',
              ExportFormat.gif => 'GIF',
              _ => _settings.formatLabel,
            },
            onSelected: (value) => _update(_settings.copyWith(format: value)),
          ),
          const SizedBox(height: 6),
          Text(switch (_settings.format) {
            ExportFormat.mp4H264 => 'Plays everywhere.',
            ExportFormat.mp4Hevc =>
              'About half the size. Plays on modern phones, Macs and most '
                  'social apps; older Windows PCs may need the HEVC '
                  'extension.',
            ExportFormat.gif =>
              'Silent, looping and capped at 720p. Best for short clips.',
            _ => '',
          }, style: const TextStyle(color: kTextSecondary, fontSize: 12.5)),
          const SizedBox(height: 16),
          _sectionLabel('RESOLUTION'),
          const SizedBox(height: 8),
          _choiceWrap<ExportResolution>(
            values: gif
                ? const [ExportResolution.p480, ExportResolution.p720]
                : ExportResolution.values,
            selected: gif && _settings.resolution == ExportResolution.original
                ? ExportResolution.p480
                : gif && _settings.resolution == ExportResolution.p1080
                ? ExportResolution.p720
                : _settings.resolution,
            label: (value) => switch (value) {
              ExportResolution.original => 'Original',
              ExportResolution.p1080 => '1080p',
              ExportResolution.p720 => '720p',
              ExportResolution.p480 => '480p',
            },
            onSelected: (value) =>
                _update(_settings.copyWith(resolution: value)),
          ),
          const SizedBox(height: 16),
          _sectionLabel('FRAME RATE'),
          const SizedBox(height: 8),
          _choiceWrap<ExportFrameRate>(
            values: ExportFrameRate.values,
            selected: _settings.frameRate,
            label: (value) => switch (value) {
              ExportFrameRate.source => gif ? '15 fps' : 'Same as source',
              ExportFrameRate.fps24 => '24 fps',
              ExportFrameRate.fps30 => '30 fps',
              ExportFrameRate.fps60 => gif ? '30 fps max' : '60 fps',
            },
            onSelected: (value) =>
                _update(_settings.copyWith(frameRate: value)),
          ),
          if (!gif) ...[
            const SizedBox(height: 16),
            _sectionLabel('QUALITY'),
            const SizedBox(height: 8),
            _choiceWrap<ExportQuality>(
              values: ExportQuality.values,
              selected: _settings.quality,
              label: (value) => switch (value) {
                ExportQuality.compact => 'Smaller file',
                ExportQuality.balanced => 'Balanced',
                ExportQuality.high => 'High',
                ExportQuality.maximum => 'Maximum',
              },
              onSelected: (value) =>
                  _update(_settings.copyWith(quality: value)),
            ),
            const SizedBox(height: 12),
            _buildToggleRow(
              key: const ValueKey('export_audio_toggle'),
              icon: Icons.graphic_eq_rounded,
              label: 'Include audio',
              value: _settings.includeAudio,
              onChanged: (value) =>
                  _update(_settings.copyWith(includeAudio: value)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
      decoration: const BoxDecoration(
        color: kSurfaceElevated,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(bottom: BorderSide(color: kBorder)),
      ),
      child: Row(
        children: [
          const Icon(Icons.ios_share_rounded, color: kAccent, size: 22),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Export',
              style: TextStyle(
                color: kTextPrimary,
                fontSize: 19,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.35,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Close',
            onPressed: _isExporting ? null : () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 17),
      decoration: const BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
        border: Border(top: BorderSide(color: kBorder)),
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _isExporting ? null : () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              key: const ValueKey('export_start'),
              onPressed: _isExporting || !_canExport
                  ? null
                  : _kind == ExportOutputKind.timelineFile
                  ? _saveTimelineFile
                  : () {
                      setState(() => _isExporting = true);
                      widget.onExport(_settings);
                    },
              icon: _isExporting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        color: kOnAccent,
                        strokeWidth: 2,
                      ),
                    )
                  : Icon(
                      _kind == ExportOutputKind.timelineFile
                          ? Icons.save_alt_rounded
                          : _settings.isStillFrame
                          ? Icons.image_outlined
                          : _settings.isAudioOnly
                          ? Icons.graphic_eq_rounded
                          : _settings.isGif
                          ? Icons.gif_box_outlined
                          : Icons.movie_creation_outlined,
                      size: 18,
                    ),
              label: Text(
                _isExporting
                    ? 'Starting…'
                    : _kind == ExportOutputKind.timelineFile
                    ? (_savingFile ? 'Saving…' : 'Save file')
                    : _settings.isStillFrame
                    ? 'Save frame'
                    : _settings.isAudioOnly
                    ? 'Export audio'
                    : _settings.isGif
                    ? 'Export GIF'
                    : 'Export video',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToggleRow({
    required Key key,
    required IconData icon,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(10),
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Icon(icon, size: 18, color: value ? kAccent : kTextSecondary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: kTextPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Switch.adaptive(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(String label) {
    return Text(
      label,
      style: const TextStyle(
        color: kTextSecondary,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.9,
      ),
    );
  }

  Widget _choiceWrap<T>({
    required List<T> values,
    required T selected,
    required String Function(T value) label,
    required ValueChanged<T> onSelected,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: values.map((value) {
        final isSelected = value == selected;
        return ChoiceChip(
          label: Text(label(value)),
          selected: isSelected,
          showCheckmark: false,
          side: BorderSide(color: isSelected ? kAccent : kBorder),
          labelStyle: TextStyle(
            color: isSelected ? kTextPrimary : kTextSecondary,
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
          ),
          avatar: isSelected
              ? const Icon(Icons.check_rounded, color: kAccent, size: 15)
              : null,
          onSelected: (enabled) {
            if (enabled) onSelected(value);
          },
        );
      }).toList(),
    );
  }
}

class _PresetCard extends StatelessWidget {
  const _PresetCard({
    super.key,
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final ExportPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, title, detail) = switch (preset) {
      ExportPreset.social => (Icons.public_rounded, 'Social', '1080p · 30 fps'),
      ExportPreset.highQuality => (
        Icons.high_quality_rounded,
        'Best quality',
        'Original size',
      ),
      ExportPreset.smallFile => (
        Icons.compress_rounded,
        'Small file',
        '720p · HEVC',
      ),
      ExportPreset.gif => (Icons.gif_box_outlined, 'GIF', '480p · no sound'),
    };
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? kAccent.withValues(alpha: 0.1) : kSurfaceElevated,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? kAccent : kBorder,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: selected ? kAccent : kTextSecondary),
                const SizedBox(height: 10),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: kTextPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kTextSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// `mm:ss.cc` (or `h:mm:ss.cc`) for the frame-export label.
String formatStillFramePosition(Duration position) {
  final safe = position.isNegative ? Duration.zero : position;
  final hours = safe.inHours;
  final minutes = safe.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = safe.inSeconds.remainder(60).toString().padLeft(2, '0');
  final hundredths = (safe.inMilliseconds.remainder(1000) ~/ 10)
      .toString()
      .padLeft(2, '0');
  return hours > 0
      ? '$hours:$minutes:$seconds.$hundredths'
      : '$minutes:$seconds.$hundredths';
}
