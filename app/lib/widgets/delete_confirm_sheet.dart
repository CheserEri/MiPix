import 'package:flutter/material.dart';

/// 删除本地媒体的确认弹窗。
///
/// 采用 MIUI 相册风格的底部白色悬浮卡片：居中标题 + 两个等宽胶囊按钮，
/// 避免触发 Android 系统 MediaStore 删除授权弹窗（样式无法自定义）。
Future<bool> showDeleteConfirmSheet(
  BuildContext context, {
  required String message,
  String cancelLabel = '拒绝',
  String confirmLabel = '允许',
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.24),
    elevation: 0,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: _DeleteConfirmCard(
          message: message,
          cancelLabel: cancelLabel,
          confirmLabel: confirmLabel,
          onCancel: () => Navigator.pop(sheetContext, false),
          onConfirm: () => Navigator.pop(sheetContext, true),
        ),
      ),
    ),
  );
  return result ?? false;
}

class _DeleteConfirmCard extends StatelessWidget {
  final String message;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const _DeleteConfirmCard({
    required this.message,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(18, 26, 18, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w600,
              color: Color(0xFF141414),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: _SheetPillButton(
                  label: cancelLabel,
                  textColor: const Color(0xFF1A1A1A),
                  onTap: onCancel,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _SheetPillButton(
                  label: confirmLabel,
                  textColor: const Color(0xFFE53935),
                  onTap: onConfirm,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SheetPillButton extends StatelessWidget {
  final String label;
  final Color textColor;
  final VoidCallback onTap;

  const _SheetPillButton({
    required this.label,
    required this.textColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFF2F2F2),
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 52,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
