/// Fakes shared by the Discover tests and the UI screenshot harness.
library;

import 'dart:async';
import 'package:caption_craft/core/utils/discover_download_manager.dart';
import 'package:caption_craft/features/editor/models/discover_models.dart';
import 'package:caption_craft/features/editor/widgets/discover_browser_tab.dart';

class FakeDiscoverBrowser
    implements DiscoverBrowserController, DiscoverBrowserLifecycleController {
  FakeDiscoverBrowser({this.scanResults = const []});

  final List<DiscoveredMediaCandidate> scanResults;
  final List<Uri> loadCalls = <Uri>[];
  final List<int> scanLimits = <int>[];
  final List<bool> activeStates = <bool>[];

  @override
  Future<void> setActive(bool active) async => activeStates.add(active);

  @override
  Future<bool> canGoBack() async => false;

  @override
  Future<bool> canGoForward() async => false;

  @override
  Future<Map<String, String>> downloadHeaders(Uri resourceUri) async => const {
    'Referer': 'https://example.test/gallery',
    'Cookie': 'session=fake',
  };

  @override
  Future<void> goBack() async {}

  @override
  Future<void> goForward() async {}

  @override
  Future<void> load(Uri uri) async => loadCalls.add(uri);

  @override
  Future<void> reload() async {}

  @override
  Future<List<DiscoveredMediaCandidate>> scanMedia({required int limit}) async {
    scanLimits.add(limit);
    return scanResults.take(limit).toList(growable: false);
  }

  @override
  Future<void> stop() async {}
}

class YoutubeRequestRecord {
  const YoutubeRequestRecord({
    required this.info,
    required this.format,
    required this.acknowledged,
    this.outputFileName,
  });

  final YoutubeVideoInfo info;
  final YoutubeFormatOption format;
  final bool acknowledged;
  final String? outputFileName;
}

class InstagramRequestRecord {
  const InstagramRequestRecord({
    required this.info,
    required this.media,
    required this.acknowledged,
    this.outputFileName,
  });

  final InstagramPostInfo info;
  final InstagramMediaOption media;
  final bool acknowledged;
  final String? outputFileName;
}

class FakeDiscoverFacade implements DiscoverDownloadFacade {
  FakeDiscoverFacade({
    List<DiscoverDownloadItem> initialItems = const [],
    YoutubeVideoInfo? youtubeInfo,
    InstagramPostInfo? instagramInfo,
  }) : _items = [...initialItems],
       youtubeInfo = youtubeInfo ?? fakeYoutubeInfo(),
       instagramInfo = instagramInfo ?? fakeInstagramInfo();

  final StreamController<List<DiscoverDownloadItem>> _controller =
      StreamController<List<DiscoverDownloadItem>>.broadcast(sync: true);
  List<DiscoverDownloadItem> _items;
  final YoutubeVideoInfo youtubeInfo;
  final InstagramPostInfo instagramInfo;
  final List<DiscoverDownloadRequest> directRequests = [];
  final List<String> inspectedUrls = [];
  final List<String> inspectedInstagramUrls = [];
  final List<YoutubeRequestRecord> youtubeRequests = [];
  final List<InstagramRequestRecord> instagramRequests = [];
  final List<String> cancelledIds = [];
  final List<String> retriedIds = [];
  final List<String> deletedIds = [];
  final List<String> openedIds = [];
  int _counter = 0;

  @override
  List<DiscoverDownloadItem> get currentItems => List.unmodifiable(_items);

  @override
  Stream<List<DiscoverDownloadItem>> get items => _controller.stream;

  @override
  Future<void> initialize() async {}

  @override
  Future<DiscoverDownloadItem> enqueueDirect(
    DiscoverDownloadRequest request,
  ) async {
    directRequests.add(request);
    final now = DateTime.utc(2026, 8, 11, 12, 0, _counter++);
    final item = DiscoverDownloadItem(
      id: 'direct-$_counter',
      source: DiscoverDownloadSource.direct,
      status: DiscoverDownloadStatus.queued,
      sourceUrl: request.url,
      pageUrl: request.pageUrl,
      displayName: request.displayName,
      fileName: request.displayName,
      mimeType: request.mimeType,
      kind: request.kind,
      receivedBytes: 0,
      createdAt: now,
      updatedAt: now,
    );
    _replace(items: [item, ..._items]);
    return item;
  }

  @override
  Future<YoutubeVideoInfo> inspectYoutube(String url) async {
    inspectedUrls.add(url);
    return youtubeInfo;
  }

  @override
  Future<InstagramPostInfo> inspectInstagram(String url) async {
    inspectedInstagramUrls.add(url);
    return instagramInfo;
  }

  @override
  Future<DiscoverDownloadItem> enqueueYoutube({
    required YoutubeVideoInfo info,
    required YoutubeFormatOption format,
    required bool permittedContentAcknowledged,
    String? outputFileName,
  }) async {
    if (!permittedContentAcknowledged) {
      throw StateError('Permission acknowledgement is required.');
    }
    youtubeRequests.add(
      YoutubeRequestRecord(
        info: info,
        format: format,
        acknowledged: permittedContentAcknowledged,
        outputFileName: outputFileName,
      ),
    );
    final now = DateTime.utc(2026, 8, 11, 13, 0, _counter++);
    final item = DiscoverDownloadItem(
      id: 'youtube-$_counter',
      source: DiscoverDownloadSource.youtube,
      status: DiscoverDownloadStatus.downloading,
      sourceUrl: info.canonicalUrl,
      displayName: info.title,
      fileName: '${outputFileName ?? info.title}.${format.container}',
      kind: format.kind == YoutubeDownloadKind.audioOnly
          ? DiscoverMediaKind.audio
          : DiscoverMediaKind.video,
      receivedBytes: 25,
      totalBytes: 100,
      createdAt: now,
      updatedAt: now,
    );
    _replace(items: [item, ..._items]);
    return item;
  }

