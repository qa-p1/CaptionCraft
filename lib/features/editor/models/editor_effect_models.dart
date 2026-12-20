import 'dart:math' as math;

import '../../../core/utils/project_parse_diagnostics.dart';

import 'package:uuid/uuid.dart';

enum EditorEffectDomain { visual, audio }

enum EditorEffectScope {
  clip,
  track,
  group,
  compound,
  adjustmentLayer,
  audioBus,
  project,
}

enum EditorEffectType {
  gaussianBlur,
  directionalBlur,
  motionBlur,
  sharpen,
  glow,
  bloom,
  vignette,
  grain,
  noise,
  pixelate,
  mosaic,
  posterize,
  emboss,
  edgeDetection,
  chromaticAberration,
  lensDistortion,
  fisheye,
  warp,
  ripple,
  wave,
  shake,
  glitch,
  rgbSplit,
  scanLines,
  vhs,
  crt,
  halftone,
  comic,
  sketch,
  stylized,
  dropShadow,
  outline,
  stroke,
  reflection,
  flare,
  glare,
  bokeh,
  lightLeak,
  prism,
  cinematicGlow,
  colorGrade,
  lut,
  equalizer,
  compressor,
  limiter,
  noiseGate,
  deEsser,
  noiseReduction,
  hissReduction,
  humReduction,
  windReduction,
  clickRemoval,
  declip,
  dialogueEnhance,
  deReverb,
  reverb,
  delay,
  distortion,
  pitch,
  timeStretch,
}

enum EditorEffectMaskShape { rectangle, ellipse, freeform }

enum EditorEffectInterpolation { hold, linear, easeIn, easeOut, easeInOut }

enum EditorAudioChannelMode { stereo, mono, dualMono, leftOnly, rightOnly }

enum EditorColorSpace { automatic, sdr709, log, hlg, pq, wideGamut }

enum EditorToneMapMode { hable, reinhard, mobius }

const Map<EditorEffectType, String> _effectLabels = {
  EditorEffectType.gaussianBlur: 'Gaussian Blur',
  EditorEffectType.directionalBlur: 'Directional Blur',
  EditorEffectType.motionBlur: 'Motion Blur',
  EditorEffectType.sharpen: 'Sharpen',
  EditorEffectType.glow: 'Glow',
  EditorEffectType.bloom: 'Bloom',
  EditorEffectType.vignette: 'Vignette',
  EditorEffectType.grain: 'Film Grain',
  EditorEffectType.noise: 'Noise',
  EditorEffectType.pixelate: 'Pixelate',
  EditorEffectType.mosaic: 'Mosaic',
  EditorEffectType.posterize: 'Posterize',
  EditorEffectType.emboss: 'Emboss',
  EditorEffectType.edgeDetection: 'Edge Detection',
  EditorEffectType.chromaticAberration: 'Chromatic Aberration',
  EditorEffectType.lensDistortion: 'Lens Distortion',
  EditorEffectType.fisheye: 'Fisheye',
  EditorEffectType.warp: 'Warp',
  EditorEffectType.ripple: 'Ripple',
  EditorEffectType.wave: 'Wave',
  EditorEffectType.shake: 'Shake',
  EditorEffectType.glitch: 'Glitch',
  EditorEffectType.rgbSplit: 'RGB Split',
  EditorEffectType.scanLines: 'Scan Lines',
  EditorEffectType.vhs: 'VHS',
  EditorEffectType.crt: 'CRT',
  EditorEffectType.halftone: 'Halftone',
  EditorEffectType.comic: 'Comic',
  EditorEffectType.sketch: 'Sketch',
  EditorEffectType.stylized: 'Stylized',
  EditorEffectType.dropShadow: 'Drop Shadow',
  EditorEffectType.outline: 'Outline',
  EditorEffectType.stroke: 'Stroke',
  EditorEffectType.reflection: 'Reflection',
  EditorEffectType.flare: 'Lens Flare',
  EditorEffectType.glare: 'Glare',
  EditorEffectType.bokeh: 'Bokeh',
  EditorEffectType.lightLeak: 'Light Leak',
  EditorEffectType.prism: 'Prism',
  EditorEffectType.cinematicGlow: 'Cinematic Glow',
  EditorEffectType.colorGrade: 'Color Grade',
  EditorEffectType.lut: 'LUT',
  EditorEffectType.equalizer: 'Equalizer',
  EditorEffectType.compressor: 'Compressor',
  EditorEffectType.limiter: 'Limiter',
  EditorEffectType.noiseGate: 'Noise Gate',
  EditorEffectType.deEsser: 'De-esser',
  EditorEffectType.noiseReduction: 'Noise Reduction',
  EditorEffectType.hissReduction: 'Hiss Reduction',
  EditorEffectType.humReduction: 'Hum Reduction',
  EditorEffectType.windReduction: 'Wind Reduction',
  EditorEffectType.clickRemoval: 'Click & Pop Removal',
  EditorEffectType.declip: 'De-clip',
  EditorEffectType.dialogueEnhance: 'Dialogue Enhance',
  EditorEffectType.deReverb: 'De-reverb',
  EditorEffectType.reverb: 'Reverb',
  EditorEffectType.delay: 'Delay',
  EditorEffectType.distortion: 'Distortion',
  EditorEffectType.pitch: 'Pitch',
  EditorEffectType.timeStretch: 'Time Stretch',
};

const Set<EditorEffectType> _audioEffectTypes = {
  EditorEffectType.equalizer,
  EditorEffectType.compressor,
  EditorEffectType.limiter,
  EditorEffectType.noiseGate,
  EditorEffectType.deEsser,
  EditorEffectType.noiseReduction,
  EditorEffectType.hissReduction,
  EditorEffectType.humReduction,
  EditorEffectType.windReduction,
  EditorEffectType.clickRemoval,
  EditorEffectType.declip,
  EditorEffectType.dialogueEnhance,
  EditorEffectType.deReverb,
  EditorEffectType.reverb,
  EditorEffectType.delay,
  EditorEffectType.distortion,
  EditorEffectType.pitch,
  EditorEffectType.timeStretch,
};

extension EditorEffectTypeMetadata on EditorEffectType {
  String get label => _effectLabels[this] ?? name;

  EditorEffectDomain get domain => _audioEffectTypes.contains(this)
      ? EditorEffectDomain.audio
      : EditorEffectDomain.visual;

  String get category {
    if (domain == EditorEffectDomain.audio) return 'Audio';
    if (this == EditorEffectType.colorGrade || this == EditorEffectType.lut) {
      return 'Color';
    }
    if ({
      EditorEffectType.gaussianBlur,
      EditorEffectType.directionalBlur,
      EditorEffectType.motionBlur,
    }.contains(this)) {
      return 'Blur';
    }
    if ({
      EditorEffectType.dropShadow,
      EditorEffectType.outline,
      EditorEffectType.stroke,
      EditorEffectType.reflection,
    }.contains(this)) {
      return 'Depth';
    }
    if ({
      EditorEffectType.flare,
      EditorEffectType.glare,
      EditorEffectType.bokeh,
      EditorEffectType.lightLeak,
      EditorEffectType.prism,
      EditorEffectType.cinematicGlow,
    }.contains(this)) {
      return 'Lens';
    }
    return 'Stylize';
  }

  bool get supportsMask =>
      domain == EditorEffectDomain.visual && this != EditorEffectType.lut;

  double get defaultIntensity {
    return switch (this) {
      EditorEffectType.glow ||
      EditorEffectType.bloom ||
      EditorEffectType.dropShadow ||
      EditorEffectType.outline ||
      EditorEffectType.stroke ||
      EditorEffectType.flare ||
      EditorEffectType.glare ||
      EditorEffectType.bokeh ||
      EditorEffectType.lightLeak ||
      EditorEffectType.prism ||
      EditorEffectType.cinematicGlow => 0.45,
      EditorEffectType.reflection => 0.3,
      _ => 1,
    };
  }

