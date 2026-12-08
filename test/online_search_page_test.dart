import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_music/app/providers.dart';
import 'package:flutter_music/core/online_music/online_music_repository.dart';
import 'package:flutter_music/core/online_music/online_track.dart';
import 'package:flutter_music/core/online_music/online_track_playback.dart';
import 'package:flutter_music/features/online_search/online_provider_icon.dart';
import 'package:flutter_music/features/online_search/online_search_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('窄屏会展示空闲状态和部分搜索结果', (tester) async {
    tester.view.physicalSize = const Size(390, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final playback = _FakePlayback();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineMusicRepositoryProvider.overrideWithValue(
            const _ResultRepository(),
          ),
          onlineTrackPlaybackProvider.overrideWithValue(playback),
          onlineSearchShowArtworkProvider.overrideWithValue(
            const AsyncData(true),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: OnlineSearchPage())),
      ),
    );

    // 首次搜索前不摆放任何引导文案：在线搜索不要求登录。
    expect(find.text('输入关键字后点击搜索'), findsNothing);
    expect(find.textContaining('登录'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Song');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Test Song'), findsNothing);
    await tester.tap(find.byTooltip('立即搜索'));
    await tester.pumpAndSettle();

    expect(find.text('Test Song'), findsOneWidget);
    expect(find.textContaining('source-b 暂时不可用'), findsOneWidget);
    expect(find.textContaining('source-a'), findsNothing);
    expect(find.byTooltip('播放 Test Song'), findsNothing);
    expect(find.byTooltip('更多操作'), findsOneWidget);
    final providerIcon = find.byType(OnlineProviderIcon);
    expect(providerIcon, findsOneWidget);
    expect(find.byTooltip('音源：source-a'), findsOneWidget);
    final resultsViewport = tester.getRect(find.byType(SingleChildScrollView));
    final resultCard = tester.getRect(
      find.ancestor(of: find.text('Test Song'), matching: find.byType(Card)),
    );
    final iconRect = tester.getRect(providerIcon);
    expect(resultCard.left - resultsViewport.left, 8);
    expect(resultsViewport.right - resultCard.right, 8);
    expect(iconRect.center.dx, greaterThan(resultCard.center.dx));
    expect(iconRect.center.dy, lessThan(resultCard.center.dy));
    await tester.tap(find.text('Test Song'));
    await tester.pumpAndSettle();
    expect(playback.played.single.title, 'Test Song');
    expect(tester.takeException(), isNull);
  });

  testWidgets('清空关键字后保留上次结果，直到下一次搜索', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineMusicRepositoryProvider.overrideWithValue(
            const _EchoRepository(),
          ),
          onlineTrackPlaybackProvider.overrideWithValue(_FakePlayback()),
          onlineSearchShowArtworkProvider.overrideWithValue(
            const AsyncData(true),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: OnlineSearchPage())),
      ),
    );

    await tester.enterText(find.byType(TextField), 'Song');
    await tester.pump();
    await tester.tap(find.byTooltip('立即搜索'));
    await tester.pumpAndSettle();
    expect(find.text('Song 结果'), findsOneWidget);

    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pump();

    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      isEmpty,
    );
    expect(find.text('Song 结果'), findsOneWidget);
    expect(find.byTooltip('清空搜索'), findsNothing);
    expect(
      tester
          .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.search))
          .onPressed,
      isNull,
    );

    await tester.enterText(find.byType(TextField), 'Album');
    await tester.pump();
    await tester.tap(find.byTooltip('立即搜索'));
    await tester.pumpAndSettle();

    expect(find.text('Song 结果'), findsNothing);
    expect(find.text('Album 结果'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('错误状态提供可访问的重试操作', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineMusicRepositoryProvider.overrideWithValue(
            const _ErrorRepository(),
          ),
          onlineTrackPlaybackProvider.overrideWithValue(_FakePlayback()),
          onlineSearchShowArtworkProvider.overrideWithValue(
            const AsyncData(true),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: OnlineSearchPage())),
      ),
    );

    await tester.enterText(find.byType(TextField), 'Song');
    await tester.pump();
    await tester.tap(find.byTooltip('立即搜索'));
    await tester.pumpAndSettle();

    expect(find.text('在线搜索失败'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '重试'), findsOneWidget);
  });

  testWidgets('深色横屏和大字体下不会布局溢出', (tester) async {
    tester.view.physicalSize = const Size(780, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineMusicRepositoryProvider.overrideWithValue(
            const _ResultRepository(),
          ),
          onlineTrackPlaybackProvider.overrideWithValue(_FakePlayback()),
          onlineSearchShowArtworkProvider.overrideWithValue(
            const AsyncData(true),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: const MediaQuery(
            data: MediaQueryData(
              textScaler: TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: Scaffold(body: OnlineSearchPage()),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'Song');
    await tester.pump();
    await tester.tap(find.byTooltip('立即搜索'));
    await tester.pumpAndSettle();

    expect(find.text('Test Song'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('页面重新挂载后保留搜索词和结果', (tester) async {
    var showSearch = true;
    late StateSetter setHostState;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineMusicRepositoryProvider.overrideWithValue(
            const _ResultRepository(),
          ),
          onlineTrackPlaybackProvider.overrideWithValue(_FakePlayback()),
          onlineSearchShowArtworkProvider.overrideWithValue(
            const AsyncData(true),
          ),
        ],
        child: MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return Scaffold(
                body: showSearch
                    ? const OnlineSearchPage()
                    : const Text('其他页面'),
              );
            },
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'Song');
    await tester.pump();
    await tester.tap(find.byTooltip('立即搜索'));
    await tester.pumpAndSettle();
    expect(find.text('Test Song'), findsOneWidget);

    setHostState(() => showSearch = false);
    await tester.pump();
    expect(find.text('其他页面'), findsOneWidget);

    setHostState(() => showSearch = true);
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Song'), findsOneWidget);
    expect(find.text('Test Song'), findsOneWidget);
  });

  testWidgets('关闭搜索封面后不展示也不请求封面', (tester) async {
    final repository = _ArtworkResultRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineMusicRepositoryProvider.overrideWithValue(repository),
          onlineTrackPlaybackProvider.overrideWithValue(_FakePlayback()),
          onlineSearchShowArtworkProvider.overrideWithValue(
            const AsyncData(false),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: OnlineSearchPage())),
      ),
    );

    await tester.enterText(find.byType(TextField), 'Song');
    await tester.pump();
    await tester.tap(find.byTooltip('立即搜索'));
    await tester.pumpAndSettle();

    expect(find.text('Artwork Song'), findsOneWidget);
    expect(find.byIcon(Icons.music_note_rounded), findsNothing);
    expect(repository.artworkCalls, 0);
  });

  testWidgets('首屏不足一屏时自动补取下一页并提示到底', (tester) async {
    tester.view.physicalSize = const Size(375, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = _PagedResultRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineMusicRepositoryProvider.overrideWithValue(repository),
          onlineTrackPlaybackProvider.overrideWithValue(_FakePlayback()),
          onlineSearchShowArtworkProvider.overrideWithValue(
            const AsyncData(true),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: OnlineSearchPage())),
      ),
    );

    await tester.enterText(find.byType(TextField), 'Song');
    await tester.pump();
    await tester.tap(find.byTooltip('立即搜索'));
    await tester.pumpAndSettle();

    expect(find.text('Page 1 Song'), findsOneWidget);
    expect(find.text('Page 2 Song'), findsOneWidget);
    expect(repository.cursors, <String?>[null, 'next-page']);
    expect(find.text('已经到底啦 · 共 2 首'), findsOneWidget);
    expect(find.text('上一页'), findsNothing);
    expect(find.text('下一页'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('首屏填满时滚动到底部才加载下一页', (tester) async {
    tester.view.physicalSize = const Size(375, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = _LongPagedResultRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineMusicRepositoryProvider.overrideWithValue(repository),
          onlineTrackPlaybackProvider.overrideWithValue(_FakePlayback()),
          onlineSearchShowArtworkProvider.overrideWithValue(
            const AsyncData(true),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: OnlineSearchPage())),
      ),
    );

    await tester.enterText(find.byType(TextField), 'Song');
    await tester.pump();
    await tester.tap(find.byTooltip('立即搜索'));
    await tester.pumpAndSettle();

    expect(find.text('Song 1'), findsOneWidget);
    expect(find.text('Song 21'), findsNothing);
    expect(repository.cursors, <String?>[null]);

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -2400),
    );
    await tester.pumpAndSettle();

    expect(repository.cursors, <String?>[null, 'next-page']);
    expect(find.text('Song 21'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽屏下搜索结果铺满行宽并展示各音源图标且大字体不溢出', (tester) async {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineMusicRepositoryProvider.overrideWithValue(
            const _MultiProviderRepository(),
          ),
          onlineTrackPlaybackProvider.overrideWithValue(_FakePlayback()),
          onlineSearchShowArtworkProvider.overrideWithValue(
            const AsyncData(true),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: const MediaQuery(
            data: MediaQueryData(
              textScaler: TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: Scaffold(body: OnlineSearchPage()),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'Song');
    await tester.pump();
    await tester.tap(find.byTooltip('立即搜索'));
    await tester.pumpAndSettle();

    final firstCard = tester.getRect(
      find.ancestor(of: find.text('网易云歌曲'), matching: find.byType(Card)),
    );
    expect(firstCard.width, 1376);
    expect(find.byTooltip('音源：网易云音乐'), findsOneWidget);
    expect(find.byTooltip('音源：Bilibili'), findsOneWidget);
    expect(find.byTooltip('音源：Spotify'), findsOneWidget);
    expect(find.byTooltip('音源：QQ音乐'), findsOneWidget);
    expect(find.textContaining('netease'), findsNothing);
    expect(find.textContaining('bilibili'), findsNothing);
    expect(find.textContaining('spotify'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _EchoRepository implements OnlineMusicSearchRepository {
  const _EchoRepository();

  @override
  Future<OnlineMusicSearchResult> search(
    String query, {
    String? cursor,
  }) async => OnlineMusicSearchResult(
    items: [
      OnlineTrack(
        provider: 'source-a',
        trackId: 'track-$query',
        title: '$query 结果',
        artists: const ['Artist'],
        album: 'Album',
        playable: true,
        capabilities: const {'playback'},
      ),
    ],
    partial: false,
    warnings: const [],
  );

  @override
  Future<OnlinePlaybackSource> preparePlayback(OnlineTrack track) =>
      throw UnimplementedError();

  @override
  Future<String?> loadLyrics(OnlineTrack track) async => null;

  @override
  Future<Uint8List?> loadArtwork(OnlineTrack track) async => null;
}

class _ResultRepository implements OnlineMusicSearchRepository {
  const _ResultRepository();

  @override
  Future<OnlineMusicSearchResult> search(
    String query, {
    String? cursor,
  }) async => const OnlineMusicSearchResult(
    items: [
      OnlineTrack(
        provider: 'source-a',
        trackId: 'track-1',
        title: 'Test Song',
        artists: ['Test Artist'],
        album: 'Test Album',
        playable: true,
        capabilities: {'playback'},
      ),
    ],
    partial: true,
    warnings: [
      OnlineMusicWarning(
        provider: 'source-b',
        code: 'online_music_source_unavailable',
        message: 'Unavailable',
      ),
    ],
  );

  @override
  Future<OnlinePlaybackSource> preparePlayback(OnlineTrack track) =>
      throw UnimplementedError();

  @override
  Future<String?> loadLyrics(OnlineTrack track) async => null;

  @override
  Future<Uint8List?> loadArtwork(OnlineTrack track) async => null;
}

class _ErrorRepository implements OnlineMusicSearchRepository {
  const _ErrorRepository();

  @override
  Future<OnlineMusicSearchResult> search(String query, {String? cursor}) =>
      Future.error(StateError('Service unavailable'));

  @override
  Future<OnlinePlaybackSource> preparePlayback(OnlineTrack track) =>
      throw UnimplementedError();

  @override
  Future<String?> loadLyrics(OnlineTrack track) async => null;

  @override
  Future<Uint8List?> loadArtwork(OnlineTrack track) async => null;
}

class _ArtworkResultRepository implements OnlineMusicSearchRepository {
  var artworkCalls = 0;

  @override
  Future<OnlineMusicSearchResult> search(
    String query, {
    String? cursor,
  }) async => const OnlineMusicSearchResult(
    items: [
      OnlineTrack(
        provider: 'source-a',
        trackId: 'artwork-track',
        title: 'Artwork Song',
        artists: ['Test Artist'],
        album: 'Test Album',
        playable: true,
        capabilities: {'playback', 'artwork'},
      ),
    ],
    partial: false,
    warnings: [],
  );

  @override
  Future<Uint8List?> loadArtwork(OnlineTrack track) async {
    artworkCalls++;
    return null;
  }

  @override
  Future<String?> loadLyrics(OnlineTrack track) async => null;

  @override
  Future<OnlinePlaybackSource> preparePlayback(OnlineTrack track) =>
      throw UnimplementedError();
}

class _PagedResultRepository implements OnlineMusicSearchRepository {
  final cursors = <String?>[];

  @override
  Future<OnlineMusicSearchResult> search(String query, {String? cursor}) async {
    cursors.add(cursor);
    final firstPage = cursor == null;
    return OnlineMusicSearchResult(
      items: [
        OnlineTrack(
          provider: 'source-a',
          trackId: firstPage ? 'page-1' : 'page-2',
          title: firstPage ? 'Page 1 Song' : 'Page 2 Song',
          artists: const ['Artist'],
          album: 'Album',
          playable: true,
          capabilities: const {'playback'},
        ),
      ],
      partial: false,
      warnings: const [],
      nextCursor: firstPage ? 'next-page' : null,
    );
  }

  @override
  Future<Uint8List?> loadArtwork(OnlineTrack track) async => null;

  @override
  Future<String?> loadLyrics(OnlineTrack track) async => null;

  @override
  Future<OnlinePlaybackSource> preparePlayback(OnlineTrack track) =>
      throw UnimplementedError();
}

class _LongPagedResultRepository implements OnlineMusicSearchRepository {
  final cursors = <String?>[];

  @override
  Future<OnlineMusicSearchResult> search(String query, {String? cursor}) async {
    cursors.add(cursor);
    final firstPage = cursor == null;
    final start = firstPage ? 1 : 21;
    return OnlineMusicSearchResult(
      items: [
        for (var index = start; index < start + 20; index++)
          OnlineTrack(
            provider: 'source-a',
            trackId: 'track-$index',
            title: 'Song $index',
            artists: const ['Artist'],
            album: 'Album',
            playable: true,
            capabilities: const {'playback'},
          ),
      ],
      partial: false,
      warnings: const [],
      nextCursor: firstPage ? 'next-page' : null,
    );
  }

  @override
  Future<Uint8List?> loadArtwork(OnlineTrack track) async => null;

  @override
  Future<String?> loadLyrics(OnlineTrack track) async => null;

  @override
  Future<OnlinePlaybackSource> preparePlayback(OnlineTrack track) =>
      throw UnimplementedError();
}

class _MultiProviderRepository implements OnlineMusicSearchRepository {
  const _MultiProviderRepository();

  @override
  Future<OnlineMusicSearchResult> search(
    String query, {
    String? cursor,
  }) async => const OnlineMusicSearchResult(
    items: [
      OnlineTrack(
        provider: 'netease',
        trackId: 'n1',
        title: '网易云歌曲',
        artists: ['歌手A'],
        album: '专辑A',
        playable: true,
        capabilities: {'playback'},
      ),
      OnlineTrack(
        provider: 'bilibili',
        trackId: 'b1',
        title: 'B站歌曲',
        artists: ['歌手B'],
        album: '专辑B',
        playable: true,
        capabilities: {'playback'},
      ),
      OnlineTrack(
        provider: 'spotify',
        trackId: 's1',
        title: 'Spotify歌曲',
        artists: ['歌手C'],
        album: '专辑C',
        playable: true,
        capabilities: {'playback'},
      ),
      OnlineTrack(
        provider: 'qq',
        trackId: 'q1',
        title: 'QQ歌曲',
        artists: ['歌手D'],
        album: '专辑D',
        playable: true,
        capabilities: {'playback'},
      ),
    ],
    partial: false,
    warnings: [],
  );

  @override
  Future<Uint8List?> loadArtwork(OnlineTrack track) async => null;

  @override
  Future<String?> loadLyrics(OnlineTrack track) async => null;

  @override
  Future<OnlinePlaybackSource> preparePlayback(OnlineTrack track) =>
      throw UnimplementedError();
}

class _FakePlayback implements OnlineTrackPlayback {
  final played = <OnlineTrack>[];

  @override
  bool get supported => true;

  @override
  Future<void> play(OnlineTrack track) async => played.add(track);
}
