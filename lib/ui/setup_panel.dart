import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/state/batch_controller.dart';

class SetupPanel extends StatefulWidget {
  const SetupPanel({
    super.key,
    required this.controller,
    required this.onPickDirectory,
  });

  final BatchController controller;
  final Future<void> Function({required bool isSource}) onPickDirectory;

  @override
  State<SetupPanel> createState() => _SetupPanelState();
}

class _SetupPanelState extends State<SetupPanel> {
  final TextEditingController _batchSizeInput = TextEditingController();

  @override
  void initState() {
    super.initState();
    _batchSizeInput.text = '${widget.controller.batchSize}';
  }

  @override
  void didUpdateWidget(SetupPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final value = '${widget.controller.batchSize}';
    if (_batchSizeInput.text != value) _batchSizeInput.text = value;
  }

  @override
  void dispose() {
    _batchSizeInput.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final isAndroid = Platform.isAndroid;
    final sameDir = c.sourceDir != null &&
        c.targetDir != null &&
        c.sourceDir == c.targetDir;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildCommandsCard(context),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('处理动作',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (final act in BatchAction.values)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(act.label),
                              labelPadding: const EdgeInsets.symmetric(
                                  horizontal: 6),
                              visualDensity: VisualDensity.compact,
                              selected: c.action == act,
                              selectedColor: act.color.withOpacity(0.14),
                              onSelected: (_) => c.setAction(act),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    c.action == BatchAction.move
                        ? '文件移动到目标目录，源目录不再保留，可撤销'
                        : c.action == BatchAction.copy
                            ? '复制到目标目录，源文件保留，可撤销（删除副本）'
                            : isAndroid
                                ? '永久删除文件（Android 无回收站），不可撤销'
                                : '文件移入 Windows 回收站，可从回收站还原',
                    style: TextStyle(
                      fontSize: 12,
                      color: c.action == BatchAction.delete
                          ? Colors.red.shade700
                          : Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _DirectoryCard(
            title: '源目录',
            subtitle: '从这里读取待处理文件',
            icon: Icons.folder_open_rounded,
            accent: const Color(0xFF4F46E5),
            path: c.sourceDir,
            displayPath: c.sourceDir == null
                ? null
                : (isAndroid ? c.service.displayName(c.sourceDir!) : c.sourceDir!),
            busy: c.busy,
            onPick: () => widget.onPickDirectory(isSource: true),
            onRefresh: c.sourceDir == null ? null : c.loadSource,
          ),
          const SizedBox(height: 12),
          _DirectoryCard(
            title: '目标目录',
            subtitle: c.action == BatchAction.delete
                ? '删除操作不需要目标目录'
                : c.action == BatchAction.copy
                    ? '本批文件将复制到这里'
                    : '本批文件将移动到这里',
            icon: Icons.drive_folder_upload_rounded,
            accent: const Color(0xFF059669),
            dimmed: c.action == BatchAction.delete,
            path: c.targetDir,
            displayPath: c.targetDir == null
                ? null
                : (isAndroid ? c.service.displayName(c.targetDir!) : c.targetDir!),
            busy: c.busy,
            onPick: () => widget.onPickDirectory(isSource: false),
            warning: sameDir && c.action != BatchAction.delete
                ? '目标目录与源目录相同，请选择其他目录'
                : null,
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('排序方式', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final field in SortField.values)
                        ChoiceChip(
                          label: Text(field.label),
                          selected: c.sortField == field,
                          onSelected: (_) =>
                              c.setSort(field, c.sortOrder),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => c.setSort(
                          c.sortField,
                          c.sortOrder == SortOrder.ascending
                              ? SortOrder.descending
                              : SortOrder.ascending,
                        ),
                        icon: Icon(
                          c.sortOrder == SortOrder.ascending
                              ? Icons.arrow_upward_rounded
                              : Icons.arrow_downward_rounded,
                          size: 16,
                        ),
                        label: Text('${c.sortOrder.label} · ${c.sortField.label}'),
                      ),
                      const Spacer(),
                      if (isAndroid && c.sortField == SortField.created)
                        Flexible(
                          child: Tooltip(
                            message: 'Android 存储访问框架下，部分文件系统的创建时间不可用，会以修改时间代替',
                            child: Icon(Icons.info_outline_rounded,
                                size: 16, color: Colors.grey.shade500),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('批次设置', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 120,
                        child: TextField(
                          controller: _batchSizeInput,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: const InputDecoration(
                            labelText: '每批个数',
                            border: OutlineInputBorder(),
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 12, vertical: 12),
                          ),
                          onChanged: (value) {
                            final n = int.tryParse(value);
                            if (n != null && n > 0) c.setBatchSize(n);
                          },
                        ),
                      ),
                      ...[10, 20, 50, 100].map((n) => ChoiceChip(
                            label: Text('$n'),
                            selected: c.batchSize == n,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => c.setBatchSize(n),
                          )),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('包含子文件夹中的文件'),
                    value: c.includeSubfolders,
                    onChanged: c.busy ? null : c.setIncludeSubfolders,
                  ),
                  if (c.action != BatchAction.delete) ...[
                    const Divider(height: 12),
                    Row(
                      children: [
                        Text('同名冲突',
                            style: Theme.of(context).textTheme.bodyMedium),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButton<ConflictPolicy>(
                          isExpanded: true,
                          value: c.conflictPolicy,
                          underline: const SizedBox(),
                          items: [
                            for (final policy in ConflictPolicy.values)
                              DropdownMenuItem(
                                value: policy,
                                child: Text(policy.label,
                                    style: Theme.of(context).textTheme.bodyMedium),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) c.setConflictPolicy(v);
                          },
                        ),
                      ),
                    ],
                  ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCommandsCard(BuildContext context) {
    final c = widget.controller;
    final commands = c.commandStore.commands;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bookmarks_rounded,
                    size: 18, color: const Color(0xFF4F46E5)),
                const SizedBox(width: 8),
                Text('处理命令',
                    style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                TextButton.icon(
                  onPressed: c.busy || c.sourceDir == null
                      ? null
                      : () => c.saveCurrentCommand(),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 32),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('保存当前'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (commands.isEmpty)
              Text(
                '处理一批后会自动保存命令，点击即可一键填充全部设置',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const ClampingScrollPhysics(),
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
                            fontWeight:
                                active ? FontWeight.w700 : FontWeight.w600,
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
                        onTap: c.busy ? null : () => c.applyCommand(cmd),
                      ),
                    );
                  },
                ),
              ),
            if (c.activeCommandId != null) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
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
            ],
          ],
        ),
      ),
    );
  }
}