  Map<String, double> get defaultParameters {
    return switch (this) {
      EditorEffectType.gaussianBlur => {'radius': 12},
      EditorEffectType.directionalBlur => {'radius': 12, 'angle': 0},
      EditorEffectType.motionBlur => {'amount': 0.35, 'angle': 0},
      EditorEffectType.sharpen => {'amount': 0.4},
      EditorEffectType.glow => {'radius': 18, 'threshold': 0.65},
      EditorEffectType.bloom => {'radius': 22, 'threshold': 0.7},
      EditorEffectType.vignette => {'amount': 0.35, 'softness': 0.7},
      EditorEffectType.grain => {'amount': 0.18},
      EditorEffectType.noise => {'amount': 0.12},
      EditorEffectType.pixelate => {'size': 12},
      EditorEffectType.mosaic => {'size': 18},
      EditorEffectType.posterize => {'levels': 6},
      EditorEffectType.emboss => {'amount': 0.65},
      EditorEffectType.edgeDetection => {'amount': 0.8},
      EditorEffectType.chromaticAberration => {'amount': 3},
      EditorEffectType.lensDistortion => {'amount': 0.18},
      EditorEffectType.fisheye => {'amount': 0.22},
      EditorEffectType.warp => {'amount': 0.2},
      EditorEffectType.ripple => {'amount': 0.2, 'frequency': 4},
      EditorEffectType.wave => {'amount': 0.15, 'frequency': 3},
      EditorEffectType.shake => {'amount': 0.25, 'frequency': 8},
      EditorEffectType.glitch => {'amount': 0.25},
      EditorEffectType.rgbSplit => {'amount': 4},
      EditorEffectType.scanLines => {'amount': 0.35, 'spacing': 4},
      EditorEffectType.vhs => {'amount': 0.35},
      EditorEffectType.crt => {'amount': 0.35},
      EditorEffectType.halftone => {'amount': 0.5, 'size': 5},
      EditorEffectType.comic => {'amount': 0.65},
      EditorEffectType.sketch => {'amount': 0.7},
      EditorEffectType.stylized => {'amount': 0.5},
      EditorEffectType.dropShadow => {
        'amount': 0.45,
        'blur': 10,
        'offsetX': 8,
        'offsetY': 8,
      },
      EditorEffectType.outline => {'amount': 0.45, 'width': 4},
      EditorEffectType.stroke => {'amount': 0.45, 'width': 3},
      EditorEffectType.reflection => {'amount': 0.25, 'offset': 0.1},
      EditorEffectType.flare => {
        'amount': 0.35,
        'positionX': 0.7,
        'positionY': 0.25,
      },
      EditorEffectType.glare => {'amount': 0.35},
      EditorEffectType.bokeh => {'amount': 0.3, 'size': 12},
      EditorEffectType.lightLeak => {'amount': 0.3, 'position': 0.5},
      EditorEffectType.prism => {'amount': 0.25},
      EditorEffectType.cinematicGlow => {'amount': 0.35, 'radius': 18},
      EditorEffectType.colorGrade => {},
      EditorEffectType.lut => {'intensity': 1},
      EditorEffectType.equalizer => {'frequency': 1000, 'gain': 0, 'width': 1},
      EditorEffectType.compressor => {
        'threshold': -18,
        'ratio': 3,
        'attack': 20,
        'release': 250,
      },
      EditorEffectType.limiter => {'limit': -1, 'attack': 5, 'release': 50},
      EditorEffectType.noiseGate => {'threshold': -45, 'range': -18},
      EditorEffectType.deEsser => {'frequency': 5500, 'amount': 0.35},
      EditorEffectType.noiseReduction => {'amount': 0.35},
      EditorEffectType.hissReduction => {'amount': 0.35, 'floor': -50},
      EditorEffectType.humReduction => {
        'frequency': 60,
        'amount': 0.5,
        'harmonics': 3,
      },
      EditorEffectType.windReduction => {'cutoff': 120, 'amount': 0.5},
      EditorEffectType.clickRemoval => {'amount': 0.45},
      EditorEffectType.declip => {'amount': 0.45},
      EditorEffectType.dialogueEnhance => {
        'presence': 0.35,
        'clarity': 0.3,
        'warmth': 0.15,
        'compression': 0.3,
      },
      EditorEffectType.deReverb => {'amount': 0.35, 'room': 0.5},
      EditorEffectType.reverb => {'room': 0.35, 'damping': 0.5},
      EditorEffectType.delay => {'delayMs': 180, 'decay': 0.35},
      EditorEffectType.distortion => {'amount': 0.2},
      EditorEffectType.pitch => {'semitones': 0},
      EditorEffectType.timeStretch => {'rate': 1},
    };
  }
}

double _effectDouble(Object? value, double fallback) {
  if (value is num && value.isFinite) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value);
    if (parsed != null && parsed.isFinite) return parsed;
  }
  if (value != null) recordProjectParseLoss('Invalid effect numeric value.');
  return fallback;
}

int _effectInt(Object? value, int fallback) {
  if (value is num && value.isFinite) return value.toInt();
  if (value is String) {
    final parsed = int.tryParse(value);
    if (parsed != null) return parsed;
  }
  if (value != null) recordProjectParseLoss('Invalid effect integer value.');
  return fallback;
}

Map<String, dynamic> _effectMap(Object? value) {
  if (value is! Map) {
    if (value != null) recordProjectParseLoss('Expected a nested effect map.');
    return <String, dynamic>{};
  }
  return Map<String, dynamic>.from(value);
}

List<T> _effectModelsFromJson<T>(Object? value, T Function(Object?) parser) {
  if (value is! List) {
    if (value != null) recordProjectParseLoss('Expected a nested effect list.');
    return const [];
  }
  return value.map((candidate) {
    if (candidate is! Map) {
      recordProjectParseLoss('Invalid item in a nested effect list.');
    }
    return parser(candidate);
  }).toList();
}

EditorEffectType _effectType(Object? value) {
  return EditorEffectType.values.firstWhere(
    (candidate) => candidate.name == value,
    orElse: () => EditorEffectType.stylized,
  );
}

EditorEffectInterpolation _effectInterpolation(Object? value) {
  return EditorEffectInterpolation.values.firstWhere(
    (candidate) => candidate.name == value,
    orElse: () => EditorEffectInterpolation.linear,
  );
}

class EditorMaskPoint {
  final double x;
  final double y;

  const EditorMaskPoint(this.x, this.y);

  EditorMaskPoint get normalized => EditorMaskPoint(
    x.clamp(0.0, 1.0).toDouble(),
    y.clamp(0.0, 1.0).toDouble(),
  );

  EditorMaskPoint lerp(EditorMaskPoint other, double amount) {
    final progress = amount.clamp(0.0, 1.0).toDouble();
    return EditorMaskPoint(
      x + (other.x - x) * progress,
      y + (other.y - y) * progress,
    ).normalized;
  }

  Map<String, dynamic> toJson() => {'x': normalized.x, 'y': normalized.y};

  factory EditorMaskPoint.fromJson(Object? value) {
    final json = _effectMap(value);
    return EditorMaskPoint(
      _effectDouble(json['x'], 0.5),
      _effectDouble(json['y'], 0.5),
    ).normalized;
  }
}

class EditorMaskTrackingKeyframe {
  final String id;
  final Duration time;
  final double x;
  final double y;
  final double width;
  final double height;
  final List<EditorMaskPoint> points;
  final double confidence;

  EditorMaskTrackingKeyframe({
    String? id,
    required this.time,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.points = const [],
    this.confidence = 1,
  }) : id = id?.trim().isNotEmpty == true ? id! : const Uuid().v4();

  EditorMaskTrackingKeyframe copyWith({
    Duration? time,
    double? x,
    double? y,
    double? width,
    double? height,
    List<EditorMaskPoint>? points,
    double? confidence,
  }) {
    return EditorMaskTrackingKeyframe(
      id: id,
      time: time ?? this.time,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      points: List.unmodifiable(points ?? this.points),
      confidence: confidence ?? this.confidence,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'timeMs': math.max(0, time.inMilliseconds),
    'x': x.clamp(0.0, 1.0),
    'y': y.clamp(0.0, 1.0),
    'width': width.clamp(0.02, 1.0),
    'height': height.clamp(0.02, 1.0),
    'points': points.map((point) => point.toJson()).toList(),
    'confidence': confidence.clamp(0.0, 1.0),
  };

  factory EditorMaskTrackingKeyframe.fromJson(Object? value) {
    final json = _effectMap(value);
    return EditorMaskTrackingKeyframe(
      id: json['id'] as String?,
      time: Duration(milliseconds: math.max(0, _effectInt(json['timeMs'], 0))),
      x: _effectDouble(json['x'], 0.25),
      y: _effectDouble(json['y'], 0.25),
      width: _effectDouble(json['width'], 0.5),
      height: _effectDouble(json['height'], 0.5),
      points: _effectModelsFromJson(json['points'], EditorMaskPoint.fromJson),
      confidence: _effectDouble(json['confidence'], 1),
    );
  }
}

class EditorEffectMask {
  final EditorEffectMaskShape shape;
  final double x;
  final double y;
  final double width;
  final double height;
  final double feather;
  final bool inverted;
  final bool trackingEnabled;
  final String? trackingTargetId;
  final List<EditorMaskPoint> points;
  final List<EditorMaskTrackingKeyframe> trackingKeyframes;

