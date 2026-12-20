import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mipix_app/models/models.dart';
import 'package:mipix_app/providers/album_provider.dart';
import 'package:mipix_app/providers/transfer_provider.dart';
import 'package:mipix_app/screens/photo_grid_screen.dart';

class _FakeAlbumItems extends LocalAlbumItemsNotifier {
  _FakeAlbumItems(super.albumId);

  @override
  Future<void> load() async {}

  void emit(List<MediaItem> items) {
    state = AsyncValue.data(items);
  }

  void emitError(Object error) {
    state = AsyncValue.error(error, StackTrace.current);
  }
}

class _FakeLibrary extends LocalLibraryNotifier {
  _FakeLibrary(super.ref);

  @override
  Future<void> load() async {}
}

MediaItem _photo(String path) => MediaItem(
      id: 'photo-1',
      name: 'IMG_0001.jpg',
      path: path,
      source: MediaSource.local(),
      mimeType: 'image/jpeg',
      size: 1,
      width: 1,
      height: 1,
      modifiedAt: DateTime(2026, 1, 1),
    );

Widget _app({
  required String albumId,
  required _FakeAlbumItems fake,
}) {
  return ProviderScope(
    overrides: [
      albumItemsProvider(albumId).overrideWith((ref) => fake),
      localLibraryProvider.overrideWith((ref) => _FakeLibrary(ref)),
      uploadingPathsProvider.overrideWithValue(const <String>{}),
    ],
    child: MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => PhotoGridScreen(
                    albumId: albumId,
                    albumName: '微信',
                    isLocal: true,
                  ),
                ),
              ),
              child: const Text('open-album'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final gifBytes = Uint8List.fromList(<int>[
    ...'GIF89a'.codeUnits,
    0x01, 0x00, 0x01, 0x00,
    0x80, 0x00, 0x00,
    0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF,
    0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
    0x02, 0x02, 0x44, 0x01, 0x00,
    0x3B,
  ]);

  late File gifFile;

  setUp(() async {
    gifFile = File('${Directory.systemTemp.path}/mipix_album_empty.gif');
    await gifFile.writeAsBytes(gifBytes, flush: true);
  });

  tearDown(() async {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    if (gifFile.existsSync()) await gifFile.delete();
  });

  testWidgets('本地相册照片被删空后自动返回上一级', (tester) async {
    const albumId = 'album-wechat';
    final fake = _FakeAlbumItems(albumId)..emit([_photo(gifFile.path)]);

    await tester.pumpWidget(_app(albumId: albumId, fake: fake));
    await tester.tap(find.text('open-album'));
    await tester.pumpAndSettle();
    expect(find.text('微信'), findsOneWidget);

    // 最后一张照片被删除或移出相册。
    fake.emit([]);
    await tester.pumpAndSettle();

    expect(find.text('open-album'), findsOneWidget);
    expect(find.text('微信'), findsNothing);
  });

  testWidgets('本地相册加载失败时只展示友好提示，不暴露异常信息', (tester) async {
    const albumId = 'album-error';
    final fake = _FakeAlbumItems(albumId)
      ..emitError(StateError('Unable to fetch properties for path -643270046.'));

    await tester.pumpWidget(_app(albumId: albumId, fake: fake));
    await tester.tap(find.text('open-album'));
    await tester.pumpAndSettle();

    expect(find.text('加载失败，请稍后重试'), findsOneWidget);
    expect(find.textContaining('Unable to fetch properties'), findsNothing);
    expect(find.textContaining('-643270046'), findsNothing);
  });
}
