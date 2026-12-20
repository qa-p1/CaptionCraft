import 'package:caption_craft/core/utils/timeline_interchange_export.dart';
import 'package:caption_craft/features/editor/models/timeline_models.dart';
import 'package:flutter_test/flutter_test.dart';

EditorTimeline _demoTimeline() {
  final a = EditorAssetReference(
    id: 'a',
    type: EditorAssetType.video,
    label: 'a.mp4',
    sourcePath: '/media/a.mp4',
    metadata: const {
      'durationMs': 10000,
      'width': 1920,
      'height': 1080,
      'frameRate': 30,
      'hasAudio': true,
    },
  );
  final b = EditorAssetReference(
    id: 'b',
    type: EditorAssetType.video,
    label: 'b & c.mp4',
    sourcePath: '/media/b & c.mp4',
    metadata: const {'durationMs': 3000, 'hasAudio': false},
  );
  final logo = EditorAssetReference(
    id: 'logo',
    type: EditorAssetType.image,
    label: 'logo.png',
    sourcePath: '/media/logo.png',
  );
  final music = EditorAssetReference(
    id: 'music',
    type: EditorAssetType.audio,
    label: 'music.mp3',
    sourcePath: '/media/music.mp3',
    metadata: const {'durationMs': 12000},
  );
  return EditorTimeline(
    assets: [a, b, logo, music],
    markers: [
      TimelineMarker(
        position: const Duration(milliseconds: 2500),
        label: 'Note',
      ),
      TimelineMarker(
        position: Duration.zero,
        label: 'Intro',
        type: TimelineMarkerType.chapter,
      ),
      TimelineMarker(
        position: const Duration(seconds: 5),
        label: 'Part <2>',
        type: TimelineMarkerType.chapter,
      ),
      TimelineMarker(
        position: const Duration(seconds: 6),
        label: 'Beat',
        type: TimelineMarkerType.beat,
      ),
    ],
    tracks: [
      TimelineTrack(
        id: 'overlay',
        name: 'Overlay 1',
        type: TimelineTrackType.image,
        section: TimelineTrackSection.overlay,
        clips: [
          TimelineClip(
            id: 'logo_clip',
            trackId: 'overlay',
            type: TimelineTrackType.image,
            label: 'logo',
            assetId: 'logo',
            startTime: const Duration(seconds: 1),
            endTime: const Duration(seconds: 3),
          ),
        ],
      ),
      TimelineTrack(
        id: 'base',
        name: 'Base layer',
        type: TimelineTrackType.video,
        section: TimelineTrackSection.baseVideo,
        clips: [
          TimelineClip(
            id: 'a_clip',
            trackId: 'base',
            type: TimelineTrackType.video,
            label: 'A',
            assetId: 'a',
            startTime: Duration.zero,
            endTime: const Duration(seconds: 4),
            sourceStartTime: const Duration(seconds: 1),
          ),
          TimelineClip(
            id: 'b_clip',
            trackId: 'base',
            type: TimelineTrackType.video,
            label: 'B',
            assetId: 'b',
            startTime: const Duration(seconds: 5),
            endTime: const Duration(seconds: 8),
          ),
        ],
      ),
      TimelineTrack(
        id: 'music_track',
        name: 'Audio 1',
        type: TimelineTrackType.audio,
        section: TimelineTrackSection.audio,
        clips: [
          TimelineClip(
            id: 'music_clip',
            trackId: 'music_track',
            type: TimelineTrackType.audio,
            label: 'music',
            assetId: 'music',
            startTime: Duration.zero,
            endTime: const Duration(seconds: 8),
            sourceStartTime: const Duration(seconds: 2),
          ),
        ],
      ),
    ],
  );
}