  const EditorEffectMask({
    this.shape = EditorEffectMaskShape.rectangle,
    this.x = 0.25,
    this.y = 0.25,
    this.width = 0.5,
    this.height = 0.5,
    this.feather = 0.15,
    this.inverted = false,
    this.trackingEnabled = false,
    this.trackingTargetId,
    this.points = const [],
    this.trackingKeyframes = const [],
  });

  double get safeWidth => width.clamp(0.02, 1).toDouble();
  double get safeHeight => height.clamp(0.02, 1).toDouble();
  double get safeX => x.clamp(0.0, 1 - safeWidth).toDouble();
  double get safeY => y.clamp(0.0, 1 - safeHeight).toDouble();
  double get safeFeather => feather.clamp(0.0, 1).toDouble();
  List<EditorMaskPoint> get safePoints =>
      List.unmodifiable(points.map((point) => point.normalized));

  bool get hasTrackedMotion => trackingKeyframes.length >= 2;

  EditorEffectMask resolvedAt(Duration time) {
    if (trackingKeyframes.isEmpty) return this;
    final frames = [...trackingKeyframes]
      ..sort((first, second) => first.time.compareTo(second.time));
    if (time <= frames.first.time) return _withTrackingFrame(frames.first);
    if (time >= frames.last.time) return _withTrackingFrame(frames.last);
    for (var index = 1; index < frames.length; index++) {
      final previous = frames[index - 1];
      final next = frames[index];
      if (time > next.time) continue;
      final span = math.max(
        1,
        next.time.inMicroseconds - previous.time.inMicroseconds,
      );
      final progress =
          ((time.inMicroseconds - previous.time.inMicroseconds) / span)
              .clamp(0.0, 1.0)
              .toDouble();
      final canInterpolatePoints =
          previous.points.length == next.points.length &&
          previous.points.isNotEmpty;
      return copyWith(
        x: previous.x + (next.x - previous.x) * progress,
        y: previous.y + (next.y - previous.y) * progress,
        width: previous.width + (next.width - previous.width) * progress,
        height: previous.height + (next.height - previous.height) * progress,
        points: canInterpolatePoints
            ? [
                for (
                  var pointIndex = 0;
                  pointIndex < previous.points.length;
                  pointIndex++
                )
                  previous.points[pointIndex].lerp(
                    next.points[pointIndex],
                    progress,
                  ),
              ]
            : previous.points.isNotEmpty
            ? previous.points
            : points,
      );
    }
    return this;
  }

  EditorEffectMask _withTrackingFrame(EditorMaskTrackingKeyframe frame) {
    return copyWith(
      x: frame.x,
      y: frame.y,
      width: frame.width,
      height: frame.height,
      points: frame.points.isEmpty ? points : frame.points,
    );
  }

  EditorEffectMask copyWith({
    EditorEffectMaskShape? shape,
    double? x,
    double? y,
    double? width,
    double? height,
    double? feather,
    bool? inverted,
    bool? trackingEnabled,
    String? trackingTargetId,
    bool clearTrackingTargetId = false,
    List<EditorMaskPoint>? points,
    List<EditorMaskTrackingKeyframe>? trackingKeyframes,
    bool clearTrackingKeyframes = false,
  }) {
    return EditorEffectMask(
      shape: shape ?? this.shape,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      feather: feather ?? this.feather,
      inverted: inverted ?? this.inverted,
      trackingEnabled: trackingEnabled ?? this.trackingEnabled,
      trackingTargetId: clearTrackingTargetId
          ? null
          : (trackingTargetId ?? this.trackingTargetId),
      points: List.unmodifiable(points ?? this.points),
      trackingKeyframes: List.unmodifiable(
        clearTrackingKeyframes
            ? const <EditorMaskTrackingKeyframe>[]
            : (trackingKeyframes ?? this.trackingKeyframes),
      ),
    );
  }

  EditorEffectMask trimmedFromStart(Duration removedDuration) {
    if (trackingKeyframes.isEmpty || removedDuration == Duration.zero) {
      return this;
    }
    if (removedDuration.isNegative) {
      return copyWith(
        trackingKeyframes: trackingKeyframes
            .map((frame) => frame.copyWith(time: frame.time - removedDuration))
            .toList(),
      );
    }
    final removed = removedDuration;
    final resolved = resolvedAt(removed);
    final next = <EditorMaskTrackingKeyframe>[
      EditorMaskTrackingKeyframe(
        time: Duration.zero,
        x: resolved.x,
        y: resolved.y,
        width: resolved.width,
        height: resolved.height,
        points: resolved.points,
      ),
      ...trackingKeyframes
          .where((frame) => frame.time > removed)
          .map((frame) => frame.copyWith(time: frame.time - removed)),
    ];
    return resolved.copyWith(trackingKeyframes: next);
  }

  EditorEffectMask trimmedToDuration(Duration duration) {
    final end = duration.isNegative ? Duration.zero : duration;
    if (trackingKeyframes.isEmpty) return this;
    final next = trackingKeyframes.where((frame) => frame.time <= end).toList();
    if (trackingKeyframes.any((frame) => frame.time > end) &&
        !next.any((frame) => frame.time == end)) {
      final resolved = resolvedAt(end);
      next.add(
        EditorMaskTrackingKeyframe(
          time: end,
          x: resolved.x,
          y: resolved.y,
          width: resolved.width,
          height: resolved.height,
          points: resolved.points,
        ),
      );
    }
    return copyWith(trackingKeyframes: next);
  }

  EditorEffectMask retimed(Duration oldDuration, Duration newDuration) {
    final oldUs = oldDuration.inMicroseconds;
    final newUs = math.max(0, newDuration.inMicroseconds);
    if (trackingKeyframes.isEmpty || oldUs <= 0 || oldUs == newUs) {
      return this;
    }
    return copyWith(
      trackingKeyframes: trackingKeyframes
          .map(
            (frame) => frame.copyWith(
              time: Duration(
                microseconds: (frame.time.inMicroseconds * newUs / oldUs)
                    .round(),
              ),
            ),
          )
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    'shape': shape.name,
    'x': safeX,
    'y': safeY,
    'width': safeWidth,
    'height': safeHeight,
    'feather': safeFeather,
    'inverted': inverted,
    'trackingEnabled': trackingEnabled,
    'trackingTargetId': trackingTargetId,
    'points': safePoints.map((point) => point.toJson()).toList(),
    'trackingKeyframes': trackingKeyframes
        .map((frame) => frame.toJson())
        .toList(),
  };

  factory EditorEffectMask.fromJson(Map<String, dynamic> json) {
    return EditorEffectMask(
      shape: EditorEffectMaskShape.values.firstWhere(
        (candidate) => candidate.name == json['shape'],
        orElse: () => EditorEffectMaskShape.rectangle,
      ),
      x: _effectDouble(json['x'], 0.25),
      y: _effectDouble(json['y'], 0.25),
      width: _effectDouble(json['width'], 0.5),
      height: _effectDouble(json['height'], 0.5),
      feather: _effectDouble(json['feather'], 0.15),
      inverted: json['inverted'] as bool? ?? false,
      trackingEnabled: json['trackingEnabled'] as bool? ?? false,
      trackingTargetId: json['trackingTargetId'] as String?,
      points: _effectModelsFromJson(json['points'], EditorMaskPoint.fromJson),
      trackingKeyframes: _effectModelsFromJson(
        json['trackingKeyframes'],
        EditorMaskTrackingKeyframe.fromJson,
      ),
    );
  }
}

class EditorEffectParameterKeyframe {
  final String id;
  final String parameter;
  final Duration time;
  final double value;
  final EditorEffectInterpolation interpolation;

  /// The retained portion of the original outgoing easing segment.
  final double interpolationStart;
  final double interpolationEnd;

  EditorEffectParameterKeyframe({
    String? id,
    required String parameter,
    required Duration time,
    required double value,
    this.interpolation = EditorEffectInterpolation.linear,
    double interpolationStart = 0,
    double interpolationEnd = 1,
  }) : interpolationStart = interpolationStart.isFinite
           ? interpolationStart.clamp(0.0, 1.0).toDouble()
           : 0,
       interpolationEnd = interpolationEnd.isFinite
           ? interpolationEnd.clamp(0.0, 1.0).toDouble()
           : 1,
       id = id?.trim().isNotEmpty == true ? id! : const Uuid().v4(),
       parameter = parameter.trim().isEmpty ? 'amount' : parameter.trim(),
       time = time.isNegative ? Duration.zero : time,
       value = value.isFinite ? value : 0;

