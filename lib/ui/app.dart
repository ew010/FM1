import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/platform/file_service.dart';
import 'package:batch_mover/ui/dir_picker_dialog.dart';
import 'package:batch_mover/state/batch_controller.dart';
import 'package:batch_mover/ui/batch_view.dart';
import 'package:batch_mover/ui/commands_dialog.dart';
import 'package:batch_mover/ui/history_panel.dart';
import 'package:batch_mover/ui/setup_panel.dart';

class BatchMoverApp extends StatelessWidget {
  const BatchMoverApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FM1',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF4F46E5),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF6F7FB),
        cardTheme: CardThemeData(
          elevation: 0,
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: Colors.indigo.withOpacity(0.10)),
          ),
        ),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.controller});

  /// 可选注入控制器，便于界面测试；正常运行时自动创建。
  final BatchController? controller;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final BatchController controller;
  String? _lastNotice;

  @override
  void initState() {
    super.initState();
    controller = widget.controller ?? BatchController(createFileService());
    controller.addListener(_onControllerChanged);
    controller.init();
  }

  @override
  void dispose() {
    controller.removeListener(_onControllerChanged);
    controller.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final notice = controller.notice;
    if (notice != null && notice != _lastNotice) {
      _lastNotice = notice;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(notice),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ));
      });
    }
  }

  Future<void> _pickDirectory({required bool isSource}) async {
    final service = controller.service;
    final initial = isSource ? controller.sourceDir : controller.targetDir;
    final String? picked = service.supportsInAppPicker
        ? await showInAppDirPicker(
            context,
            service,
            initialPath: initial,
            requireWritable: !isSource && controller.action != BatchAction.delete,
          )
        : await service.pickDirectory(initialPath: initial);
    if (picked == null || !mounted) return;
    if (isSource) {
      await controller.setSourceDir(picked);
    } else {
      await controller.setTargetDir(picked);
    }
  }

  Future<void> _pickTargetWithSystemPicker() async {
    final picked = await controller.service.pickDirectory();
    if (picked == null || !mounted) return;
    await controller.setTargetDir(picked);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('已通过系统选择器授权目标目录，正在重试本批'),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: 2),
      ));
    await _processBatch();
  }

  Future<void> _processBatch() async {
    if (controller.action == BatchAction.delete) {
      final count = controller.selectedBatch.length;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded, color: Colors.red),
          title: Text('确认删除本批 $count 个文件？'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                Platform.isAndroid
                    ? 'Android 将通过系统存储框架永久删除这些文件，无法撤销，请确认后再继续。'
                    : '文件将移入 Windows 回收站，可从系统回收站还原。',
                style: Theme.of(ctx).textTheme.bodyMedium,
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final entry in controller.selectedBatch)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Text(
                            '• ${entry.name}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey.shade600),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.shade600,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('删除 $count 个文件'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await controller.processCurrentBatch();
  }

  void _skipBatch() {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    controller.skipCurrentBatch();
  }

  Future<void> _undo() async {
    final message = await controller.undoLastBatch();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ));
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): () {
          // 焦点在输入框时不触发，避免误移动文件
          final focus = FocusManager.instance.primaryFocus;
          if (focus?.context?.widget is EditableText) return;
          if (!controller.busy && controller.selectedBatch.isNotEmpty) {
            _processBatch();
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            leading: Center(
              child: TextButton.icon(
                onPressed: () => showCommandsDialog(context, controller),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 36),
                ),
                icon: const Icon(Icons.more_horiz_rounded, size: 20),
                label: const Text('更多',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
            ),
            leadingWidth: 82,
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.move_to_inbox_rounded),
                SizedBox(width: 10),
                Text('FM1'),
              ],
            ),
            actions: [
              IconButton(
                tooltip: '重新扫描源目录',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: controller.busy || controller.sourceDir == null
                    ? null
                    : controller.loadSource,
              ),
              Builder(
                builder: (context) => IconButton(
                  tooltip: '历史与已跳过',
                  icon: _BadgeIcon(
                    count: controller.history.length + controller.skipped.length,
                    icon: Icons.history_rounded,
                  ),
                  onPressed: () => Scaffold.of(context).openEndDrawer(),
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
          endDrawer: HistoryPanel(
            controller: controller,
            onUndo: _undo,
          ),
          body: AnimatedBuilder(
            animation: controller,
            builder: (context, _) {
              return _buildBody(context);
            },
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final done = controller.processedCount;
    final remaining = controller.pending.length;
    final total = controller.totalDiscovered;
    final progress = total == 0 ? 0.0 : done / total;

    return Column(
      children: [
        LinearProgressIndicator(
          value: progress,
          minHeight: 4,
          backgroundColor: Colors.indigo.withOpacity(0.08),
        ),
        if (controller.isProcessingBatch) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: controller.action.color.withOpacity(0.07),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: controller.action.color.withOpacity(0.22)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          value: controller.batchProgress,
                          strokeWidth: 2,
                          color: controller.action.color,
                          backgroundColor:
                              controller.action.color.withOpacity(0.20),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '正在${controller.action.label}本批 '
                          '${controller.batchProgressDone}/${controller.batchProgressTotal} 个文件'
                          ' · ${(controller.batchProgress * 100).toStringAsFixed(0)}%',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: controller.action.color,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: controller.batchProgress,
                      minHeight: 6,
                      backgroundColor:
                          controller.action.color.withOpacity(0.16),
                      color: controller.action.color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _StatChip(
                      label: '已处理',
                      value: '$done',
                      color: const Color(0xFF059669),
                      icon: Icons.check_circle_outline_rounded,
                    ),
                    _StatChip(
                      label: '待处理',
                      value: '$remaining',
                      color: const Color(0xFF4F46E5),
                      icon: Icons.inventory_2_outlined,
                    ),
                    _StatChip(
                      label: '剩余批次',
                      value: '${controller.remainingBatches}',
                      color: const Color(0xFFD97706),
                      icon: Icons.layers_outlined,
                    ),
                    if (controller.skipped.isNotEmpty)
                      _StatChip(
                        label: '已跳过',
                        value: '${controller.skipped.length}',
                        color: Colors.grey.shade600,
                        icon: Icons.skip_next_rounded,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${(progress * 100).toStringAsFixed(0)}% 完成',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.grey.shade600,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
        ),
        if (controller.error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.red.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.error_outline_rounded,
                          color: Colors.red.shade700, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          controller.error!,
                          style:
                              TextStyle(color: Colors.red.shade800, fontSize: 13),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 16),
                        visualDensity: VisualDensity.compact,
                        onPressed: controller.clearError,
                      ),
                    ],
                  ),
                  if (Platform.isAndroid &&
                      controller.error!.contains('TRANSFER_FAILED')) ...[
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: controller.busy
                            ? null
                            : _pickTargetWithSystemPicker,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(0, 30),
                          foregroundColor: Colors.red.shade800,
                        ),
                        icon: const Icon(Icons.folder_shared_outlined, size: 16),
                        label: const Text('改用系统选择器授权目标目录'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 1000;
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: 340,
                            child: SetupPanel(
                              controller: controller,
                              onPickDirectory: _pickDirectory,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: BatchView(
                              controller: controller,
                              onProcess: _processBatch,
                              onSkip: _skipBatch,
                              onUndo: _undo,
                              isWide: true,
                            ),
                          ),
                        ],
                      )
                    : SingleChildScrollView(
                        child: Column(
                          children: [
                            SetupPanel(
                              controller: controller,
                              onPickDirectory: _pickDirectory,
                            ),
                            const SizedBox(height: 16),
                            BatchView(
                              controller: controller,
                              onProcess: _processBatch,
                              onSkip: _skipBatch,
                              onUndo: _undo,
                              isWide: false,
                            ),
                          ],
                        ),
                      ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _BadgeIcon extends StatelessWidget {
  const _BadgeIcon({required this.count, required this.icon});

  final int count;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon),
        if (count > 0)
          Positioned(
            right: -6,
            top: -4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.red.shade600,
                borderRadius: BorderRadius.circular(8),
              ),
              constraints: const BoxConstraints(minWidth: 16),
              child: Text(
                '$count',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 10, height: 1.2),
              ),
            ),
          ),
      ],
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final String value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.20)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 7),
          Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color),
          ),
        ],
      ),
    );
  }
}
