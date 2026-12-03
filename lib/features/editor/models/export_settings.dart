enum ExportRange { entireTimeline, workArea }

enum ExportResolution { original, p1080, p720, p480 }

enum ExportFrameRate { source, fps24, fps30, fps60 }

enum ExportQuality { compact, balanced, high, maximum }

/// Container and codec of the delivered file.
enum ExportFormat {
  /// H.264 in MP4: plays everywhere.
  mp4H264,

  /// HEVC in MP4: roughly half the size at the same quality; supported by
  /// modern phones, macOS, Windows with the HEVC extension, and most social
  /// platforms.
  mp4Hevc,

  /// Animated GIF without audio, for chats, docs and READMEs.
  gif,
}

/// One-tap starting points. Picking one sets the individual options, which
/// stay editable.
enum ExportPreset { social, highQuality, smallFile, gif }

class ExportSettings {
  final ExportResolution resolution;
  final ExportFrameRate frameRate;
  final ExportQuality quality;
  final bool includeAudio;
  final bool burnSubtitles;
  final bool saveToGallery;
  final ExportRange range;
  final ExportFormat format;

  const ExportSettings({
    this.resolution = ExportResolution.original,
    this.frameRate = ExportFrameRate.source,
    this.quality = ExportQuality.high,
    this.includeAudio = true,
    this.burnSubtitles = true,
    this.saveToGallery = true,
    this.range = ExportRange.entireTimeline,
    this.format = ExportFormat.mp4H264,
  });

  /// GIFs are capped well below video resolutions: past 480p they grow to
  /// tens of megabytes without looking better in the places GIFs are used.
  static const int gifDefaultHeight = 480;
  static const int gifMaximumHeight = 720;
  static const int gifDefaultFps = 15;
  static const int gifMaximumFps = 30;

  bool get isGif => format == ExportFormat.gif;

  String get fileExtension => isGif ? 'gif' : 'mp4';

  /// Whether the file will carry an audio stream. GIF has no audio.
  bool get includesAudio => includeAudio && !isGif;

  ExportSettings applyPreset(ExportPreset preset) => switch (preset) {
    ExportPreset.social => copyWith(
      format: ExportFormat.mp4H264,
      resolution: ExportResolution.p1080,
      frameRate: ExportFrameRate.fps30,
      quality: ExportQuality.high,
    ),
    // Matches the defaults: never upscales, keeps the source cadence.
    ExportPreset.highQuality => copyWith(
      format: ExportFormat.mp4H264,
      resolution: ExportResolution.original,
      frameRate: ExportFrameRate.source,
      quality: ExportQuality.high,
    ),
    ExportPreset.smallFile => copyWith(
      format: ExportFormat.mp4Hevc,
      resolution: ExportResolution.p720,
      frameRate: ExportFrameRate.fps30,
      quality: ExportQuality.balanced,
    ),
    ExportPreset.gif => copyWith(
      format: ExportFormat.gif,
      resolution: ExportResolution.p480,
      frameRate: ExportFrameRate.source,
      quality: ExportQuality.balanced,
    ),
  };

  /// The preset these settings currently match, if any.
  ExportPreset? get matchingPreset {
    for (final preset in ExportPreset.values) {
      final candidate = applyPreset(preset);
      if (candidate.format == format &&
          candidate.resolution == resolution &&
          candidate.frameRate == frameRate &&
          candidate.quality == quality) {
        return preset;
      }
    }
    return null;
  }

  String get formatLabel => switch (format) {
    ExportFormat.mp4H264 => 'MP4 · H.264',
    ExportFormat.mp4Hevc => 'MP4 · HEVC',
    ExportFormat.gif => 'GIF',
  };

  int? get targetHeight {
    if (isGif) {
      return switch (resolution) {
        ExportResolution.original || ExportResolution.p480 => gifDefaultHeight,
        _ => gifMaximumHeight,
      };
    }
    switch (resolution) {
      case ExportResolution.original:
        return null;
      case ExportResolution.p1080:
        return 1080;
      case ExportResolution.p720:
        return 720;
      case ExportResolution.p480:
        return 480;
    }
  }

  int? get targetFps {
    if (isGif) {
      return switch (frameRate) {
        ExportFrameRate.source => gifDefaultFps,
        ExportFrameRate.fps24 => 24,
        _ => gifMaximumFps,
      };
    }
    switch (frameRate) {
      case ExportFrameRate.source:
        return null;
      case ExportFrameRate.fps24:
        return 24;
      case ExportFrameRate.fps30:
        return 30;
      case ExportFrameRate.fps60:
        return 60;
    }
  }

  int get crf {
    switch (quality) {
      case ExportQuality.compact:
        return 28;
      case ExportQuality.balanced:
        return 23;
      case ExportQuality.high:
        return 19;
      case ExportQuality.maximum:
        return 16;
    }
  }

  String get preset {
    switch (quality) {
      case ExportQuality.compact:
        return 'veryfast';
      case ExportQuality.balanced:
        return 'fast';
      case ExportQuality.high:
        return 'faster';
      case ExportQuality.maximum:
        return 'fast';
    }
  }

  String get resolutionLabel {
    switch (resolution) {
      case ExportResolution.original:
        return 'Original';
      case ExportResolution.p1080:
        return '1080p';
      case ExportResolution.p720:
        return '720p';
      case ExportResolution.p480:
        return '480p';
    }
  }

  String get frameRateLabel {
    switch (frameRate) {
      case ExportFrameRate.source:
        return 'Source';
      case ExportFrameRate.fps24:
        return '24 fps';
      case ExportFrameRate.fps30:
        return '30 fps';
      case ExportFrameRate.fps60:
        return '60 fps';
    }
  }

  String get qualityLabel {
    switch (quality) {
      case ExportQuality.compact:
        return 'Compact';
      case ExportQuality.balanced:
        return 'Balanced';
      case ExportQuality.high:
        return 'High';
      case ExportQuality.maximum:
        return 'Maximum';
    }
  }

  ExportSettings copyWith({
    ExportResolution? resolution,
    ExportFrameRate? frameRate,
    ExportQuality? quality,
    bool? includeAudio,
    bool? burnSubtitles,
    bool? saveToGallery,
    ExportRange? range,
    ExportFormat? format,
  }) {
    return ExportSettings(
      resolution: resolution ?? this.resolution,
      frameRate: frameRate ?? this.frameRate,
      quality: quality ?? this.quality,
      includeAudio: includeAudio ?? this.includeAudio,
      burnSubtitles: burnSubtitles ?? this.burnSubtitles,
      saveToGallery: saveToGallery ?? this.saveToGallery,
      range: range ?? this.range,
      format: format ?? this.format,
    );
  }
}
