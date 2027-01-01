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
    final totalBatches = controller.remainingBatches +
        controller.history.length +
        controller.batchesSkipped;
    final theme = Theme.of(context);

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: isWide
                ? Row(
                    children: [
                      _buildBatchBadge(batch.isEmpty, batchNumber),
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
                        if (_resetBatchButton() != null) ...[
                          const SizedBox(width: 4),
                          _resetBatchButton()!,
                        ],
                      ],
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _buildBatchBadge(batch.isEmpty, batchNumber),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              batch.isEmpty
                                  ? '没有更多待处理文件'
                                  : '共 $totalBatches 批 · 本批 ${batch.length} 个 · 已选 ${selected.length} 个',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: Colors.grey.shade600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (batch.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            TextButton(
                              onPressed: controller.selectAll,
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                minimumSize: const Size(0, 32),
                              ),
                              child: const Text('全选'),
                            ),
                            TextButton(
                              onPressed: controller.deselectAll,
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                minimumSize: const Size(0, 32),
                              ),
                              child: const Text('全不选'),
                            ),
                            const Spacer(),
                            if (_resetBatchButton() != null)
                              _resetBatchButton()!,
                          ],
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

  Widget? _resetBatchButton() {
    if (controller.batchesDone == 0 || controller.busy) return null;
    return TextButton.icon(
      onPressed: controller.resetBatchCount,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(0, 32),
      ),
      icon: const Icon(Icons.restart_alt_rounded, size: 16),
      label: const Text('重置批次'),
    );
  }

  Widget _buildBatchBadge(bool empty, int batchNumber) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF4F46E5).withOpacity(0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        empty ? '已完成' : '第 $batchNumber 批',
        style: const TextStyle(
          color: Color(0xFF4F46E5),
          fontWeight: FontWeight.bold,
          fontSize: 13,
        ),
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
    final compact = !isWide;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      shrinkWrap: compact,
      physics: compact ? const NeverScrollableScrollPhysics() : null,
      itemCount: batch.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final entry = batch[index];
        final checked = !controller.excludedIds.contains(entry.id);
        final metaRow = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              fit: FlexFit.loose,
              child: _MetaLabel(
                text: compact ? entry.formattedShortTime : entry.formattedTime,
                highlight: highlightTime,
                icon: Icons.schedule_rounded,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              fit: FlexFit.loose,
              child: _MetaLabel(
                text: entry.formattedSize,
                highlight: highlightSize,
                icon: Icons.data_usage_rounded,
              ),
            ),
          ],
        );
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
            contentPadding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 16,
              vertical: 2,
            ),
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: compact ? 22 : 28,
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
                compact
                    ? Transform.scale(
                        scale: 0.85,
                        child: SizedBox(
                          width: 34,
                          height: 34,
                          child: Checkbox(
                            value: checked,
                            onChanged: (_) => controller.toggleExclude(entry.id),
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                      )
                    : Checkbox(
                        value: checked,
                        onChanged: (_) => controller.toggleExclude(entry.id),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
              ],
            ),
            // 手机窄屏：文件名占满整行、最多两行完整显示，时间与大小下沉到副标题
            title: Text(
              entry.name,
              maxLines: compact ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: compact ? 14 : 14,
                color: checked ? Colors.grey.shade900 : Colors.grey.shade500,
              ),
            ),
            subtitle: compact
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (entry.relativePath.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            entry.relativePath,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11, color: Colors.grey.shade400),
                          ),
                        ),
                      metaRow,
                    ],
                  )
                : entry.relativePath.isNotEmpty
                    ? Text(
                        entry.relativePath,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: Colors.grey.shade400),
                      )
                    : null,
            trailing: compact ? null : metaRow,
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
                            maxLines: isWide ? 1 : 2,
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
    final primary = Tooltip(
      message: '${act.label}选中的文件并自动进入下一批（桌面端可按 Enter）',
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          backgroundColor: act.color,
          foregroundColor: Colors.white,
        ),
        onPressed: controller.canProcess ? onProcess : null,
        icon: Icon(act.icon),
        label: Text('${act.label}本批（$selectedCount 个）→'),
      ),
    );
    final skipButton = OutlinedButton(
      onPressed: controller.busy ? null : onSkip,
      child: const Text('跳过本批'),
    );
    final undoButton = controller.canUndo
        ? TextButton.icon(
            onPressed: controller.busy ? null : onUndo,
            icon: const Icon(Icons.undo_rounded, size: 17),
            label: const Text('撤销上一批'),
          )
        : null;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
        border: Border(top: BorderSide(color: Colors.grey.shade200)),
      ),
      child: isWide
          ? Row(
              children: [
                primary,
                const SizedBox(width: 10),
                skipButton,
                const Spacer(),
                if (undoButton != null) undoButton,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                primary,
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(child: skipButton),
                    if (undoButton != null) ...[
                      const SizedBox(width: 8),
                      undoButton,
                    ],
                  ],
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
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: color,
              fontWeight: highlight ? FontWeight.w700 : FontWeight.normal,
            ),
          ),
        ),
      ],
    );
  }
}
