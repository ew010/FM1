import 'package:flutter/material.dart';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/state/batch_controller.dart';

class BatchView extends StatelessWidget {
  const BatchView({
    super.key,
    required this.controller,
    required this.onProcess,
    required this.onSkip,
    required this.onUndo,
    this.isWide = true,
  });

  final BatchController controller;
  final Future<void> Function() onProcess;
  final VoidCallback onSkip;
  final Future<void> Function() onUndo;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final batch = controller.currentBatch;
    final selected = controller.selectedBatch;
    final batchNumber = controller.batchesDone + 1;
    final totalBatches = controller.remainingBatches + controller.batchesDone;
    final theme = Theme.of(context);

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF4F46E5).withOpacity(0.10),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    batch.isEmpty ? '已完成' : '第 $batchNumber 批',
                    style: const TextStyle(
                      color: Color(0xFF4F46E5),
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    batch.isEmpty
                        ? '没有更多待处理文件'
                        : '共 $totalBatches 批 · 本批 ${batch.length} 个 · 已选 ${selected.length} 个',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Colors.grey.shade600,
                    ),
                  ),
                ),
                if (batch.isNotEmpty) ...[
                  TextButton(
                    onPressed: controller.selectAll,
                    child: const Text('全选'),
                  ),
                  TextButton(
                    onPressed: controller.deselectAll,
                    child: const Text('全不选'),
                  ),
                ],
              ],
            ),
          ),
          if (batch.isEmpty)
            isWide
                ? Expanded(child: _buildEmptyState(context))
                : SizedBox(height: 260, child: _buildEmptyState(context))
          else
            isWide
                ? Expanded(child: _buildFileList(context, batch))
                : _buildFileList(context, batch),
          if (batch.isNotEmpty) ...[
            _buildNextPreview(context),
            _buildActionBar(context, selected.length),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final hasSource = controller.sourceDir != null;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              controller.busy
                  ? Icons.hourglass_top_rounded
                  : controller.processedCount > 0 || controller.skipped.isNotEmpty
                      ? Icons.task_alt_rounded
                      : Icons.folder_open_rounded,
              size: 64,
              color: Colors.indigo.withOpacity(0.35),
            ),
            const SizedBox(height: 16),
            Text(
              controller.busy
                  ? '正在读取文件…'
                  : !hasSource
                      ? '请先选择源目录'
                      : controller.processedCount > 0 || controller.skipped.isNotEmpty
                          ? '全部文件已处理完毕'
                          : '该目录中没有文件',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              controller.busy
                  ? '请稍候'
                  : !hasSource
                      ? '在左侧选择要分批处理的文件夹，再选择目标目录'
                      : '已处理 ${controller.processedCount} 个，跳过 ${controller.skipped.length} 个',
              style: TextStyle(color: Colors.grey.shade500),
            ),
            if (hasSource && !controller.busy) ...[
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: controller.loadSource,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('重新扫描源目录'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFileList(BuildContext context, List<FileEntry> batch) {
    final highlightTime = controller.sortField == SortField.created;
    final highlightSize = controller.sortField == SortField.size;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      shrinkWrap: !isWide,
      physics: isWide ? null : const NeverScrollableScrollPhysics(),
      itemCount: batch.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final entry = batch[index];
        final checked = !controller.excludedIds.contains(entry.id);
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: checked
                  ? Colors.indigo.withOpacity(0.10)
                  : Colors.grey.shade200,
            ),
          ),
          child: ListTile(
            tileColor: checked ? Colors.white : Colors.grey.shade50,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10)),
            dense: true,
            visualDensity: VisualDensity.compact,
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    (controller.totalDiscovered - controller.pending.length + index + 1)
                        .toString()
                        .padLeft(2, '0'),
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade400,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Checkbox(
                  value: checked,
                  onChanged: (_) => controller.toggleExclude(entry.id),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ],
            ),
            title: Text(
              entry.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 14,
                color: checked ? Colors.grey.shade900 : Colors.grey.shade500,
              ),
            ),
            subtitle: entry.relativePath.isNotEmpty
                ? Text(
                    entry.relativePath,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade400),
                  )
                : null,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MetaLabel(
                  text: entry.formattedTime,
                  highlight: highlightTime,
                  icon: Icons.schedule_rounded,
                ),
                const SizedBox(width: 12),
                _MetaLabel(
                  text: entry.formattedSize,
                  highlight: highlightSize,
                  icon: Icons.data_usage_rounded,
                ),
              ],
            ),
            onTap: () => controller.toggleExclude(entry.id),
          ),
        );
      },
    );
  }

  Widget _buildNextPreview(BuildContext context) {
    final next = controller.nextBatchPreview;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        border: Border(top: BorderSide(color: Colors.grey.shade200)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.preview_rounded, size: 15, color: Colors.grey.shade500),
              const SizedBox(width: 6),
              Text(
                next.isEmpty
                    ? '这是最后一批'
                    : '下一批预览（${next.length} 个）',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey.shade600,
                ),
              ),
            ],
          ),
          if (next.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '移动后将全部完成',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 120),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4, left: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final entry in next)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            '• ${entry.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey.shade600),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildActionBar(BuildContext context, int selectedCount) {
    final act = controller.action;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
        border: Border(top: BorderSide(color: Colors.grey.shade200)),
      ),
      child: Row(
        children: [
          Tooltip(
            message: '${act.label}选中的文件并自动进入下一批（桌面端可按 Enter）',
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                backgroundColor: act.color,
                foregroundColor: Colors.white,
              ),
              onPressed: controller.canProcess ? onProcess : null,
              icon: Icon(act.icon),
              label: Text('${act.label}本批（$selectedCount 个）→'),
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton(
            onPressed: controller.busy ? null : onSkip,
            child: const Text('跳过本批'),
          ),
          const Spacer(),
          if (controller.canUndo)
            TextButton.icon(
              onPressed: controller.busy ? null : onUndo,
              icon: const Icon(Icons.undo_rounded, size: 17),
              label: const Text('撤销上一批'),
            ),
        ],
      ),
    );
  }
}

class _MetaLabel extends StatelessWidget {
  const _MetaLabel({
    required this.text,
    required this.highlight,
    required this.icon,
  });

  final String text;
  final bool highlight;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final color = highlight ? const Color(0xFF4F46E5) : Colors.grey.shade500;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 3),
        Text(
          text,
          style: TextStyle(
            fontSize: 12,
            color: color,
            fontWeight: highlight ? FontWeight.w700 : FontWeight.normal,
          ),
        ),
      ],
    );
  }
}
