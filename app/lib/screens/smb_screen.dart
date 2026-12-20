import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../design_preview/preview_theme.dart';
import '../models/models.dart';
import '../providers/smb_provider.dart';
import '../widgets/animations.dart';
import '../widgets/smb_server_dialog.dart';
import 'photo_grid_screen.dart';

const SystemUiOverlayStyle _smbOverlayStyle = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarDividerColor: Colors.transparent,
  systemNavigationBarContrastEnforced: false,
  systemStatusBarContrastEnforced: false,
);

class SmbScreen extends ConsumerWidget {
  const SmbScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final serversAsync = ref.watch(smbServersProvider);
    final topSafe = MediaQuery.of(context).padding.top;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _smbOverlayStyle,
      child: Scaffold(
        backgroundColor: GalleryPreviewColors.background,
        body: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(4, topSafe + 4, 8, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded,
                        size: 21, color: GalleryPreviewColors.textPrimary),
                  ),
                  const SizedBox(width: 2),
                  const Expanded(
                    child: Text(
                      'SMB 服务器',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: GalleryPreviewColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => _showAddDialog(context, ref),
                    tooltip: '添加服务器',
                    icon: const Icon(Icons.add_rounded,
                        size: 27, color: GalleryPreviewColors.accent),
                  ),
                ],
              ),
            ),
            Expanded(
              child: serversAsync.when(
                loading: () => const Center(
                  child: CircularProgressIndicator(
                    color: GalleryPreviewColors.accent,
                  ),
                ),
                error: (err, _) => _EmptyState(
                  icon: Icons.error_outline_rounded,
                  title: '加载失败',
                  subtitle: '请稍后重试，或检查服务器配置',
                ),
                data: (servers) {
                  if (servers.isEmpty) {
                    return _EmptyState(
                      icon: Icons.cloud_off_rounded,
                      title: '暂无 SMB 服务器',
                      subtitle: '点击右上角 + 添加服务器',
                      action: GestureDetector(
                        onTap: () => _showAddDialog(context, ref),
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 22),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: GalleryPreviewColors.accent,
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: const Text(
                            '添加服务器',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                    itemCount: servers.length,
                    itemBuilder: (context, index) {
                      final server = servers[index];
                      return FadeSlideIn(
                        index: index,
                        child: _serverCard(context, ref, server),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _serverCard(BuildContext context, WidgetRef ref, SmbConfig server) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: GalleryPreviewColors.surface,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            ref.read(selectedSmbServerProvider.notifier).state = server.id;
            ref.read(smbCurrentPathProvider.notifier).state = '';
            Navigator.push(
              context,
              PageSlideTransition(
                child: PhotoGridScreen(
                  albumId: server.id,
                  albumName: server.name,
                  isLocal: false,
                ),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: GalleryPreviewColors.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.computer_rounded,
                      color: GalleryPreviewColors.accent, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        server.name,
                        style: const TextStyle(
                          color: GalleryPreviewColors.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${server.host}:${server.port}/${server.share}',
                        style: GalleryPreviewText.secondary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_horiz_rounded,
                      color: GalleryPreviewColors.textSecondary, size: 22),
                  color: GalleryPreviewColors.surface,
                  surfaceTintColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                        value: 'test',
                        child: Text('测试连接',
                            style: TextStyle(
                                color: GalleryPreviewColors.textPrimary))),
                    PopupMenuItem(
                        value: 'browse',
                        child: Text('浏览目录',
                            style: TextStyle(
                                color: GalleryPreviewColors.textPrimary))),
                    PopupMenuItem(
                        value: 'edit',
                        child: Text('编辑',
                            style: TextStyle(
                                color: GalleryPreviewColors.textPrimary))),
                    PopupMenuItem(
                        value: 'delete',
                        child: Text('删除',
                            style: TextStyle(
                                color: GalleryPreviewColors.statusDanger))),
                  ],
                  onSelected: (value) {
                    if (value == 'test') _testConnection(context, ref, server);
                    if (value == 'browse') {
                      ref.read(selectedSmbServerProvider.notifier).state =
                          server.id;
                      ref.read(smbCurrentPathProvider.notifier).state = '';
                      Navigator.push(
                        context,
                        PageSlideTransition(
                          child: PhotoGridScreen(
                            albumId: server.id,
                            albumName: server.name,
                            isLocal: false,
                          ),
                        ),
                      );
                    }
                    if (value == 'edit') _showEditDialog(context, ref, server);
                    if (value == 'delete') _confirmDelete(context, ref, server);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showAddDialog(BuildContext context, WidgetRef ref) {
    showSmbServerDialog(
      context,
      onSubmit: (config) async {
        try {
          await ref.read(smbServersProvider.notifier).addServer(config);
          if (context.mounted) {
            _showMessage(context, 'SMB 服务器已添加');
          }
        } catch (_) {
          if (context.mounted) {
            _showMessage(context, '添加失败，请检查后端连接或服务器配置', isError: true);
          }
          rethrow;
        }
      },
    );
  }

  void _showEditDialog(BuildContext context, WidgetRef ref, SmbConfig server) {
    showSmbServerDialog(
      context,
      initial: server,
      onSubmit: (config) async {
        try {
          await ref
              .read(smbServersProvider.notifier)
              .updateServer(server.id, config);
          if (context.mounted) {
            _showMessage(context, 'SMB 服务器已更新');
          }
        } catch (_) {
          if (context.mounted) {
            _showMessage(context, '保存失败，请检查后端连接或服务器配置', isError: true);
          }
          rethrow;
        }
      },
    );
  }

  Future<void> _testConnection(
      BuildContext context, WidgetRef ref, SmbConfig server) async {
    final ok =
        await ref.read(smbServersProvider.notifier).testConnection(server.id);
    if (context.mounted) {
      _showMessage(
        context,
        ok ? '连接成功' : '连接失败',
        isError: !ok,
      );
    }
  }

  void _showMessage(BuildContext context, String message,
      {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError
            ? GalleryPreviewColors.statusDanger
            : GalleryPreviewColors.statusSuccess,
      ),
    );
  }

  void _confirmDelete(BuildContext context, WidgetRef ref, SmbConfig server) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: GalleryPreviewColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text(
          '删除服务器',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: GalleryPreviewColors.textPrimary,
          ),
        ),
        content: Text(
          '确定删除 "${server.name}" 吗？',
          style: GalleryPreviewText.secondary.copyWith(height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              '取消',
              style: TextStyle(color: GalleryPreviewColors.textSecondary),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: GalleryPreviewColors.statusDanger,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              try {
                await ref
                    .read(smbServersProvider.notifier)
                    .deleteServer(server.id);
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  _showMessage(context, 'SMB 服务器已删除');
                }
              } catch (_) {
                if (ctx.mounted) {
                  _showMessage(context, '删除失败，请稍后重试', isError: true);
                }
              }
            },
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: GalleryPreviewColors.textTertiary),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: GalleryPreviewColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: GalleryPreviewText.secondary.copyWith(height: 1.5),
            ),
            if (action != null) ...[
              const SizedBox(height: 20),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