  EditorEffectParameterKeyframe copyWith({
    String? parameter,
    Duration? time,
    double? value,
    EditorEffectInterpolation? interpolation,
    double? interpolationStart,
    double? interpolationEnd,
  }) {
    return EditorEffectParameterKeyframe(
      id: id,
      parameter: parameter ?? this.parameter,
      time: time ?? this.time,
      value: value ?? this.value,
      interpolation: interpolation ?? this.interpolation,
      interpolationStart: interpolationStart ?? this.interpolationStart,
      interpolationEnd: interpolationEnd ?? this.interpolationEnd,
    );
  }

  EditorEffectParameterKeyframe cloneWithNewId() {
    return EditorEffectParameterKeyframe(
      parameter: parameter,
      time: time,
      value: value,
      interpolation: interpolation,
      interpolationStart: interpolationStart,
      interpolationEnd: interpolationEnd,
    );
  }

  double interpolationProgress(double progress) {
    double ease(double value) => switch (interpolation) {
      EditorEffectInterpolation.hold => value < 1 ? 0.0 : 1.0,
      EditorEffectInterpolation.linear => value,
      EditorEffectInterpolation.easeIn => value * value,
      EditorEffectInterpolation.easeOut => 1 - (1 - value) * (1 - value),
      EditorEffectInterpolation.easeInOut =>
        value < 0.5
            ? 2 * value * value
            : (1 - math.pow(-2 * value + 2, 2) / 2).toDouble(),
    };
    final start = interpolationStart;
    final end = math.max(start, interpolationEnd);
    final first = ease(start);
    final delta = ease(end) - first;
    if (delta.abs() < 1e-12) {
      return interpolation == EditorEffectInterpolation.hold ? 0 : progress;
    }
    return (ease(start + (end - start) * progress) - first) / delta;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'parameter': parameter,
    'timeMs': time.inMilliseconds,
    'value': value,
    'interpolation': interpolation.name,
    if (interpolationStart != 0) 'interpolationStart': interpolationStart,
    if (interpolationEnd != 1) 'interpolationEnd': interpolationEnd,
  };

  factory EditorEffectParameterKeyframe.fromJson(Map<String, dynamic> json) {
    return EditorEffectParameterKeyframe(
      id: json['id'] as String?,
      parameter: json['parameter'] as String? ?? 'amount',
      time: Duration(milliseconds: _effectInt(json['timeMs'], 0)),
      value: _effectDouble(json['value'], 0),
      interpolation: _effectInterpolation(json['interpolation']),
      interpolationStart: _effectDouble(json['interpolationStart'], 0),
      interpolationEnd: _effectDouble(json['interpolationEnd'], 1),
    );
  }
}

class EditorEffect {
  final String id;
  final EditorEffectType type;
  final String? customName;
  final bool enabled;
  final double intensity;
  final Map<String, dynamic> parameters;
  final EditorEffectMask? mask;
  final List<EditorEffectParameterKeyframe> keyframes;
  late final Map<String, List<EditorEffectParameterKeyframe>>
  _keyframesByParameter = _indexParameterKeyframes();

  EditorEffect({
    String? id,
    required this.type,
    this.customName,
    this.enabled = true,
    double? intensity,
    Map<String, dynamic>? parameters,
    this.mask,
    List<EditorEffectParameterKeyframe>? keyframes,
  }) : id = id?.trim().isNotEmpty == true ? id! : const Uuid().v4(),
       intensity = (intensity ?? type.defaultIntensity)
           .clamp(0.0, 1.0)
           .toDouble(),
       parameters = Map.unmodifiable({
         ...type.defaultParameters,
         ...?parameters,
       }),
       keyframes = List.unmodifiable(_normalizedEffectKeyframes(keyframes));

  String get displayName =>
      customName?.trim().isNotEmpty == true ? customName!.trim() : type.label;

  EditorEffectDomain get domain => type.domain;

  double parameter(String name, [double fallback = 0]) {
    return _effectDouble(parameters[name], fallback);
  }

  Map<String, List<EditorEffectParameterKeyframe>> _indexParameterKeyframes() {
    final index = <String, List<EditorEffectParameterKeyframe>>{};
    for (final frame in keyframes) {
      (index[frame.parameter] ??= []).add(frame);
    }
    for (final frames in index.values) {
      frames.sort((a, b) => a.time.compareTo(b.time));
    }
    return index;
  }

  double parameterAt(String name, Duration time, {double fallback = 0}) {
    final frames = _keyframesByParameter[name];
    if (frames == null || frames.isEmpty) return parameter(name, fallback);
    if (time <= frames.first.time) return frames.first.value;
    if (time >= frames.last.time) return frames.last.value;
    var lower = 1;
    var upper = frames.length - 1;
    while (lower < upper) {
      final middle = (lower + upper) ~/ 2;
      if (time <= frames[middle].time) {
        upper = middle;
      } else {
        lower = middle + 1;
      }
    }
    final previous = frames[lower - 1];
    final next = frames[lower];
    final total = math.max(
      1,
      next.time.inMicroseconds - previous.time.inMicroseconds,
    );
    final progress =
        ((time.inMicroseconds - previous.time.inMicroseconds) / total)
            .clamp(0.0, 1.0)
            .toDouble();
    return previous.value +
        (next.value - previous.value) *
            previous.interpolationProgress(progress);
  }

  EditorEffect copyWith({
    EditorEffectType? type,
    String? customName,
    bool clearCustomName = false,
    bool? enabled,
    double? intensity,
    Map<String, dynamic>? parameters,
    EditorEffectMask? mask,
    bool clearMask = false,
    List<EditorEffectParameterKeyframe>? keyframes,
  }) {
    return EditorEffect(
      id: id,
      type: type ?? this.type,
      customName: clearCustomName ? null : (customName ?? this.customName),
      enabled: enabled ?? this.enabled,
      intensity: intensity ?? this.intensity,
      parameters: parameters ?? this.parameters,
      mask: clearMask ? null : (mask ?? this.mask),
      keyframes: keyframes ?? this.keyframes,
    );
  }

  EditorEffect withParameter(String name, double value) {
    return copyWith(parameters: {...parameters, name: value});
  }

  EditorEffect cloneWithNewId() {
    return EditorEffect(
      type: type,
      customName: customName,
      enabled: enabled,
      intensity: intensity,
      parameters: parameters,
      mask: mask?.copyWith(),
      keyframes: keyframes
          .map((keyframe) => keyframe.cloneWithNewId())
          .toList(),
    );
  }

  EditorEffect trimmedFromStart(
    Duration removedDuration, {
    bool cloneIdentity = false,
  }) {
    if (removedDuration == Duration.zero) {
      return cloneIdentity ? cloneWithNewId() : this;
    }
    if (removedDuration.isNegative) {
      final extended = copyWith(
        keyframes: keyframes
            .map((frame) => frame.copyWith(time: frame.time - removedDuration))
            .toList(),
        mask: mask?.trimmedFromStart(removedDuration),
      );
      return cloneIdentity ? extended.cloneWithNewId() : extended;
    }
    final removed = removedDuration;
    final trimmed = <EditorEffectParameterKeyframe>[];
    final parametersWithFrames = keyframes
        .map((keyframe) => keyframe.parameter)
        .toSet();
    for (final parameterName in parametersWithFrames) {
      final frames = keyframes
          .where((keyframe) => keyframe.parameter == parameterName)
          .toList();
      final boundaryValue = parameterAt(
        parameterName,
        removed,
        fallback: parameter(parameterName),
      );
      final exactBoundary = frames
          .where((keyframe) => keyframe.time == removed)
          .firstOrNull;
      final previous = frames.where((frame) => frame.time < removed).lastOrNull;
      final next = frames.where((frame) => frame.time > removed).firstOrNull;
      final outgoing = exactBoundary ?? previous;
      final cutProgress = previous != null && next != null
          ? (removed - previous.time).inMicroseconds /
                (next.time - previous.time).inMicroseconds
          : 0.0;
      trimmed.add(
        EditorEffectParameterKeyframe(
          id: cloneIdentity ? null : exactBoundary?.id,
          parameter: parameterName,
          time: Duration.zero,
          value: boundaryValue,
          interpolation:
              outgoing?.interpolation ?? EditorEffectInterpolation.linear,
          interpolationStart: exactBoundary != null
              ? exactBoundary.interpolationStart
              : previous != null && next != null
              ? previous.interpolationStart +
                    (previous.interpolationEnd - previous.interpolationStart) *
                        cutProgress
              : 0,
          interpolationEnd: outgoing?.interpolationEnd ?? 1,
        ),
      );
      for (final frame in frames.where((keyframe) => keyframe.time > removed)) {
        trimmed.add(
          EditorEffectParameterKeyframe(
            id: cloneIdentity ? null : frame.id,
            parameter: frame.parameter,
            time: frame.time - removed,
            value: frame.value,
            interpolation: frame.interpolation,
            interpolationStart: frame.interpolationStart,
            interpolationEnd: frame.interpolationEnd,
          ),
        );
      }
    }
    return EditorEffect(
      id: cloneIdentity ? null : id,
      type: type,
      customName: customName,
      enabled: enabled,
      intensity: intensity,
      parameters: parameters,
      mask: mask?.trimmedFromStart(removed),
      keyframes: trimmed,
    );
  }

