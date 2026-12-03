import 'package:caption_craft/core/theme/app_theme.dart';
import 'package:caption_craft/core/utils/discover_media_extraction_service.dart';
import 'package:caption_craft/features/editor/models/discover_models.dart';
import 'package:caption_craft/features/editor/providers/discover_provider.dart';
import 'package:caption_craft/features/editor/widgets/discover_browser_tab.dart';
import 'package:caption_craft/features/editor/widgets/discover_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/discover_fakes.dart';

void main() {
  testWidgets('keeps all Discover destinations and browser state alive', (
    tester,
  ) async {
    final facade = FakeDiscoverFacade();
    final browser = FakeDiscoverBrowser();
    await _pumpSheet(tester, facade: facade, browser: browser);

    final fullScreenSheet = find.byKey(
      const ValueKey('discover-fullscreen-sheet'),
    );
    expect(fullScreenSheet, findsOne);
    expect(tester.getSize(fullScreenSheet), const Size(430, 900));
    expect(
      find.text('Find media online, download it, and add it to your timeline.'),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('discover-navigation')), findsOne);
    expect(find.byKey(const ValueKey('discover-nav-browser')), findsOne);
    expect(find.byKey(const ValueKey('discover-nav-youtube')), findsOne);
    expect(find.byKey(const ValueKey('discover-nav-instagram')), findsOne);
    expect(find.byKey(const ValueKey('discover-nav-downloads')), findsOne);
    expect(find.byKey(const ValueKey('fake-browser-surface')), findsOne);

    final address = find.byKey(const ValueKey('discover-browser-address'));
    await tester.enterText(address, 'state survives switching tabs');
    await tester.tap(find.byKey(const ValueKey('discover-nav-youtube')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('discover-youtube-tab')), findsOne);
    await tester.tap(find.byKey(const ValueKey('discover-nav-downloads')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('discover-downloads-tab')), findsOne);
    await tester.tap(find.byKey(const ValueKey('discover-nav-browser')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(address).controller!.text,
      'state survives switching tabs',
    );
    expect(browser.loadCalls, isEmpty);
    expect(browser.activeStates, [false, true]);
  });

  testWidgets('modal Discover opens large and can be resized', (tester) async {
    final facade = FakeDiscoverFacade();
    await tester.binding.setSurfaceSize(const Size(430, 900));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
      facade.dispose();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [discoverDownloadFacadeProvider.overrideWithValue(facade)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  key: const ValueKey('open-discover'),
                  onPressed: () => showDiscoverSheet<void>(
                    context: context,
                    browserControllerOverride: FakeDiscoverBrowser(),
                    browserSurfaceBuilder: (_, _) =>
                        const ColoredBox(color: kBackground),
                    onAddToTimeline: (_) async {},
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('open-discover')));
    await tester.pump();

    final sheet = find.byKey(const ValueKey('discover-fullscreen-sheet'));
    expect(sheet, findsOne);
    final initialHeight = tester.getSize(sheet).height;
    expect(initialHeight, greaterThan(400));
    final handle = find.byKey(const ValueKey('resizable_sheet_handle'));
    expect(handle, findsOneWidget);
    await tester.drag(handle, const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(tester.getSize(sheet).height, lessThan(initialHeight));
    expect(
      find.text('Find media online, download it, and add it to your timeline.'),
      findsNothing,
    );
  });

  testWidgets(
    'shows a clear fallback when the embedded browser is unsupported',
    (tester) async {
      final facade = FakeDiscoverFacade();
      addTearDown(facade.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [discoverDownloadFacadeProvider.overrideWithValue(facade)],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: DiscoverSheet(
              browserSupportedOverride: false,
              onAddToTimeline: (_) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Embedded browser unavailable on Windows'),
        findsOneWidget,
      );
      expect(find.byType(DiscoverBrowserTab), findsNothing);
    },
  );

  testWidgets('browser enforces HTTPS and queues scanned media only', (
    tester,
  ) async {
    const candidate = DiscoveredMediaCandidate(
      url: 'https://cdn.example.test/poster.jpg',
      kind: DiscoverMediaKind.image,
      origin: DiscoverMediaOrigin.imageElement,
      pageUrl: 'https://example.test/gallery',
      title: 'Example image',
      mimeType: 'image/jpeg',
    );
    final facade = FakeDiscoverFacade();
    final browser = FakeDiscoverBrowser(scanResults: const [candidate]);
    final imported = <DiscoverDownloadItem>[];
    await _pumpSheet(
      tester,
      facade: facade,
      browser: browser,
      onAddToTimeline: (item) async => imported.add(item),
    );

    final address = find.byKey(const ValueKey('discover-browser-address'));
    await tester.enterText(address, 'http://insecure.example.test/media');
    await tester.tap(find.byKey(const ValueKey('discover-browser-go')));
    await tester.pumpAndSettle();
    expect(browser.loadCalls, isEmpty);
    expect(find.textContaining('HTTPS'), findsOne);

    await tester.enterText(address, 'example.test/gallery');
    await tester.tap(find.byKey(const ValueKey('discover-browser-go')));
    await tester.pumpAndSettle();
    expect(browser.loadCalls.single.scheme, 'https');

    await tester.tap(find.byKey(const ValueKey('discover-browser-scan')));
    await tester.pumpAndSettle();
    expect(browser.scanLimits, [DiscoverMediaExtractionService.maxCandidates]);
    expect(
      find.byKey(
        const ValueKey(
          'discover-browser-candidate-https://cdn.example.test/poster.jpg',
        ),
      ),
      findsOne,
    );

    final candidateAdd = find.byKey(
      const ValueKey(
        'discover-browser-add-https://cdn.example.test/poster.jpg',
      ),
    );
    final candidateGrid = find.descendant(
      of: find.byKey(const ValueKey('discover-browser-candidate-grid')),
      matching: find.byType(Scrollable),
    );
    await tester.drag(candidateGrid, const Offset(0, -140));
    await tester.pumpAndSettle();
    await tester.tap(candidateAdd);
    await tester.pump(const Duration(milliseconds: 300));
    expect(facade.directRequests, hasLength(1));
    expect(facade.directRequests.single.url, candidate.url);
    expect(facade.directRequests.single.headers['Cookie'], 'session=fake');
    facade.completeDirect(
      facade.currentItems.single.id,
      localPath: r'C:\downloads\poster.jpg',
    );
    await tester.pump();
    expect(imported, isEmpty);
    expect(find.text('Download added. Track it in Downloads.'), findsOne);
    await tester.tap(candidateAdd);
    await tester.pump();
    expect(facade.directRequests, hasLength(1));
    expect(
      find.byKey(
        const ValueKey(
          'discover-browser-download-https://cdn.example.test/poster.jpg',
        ),
      ),
      findsNothing,
    );
  });

  testWidgets('YouTube inspection exposes formats and requires permission', (
    tester,
  ) async {
    final facade = FakeDiscoverFacade(youtubeInfo: fakeYoutubeInfo());
    final imported = <DiscoverDownloadItem>[];
    await _pumpSheet(
      tester,
      facade: facade,
      browser: FakeDiscoverBrowser(),
      initialDestination: DiscoverDestination.youtube,
      onAddToTimeline: (item) async => imported.add(item),
    );

    await tester.enterText(
      find.byKey(const ValueKey('discover-youtube-url')),
      'https://www.youtube.com/watch?v=abc123',
    );
    await tester.tap(find.byKey(const ValueKey('discover-youtube-inspect')));
    await tester.pumpAndSettle();

    expect(facade.inspectedUrls, hasLength(1));
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == 'A test video',
      ),
      findsOne,
    );
    expect(
      find.byKey(
        const ValueKey(
          'discover-youtube-kind-YoutubeDownloadKind.splitVideoAudio',
        ),
      ),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('discover-youtube-kind-splitVideoAudio')),
      findsOne,
    );
    final audioKind = find.byKey(
      const ValueKey('discover-youtube-kind-audioOnly'),
    );
    await tester.tap(audioKind);
    await tester.pump();
    expect(tester.widget<ChoiceChip>(audioKind).selected, isTrue);
    final splitKind = find.byKey(
      const ValueKey('discover-youtube-kind-splitVideoAudio'),
    );
    await tester.tap(splitKind);
    await tester.pump();
    expect(tester.widget<ChoiceChip>(splitKind).selected, isTrue);

    final download = find.byKey(const ValueKey('discover-youtube-download'));
    await tester.scrollUntilVisible(
      download,
      250,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('discover-youtube-options')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(tester.widget<ButtonStyleButton>(download).onPressed, isNull);
    final permission = find.byKey(
      const ValueKey('discover-youtube-permission'),
    );
    await tester.ensureVisible(permission);
    await tester.tap(permission);
    await tester.pump();
    await tester.ensureVisible(download);
    expect(tester.widget<ButtonStyleButton>(download).onPressed, isNotNull);
    await tester.tap(download);
    await tester.pump(const Duration(milliseconds: 300));

    expect(facade.youtubeRequests, hasLength(1));
    expect(facade.youtubeRequests.single.acknowledged, isTrue);
    expect(
      facade.youtubeRequests.single.format.kind,
      YoutubeDownloadKind.splitVideoAudio,
    );
    expect(imported, isEmpty);
    expect(
      find.text('YouTube download added. Track it in Downloads.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('discover-youtube-active-download')),
      findsOne,
    );
  });

  testWidgets('Instagram inspection exposes media and requires permission', (
    tester,
  ) async {
    final facade = FakeDiscoverFacade(instagramInfo: fakeInstagramInfo());
    await _pumpSheet(
      tester,
      facade: facade,
      browser: FakeDiscoverBrowser(),
      initialDestination: DiscoverDestination.instagram,
    );

    await tester.enterText(
      find.byKey(const ValueKey('discover-instagram-url')),
      'https://www.instagram.com/reel/Caption123/',
    );
    await tester.tap(find.byKey(const ValueKey('discover-instagram-inspect')));
    await tester.pumpAndSettle();

    expect(facade.inspectedInstagramUrls, hasLength(1));
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == 'A test Reel',
      ),
      findsOne,
    );
    expect(
      find.byKey(const ValueKey('discover-instagram-media-Caption123-0')),
      findsOne,
    );

    final download = find.byKey(const ValueKey('discover-instagram-download'));
    await tester.scrollUntilVisible(
      download,
      220,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('discover-instagram-tab')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(tester.widget<ButtonStyleButton>(download).onPressed, isNull);
    final permission = find.byKey(
      const ValueKey('discover-instagram-permission'),
    );
    await tester.ensureVisible(permission);
    await tester.tap(permission);
    await tester.pump();
    await tester.ensureVisible(download);
    expect(tester.widget<ButtonStyleButton>(download).onPressed, isNotNull);
    await tester.tap(download);
    await tester.pump(const Duration(milliseconds: 300));

    expect(facade.instagramRequests, hasLength(1));
    expect(facade.instagramRequests.single.acknowledged, isTrue);
    expect(facade.instagramRequests.single.media.id, 'Caption123-0');
    expect(
      find.text('Instagram download added. Track it in Downloads.'),
      findsOne,
    );
    expect(
      find.byKey(const ValueKey('discover-instagram-active-download')),
      findsOne,
    );
  });

  testWidgets('download actions work and timeline import closes Discover', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 8, 11);
    final facade = FakeDiscoverFacade(
      initialItems: [
        fakeDownloadItem(
          id: 'ready',
          status: DiscoverDownloadStatus.completed,
          now: now,
          localPath: r'C:\downloads\ready.mp4',
        ),
      ],
    );
    final imported = <DiscoverDownloadItem>[];
    await _pumpSheet(
      tester,
      facade: facade,
      browser: FakeDiscoverBrowser(),
      initialDestination: DiscoverDestination.downloads,
      onAddToTimeline: (item) async => imported.add(item),
    );

    final open = find.byKey(const ValueKey('discover-download-open-ready'));
    await tester.tap(open);
    await tester.pump();
    expect(facade.openedIds, ['ready']);

    final add = find.byKey(const ValueKey('discover-download-add-ready'));
    await tester.tap(add);
    await tester.pump();
    expect(imported.map((item) => item.id), ['ready']);
    expect(
      find.byKey(const ValueKey('discover-fullscreen-sheet')),
      findsNothing,
    );
  });

  testWidgets('download queue exposes retry and cancel actions', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 8, 11);
    final facade = FakeDiscoverFacade(
      initialItems: [
        fakeDownloadItem(
          id: 'active',
          status: DiscoverDownloadStatus.downloading,
          now: now,
          receivedBytes: 50,
          totalBytes: 100,
        ),
        fakeDownloadItem(
          id: 'failed',
          status: DiscoverDownloadStatus.failed,
          now: now.subtract(const Duration(seconds: 1)),
          errorMessage: 'Network disconnected.',
        ),
      ],
    );
    await _pumpSheet(
      tester,
      facade: facade,
      browser: FakeDiscoverBrowser(),
      initialDestination: DiscoverDestination.downloads,
    );

    final cancel = find.byKey(
      const ValueKey('discover-download-cancel-active'),
    );
    await tester.tap(cancel);
    await tester.pump();
    expect(facade.cancelledIds, ['active']);

    final retry = find.byKey(const ValueKey('discover-download-retry-failed'));
    final listScrollable = find.descendant(
      of: find.byKey(const ValueKey('discover-download-list')),
      matching: find.byType(Scrollable),
    );
    await tester.drag(listScrollable, const Offset(0, -260));
    await tester.pumpAndSettle();
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pump();
    expect(facade.retriedIds, ['failed']);
  });
}

