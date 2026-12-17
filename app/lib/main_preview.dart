import 'package:flutter/material.dart';

import 'design_preview/gallery_preview_screen.dart';
import 'preview_font_stub.dart' if (dart.library.js_interop) 'preview_font_web.dart'
    as preview_font;

/// 新版 UI 独立预览入口：只加载设计预览页面，不依赖相册 / SMB 等插件。
///
/// Web 预览：`flutter run -d chrome -t lib/main_preview.dart`
/// 或先构建 `flutter build web -t lib/main_preview.dart --no-web-resources-cdn`
/// 再用任意静态服务器打开 `build/web`。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await preview_font.loadPreviewFont();
  runApp(
    MaterialApp(
      title: 'MiPix 新版 UI 预览',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        fontFamily: 'PreviewCJK',
        fontFamilyFallback: const ['PreviewCJK'],
        scaffoldBackgroundColor: const Color(0xFFF4F4F5),
      ),
      home: const GalleryPreviewScreen(),
    ),
  );
}