  EditorEffect trimmedToDuration(Duration duration) {
    final end = duration.isNegative ? Duration.zero : duration;
    final trimmed = <EditorEffectParameterKeyframe>[];
    final parametersWithFrames = keyframes
        .map((keyframe) => keyframe.parameter)
        .toSet();
    for (final parameterName in parametersWithFrames) {
      final frames = keyframes
          .where((keyframe) => keyframe.parameter == parameterName)
          .toList();
      final retained = frames
          .where((keyframe) => keyframe.time <= end)
          .toList();
      if (frames.any((keyframe) => keyframe.time > end) &&
          !frames.any((keyframe) => keyframe.time == end)) {
        final next = frames.firstWhere((frame) => frame.time > end);
        if (retained.isNotEmpty) {
          final previous = retained.last;
          final progress =
              (end - previous.time).inMicroseconds /
              (next.time - previous.time).inMicroseconds;
          retained[retained.length - 1] = previous.copyWith(
            interpolationEnd:
                previous.interpolationStart +
                (previous.interpolationEnd - previous.interpolationStart) *
                    progress,
          );
        }
        retained.add(
          EditorEffectParameterKeyframe(
            parameter: parameterName,
            time: end,
            value: parameterAt(
              parameterName,
              end,
              fallback: parameter(parameterName),
            ),
            interpolation:
                frames
                    .where((keyframe) => keyframe.time < end)
                    .lastOrNull
                    ?.interpolation ??
                EditorEffectInterpolation.linear,
          ),
        );
      }
      trimmed.addAll(retained);
    }
    return copyWith(keyframes: trimmed, mask: mask?.trimmedToDuration(end));
  }

  EditorEffect retimed(Duration oldDuration, Duration newDuration) {
    final oldUs = oldDuration.inMicroseconds;
    final newUs = math.max(0, newDuration.inMicroseconds);
    if (oldUs <= 0 || oldUs == newUs) return this;
    return copyWith(
      keyframes: keyframes
          .map(
            (keyframe) => keyframe.copyWith(
              time: Duration(
                microseconds: (keyframe.time.inMicroseconds * newUs / oldUs)
                    .round(),
              ),
            ),
          )
          .toList(),
      mask: mask?.retimed(oldDuration, newDuration),
    );
  }

  EditorEffect upsertKeyframe({
    required String parameter,
    required Duration time,
    required double value,
    EditorEffectInterpolation? interpolation,
  }) {
    final next = [...keyframes]
      ..removeWhere(
        (keyframe) => keyframe.parameter == parameter && keyframe.time == time,
      )
      ..add(
        EditorEffectParameterKeyframe(
          parameter: parameter,
          time: time,
          value: value,
          interpolation: interpolation ?? EditorEffectInterpolation.linear,
        ),
      )
      ..sort((a, b) {
        final timeComparison = a.time.compareTo(b.time);
        return timeComparison != 0
            ? timeComparison
            : a.parameter.compareTo(b.parameter);
      });
    return copyWith(keyframes: next);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'customName': customName,
    'enabled': enabled,
    'intensity': intensity,
    'parameters': parameters,
    'mask': mask?.toJson(),
    'keyframes': keyframes.map((keyframe) => keyframe.toJson()).toList(),
  };

  factory EditorEffect.fromJson(Map<String, dynamic> json) {
    final type = _effectType(json['type']);
    final rawKeyframes = json['keyframes'];
    final keyframes = <EditorEffectParameterKeyframe>[];
    if (rawKeyframes is List) {
      for (final candidate in rawKeyframes) {
        final map = candidate is Map
            ? Map<String, dynamic>.from(candidate)
            : null;
        if (map == null) {
          recordProjectParseLoss('Invalid effect keyframe.');
          continue;
        }
        try {
          keyframes.add(EditorEffectParameterKeyframe.fromJson(map));
        } catch (_) {
          recordProjectParseLoss('Could not restore an effect keyframe.');
        }
      }
    }
    if (rawKeyframes != null && rawKeyframes is! List) {
      recordProjectParseLoss('Expected an effect keyframe list.');
    }
    final maskValue = json['mask'];
    if (maskValue != null && maskValue is! Map) {
      recordProjectParseLoss('Expected an effect mask map.');
    }
    final maskMap = maskValue is Map
        ? Map<String, dynamic>.from(maskValue)
        : null;
    return EditorEffect(
      id: json['id'] as String?,
      type: type,
      customName: json['customName'] as String?,
      enabled: json['enabled'] as bool? ?? true,
      intensity: json.containsKey('intensity')
          ? _effectDouble(json['intensity'], type.defaultIntensity)
          : null,
      parameters: _effectMap(json['parameters']),
      mask: maskMap == null ? null : EditorEffectMask.fromJson(maskMap),
      keyframes: keyframes,
    );
  }
}

List<EditorEffectParameterKeyframe> _normalizedEffectKeyframes(
  List<EditorEffectParameterKeyframe>? keyframes,
) {
  final byParameterAndTime = <String, EditorEffectParameterKeyframe>{};
  final usedIds = <String>{};
  for (final keyframe in keyframes ?? const []) {
    var normalized = EditorEffectParameterKeyframe(
      id: keyframe.id,
      parameter: keyframe.parameter,
      time: keyframe.time,
      value: keyframe.value,
      interpolation: keyframe.interpolation,
      interpolationStart: keyframe.interpolationStart,
      interpolationEnd: keyframe.interpolationEnd,
    );
    if (!usedIds.add(normalized.id)) {
      normalized = normalized.cloneWithNewId();
      usedIds.add(normalized.id);
    }
    byParameterAndTime['${normalized.parameter}:${normalized.time.inMicroseconds}'] =
        normalized;
  }
  final normalized = byParameterAndTime.values.toList()
    ..sort((first, second) {
      final byTime = first.time.compareTo(second.time);
      return byTime != 0 ? byTime : first.parameter.compareTo(second.parameter);
    });
  return normalized;
}

class EditorEffectStack {
  final List<EditorEffect> effects;

  const EditorEffectStack({this.effects = const []});

  bool get isEmpty => effects.isEmpty;
  bool get isNotEmpty => effects.isNotEmpty;

  EditorEffect? get firstEnabled => effects
      .where((effect) => effect.enabled)
      .cast<EditorEffect?>()
      .firstOrNull;

  EditorEffect? byId(String id) =>
      effects.where((effect) => effect.id == id).firstOrNull;

  EditorEffectStack copyWith({List<EditorEffect>? effects}) {
    return EditorEffectStack(
      effects: List.unmodifiable(effects ?? this.effects),
    );
  }

  EditorEffectStack add(EditorEffect effect) =>
      copyWith(effects: [...effects, effect]);

  EditorEffectStack cloneWithNewIds() => copyWith(
    effects: effects.map((effect) => effect.cloneWithNewId()).toList(),
  );

  EditorEffectStack trimmedFromStart(
    Duration removedDuration, {
    bool cloneIdentities = false,
  }) => copyWith(
    effects: effects
        .map(
          (effect) => effect.trimmedFromStart(
            removedDuration,
            cloneIdentity: cloneIdentities,
          ),
        )
        .toList(),
  );

  EditorEffectStack trimmedToDuration(Duration duration) => copyWith(
    effects: effects
        .map((effect) => effect.trimmedToDuration(duration))
        .toList(),
  );

  EditorEffectStack retimed(Duration oldDuration, Duration newDuration) =>
      copyWith(
        effects: effects
            .map((effect) => effect.retimed(oldDuration, newDuration))
            .toList(),
      );

  ({EditorEffectStack leading, EditorEffectStack trailing}) splitAt(
    Duration splitTime,
  ) {
    final safeTime = splitTime.isNegative ? Duration.zero : splitTime;
    return (
      leading: trimmedToDuration(safeTime),
      trailing: trimmedFromStart(safeTime, cloneIdentities: true),
    );
  }