class _DirectoryCard extends StatelessWidget {
  const _DirectoryCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.path,
    required this.displayPath,
    required this.busy,
    required this.onPick,
    this.onRefresh,
    this.warning,
    this.dimmed = false,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final String? path;
  final String? displayPath;
  final bool busy;
  final VoidCallback onPick;
  final VoidCallback? onRefresh;
  final String? warning;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: dimmed ? 0.55 : 1.0,
      child: Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: accent.withOpacity(0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: accent, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: Theme.of(context).textTheme.titleMedium),
                      Text(subtitle,
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade500)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Tooltip(
                message: path ?? '尚未选择',
                child: Text(
                  displayPath ?? '尚未选择目录',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: displayPath == null ? Colors.grey.shade400 : Colors.grey.shade800,
                    fontFamily: displayPath == null ? null : 'monospace',
                  ),
                ),
              ),
            ),
            if (warning != null) ...[
              const SizedBox(height: 6),
              Text(warning!,
                  style: TextStyle(fontSize: 12, color: Colors.orange.shade800)),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: accent.withOpacity(0.08),
                      foregroundColor: accent,
                      side: BorderSide(color: accent.withOpacity(0.25)),
                    ),
                    onPressed: busy ? null : onPick,
                    child: Text(path == null ? '选择目录' : '重新选择'),
                  ),
                ),
                if (onRefresh != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: '重新读取该目录',
                    onPressed: busy ? null : onRefresh,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
      ),
    );
  }
}
