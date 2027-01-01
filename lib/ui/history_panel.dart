import 'package:flutter/material.dart';

import 'package:batch_mover/state/batch_controller.dart';

class HistoryPanel extends StatelessWidget {
  const HistoryPanel({
    super.key,
    required this.controller,
    required this.onUndo,
  });

  final BatchController controller;
  final Future<void> Function() onUndo;

  @override
  Widget build(BuildContext context) {
    return Drawer(
      width: (MediaQuery.of(context).size.width * 0.92).clamp(0.0, 400.0),
      child: DefaultTabController(
        length: 2,
        child: Column(
          children: [
            DrawerHeader(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text('处理记录',
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 4),
                  Text('已处理 ${controller.history.length} 批 · 已跳过 ${controller.batchesSkipped} 批 · 已处理 ${controller.processedCount} 个 · 已跳过 ${controller.skipped.length} 个',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            const TabBar(
              tabs: [
                Tab(text: '已处理批次'),
                Tab(text: '已跳过文件'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildHistoryList(context),
                  _buildSkippedList(context),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryList(BuildContext context) {
    final records = controller.history.reversed.toList();
    if (records.isEmpty) {
      return const Center(child: Text('还没有处理记录'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: records.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final batch = records[index];
        final isLatest = index == 0;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('第 ${batch.batchNumber} 批',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: batch.action.color.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        batch.action.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: batch.action.color,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${batch.timestamp.hour.toString().padLeft(2, '0')}:${batch.timestamp.minute.toString().padLeft(2, '0')}',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${batch.action.label} ${batch.entries.length} 个${batch.skippedEntries.isNotEmpty ? ' · 跳过 ${batch.skippedEntries.length} 个' : ''}',
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                ),
                const SizedBox(height: 8),
                // 完整列出该批次每个文件名，不做数量截断
                ...batch.entries.map((e) {
                  final moved = batch.records
                      .where((r) => r.sourceId == e.id && r.wasRenamed)
                      .firstOrNull;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Row(
                      children: [
                        Icon(Icons.arrow_forward_rounded,
                            size: 13, color: Colors.grey.shade400),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            e.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey.shade600),
                          ),
                        ),
                        if (moved != null)
                          Tooltip(
                            message: '目标目录同名，已自动改名为 ${moved.finalName}',
                            child: Icon(Icons.edit_note_rounded,
                                size: 14, color: Colors.orange.shade600),
                          ),
                      ],
                    ),
                  );
                }),
                ...batch.skippedEntries.map((e) => Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        children: [
                          Icon(Icons.skip_next_rounded,
                              size: 13, color: Colors.grey.shade400),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              e.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12, color: Colors.grey.shade400),
                            ),
                          ),
                        ],
                      ),
                    )),
                if (isLatest && controller.canUndo) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: controller.busy ? null : onUndo,
                      icon: const Icon(Icons.undo_rounded, size: 16),
                      label: const Text('撤销这一批'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSkippedList(BuildContext context) {
    if (controller.skipped.isEmpty) {
      return const Center(child: Text('没有被跳过的文件'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: controller.skipped.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final entry = controller.skipped[index];
        return ListTile(
          dense: true,
          title: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(entry.formattedSize),
          trailing: TextButton(
            onPressed: () => controller.restoreSkipped(entry),
            child: const Text('放回队列'),
          ),
        );
      },
    );
  }
}