  EditorEffectStack remove(String effectId) => copyWith(
    effects: effects.where((effect) => effect.id != effectId).toList(),
  );

  EditorEffectStack toggle(String effectId) => copyWith(
    effects: effects
        .map(
          (effect) => effect.id == effectId
              ? effect.copyWith(enabled: !effect.enabled)
              : effect,
        )
        .toList(),
  );

  EditorEffectStack reorder(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= effects.length) return this;
    final adjustedIndex = newIndex > oldIndex ? newIndex - 1 : newIndex;
    if (adjustedIndex < 0 || adjustedIndex >= effects.length) return this;
    final next = [...effects];
    final moved = next.removeAt(oldIndex);
    next.insert(adjustedIndex, moved);
    return copyWith(effects: next);
  }

  Map<String, dynamic> toJson() => {
    'effects': effects.map((effect) => effect.toJson()).toList(),
  };

  factory EditorEffectStack.fromJson(Object? value) {
    if (value is! Map) {
      if (value != null) {
        recordProjectParseLoss('Expected an effect stack map.');
      }
      return const EditorEffectStack();
    }
    final rawEffects = value['effects'];
    if (rawEffects is! List) {
      if (rawEffects != null) {
        recordProjectParseLoss('Expected an effect list.');
      }
      return const EditorEffectStack();
    }
    final effects = <EditorEffect>[];
    for (final candidate in rawEffects) {
      if (candidate is! Map) {
        recordProjectParseLoss('Invalid effect in the effect stack.');
        continue;
      }
      try {
        effects.add(
          EditorEffect.fromJson(Map<String, dynamic>.from(candidate)),
        );
      } catch (_) {
        recordProjectParseLoss('Could not restore an effect.');
      }
    }
    return EditorEffectStack(effects: List.unmodifiable(effects));
  }
}

class EditorEffectContainer {
  final String id;
  final EditorEffectScope scope;
  final String targetId;
  final String label;
  final bool enabled;
  final EditorEffectStack stack;

  EditorEffectContainer({
    String? id,
    required this.scope,
    required this.targetId,
    required this.label,
    this.enabled = true,
    this.stack = const EditorEffectStack(),
  }) : id = id?.trim().isNotEmpty == true ? id! : const Uuid().v4();

  EditorEffectContainer copyWith({
    EditorEffectScope? scope,
    String? targetId,
    String? label,
    bool? enabled,
    EditorEffectStack? stack,
  }) {
    return EditorEffectContainer(
      id: id,
      scope: scope ?? this.scope,
      targetId: targetId ?? this.targetId,
      label: label ?? this.label,
      enabled: enabled ?? this.enabled,
      stack: stack ?? this.stack,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'scope': scope.name,
    'targetId': targetId,
    'label': label,
    'enabled': enabled,
    'stack': stack.toJson(),
  };

  factory EditorEffectContainer.fromJson(Map<String, dynamic> json) {
    return EditorEffectContainer(
      id: json['id'] as String?,
      scope: EditorEffectScope.values.firstWhere(
        (candidate) => candidate.name == json['scope'],
        orElse: () => EditorEffectScope.group,
      ),
      targetId: json['targetId'] as String? ?? '',
      label: json['label'] as String? ?? 'Effects',
      enabled: json['enabled'] as bool? ?? true,
      stack: EditorEffectStack.fromJson(json['stack']),
    );
  }
}

class TimelineGroup {
  final String id;
  final String name;
  final List<String> clipIds;
  final bool enabled;

  TimelineGroup({
    String? id,
    required this.name,
    required Iterable<String> clipIds,
    this.enabled = true,
  }) : id = id?.trim().isNotEmpty == true ? id! : const Uuid().v4(),
       clipIds = List.unmodifiable(
         clipIds
             .map((clipId) => clipId.trim())
             .where((clipId) => clipId.isNotEmpty)
             .toSet(),
       );

  TimelineGroup copyWith({
    String? name,
    Iterable<String>? clipIds,
    bool? enabled,
  }) {
    return TimelineGroup(
      id: id,
      name: name ?? this.name,
      clipIds: clipIds ?? this.clipIds,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'clipIds': clipIds,
    'enabled': enabled,
  };

  factory TimelineGroup.fromJson(Map<String, dynamic> json) {
    return TimelineGroup(
      id: json['id'] as String?,
      name: json['name'] as String? ?? 'Group',
      clipIds: json['clipIds'] is List
          ? (json['clipIds'] as List).whereType<String>()
          : const <String>[],
      enabled: json['enabled'] as bool? ?? true,
    );
  }
}

class TimelineCompoundClip {
  final String id;
  final String name;
  final List<String> clipIds;
  final bool enabled;

  TimelineCompoundClip({
    String? id,
    required this.name,
    required Iterable<String> clipIds,
    this.enabled = true,
  }) : id = id?.trim().isNotEmpty == true ? id! : const Uuid().v4(),
       clipIds = List.unmodifiable(
         clipIds
             .map((clipId) => clipId.trim())
             .where((clipId) => clipId.isNotEmpty)
             .toSet(),
       );

  TimelineCompoundClip copyWith({
    String? name,
    Iterable<String>? clipIds,
    bool? enabled,
  }) {
    return TimelineCompoundClip(
      id: id,
      name: name ?? this.name,
      clipIds: clipIds ?? this.clipIds,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'clipIds': clipIds,
    'enabled': enabled,
  };

  factory TimelineCompoundClip.fromJson(Map<String, dynamic> json) {
    return TimelineCompoundClip(
      id: json['id'] as String?,
      name: json['name'] as String? ?? 'Compound clip',
      clipIds: json['clipIds'] is List
          ? (json['clipIds'] as List).whereType<String>()
          : const <String>[],
      enabled: json['enabled'] as bool? ?? true,
    );
  }
}

class EditorEffectPreset {
  final String id;
  final String name;
  final String? description;
  final EditorEffectStack stack;
  final DateTime createdAt;

  EditorEffectPreset({
    String? id,
    required this.name,
    this.description,
    required this.stack,
    DateTime? createdAt,
  }) : id = id?.trim().isNotEmpty == true ? id! : const Uuid().v4(),
       createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'stack': stack.toJson(),
    'createdAt': createdAt.toIso8601String(),
  };

  factory EditorEffectPreset.fromJson(Map<String, dynamic> json) {
    return EditorEffectPreset(
      id: json['id'] as String?,
      name: json['name'] as String? ?? 'Preset',
      description: json['description'] as String?,
      stack: EditorEffectStack.fromJson(json['stack']),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
    );
  }
}

class EditorColorCurvePoint {
  final double input;
  final double output;

  const EditorColorCurvePoint(this.input, this.output);

  EditorColorCurvePoint normalized() => EditorColorCurvePoint(
    input.clamp(0.0, 1.0).toDouble(),
    output.clamp(0.0, 1.0).toDouble(),
  );

  Map<String, dynamic> toJson() => {
    'input': normalized().input,
    'output': normalized().output,
  };

  factory EditorColorCurvePoint.fromJson(Map<String, dynamic> json) {
    return EditorColorCurvePoint(
      _effectDouble(json['input'], 0),
      _effectDouble(json['output'], 0),
    ).normalized();
  }
}

class EditorColorCurve {
  final List<EditorColorCurvePoint> points;

  const EditorColorCurve({
    this.points = const [
      EditorColorCurvePoint(0, 0),
      EditorColorCurvePoint(1, 1),
    ],
  });

  bool get isIdentity =>
      points.length == 2 &&
      (points.first.input - 0).abs() < 0.0001 &&
      (points.first.output - 0).abs() < 0.0001 &&
      (points.last.input - 1).abs() < 0.0001 &&
      (points.last.output - 1).abs() < 0.0001;

  double valueAt(double input) {
    final normalizedInput = input.clamp(0.0, 1.0).toDouble();
    final sorted = points.map((point) => point.normalized()).toList()
      ..sort((first, second) => first.input.compareTo(second.input));
    if (sorted.isEmpty) return normalizedInput;
    if (normalizedInput <= sorted.first.input) return sorted.first.output;
    if (normalizedInput >= sorted.last.input) return sorted.last.output;
    for (var index = 1; index < sorted.length; index++) {
      final previous = sorted[index - 1];
      final next = sorted[index];
      if (normalizedInput > next.input) continue;
      final span = math.max(0.000001, next.input - previous.input);
      final progress = (normalizedInput - previous.input) / span;
      return previous.output + (next.output - previous.output) * progress;
    }
    return sorted.last.output;
  }

  EditorColorCurve copyWith({List<EditorColorCurvePoint>? points}) {
    return EditorColorCurve(points: List.unmodifiable(points ?? this.points));
  }

