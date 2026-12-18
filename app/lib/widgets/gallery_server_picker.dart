import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design_preview/preview_theme.dart';
import '../models/models.dart';
import '../providers/app_provider.dart';
import '../providers/smb_provider.dart';
import '../providers/transfer_provider.dart';

/// 新版 UI 的 SMB 服务器切换底部弹层。
///
/// 选择后同步默认服务器、当前 SMB 服务器与路径，并刷新该服务器的相册列表。
Future<void> showGalleryServerPicker(
  BuildContext context,
  WidgetRef ref, {
  String? activeId,
}) async {
  final servers = ref.read(smbServersProvider).valueOrNull ?? const <SmbConfig>[];
  if (servers.isEmpty) return;
  final current = activeId ??
      ref.read(effectiveServerIdProvider) ??
      servers.first.id;
  final chosen = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _ServerPickerSheet(
      servers: servers,
      activeId: current,
    ),
  );
  if (chosen == null || !context.mounted) return;
  ref.read(defaultServerProvider.notifier).select(chosen);
  ref.read(selectedSmbServerProvider.notifier).state = chosen;
  ref.read(smbCurrentPathProvider.notifier).state = '';
  ref.invalidate(allSmbAlbumsProvider(chosen));
}

class _ServerPickerSheet extends StatelessWidget {
  const _ServerPickerSheet({required this.servers, required this.activeId});

  final List<SmbConfig> servers;
  final String activeId;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        decoration: BoxDecoration(
          color: GalleryPreviewColors.surface,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(22, 20, 22, 10),
              child: Text(
                '选择 SMB 服务器',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: GalleryPreviewColors.textPrimary,
                ),
              ),
            ),
            for (final server in servers)
              InkWell(
                onTap: () => Navigator.of(context).pop(server.id),
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              server.name,
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                                color: GalleryPreviewColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${server.host}:${server.port}/${server.share}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GalleryPreviewText.secondary,
                            ),
                          ],
                        ),
                      ),
                      if (server.id == activeId)
                        const Icon(Icons.check_rounded,
                            size: 21, color: GalleryPreviewColors.accent),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }
}
