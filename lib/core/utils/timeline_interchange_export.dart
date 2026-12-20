import 'dart:math' as math;

import 'package:path/path.dart' as p;

import '../../features/editor/models/export_settings.dart';
import '../../features/editor/models/timeline_models.dart';
import 'timeline_export_service.dart';

/// Picture size and frame rate a timeline is exchanged at.
class TimelineInterchangeFormat {
  final int width;
  final int height;
  final int framesPerSecond;

  const TimelineInterchangeFormat({
    required this.width,
    required this.height,
    required this.framesPerSecond,
  });
}

/// Writes a timeline for other editors: FCPXML 1.10 (Final Cut Pro,
/// DaVinci Resolve, Premiere Pro through its XML importer) and a CMX3600 EDL.
///
/// Both are edit decision lists, not renders: they reference the original
/// media files, place clips at frame-accurate positions and keep markers.
/// Effects, titles, captions and speed curves stay in CaptionCraft; EDL speed
/// changes are written as M2 lines.
class TimelineInterchangeExport {
  TimelineInterchangeExport._();

  /// The format the video export would render at: the canvas settings over
  /// the first base-layer source, falling back to 1080p30.
  static TimelineInterchangeFormat formatFor(EditorTimeline timeline) {
    Map<String, dynamic> metadata = const {};
    for (final track in timeline.visualTracksInPaintOrder) {
      final clip = track.clips
          .where((clip) => clip.enabled && clip.type.isVisualMedia)
          .firstOrNull;
      if (clip == null) continue;
      metadata = timeline.assetForClip(clip)?.metadata ?? const {};
      break;
    }
    num? number(Object? value) =>
        value is num ? value : num.tryParse('${value ?? ''}');
    final canvas = TimelineExportService.resolveCanvasSize(
      timeline.canvasSettings,
      const ExportSettings(),
      sourceWidth: number(metadata['width'])?.toInt() ?? 1920,
      sourceHeight: number(metadata['height'])?.toInt() ?? 1080,
      sourceFrameRate: number(metadata['frameRate'])?.toDouble() ?? 30,
    );
    return TimelineInterchangeFormat(
      width: canvas.width,
      height: canvas.height,
      framesPerSecond: canvas.framesPerSecond,
    );
  }