  Map<String, dynamic> toJson() => {
    'points': points.map((point) => point.toJson()).toList(),
  };

  factory EditorColorCurve.fromJson(Object? value) {
    if (value is! Map || value['points'] is! List) {
      if (value != null) recordProjectParseLoss('Invalid color curve.');
      return const EditorColorCurve();
    }
    final points = <EditorColorCurvePoint>[];
    for (final candidate in value['points'] as List) {
      if (candidate is! Map) {
        recordProjectParseLoss('Invalid color curve point.');
        continue;
      }
      points.add(
        EditorColorCurvePoint.fromJson(Map<String, dynamic>.from(candidate)),
      );
    }
    points.sort((a, b) => a.input.compareTo(b.input));
    if (points.length < 2) {
      recordProjectParseLoss('Color curve has fewer than two valid points.');
    }
    return EditorColorCurve(
      points: points.length >= 2
          ? points
          : const [EditorColorCurvePoint(0, 0), EditorColorCurvePoint(1, 1)],
    );
  }
}

class EditorColorWheels {
  final double shadowsRed;
  final double shadowsGreen;
  final double shadowsBlue;
  final double midtonesRed;
  final double midtonesGreen;
  final double midtonesBlue;
  final double highlightsRed;
  final double highlightsGreen;
  final double highlightsBlue;
  final double globalRed;
  final double globalGreen;
  final double globalBlue;

  const EditorColorWheels({
    this.shadowsRed = 0,
    this.shadowsGreen = 0,
    this.shadowsBlue = 0,
    this.midtonesRed = 0,
    this.midtonesGreen = 0,
    this.midtonesBlue = 0,
    this.highlightsRed = 0,
    this.highlightsGreen = 0,
    this.highlightsBlue = 0,
    this.globalRed = 0,
    this.globalGreen = 0,
    this.globalBlue = 0,
  });

  bool get isIdentity =>
      shadowsRed == 0 &&
      shadowsGreen == 0 &&
      shadowsBlue == 0 &&
      midtonesRed == 0 &&
      midtonesGreen == 0 &&
      midtonesBlue == 0 &&
      highlightsRed == 0 &&
      highlightsGreen == 0 &&
      highlightsBlue == 0 &&
      globalRed == 0 &&
      globalGreen == 0 &&
      globalBlue == 0;

  EditorColorWheels copyWith({
    double? shadowsRed,
    double? shadowsGreen,
    double? shadowsBlue,
    double? midtonesRed,
    double? midtonesGreen,
    double? midtonesBlue,
    double? highlightsRed,
    double? highlightsGreen,
    double? highlightsBlue,
    double? globalRed,
    double? globalGreen,
    double? globalBlue,
  }) {
    return EditorColorWheels(
      shadowsRed: shadowsRed ?? this.shadowsRed,
      shadowsGreen: shadowsGreen ?? this.shadowsGreen,
      shadowsBlue: shadowsBlue ?? this.shadowsBlue,
      midtonesRed: midtonesRed ?? this.midtonesRed,
      midtonesGreen: midtonesGreen ?? this.midtonesGreen,
      midtonesBlue: midtonesBlue ?? this.midtonesBlue,
      highlightsRed: highlightsRed ?? this.highlightsRed,
      highlightsGreen: highlightsGreen ?? this.highlightsGreen,
      highlightsBlue: highlightsBlue ?? this.highlightsBlue,
      globalRed: globalRed ?? this.globalRed,
      globalGreen: globalGreen ?? this.globalGreen,
      globalBlue: globalBlue ?? this.globalBlue,
    );
  }

  Map<String, dynamic> toJson() => {
    'shadowsRed': shadowsRed,
    'shadowsGreen': shadowsGreen,
    'shadowsBlue': shadowsBlue,
    'midtonesRed': midtonesRed,
    'midtonesGreen': midtonesGreen,
    'midtonesBlue': midtonesBlue,
    'highlightsRed': highlightsRed,
    'highlightsGreen': highlightsGreen,
    'highlightsBlue': highlightsBlue,
    'globalRed': globalRed,
    'globalGreen': globalGreen,
    'globalBlue': globalBlue,
  };

  factory EditorColorWheels.fromJson(Object? value) {
    final json = _effectMap(value);
    return EditorColorWheels(
      shadowsRed: _effectDouble(json['shadowsRed'], 0),
      shadowsGreen: _effectDouble(json['shadowsGreen'], 0),
      shadowsBlue: _effectDouble(json['shadowsBlue'], 0),
      midtonesRed: _effectDouble(json['midtonesRed'], 0),
      midtonesGreen: _effectDouble(json['midtonesGreen'], 0),
      midtonesBlue: _effectDouble(json['midtonesBlue'], 0),
      highlightsRed: _effectDouble(json['highlightsRed'], 0),
      highlightsGreen: _effectDouble(json['highlightsGreen'], 0),
      highlightsBlue: _effectDouble(json['highlightsBlue'], 0),
      globalRed: _effectDouble(json['globalRed'], 0),
      globalGreen: _effectDouble(json['globalGreen'], 0),
      globalBlue: _effectDouble(json['globalBlue'], 0),
    );
  }
}

class EditorColorQualifier {
  final bool enabled;
  final bool skinTone;
  final int color;
  final double hueRange;
  final double saturationRange;
  final double luminanceRange;
  final double softness;
  final double hueShift;
  final double saturationShift;
  final double luminanceShift;
  final EditorEffectMask? spatialMask;

  const EditorColorQualifier({
    this.enabled = false,
    this.skinTone = false,
    this.color = 0xFFFF0000,
    this.hueRange = 0.08,
    this.saturationRange = 0.25,
    this.luminanceRange = 0.3,
    this.softness = 0.15,
    this.hueShift = 0,
    this.saturationShift = 0,
    this.luminanceShift = 0,
    this.spatialMask,
  });

  EditorColorQualifier copyWith({
    bool? enabled,
    bool? skinTone,
    int? color,
    double? hueRange,
    double? saturationRange,
    double? luminanceRange,
    double? softness,
    double? hueShift,
    double? saturationShift,
    double? luminanceShift,
    EditorEffectMask? spatialMask,
    bool clearSpatialMask = false,
  }) {
    return EditorColorQualifier(
      enabled: enabled ?? this.enabled,
      skinTone: skinTone ?? this.skinTone,
      color: color ?? this.color,
      hueRange: hueRange ?? this.hueRange,
      saturationRange: saturationRange ?? this.saturationRange,
      luminanceRange: luminanceRange ?? this.luminanceRange,
      softness: softness ?? this.softness,
      hueShift: hueShift ?? this.hueShift,
      saturationShift: saturationShift ?? this.saturationShift,
      luminanceShift: luminanceShift ?? this.luminanceShift,
      spatialMask: clearSpatialMask ? null : (spatialMask ?? this.spatialMask),
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'skinTone': skinTone,
    'color': color,
    'hueRange': hueRange,
    'saturationRange': saturationRange,
    'luminanceRange': luminanceRange,
    'softness': softness,
    'hueShift': hueShift.clamp(-180.0, 180.0),
    'saturationShift': saturationShift.clamp(-1.0, 1.0),
    'luminanceShift': luminanceShift.clamp(-1.0, 1.0),
    'spatialMask': spatialMask?.toJson(),
  };

  factory EditorColorQualifier.fromJson(Object? value) {
    final json = _effectMap(value);
    if (json['spatialMask'] != null && json['spatialMask'] is! Map) {
      recordProjectParseLoss('Expected a qualifier mask map.');
    }
    return EditorColorQualifier(
      enabled: json['enabled'] as bool? ?? false,
      skinTone: json['skinTone'] as bool? ?? false,
      color: _effectInt(json['color'], 0xFFFF0000),
      hueRange: _effectDouble(json['hueRange'], 0.08),
      saturationRange: _effectDouble(json['saturationRange'], 0.25),
      luminanceRange: _effectDouble(json['luminanceRange'], 0.3),
      softness: _effectDouble(json['softness'], 0.15),
      hueShift: _effectDouble(json['hueShift'], 0),
      saturationShift: _effectDouble(json['saturationShift'], 0),
      luminanceShift: _effectDouble(json['luminanceShift'], 0),
      spatialMask: json['spatialMask'] is Map
          ? EditorEffectMask.fromJson(
              Map<String, dynamic>.from(json['spatialMask'] as Map),
            )
          : null,
    );
  }
}

class EditorLutAsset {
  final String id;
  final String name;
  final String path;
  final String folder;
  final bool favorite;

