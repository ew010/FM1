import 'package:flutter/material.dart';

import 'package:batch_mover/state/batch_controller.dart';

/// 从左上角「更多」打开的处理命令列表。
Future<void> showCommandsDialog(
  BuildContext context,
  BatchController controller,
) {
  return showDialog<void>(
    context: context,
    builder: (_) => CommandsDialog(controller: controller),
  );
}

class CommandsDialog extends StatelessWidget {
  const CommandsDialog({super.key, required this.controller});

  final BatchController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final commands = c.commandStore.commands;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 480,
          maxHeight: MediaQuery.of(context).size.height - 120,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: Row(
                children: [
                  Icon(Icons.bookmarks_rounded,
                      size: 19, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 8),
                  Text('处理命令',
                      style: Theme.of(context).textTheme.titleLarge),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: c.busy || c.sourceDir == null
                        ? null
                        : c.saveCurrentCommand,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 32),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('保存当前'),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: commands.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
                      child: Text(
                        '处理一批后会自动保存命令，点击即可一键填充全部设置',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 13, color: Colors.grey.shade500),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                      shrinkWrap: true,
                      itemCount: commands.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final cmd = commands[index];
                        final active = c.activeCommandId == cmd.id;
                        return Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: active
                                  ? const Color(0xFF4F46E5).withOpacity(0.35)
                                  : Colors.grey.shade200,
                            ),
                          ),
                          child: ListTile(
                            tileColor: active
                                ? const Color(0xFF4F46E5).withOpacity(0.06)
                                : Colors.grey.shade50,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 2),
                            title: Text(
                              cmd.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: active
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              '${cmd.sortField.label}·${cmd.sortOrder.label} · '
                              '${cmd.batchSize}/批 · 已处理 ${cmd.batchCount} 批',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 11, color: Colors.grey.shade500),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: '重置该命令的处理批次',
                                  icon: const Icon(Icons.restart_alt_rounded,
                                      size: 18),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: c.busy
                                      ? null
                                      : () => c.resetCommandBatch(cmd.id),
                                ),
                                IconButton(
                                  tooltip: '删除该命令',
                                  icon: const Icon(Icons.delete_outline_rounded,
                                      size: 18),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: c.busy
                                      ? null
                                      : () => c.removeCommand(cmd.id),
                                ),
                              ],
                            ),
                            onTap: c.busy
                                ? null
                                : () {
                                    c.applyCommand(cmd);
                                    Navigator.of(context).pop();
                                  },
                          ),
                        );
                      },
                    ),
            ),
            if (c.activeCommandId != null) ...[
              const Divider(height: 1),
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 12, 10),
                  child: TextButton.icon(
                    onPressed: c.busy ? null : c.resetBatchCount,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 32),
                    ),
                    icon: const Icon(Icons.restart_alt_rounded, size: 16),
                    label: const Text('重置当前批次'),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