  /// FCPXML 1.10. The bottom base layer becomes the primary storyline; other
  /// picture tracks connect above it (lanes 1, 2, …) and audio tracks below it
  /// (lanes -1, -2, …). Markers and chapter markers keep their positions.
  static String buildFcpxml(
    EditorTimeline timeline, {
    required String projectName,
    required TimelineInterchangeFormat format,
  }) {
    final fps = math.max(1, format.framesPerSecond);
    int frames(Duration value) =>
        (value.inMicroseconds * fps / Duration.microsecondsPerSecond).round();
    String time(int frameCount) =>
        frameCount == 0 ? '0s' : '$frameCount/${fps}s';

    final placements = _placements(timeline);
    final totalFrames = placements.fold<int>(
      frames(timeline.duration),
      (current, placement) => math.max(current, frames(placement.clip.endTime)),
    );
    if (totalFrames <= 0 || placements.isEmpty) {
      throw StateError(
        'The timeline has no media clips to export to another editor.',
      );
    }

    // Resources: one shared format, then each used asset in project order.
    final assetIds = <String, String>{};
    final resources = StringBuffer()
      ..writeln(
        '    <format id="r1" frameDuration="1/${fps}s" '
        'width="${format.width}" height="${format.height}"/>',
      );
    var nextResource = 2;
    for (final asset in timeline.assets) {
      final uses = placements.where((item) => item.asset.id == asset.id);
      if (uses.isEmpty) continue;
      final id = 'r${nextResource++}';
      assetIds[asset.id] = id;
      final isImage = _isStill(asset);
      final hasVideo = asset.type != EditorAssetType.audio;
      final hasAudio =
          asset.type == EditorAssetType.audio ||
          (asset.type == EditorAssetType.video &&
              asset.metadata['hasAudio'] == true);
      final declaredMs = (asset.metadata['durationMs'] as num?)?.toInt() ?? 0;
      final usedFrames = uses.fold<int>(
        0,
        (current, item) => math.max(
          current,
          frames(item.clip.sourceStartTime) + _sourceFrames(item.clip, fps),
        ),
      );
      final durationFrames = isImage
          ? 0
          : math.max(
              usedFrames,
              (declaredMs * fps / Duration.millisecondsPerSecond).ceil(),
            );
      resources
        ..write(
          '    <asset id="$id" name="${_xml(asset.label)}" start="0s" '
          'duration="${time(durationFrames)}"',
        )
        ..write(hasVideo ? ' hasVideo="1" format="r1"' : '')
        ..write(
          hasAudio
              ? ' hasAudio="1" audioSources="1" audioChannels="2" '
                    'audioRate="48000"'
              : '',
        )
        ..writeln('>')
        ..writeln(
          '      <media-rep kind="original-media" '
          'src="${_xml(_mediaUri(asset))}"/>',
        )
        ..writeln('    </asset>');
    }

    // The primary storyline is contiguous: gaps fill the holes, and a closing
    // gap carries anything that runs past the last base clip.
    final spine = <_SpineItem>[];
    var cursor = 0;
    for (final placement in placements.where((item) => item.lane == 0)) {
      final start = math.max(cursor, frames(placement.clip.startTime));
      final end = frames(placement.clip.endTime);
      if (end <= start) continue;
      if (start > cursor) spine.add(_SpineItem.gap(cursor, start - cursor));
      final trimmedHead = start - frames(placement.clip.startTime);
      spine.add(
        _SpineItem.clip(
          placement,
          offset: start,
          duration: end - start,
          sourceStart: frames(placement.clip.sourceStartTime) + trimmedHead,
        ),
      );
      cursor = end;
    }
    if (cursor < totalFrames) {
      spine.add(_SpineItem.gap(cursor, totalFrames - cursor));
    }

    _SpineItem ownerAt(int frame) {
      for (final item in spine) {
        if (frame < item.offset + item.duration) return item;
      }
      return spine.last;
    }

    final connected = <_SpineItem, List<String>>{};
    for (final placement in placements.where((item) => item.lane != 0)) {
      final offset = frames(placement.clip.startTime);
      final duration = frames(placement.clip.endTime) - offset;
      if (duration <= 0) continue;
      final owner = ownerAt(offset);
      (connected[owner] ??= []).add(
        _clipElement(
          placement,
          ref: assetIds[placement.asset.id]!,
          lane: placement.lane,
          offset: owner.localTime(offset),
          duration: duration,
          sourceStart: frames(placement.clip.sourceStartTime),
          time: time,
        ),
      );
    }

    final markers =
        timeline.markers
            .where((marker) => marker.type != TimelineMarkerType.beat)
            .toList()
          ..sort((a, b) {
            final byTime = a.position.compareTo(b.position);
            return byTime != 0 ? byTime : a.type.index.compareTo(b.type.index);
          });
    final markerElements = <_SpineItem, List<String>>{};
    for (final marker in markers) {
      final frame = frames(marker.position).clamp(0, totalFrames - 1);
      final owner = ownerAt(frame);
      final start = time(owner.localTime(frame));
      final value = _xml(marker.label.trim().isEmpty ? 'Marker' : marker.label);
      (markerElements[owner] ??= []).add(
        marker.type == TimelineMarkerType.chapter
            ? '<chapter-marker start="$start" duration="1/${fps}s" '
                  'value="$value" posterOffset="0s"/>'
            : '<marker start="$start" duration="1/${fps}s" value="$value"/>',
      );
    }

    final body = StringBuffer();
    for (final item in spine) {
      final children = [...?connected[item], ...?markerElements[item]];
      final placement = item.placement;
      final open = placement == null
          ? '<gap name="Gap" offset="${time(item.offset)}" start="0s" '
                'duration="${time(item.duration)}"'
          : _clipElement(
              placement,
              ref: assetIds[placement.asset.id]!,
              lane: null,
              offset: item.offset,
              duration: item.duration,
              sourceStart: item.sourceStart,
              time: time,
              selfClosing: false,
            );
      if (children.isEmpty) {
        body.writeln('            $open/>');
        continue;
      }
      body.writeln('            $open>');
      for (final child in children) {
        body.writeln('              $child');
      }
      body.writeln(
        '            </${placement == null ? 'gap' : _elementName(placement)}>',
      );
    }

    return '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<!DOCTYPE fcpxml>\n'
        '<fcpxml version="1.10">\n'
        '  <resources>\n'
        '$resources'
        '  </resources>\n'
        '  <library>\n'
        '    <event name="CaptionCraft">\n'
        '      <project name="${_xml(projectName)}">\n'
        '        <sequence format="r1" duration="${time(totalFrames)}" '
        'tcStart="0s" tcFormat="NDF" audioLayout="stereo" audioRate="48k">\n'
        '          <spine>\n'
        '$body'
        '          </spine>\n'
        '        </sequence>\n'
        '      </project>\n'
        '    </event>\n'
        '  </library>\n'
        '</fcpxml>\n';
  }

