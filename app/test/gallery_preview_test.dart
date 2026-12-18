import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mipix_app/design_preview/gallery_preview_screen.dart';
import 'package:mipix_app/design_preview/preview_albums_tab.dart';
import 'package:mipix_app/design_preview/preview_transfers_tab.dart';

void main() {
  testWidgets('设计预览：照片 / 相册 / 传输、更多菜单、多选备份与查看页', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: GalleryPreviewScreen()),
    );
    await tester.pumpAndSettle();

    // 照片页：标题、日期分组、视频角标、上传中角标；无排序/搜索入口。
    expect(find.text('照片'), findsWidgets);
    expect(find.text('今天'), findsOneWidget);
    expect(find.text('0:09'), findsOneWidget);
    expect(find.text('上传中'), findsWidgets);
    expect(find.byIcon(Icons.tune_rounded), findsNothing);
    expect(find.byIcon(Icons.search_rounded), findsNothing);

    // 更多菜单：对齐真实主界面菜单项。
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('刷新照片'), findsOneWidget);
    expect(find.text('刷新相册'), findsOneWidget);
    expect(find.text('刷新 SMB'), findsOneWidget);
    expect(find.text('释放空间'), findsNothing);
    await tester.tap(find.text('刷新照片'));
    await tester.pumpAndSettle();
    expect(find.text('刷新照片'), findsNothing);

    // 多选：长按进入，底部「备份 N / 清除选择」，备份弹层选择 SMB 服务器。
    await tester.longPress(find.text('0:09'));
    await tester.pumpAndSettle();
    expect(find.text('已选择1项'), findsOneWidget);
    expect(find.text('全选'), findsOneWidget);
    expect(find.text('备份 1'), findsOneWidget);
    expect(find.text('清除选择'), findsOneWidget);
    expect(find.text('添加到'), findsNothing);

    await tester.tap(find.text('备份 1'));
    await tester.pumpAndSettle();
    expect(find.text('备份到 SMB'), findsOneWidget);
    expect(find.text('将按手机相册名称在 SMB 上创建同名文件夹'), findsOneWidget);
    expect(find.text('开始备份'), findsOneWidget);
    await tester.tap(find.text('开始备份'));
    await tester.pumpAndSettle();
    expect(find.text('备份 1'), findsNothing);
    // 等待提示条消失，避免遮挡后续点击。
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // 查看页：发送 / 删除 / 更多；无编辑、收藏。
    await tester.tap(find.text('0:09'));
    await tester.pumpAndSettle();
    expect(find.text('2026年12月16日'), findsOneWidget);
    expect(find.text('发送'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    expect(find.text('更多'), findsOneWidget);
    expect(find.text('编辑'), findsNothing);
    expect(find.text('收藏'), findsNothing);

    // 查看页更多菜单：备份到 SMB / 详情。
    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    expect(find.text('备份到 SMB'), findsOneWidget);
    expect(find.text('详情'), findsOneWidget);
    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();
    expect(find.text('拍摄时间'), findsOneWidget);
    expect(find.text('内部存储/DCIM/Camera'), findsOneWidget);
    await tester.tapAt(const Offset(20, 100));
    await tester.pumpAndSettle();
    expect(find.text('拍摄时间'), findsNothing);

    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();

    // 相册页：系统相册 / 我的相册 / SMB 相册（服务器切换 + 刷新），无人物/创作/最近删除/自定义。
    await tester.tap(find.text('相册'));
    await tester.pumpAndSettle();
    expect(find.text('系统相册'), findsOneWidget);
    expect(find.text('全部照片'), findsOneWidget);
    expect(find.text('相机'), findsOneWidget);
    expect(find.text('人物'), findsNothing);
    expect(find.text('创作'), findsNothing);

    final albumsScrollable = find.descendant(
      of: find.byType(PreviewAlbumsTab),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(find.text('SMB 相册'), 300,
        scrollable: albumsScrollable);
    expect(find.text('SMB 相册'), findsOneWidget);
    expect(find.text('刷新'), findsOneWidget);
    expect(find.text('家庭 NAS'), findsOneWidget);
    await tester.tap(find.text('家庭 NAS'));
    await tester.pumpAndSettle();
    expect(find.text('办公室 NAS'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('家庭相册'), 300,
        scrollable: albumsScrollable);
    expect(find.text('家庭相册'), findsOneWidget);

    // 传输页：未同步（全部备份）+ 传输队列（状态胶囊与错误原因）。
    await tester.tap(find.text('传输 12'));
    await tester.pumpAndSettle();
    expect(find.text('未同步'), findsOneWidget);
    expect(find.text('全部备份'), findsOneWidget);
    expect(find.text('传输队列'), findsOneWidget);
    expect(find.text('清除已完成'), findsOneWidget);
    expect(find.text('传输中'), findsOneWidget);

    final transfersScrollable = find.descendant(
      of: find.byType(PreviewTransfersTab),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(find.text('已跳过'), 300,
        scrollable: transfersScrollable);
    expect(find.text('已跳过'), findsOneWidget);
    expect(find.text('失败'), findsOneWidget);
    expect(find.text('连接中断，上传失败'), findsOneWidget);
    expect(find.text('远端已存在同名文件，已跳过'), findsOneWidget);
  });

  testWidgets('设计预览：左右滑动切换照片 / 相册 / 传输', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: GalleryPreviewScreen()),
    );
    await tester.pumpAndSettle();

    final pageView = tester.widget<PageView>(find.byType(PageView));
    expect(pageView.controller!.page, closeTo(0, 0.01));

    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
    await tester.pumpAndSettle();
    expect(pageView.controller!.page, closeTo(1, 0.01));

    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
    await tester.pumpAndSettle();
    expect(pageView.controller!.page, closeTo(2, 0.01));

    await tester.fling(find.byType(PageView), const Offset(300, 0), 1200);
    await tester.pumpAndSettle();
    expect(pageView.controller!.page, closeTo(1, 0.01));
  });
}