void main() {
  group('project format', () {
    test('comes from the first base clip source and the canvas', () {
      final format = TimelineInterchangeExport.formatFor(_demoTimeline());
      expect(format.width, 1920);
      expect(format.height, 1080);
      expect(format.framesPerSecond, 30);
    });

    test('falls back to 1080p30 without metadata', () {
      final format = TimelineInterchangeExport.formatFor(
        const EditorTimeline(),
      );
      expect(format.framesPerSecond, 30);
      expect(format.height, 1080);
    });
  });

  group('FCPXML', () {
    test('matches the golden document', () {
      final xml = TimelineInterchangeExport.buildFcpxml(
        _demoTimeline(),
        projectName: 'Demo & Co',
        format: const TimelineInterchangeFormat(
          width: 1920,
          height: 1080,
          framesPerSecond: 30,
        ),
      );
      expect(xml, _goldenFcpxml);
    });

    test('is well-formed XML', () {
      final xml = TimelineInterchangeExport.buildFcpxml(
        _demoTimeline(),
        projectName: 'Demo & Co',
        format: TimelineInterchangeExport.formatFor(_demoTimeline()),
      );
      expect(checkXmlWellFormed(xml), isNull);
    });

    test('a timeline with no base clips still has a spine', () {
      final timeline = _demoTimeline();
      final withoutBase = EditorTimeline(
        assets: timeline.assets,
        tracks: timeline.tracks
            .where((track) => track.section != TimelineTrackSection.baseVideo)
            .toList(),
      );
      final xml = TimelineInterchangeExport.buildFcpxml(
        withoutBase,
        projectName: 'Only overlays',
        format: const TimelineInterchangeFormat(
          width: 1280,
          height: 720,
          framesPerSecond: 25,
        ),
      );
      expect(checkXmlWellFormed(xml), isNull);
      expect(
        xml,
        contains(
          '<gap name="Gap" offset="0s" start="0s" '
          'duration="200/25s">',
        ),
      );
      expect(xml, contains('frameDuration="1/25s" width="1280" height="720"'));
    });

    test('an empty timeline cannot be exported', () {
      expect(
        () => TimelineInterchangeExport.buildFcpxml(
          const EditorTimeline(),
          projectName: 'Empty',
          format: const TimelineInterchangeFormat(
            width: 1920,
            height: 1080,
            framesPerSecond: 30,
          ),
        ),
        throwsStateError,
      );
    });

    test('separated embedded audio is not exported twice', () {
      final timeline = _demoTimeline();
      final tracks = [
        for (final track in timeline.tracks)
          track.copyWith(
            clips: [
              for (final clip in track.clips)
                clip.id == 'a_clip'
                    ? clip.copyWith(embeddedAudioSeparated: true)
                    : clip,
            ],
          ),
      ];
      final xml = TimelineInterchangeExport.buildFcpxml(
        EditorTimeline(assets: timeline.assets, tracks: tracks),
        projectName: 'Split',
        format: TimelineInterchangeExport.formatFor(timeline),
      );
      expect(
        xml,
        contains(
          'name="A" start="30/30s" duration="120/30s" '
          'srcEnable="video"',
        ),
      );
    });

    test('the well-formedness check catches broken XML', () {
      expect(checkXmlWellFormed('<a><b></a></b>'), isNotNull);
      expect(checkXmlWellFormed('<a x="1 & 2"/>'), isNotNull);
      expect(checkXmlWellFormed('<a>text</a>'), isNull);
    });
  });

  group('EDL', () {
    test('matches the golden CMX3600 list', () {
      final edl = TimelineInterchangeExport.buildEdl(
        _demoTimeline(),
        title: 'Demo',
        framesPerSecond: 30,
      );
      expect(edl, _goldenEdl);
    });

    test('timecode is non-drop at the project rate', () {
      expect(
        TimelineInterchangeExport.timecode(25 * 3600 + 25 * 61 + 7, 25),
        '01:01:01:07',
      );
      expect(TimelineInterchangeExport.timecode(59, 60), '00:00:00:59');
    });

    test('speed changes carry an M2 line', () {
      final timeline = _demoTimeline();
      final tracks = [
        for (final track in timeline.tracks)
          track.copyWith(
            clips: [
              for (final clip in track.clips)
                clip.id == 'b_clip' ? clip.copyWith(playbackRate: 0.5) : clip,
            ],
          ),
      ];
      final edl = TimelineInterchangeExport.buildEdl(
        EditorTimeline(assets: timeline.assets, tracks: tracks),
        title: 'Speed',
        framesPerSecond: 30,
      );
      expect(
        edl,
        contains('M2   AX       015.0                00:00:00:00\r\n'),
      );
    });
  });
}