  /// CMX3600 EDL: the base layer as V events and the first four audio tracks
  /// as A, A2, A3 and A4 events, with non-drop timecode at [framesPerSecond].
  static String buildEdl(
    EditorTimeline timeline, {
    required String title,
    required int framesPerSecond,
  }) {
    final fps = math.max(1, framesPerSecond);
    int frames(Duration value) =>
        (value.inMicroseconds * fps / Duration.microsecondsPerSecond).round();
    final placements = _placements(timeline);
    final audioLanes =
        placements
            .where((item) => item.lane < 0)
            .map((item) => item.lane)
            .toSet()
            .toList()
          ..sort((a, b) => b.compareTo(a));
    final channelByLane = <int, String>{
      0: 'V',
      for (final (index, lane) in audioLanes.take(4).indexed)
        lane: index == 0 ? 'A' : 'A${index + 1}',
    };
    final events =
        placements
            .where((item) => channelByLane.containsKey(item.lane))
            .where(
              (item) => frames(item.clip.endTime) > frames(item.clip.startTime),
            )
            .toList()
          ..sort((a, b) {
            final byTime = a.clip.startTime.compareTo(b.clip.startTime);
            if (byTime != 0) return byTime;
            return b.lane.compareTo(a.lane);
          });
    if (events.isEmpty) {
      throw StateError(
        'The base layer and audio tracks have no media clips for an EDL.',
      );
    }

    final buffer = StringBuffer()
      ..write(
        'TITLE: ${_singleLine(title).isEmpty ? 'CaptionCraft' : _singleLine(title)}\r\n',
      )
      ..write('FCM: NON-DROP FRAME\r\n');
    var number = 1;
    for (final event in events) {
      if (number > 999) break;
      final clip = event.clip;
      final recordIn = frames(clip.startTime);
      final recordOut = frames(clip.endTime);
      final sourceIn = frames(clip.sourceStartTime);
      final sourceOut = sourceIn + (recordOut - recordIn);
      final channel = channelByLane[event.lane]!;
      final reel = 'AX';
      buffer
        ..write('\r\n')
        ..write(
          '${'$number'.padLeft(3, '0')}  ${reel.padRight(8)} '
          '${channel.padRight(5)} C        '
          '${timecode(sourceIn, fps)} ${timecode(sourceOut, fps)} '
          '${timecode(recordIn, fps)} ${timecode(recordOut, fps)}\r\n',
        );
      final rate = clip.playbackRate.clamp(0.25, 4).toDouble();
      if ((rate - 1).abs() > 0.0001 || clip.isReversed) {
        final speed = rate * fps * (clip.isReversed ? -1 : 1);
        final magnitude = speed.abs().toStringAsFixed(1).padLeft(5, '0');
        buffer.write(
          'M2   ${reel.padRight(8)} ${speed < 0 ? '-' : ''}$magnitude'
          '${' ' * 16}${timecode(sourceIn, fps)}\r\n',
        );
      }
      final path = event.asset.sourcePath ?? event.asset.remoteUrl ?? '';
      final name = path.isEmpty ? event.asset.label : p.basename(path);
      buffer.write('* FROM CLIP NAME: ${_singleLine(name)}\r\n');
      if (path.isNotEmpty) {
        buffer.write('* SOURCE FILE: ${_singleLine(path)}\r\n');
      }
      number++;
    }
    return buffer.toString();
  }

