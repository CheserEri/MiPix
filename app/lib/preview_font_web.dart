import 'dart:js_interop';

import 'package:flutter/services.dart';

@JS('fetch')
external JSPromise<JSObject> _fetch(JSString url);

extension type _Response(JSObject _) implements JSObject {
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

Future<ByteData> _fetchBytes(String url) async {
  final response = await _fetch(url.toJS).toDart;
  final buffer = await _Response(response).arrayBuffer().toDart;
  return ByteData.sublistView(buffer.toDart.asUint8List());
}

/// 从站点同目录 `fonts/` 拉取 Noto Sans SC，注册为预览页默认字体。
Future<void> loadPreviewFont() async {
  final base = Uri.base.resolve('fonts/');
  final loader = FontLoader('PreviewCJK');
  loader.addFont(_fetchBytes(base.resolve('NotoSansSC-Regular.otf').toString()));
  loader.addFont(_fetchBytes(base.resolve('NotoSansSC-Bold.otf').toString()));
  await loader.load();
}
