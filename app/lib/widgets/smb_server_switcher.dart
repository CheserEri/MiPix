import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/models.dart';
import '../providers/app_provider.dart';
import '../providers/smb_provider.dart';
import '../design_preview/preview_theme.dart';

/// SMB 服务器切换器。
///
/// 室内/室外往往是同一份存储、只是 IP 不同，需要随时切换当前使用的服务器。
/// 切换只改变「用哪台服务器」，不影响已备份标记（同一份存储，备份状态通用），
/// 因此切换后不会出现「明明已备份却显示未备份」。
class SmbServerSwitcher extends ConsumerWidget {
  const SmbServerSwitcher({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers =
        ref.watch(smbServersProvider).valueOrNull ?? const <SmbConfig>[];
    if (servers.isEmpty) return const SizedBox.shrink();

    final activeId = ref.watch(defaultServerProvider);
    final active = servers.firstWhere(
      (s) => s.id == activeId,
      orElse: () => servers.first,
    );
    final canSwitch = servers.length > 1;

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: canSwitch
          ? () => _showPicker(context, ref, servers, active.id)
          : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: GalleryPreviewColors.fill,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: GalleryPreviewColors.divider),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.dns_outlined, size: 14, color: GalleryPreviewColors.accent),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 110),
              child: Text(
                active.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: GalleryPreviewColors.textPrimary),
              ),
            ),
            if (canSwitch) ...[
              const SizedBox(width: 4),
              Icon(Icons.swap_horiz, size: 14, color: GalleryPreviewColors.textSecondary),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showPicker(
    BuildContext context,
    WidgetRef ref,
    List<SmbConfig> servers,
    String activeId,
  ) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: GalleryPreviewColors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '切换 SMB 服务器',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: GalleryPreviewColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '室内/室外可能是同一份存储的不同 IP，切换不影响已备份标记',
              style: TextStyle(fontSize: 12, color: GalleryPreviewColors.textSecondary),
            ),
            const SizedBox(height: 8),
            ...servers.map((s) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.dns_outlined,
                    color: s.id == activeId
                        ? GalleryPreviewColors.accent
                        : GalleryPreviewColors.textSecondary,
                  ),
                  title: Text(
                    s.name,
                    style: TextStyle(
                      color: s.id == activeId
                          ? GalleryPreviewColors.accent
                          : GalleryPreviewColors.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    '${s.host}/${s.share}',
                    style:
                        TextStyle(fontSize: 11, color: GalleryPreviewColors.textSecondary),
                  ),
                  trailing: s.id == activeId
                      ? Icon(Icons.check, size: 20, color: GalleryPreviewColors.accent)
                      : null,
                  onTap: () => Navigator.pop(ctx, s.id),
                )),
          ],
        ),
      ),
    );
    if (chosen == null || chosen == activeId) return;
    await ref.read(defaultServerProvider.notifier).select(chosen);
    // 浏览中的服务器与当前路径一并切到新服务器：路径回到根目录，
    // 避免界面仍停留在上一台服务器的相册路径上。
    ref.read(selectedSmbServerProvider.notifier).state = chosen;
    ref.read(smbCurrentPathProvider.notifier).state = '';
    // 目标服务器的相册若已缓存，强制重取一次，保证切换后立刻刷新。
    ref.invalidate(allSmbAlbumsProvider(chosen));
  }
}