const _goldenFcpxml = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE fcpxml>
<fcpxml version="1.10">
  <resources>
    <format id="r1" frameDuration="1/30s" width="1920" height="1080"/>
    <asset id="r2" name="a.mp4" start="0s" duration="300/30s" hasVideo="1" format="r1" hasAudio="1" audioSources="1" audioChannels="2" audioRate="48000">
      <media-rep kind="original-media" src="file:///media/a.mp4"/>
    </asset>
    <asset id="r3" name="b &amp; c.mp4" start="0s" duration="90/30s" hasVideo="1" format="r1">
      <media-rep kind="original-media" src="file:///media/b%20&amp;%20c.mp4"/>
    </asset>
    <asset id="r4" name="logo.png" start="0s" duration="0s" hasVideo="1" format="r1">
      <media-rep kind="original-media" src="file:///media/logo.png"/>
    </asset>
    <asset id="r5" name="music.mp3" start="0s" duration="360/30s" hasAudio="1" audioSources="1" audioChannels="2" audioRate="48000">
      <media-rep kind="original-media" src="file:///media/music.mp3"/>
    </asset>
  </resources>
  <library>
    <event name="CaptionCraft">
      <project name="Demo &amp; Co">
        <sequence format="r1" duration="240/30s" tcStart="0s" tcFormat="NDF" audioLayout="stereo" audioRate="48k">
          <spine>
            <asset-clip ref="r2" offset="0s" name="A" start="30/30s" duration="120/30s" tcFormat="NDF">
              <video ref="r4" lane="1" offset="60/30s" name="logo" start="0s" duration="60/30s"/>
              <asset-clip ref="r5" lane="-1" offset="30/30s" name="music" start="60/30s" duration="240/30s" tcFormat="NDF"/>
              <chapter-marker start="30/30s" duration="1/30s" value="Intro" posterOffset="0s"/>
              <marker start="105/30s" duration="1/30s" value="Note"/>
            </asset-clip>
            <gap name="Gap" offset="120/30s" start="0s" duration="30/30s"/>
            <asset-clip ref="r3" offset="150/30s" name="B" start="0s" duration="90/30s" tcFormat="NDF">
              <chapter-marker start="0s" duration="1/30s" value="Part &lt;2&gt;" posterOffset="0s"/>
            </asset-clip>
          </spine>
        </sequence>
      </project>
    </event>
  </library>
</fcpxml>
''';

const _goldenEdl =
    'TITLE: Demo\r\n'
    'FCM: NON-DROP FRAME\r\n'
    '\r\n'
    '001  AX       V     C        00:00:01:00 00:00:05:00 00:00:00:00 00:00:04:00\r\n'
    '* FROM CLIP NAME: a.mp4\r\n'
    '* SOURCE FILE: /media/a.mp4\r\n'
    '\r\n'
    '002  AX       A     C        00:00:02:00 00:00:10:00 00:00:00:00 00:00:08:00\r\n'
    '* FROM CLIP NAME: music.mp3\r\n'
    '* SOURCE FILE: /media/music.mp3\r\n'
    '\r\n'
    '003  AX       V     C        00:00:00:00 00:00:03:00 00:00:05:00 00:00:08:00\r\n'
    '* FROM CLIP NAME: b & c.mp4\r\n'
    '* SOURCE FILE: /media/b & c.mp4\r\n';
