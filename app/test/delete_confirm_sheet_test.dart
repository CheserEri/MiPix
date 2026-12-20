import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mipix_app/widgets/delete_confirm_sheet.dart';

void main() {
  testWidgets('删除确认弹窗沿用图2文案并返回按钮选择', (tester) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await showDeleteConfirmSheet(
                    context,
                    message: '要允许米影相册删除这张照片吗？',
                  );
                },
                child: const Text('open-sheet'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open-sheet'));
    await tester.pumpAndSettle();
    expect(find.text('要允许米影相册删除这张照片吗？'), findsOneWidget);
    expect(find.text('拒绝'), findsOneWidget);
    expect(find.text('允许'), findsOneWidget);

    await tester.tap(find.text('拒绝'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(find.text('要允许米影相册删除这张照片吗？'), findsNothing);

    result = null;
    await tester.tap(find.text('open-sheet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('允许'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