  /// Non-drop `HH:MM:SS:FF` for a frame count.
  static String timecode(int frameCount, int framesPerSecond) {
    final fps = math.max(1, framesPerSecond);
    final safe = math.max(0, frameCount);
    final frame = safe % fps;
    final totalSeconds = safe ~/ fps;
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(totalSeconds ~/ 3600)}:${two(totalSeconds ~/ 60 % 60)}:'
        '${two(totalSeconds % 60)}:${two(frame)}';
  }

  static List<_Placement> _placements(EditorTimeline timeline) {
    final placements = <_Placement>[];
    final visual = timeline.visualTracksInPaintOrder;
    final primary = visual
        .where((track) => track.section == TimelineTrackSection.baseVideo)
        .firstOrNull;
    var nextVisualLane = 1;
    for (final track in visual) {
      final lane = identical(track, primary) ? 0 : nextVisualLane++;
      for (final clip in _sorted(track.clips)) {
        if (!clip.enabled || !clip.type.isVisualMedia) continue;
        final asset = timeline.assetForClip(clip);
        if (asset == null || _mediaUri(asset).isEmpty) continue;
        placements.add(_Placement(clip, asset, lane, track));
      }
    }
    var nextAudioLane = -1;
    for (final track in timeline.tracks) {
      if (track.section != TimelineTrackSection.audio) continue;
      final lane = nextAudioLane--;
      for (final clip in _sorted(track.clips)) {
        if (!clip.enabled || clip.type != TimelineTrackType.audio) continue;
        final asset = timeline.assetForClip(clip);
        if (asset == null || _mediaUri(asset).isEmpty) continue;
        placements.add(_Placement(clip, asset, lane, track));
      }
    }
    return placements;
  }

  static List<TimelineClip> _sorted(List<TimelineClip> clips) =>
      [...clips]..sort((a, b) => a.startTime.compareTo(b.startTime));

  static bool _isStill(EditorAssetReference asset) =>
      asset.type == EditorAssetType.image ||
      (asset.type == EditorAssetType.sticker &&
          !(asset.sourcePath ?? asset.remoteUrl ?? '').toLowerCase().endsWith(
            '.gif',
          ));

  static String _elementName(_Placement placement) =>
      _isStill(placement.asset) ? 'video' : 'asset-clip';

  static String _clipElement(
    _Placement placement, {
    required String ref,
    required int? lane,
    required int offset,
    required int duration,
    required int sourceStart,
    required String Function(int frames) time,
    bool selfClosing = true,
  }) {
    final element = _elementName(placement);
    final clip = placement.clip;
    final still = element == 'video';
    final videoWithAudio =
        placement.asset.type == EditorAssetType.video &&
        placement.asset.metadata['hasAudio'] == true;
    final audioMuted = clip.audioMix.muted || placement.track.isMuted;
    final attributes = StringBuffer('<$element ref="$ref"')
      ..write(lane == null ? '' : ' lane="$lane"')
      ..write(' offset="${time(offset)}" name="${_xml(clip.label)}"')
      ..write(' start="${time(still ? 0 : sourceStart)}"')
      ..write(' duration="${time(duration)}"');
    if (videoWithAudio && (clip.embeddedAudioSeparated || audioMuted)) {
      attributes.write(' srcEnable="video"');
    }
    if (clip.type == TimelineTrackType.audio && audioMuted) {
      attributes.write(' enabled="0"');
    }
    if (!still) attributes.write(' tcFormat="NDF"');
    return selfClosing ? '$attributes/>' : attributes.toString();
  }

  static int _sourceFrames(TimelineClip clip, int fps) {
    final rate = clip.playbackRate.clamp(0.25, 4).toDouble();
    return (clip.duration.inMicroseconds *
            rate *
            fps /
            Duration.microsecondsPerSecond)
        .ceil();
  }

  static String _mediaUri(EditorAssetReference asset) {
    final path = asset.sourcePath?.trim();
    if (path != null && path.isNotEmpty) {
      if (path.startsWith('file://')) return path;
      final windows =
          RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path) || path.startsWith(r'\\');
      return Uri.file(path, windows: windows).toString();
    }
    final remote = asset.remoteUrl?.trim() ?? '';
    final uri = Uri.tryParse(remote);
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https')
        ? remote
        : '';
  }

  static String _singleLine(String value) =>
      value.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();

  static String _xml(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');
}

class _Placement {
  final TimelineClip clip;
  final EditorAssetReference asset;