  @override
  Future<DiscoverDownloadItem> enqueueInstagram({
    required InstagramPostInfo info,
    required InstagramMediaOption media,
    required bool permittedContentAcknowledged,
    String? outputFileName,
  }) async {
    if (!permittedContentAcknowledged) {
      throw StateError('Permission acknowledgement is required.');
    }
    instagramRequests.add(
      InstagramRequestRecord(
        info: info,
        media: media,
        acknowledged: permittedContentAcknowledged,
        outputFileName: outputFileName,
      ),
    );
    final now = DateTime.utc(2026, 8, 11, 14, 0, _counter++);
    final item = DiscoverDownloadItem(
      id: 'instagram-$_counter',
      source: DiscoverDownloadSource.instagram,
      status: DiscoverDownloadStatus.downloading,
      sourceUrl: info.canonicalUrl,
      pageUrl: info.canonicalUrl,
      displayName: info.title,
      fileName:
          '${outputFileName ?? info.title}.${media.kind == DiscoverMediaKind.video ? 'mp4' : 'jpg'}',
      mimeType: media.mimeType,
      kind: media.kind,
      receivedBytes: 25,
      totalBytes: 100,
      createdAt: now,
      updatedAt: now,
    );
    _replace(items: [item, ..._items]);
    return item;
  }

  @override
  Future<void> cancel(String id) async {
    cancelledIds.add(id);
    _updateStatus(id, DiscoverDownloadStatus.cancelled);
  }

  @override
  Future<void> retry(String id) async {
    retriedIds.add(id);
    _updateStatus(id, DiscoverDownloadStatus.queued);
  }

  @override
  Future<void> delete(String id) async {
    deletedIds.add(id);
    _replace(items: _items.where((item) => item.id != id).toList());
  }

  @override
  Future<bool> open(String id) async {
    openedIds.add(id);
    return true;
  }

  void _updateStatus(String id, DiscoverDownloadStatus status) {
    _replace(
      items: _items
          .map(
            (item) => item.id == id
                ? item.copyWith(status: status, updatedAt: item.updatedAt)
                : item,
          )
          .toList(),
    );
  }

  void completeDirect(String id, {required String localPath}) {
    _replace(
      items: _items
          .map(
            (item) => item.id == id
                ? item.copyWith(
                    status: DiscoverDownloadStatus.completed,
                    localPath: localPath,
                    receivedBytes: 128,
                    totalBytes: 128,
                    updatedAt: item.updatedAt.add(const Duration(seconds: 1)),
                  )
                : item,
          )
          .toList(),
    );
  }

  void _replace({required List<DiscoverDownloadItem> items}) {
    _items = items;
    if (!_controller.isClosed) _controller.add(currentItems);
  }

  @override
  void dispose() {
    if (!_controller.isClosed) unawaited(_controller.close());
  }
}

YoutubeVideoInfo fakeYoutubeInfo() {
  return const YoutubeVideoInfo(
    videoId: 'abc123',
    canonicalUrl: 'https://www.youtube.com/watch?v=abc123',
    title: 'A test video',
    author: 'Test creator',
    duration: Duration(minutes: 2, seconds: 4),
    formats: [
      YoutubeFormatOption(
        id: 'muxed-720',
        label: '720p MP4',
        kind: YoutubeDownloadKind.muxedVideo,
        container: 'mp4',
        videoFormatTag: 22,
        audioFormatTag: 22,
        resolutionLabel: '720p',
        estimatedBytes: 8 * 1024 * 1024,
      ),
      YoutubeFormatOption(
        id: 'split-1080',
        label: '1080p MP4',
        kind: YoutubeDownloadKind.splitVideoAudio,
        container: 'mp4',
        videoFormatTag: 137,
        audioFormatTag: 140,
        resolutionLabel: '1080p',
        estimatedBytes: 18 * 1024 * 1024,
      ),
      YoutubeFormatOption(
        id: 'audio-m4a',
        label: 'Audio M4A',
        kind: YoutubeDownloadKind.audioOnly,
        container: 'm4a',
        audioFormatTag: 140,
        bitrate: 128000,
        estimatedBytes: 2 * 1024 * 1024,
      ),
    ],
  );
}

InstagramPostInfo fakeInstagramInfo() {
  return const InstagramPostInfo(
    shortcode: 'Caption123',
    canonicalUrl: 'https://www.instagram.com/reel/Caption123/',
    title: 'A test Reel',
    author: 'Test creator',
    isReel: true,
    media: <InstagramMediaOption>[
      InstagramMediaOption(
        id: 'Caption123-0',
        url: 'https://cdn.example.test/reel.mp4',
        kind: DiscoverMediaKind.video,
        mimeType: 'video/mp4',
      ),
    ],
  );
}

DiscoverDownloadItem fakeDownloadItem({
  required String id,
  required DiscoverDownloadStatus status,
  required DateTime now,
  String? localPath,
  String? errorMessage,
  int receivedBytes = 0,
  int? totalBytes,
}) {
  return DiscoverDownloadItem(
    id: id,
    source: DiscoverDownloadSource.direct,
    status: status,
    sourceUrl: 'https://cdn.example.test/$id.mp4',
    displayName: 'Download $id',
    fileName: '$id.mp4',
    localPath: localPath,
    mimeType: 'video/mp4',
    kind: DiscoverMediaKind.video,
    receivedBytes: receivedBytes,
    totalBytes: totalBytes,
    createdAt: now,
    updatedAt: now,
    errorMessage: errorMessage,
  );
}