Future<void> _pumpSheet(
  WidgetTester tester, {
  required FakeDiscoverFacade facade,
  required FakeDiscoverBrowser browser,
  DiscoverDestination initialDestination = DiscoverDestination.browser,
  DiscoverTimelineImportCallback? onAddToTimeline,
}) async {
  await tester.binding.setSurfaceSize(const Size(430, 900));
  addTearDown(() async {
    await tester.binding.setSurfaceSize(null);
    facade.dispose();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [discoverDownloadFacadeProvider.overrideWithValue(facade)],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: _DiscoverSheetHarness(
          initialDestination: initialDestination,
          browser: browser,
          onAddToTimeline: onAddToTimeline ?? (_) async {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _DiscoverSheetHarness extends StatefulWidget {
  const _DiscoverSheetHarness({
    required this.initialDestination,
    required this.browser,
    required this.onAddToTimeline,
  });

  final DiscoverDestination initialDestination;
  final FakeDiscoverBrowser browser;
  final DiscoverTimelineImportCallback onAddToTimeline;

  @override
  State<_DiscoverSheetHarness> createState() => _DiscoverSheetHarnessState();
}

class _DiscoverSheetHarnessState extends State<_DiscoverSheetHarness> {
  var _isOpen = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _isOpen
          ? Align(
              alignment: Alignment.bottomCenter,
              child: DiscoverSheet(
                initialDestination: widget.initialDestination,
                browserControllerOverride: widget.browser,
                browserSurfaceBuilder: (_, _) => const ColoredBox(
                  key: ValueKey('fake-browser-surface'),
                  color: kBackground,
                  child: Center(child: Text('Fake browser')),
                ),
                onAddToTimeline: widget.onAddToTimeline,
                onClose: () => setState(() => _isOpen = false),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}