  /// 0 is the primary storyline; positive lanes are pictures above it and
  /// negative lanes audio below it.
  final int lane;
  final TimelineTrack track;

  const _Placement(this.clip, this.asset, this.lane, this.track);
}

class _SpineItem {
  final _Placement? placement;
  final int offset;
  final int duration;
  final int sourceStart;

  const _SpineItem.clip(
    _Placement this.placement, {
    required this.offset,
    required this.duration,
    required this.sourceStart,
  });

  const _SpineItem.gap(this.offset, this.duration)
    : placement = null,
      sourceStart = 0;

  /// A timeline frame in this item's own time, as FCPXML anchors children.
  int localTime(int timelineFrame) {
    final local = sourceStart + (timelineFrame - offset);
    return placement != null &&
            TimelineInterchangeExport._isStill(placement!.asset)
        ? timelineFrame - offset
        : local;
  }
}

/// Null when [xml] is well-formed; otherwise what is wrong with it.
///
/// A small structural check (balanced tags, quoted attributes, valid entity
/// references) so a broken document is never written to disk.
String? checkXmlWellFormed(String xml) {
  final stack = <String>[];
  var index = 0;
  final entity = RegExp(r'&(amp|lt|gt|quot|apos|#\d+|#x[0-9a-fA-F]+);');
  bool entitiesOk(String text) {
    for (var i = text.indexOf('&'); i >= 0; i = text.indexOf('&', i + 1)) {
      final match = entity.matchAsPrefix(text, i);
      if (match == null) return false;
    }
    return true;
  }

  final name = RegExp(r'[A-Za-z_][\w.\-:]*');
  final attribute = RegExp(r'\s+([A-Za-z_][\w.\-:]*)\s*=\s*"([^"<]*)"');
  var sawRoot = false;
  while (index < xml.length) {
    final open = xml.indexOf('<', index);
    final text = open < 0 ? xml.substring(index) : xml.substring(index, open);
    if (!entitiesOk(text)) return 'Bad entity in text near $index.';
    if (text.contains('>')) return 'Stray ">" near $index.';
    if (stack.isEmpty && sawRoot && text.trim().isNotEmpty) {
      return 'Text after the root element.';
    }
    if (open < 0) break;
    if (xml.startsWith('<?', open)) {
      final end = xml.indexOf('?>', open);
      if (end < 0) return 'Unclosed declaration.';
      index = end + 2;
      continue;
    }
    if (xml.startsWith('<!--', open)) {
      final end = xml.indexOf('-->', open);
      if (end < 0) return 'Unclosed comment.';
      index = end + 3;
      continue;
    }
    if (xml.startsWith('<!', open)) {
      final end = xml.indexOf('>', open);
      if (end < 0) return 'Unclosed doctype.';
      index = end + 1;
      continue;
    }
    final end = xml.indexOf('>', open);
    if (end < 0) return 'Unclosed tag near $open.';
    var tag = xml.substring(open + 1, end);
    if (tag.startsWith('/')) {
      final closing = tag.substring(1).trim();
      if (stack.isEmpty || stack.removeLast() != closing) {
        return 'Mismatched closing tag </$closing>.';
      }
      index = end + 1;
      continue;
    }
    final selfClosing = tag.endsWith('/');
    if (selfClosing) tag = tag.substring(0, tag.length - 1);
    final nameMatch = name.matchAsPrefix(tag);
    if (nameMatch == null) return 'Bad tag name near $open.';
    if (stack.isEmpty && sawRoot) return 'More than one root element.';
    var rest = tag.substring(nameMatch.end);
    final seen = <String>{};
    while (rest.trim().isNotEmpty) {
      final match = attribute.matchAsPrefix(rest);
      if (match == null) return 'Bad attribute in <${nameMatch[0]}>.';
      if (!seen.add(match[1]!)) return 'Duplicate attribute ${match[1]}.';
      if (!entitiesOk(match[2]!)) return 'Bad entity in attribute ${match[1]}.';
      rest = rest.substring(match.end);
    }
    sawRoot = true;
    if (!selfClosing) stack.add(nameMatch[0]!);
    index = end + 1;
  }
  if (!sawRoot) return 'No root element.';
  if (stack.isNotEmpty) return 'Unclosed <${stack.last}>.';
  return null;
}