  EditorLutAsset({
    String? id,
    required this.name,
    required this.path,
    this.folder = 'Custom',
    this.favorite = false,
  }) : id = id?.trim().isNotEmpty == true ? id! : const Uuid().v4();

  EditorLutAsset copyWith({
    String? name,
    String? path,
    String? folder,
    bool? favorite,
  }) {
    return EditorLutAsset(
      id: id,
      name: name ?? this.name,
      path: path ?? this.path,
      folder: folder ?? this.folder,
      favorite: favorite ?? this.favorite,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'path': path,
    'folder': folder,
    'favorite': favorite,
  };

  factory EditorLutAsset.fromJson(Map<String, dynamic> json) {
    return EditorLutAsset(
      id: json['id'] as String?,
      name: json['name'] as String? ?? 'LUT',
      path: json['path'] as String? ?? '',
      folder: json['folder'] as String? ?? 'Custom',
      favorite: json['favorite'] as bool? ?? false,
    );
  }
}

class EditorColorManagementSettings {
  final EditorColorSpace workingSpace;
  final EditorColorSpace outputSpace;
  final bool automaticLogTransform;
  final bool preserveHdr;
  final double referenceWhiteNits;
  final double peakLuminanceNits;
  final EditorToneMapMode toneMapMode;
  final List<EditorLutAsset> luts;

  const EditorColorManagementSettings({
    this.workingSpace = EditorColorSpace.sdr709,
    this.outputSpace = EditorColorSpace.sdr709,
    this.automaticLogTransform = true,
    this.preserveHdr = false,
    this.referenceWhiteNits = 203,
    this.peakLuminanceNits = 1000,
    this.toneMapMode = EditorToneMapMode.hable,
    this.luts = const [],
  });

  EditorColorManagementSettings copyWith({
    EditorColorSpace? workingSpace,
    EditorColorSpace? outputSpace,
    bool? automaticLogTransform,
    bool? preserveHdr,
    double? referenceWhiteNits,
    double? peakLuminanceNits,
    EditorToneMapMode? toneMapMode,
    List<EditorLutAsset>? luts,
  }) {
    return EditorColorManagementSettings(
      workingSpace: workingSpace ?? this.workingSpace,
      outputSpace: outputSpace ?? this.outputSpace,
      automaticLogTransform:
          automaticLogTransform ?? this.automaticLogTransform,
      preserveHdr: preserveHdr ?? this.preserveHdr,
      referenceWhiteNits: referenceWhiteNits ?? this.referenceWhiteNits,
      peakLuminanceNits: peakLuminanceNits ?? this.peakLuminanceNits,
      toneMapMode: toneMapMode ?? this.toneMapMode,
      luts: List.unmodifiable(luts ?? this.luts),
    );
  }

  Map<String, dynamic> toJson() => {
    'workingSpace': workingSpace.name,
    'outputSpace': outputSpace.name,
    'automaticLogTransform': automaticLogTransform,
    'preserveHdr': preserveHdr,
    'referenceWhiteNits': referenceWhiteNits.clamp(80.0, 500.0),
    'peakLuminanceNits': peakLuminanceNits.clamp(100.0, 10000.0),
    'toneMapMode': toneMapMode.name,
    'luts': luts.map((lut) => lut.toJson()).toList(),
  };

  factory EditorColorManagementSettings.fromJson(Object? value) {
    final json = _effectMap(value);
    final rawLuts = json['luts'];
    final luts = <EditorLutAsset>[];
    if (rawLuts is List) {
      for (final candidate in rawLuts) {
        if (candidate is Map) {
          luts.add(
            EditorLutAsset.fromJson(Map<String, dynamic>.from(candidate)),
          );
        } else {
          recordProjectParseLoss('Invalid color-management LUT.');
        }
      }
    } else if (rawLuts != null) {
      recordProjectParseLoss('Expected a color-management LUT list.');
    }
    return EditorColorManagementSettings(
      workingSpace: EditorColorSpace.values.firstWhere(
        (candidate) => candidate.name == json['workingSpace'],
        orElse: () => EditorColorSpace.sdr709,
      ),
      outputSpace: EditorColorSpace.values.firstWhere(
        (candidate) => candidate.name == json['outputSpace'],
        orElse: () => EditorColorSpace.sdr709,
      ),
      automaticLogTransform: json['automaticLogTransform'] as bool? ?? true,
      preserveHdr: json['preserveHdr'] as bool? ?? false,
      referenceWhiteNits: _effectDouble(
        json['referenceWhiteNits'],
        203,
      ).clamp(80.0, 500.0).toDouble(),
      peakLuminanceNits: _effectDouble(
        json['peakLuminanceNits'],
        1000,
      ).clamp(100.0, 10000.0).toDouble(),
      toneMapMode: EditorToneMapMode.values.firstWhere(
        (candidate) => candidate.name == json['toneMapMode'],
        orElse: () => EditorToneMapMode.hable,
      ),
      luts: List.unmodifiable(luts),
    );
  }
}

class AudioLoudnessAnalysis {
  final double integratedLufs;
  final double truePeakDb;
  final double samplePeakDb;
  final double rmsDb;
  final double loudnessRange;
  final double thresholdLufs;
  final double targetOffset;
  final String sourceFingerprint;
  final DateTime analyzedAt;

  AudioLoudnessAnalysis({
    required this.integratedLufs,
    required this.truePeakDb,
    required this.samplePeakDb,
    required this.rmsDb,
    required this.loudnessRange,
    required this.thresholdLufs,
    required this.targetOffset,
    required this.sourceFingerprint,
    DateTime? analyzedAt,
  }) : analyzedAt = analyzedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'integratedLufs': integratedLufs,
    'truePeakDb': truePeakDb,
    'samplePeakDb': samplePeakDb,
    'rmsDb': rmsDb,
    'loudnessRange': loudnessRange,
    'thresholdLufs': thresholdLufs,
    'targetOffset': targetOffset,
    'sourceFingerprint': sourceFingerprint,
    'analyzedAt': analyzedAt.toIso8601String(),
  };

  factory AudioLoudnessAnalysis.fromJson(Object? value) {
    final json = _effectMap(value);
    return AudioLoudnessAnalysis(
      integratedLufs: _effectDouble(json['integratedLufs'], -24),
      truePeakDb: _effectDouble(json['truePeakDb'], -1),
      samplePeakDb: _effectDouble(
        json['samplePeakDb'],
        _effectDouble(json['truePeakDb'], -1),
      ),
      rmsDb: _effectDouble(json['rmsDb'], -24),
      loudnessRange: _effectDouble(json['loudnessRange'], 0),
      thresholdLufs: _effectDouble(json['thresholdLufs'], -34),
      targetOffset: _effectDouble(json['targetOffset'], 0),
      sourceFingerprint: json['sourceFingerprint'] as String? ?? '',
      analyzedAt:
          DateTime.tryParse(json['analyzedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

class TimelineAudioBus {
  final String id;
  final String name;
  final double gain;
  final double pan;
  final bool muted;
  final bool solo;
  final EditorEffectStack effectStack;

  TimelineAudioBus({
    String? id,
    required this.name,
    double gain = 1,
    double pan = 0,
    this.muted = false,
    this.solo = false,
    this.effectStack = const EditorEffectStack(),
  }) : id = id?.trim().isNotEmpty == true ? id! : const Uuid().v4(),
       gain = gain.clamp(0.0, 2.0).toDouble(),
       pan = pan.clamp(-1.0, 1.0).toDouble();

  TimelineAudioBus copyWith({
    String? name,
    double? gain,
    double? pan,
    bool? muted,
    bool? solo,
    EditorEffectStack? effectStack,
  }) {
    return TimelineAudioBus(
      id: id,
      name: name ?? this.name,
      gain: gain ?? this.gain,
      pan: pan ?? this.pan,
      muted: muted ?? this.muted,
      solo: solo ?? this.solo,
      effectStack: effectStack ?? this.effectStack,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'gain': gain.clamp(0.0, 2.0),
    'pan': pan.clamp(-1.0, 1.0),
    'muted': muted,
    'solo': solo,
    'effectStack': effectStack.toJson(),
  };

  factory TimelineAudioBus.fromJson(Map<String, dynamic> json) {
    return TimelineAudioBus(
      id: json['id'] as String?,
      name: json['name'] as String? ?? 'Bus',
      gain: _effectDouble(json['gain'], 1).clamp(0.0, 2.0).toDouble(),
      pan: _effectDouble(json['pan'], 0).clamp(-1.0, 1.0).toDouble(),
      muted: json['muted'] as bool? ?? false,
      solo: json['solo'] as bool? ?? false,
      effectStack: EditorEffectStack.fromJson(json['effectStack']),
    );
  }
}
