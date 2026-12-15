import 'package:flutter_test/flutter_test.dart';
import 'package:mipix_app/services/download_service.dart';
import 'package:mipix_app/services/photo_service.dart';

/// 下载按来源相册归类的纯逻辑单测：
/// 相册名推导、非法名回退、目标目录选择与批量结果汇总。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('albumNameFromRemotePath', () {
    test('取父目录最后一段作为来源相册名', () {
      expect(DownloadService.albumNameFromRemotePath('动漫/cat.jpg'), '动漫');
      expect(
        DownloadService.albumNameFromRemotePath('Pictures/Gallery/owner/生活/a.jpg'),
        '生活',
      );
    });

    test('根目录文件没有来源相册', () {
      expect(DownloadService.albumNameFromRemotePath('a.jpg'), '');
      expect(DownloadService.albumNameFromRemotePath(''), '');
    });

    test('兼容反斜杠与多余斜杠', () {
      expect(DownloadService.albumNameFromRemotePath(r'动漫\cat.jpg'), '动漫');
      expect(DownloadService.albumNameFromRemotePath('/动漫//cat.jpg'), '动漫');
    });
  });

  group('normalizeAlbumName', () {
    test('合法名称（含中文与空格）原样返回', () {
      expect(DownloadService.normalizeAlbumName('动漫'), '动漫');
      expect(DownloadService.normalizeAlbumName(' 旅行 2024 '), '旅行 2024');
    });

    test('空名称回退', () {
      expect(DownloadService.normalizeAlbumName(null), isNull);
      expect(DownloadService.normalizeAlbumName(''), isNull);
      expect(DownloadService.normalizeAlbumName('   '), isNull);
      expect(DownloadService.normalizeAlbumName('.'), isNull);
      expect(DownloadService.normalizeAlbumName('..'), isNull);
    });

    test('含系统不允许字符时回退', () {
      for (final bad in ['a/b', r'a\b', 'a:b', 'a*b', 'a?b', 'a"b', 'a<b', 'a>b', 'a|b']) {
        expect(DownloadService.normalizeAlbumName(bad), isNull, reason: bad);
      }
      expect(DownloadService.normalizeAlbumName('a\nb'), isNull);
      expect(DownloadService.normalizeAlbumName('a\tb'), isNull);
    });

    test('首尾为点、超长时回退；首尾空格会被裁掉', () {
      expect(DownloadService.normalizeAlbumName('abc.'), isNull);
      expect(DownloadService.normalizeAlbumName('abc '), 'abc');
      expect(DownloadService.normalizeAlbumName('a' * 101), isNull);
      expect(DownloadService.normalizeAlbumName('a' * 100), isNotNull);
    });
  });

  group('resolveTarget', () {
    test('相册名本地化规则与相册列表一致（SMB 存显示名）', () {
      expect(PhotoService.displayNameOf('Camera'), '相机');
      expect(PhotoService.displayNameOf('Screenshots'), '截屏录屏');
      expect(PhotoService.displayNameOf('动漫'), '动漫');
    });
    test('图片写入 Pictures/<相册名>', () async {
      final target = await DownloadService.resolveTarget('动漫', isVideo: false);
      expect(target.relativePath, 'Pictures/动漫');
      expect(target.albumName, '动漫');
      expect(target.usedFallback, isFalse);
    });

    test('视频写入 Movies/<相册名>', () async {
      final target = await DownloadService.resolveTarget('动漫', isVideo: true);
      expect(target.relativePath, 'Movies/动漫');
      expect(target.albumName, '动漫');
      expect(target.usedFallback, isFalse);
    });

    test('来源相册名为空或非法时回退到 MiPix 默认目录', () async {
      final empty = await DownloadService.resolveTarget('', isVideo: false);
      expect(empty.relativePath, 'Pictures/MiPix');
      expect(empty.usedFallback, isTrue);

      final invalid = await DownloadService.resolveTarget('a/b', isVideo: true);
      expect(invalid.relativePath, 'Movies/MiPix');
      expect(invalid.usedFallback, isTrue);
    });
  });

  group('DownloadBatchResult', () {
    test('汇总成功数、失败数与实际目录', () {
      const result = DownloadBatchResult([
        DownloadOutcome(
          success: true,
          albumName: '动漫',
          relativePath: 'Pictures/动漫',
        ),
        DownloadOutcome(
          success: true,
          albumName: '动漫',
          relativePath: 'Pictures/动漫',
        ),
        DownloadOutcome(
          success: true,
          albumName: '动漫',
          relativePath: 'Movies/动漫',
        ),
        DownloadOutcome(
          success: false,
          albumName: '动漫',
          relativePath: 'Pictures/动漫',
          error: 'boom',
        ),
      ]);

      expect(result.successCount, 3);
      expect(result.failedCount, 1);
      expect(result.succeededAlbums, ['Pictures/动漫', 'Movies/动漫']);
      expect(result.hasFallback, isFalse);
      expect(result.hasLegacyPathIgnored, isFalse);
    });

    test('识别回退与系统忽略目录的情况', () {
      const result = DownloadBatchResult([
        DownloadOutcome(
          success: true,
          albumName: 'MiPix',
          relativePath: 'Pictures/MiPix',
          usedFallback: true,
        ),
        DownloadOutcome(
          success: true,
          albumName: '动漫',
          relativePath: 'Movies/动漫',
          legacyPathIgnored: true,
        ),
      ]);

      expect(result.hasFallback, isTrue);
      expect(result.hasLegacyPathIgnored, isTrue);
    });
  });
}
