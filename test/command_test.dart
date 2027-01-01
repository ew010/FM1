import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/state/batch_controller.dart';
import 'package:batch_mover/ui/commands_dialog.dart';

import 'batch_controller_test.dart';

void main() {
  test('处理批次后自动保存命令，累计批次数自动加一', () async {
    final service = MemoryFileService();
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..targetDir = 'dst'
      ..batchSize = 2
      ..sortField = SortField.size
      ..sortOrder = SortOrder.descending
      ..action = BatchAction.copy
      ..conflictPolicy = ConflictPolicy.skip;
    await c.loadSource();

    expect(c.commandStore.commands, isEmpty);

    await c.processCurrentBatch();
    expect(c.commandStore.commands.length, 1);
    var cmd = c.commandStore.commands.first;
    expect(cmd.batchCount, 1);
    expect(cmd.action, BatchAction.copy);
    expect(cmd.sortField, SortField.size);
    expect(cmd.sortOrder, SortOrder.descending);
    expect(cmd.batchSize, 2);
    expect(cmd.conflictPolicy, ConflictPolicy.skip);
    expect(cmd.sourceDir, 'src');
    expect(cmd.targetDir, 'dst');

    await c.processCurrentBatch();
    cmd = c.commandStore.commands.first;
    expect(cmd.batchCount, 2);
    expect(c.batchesDone, 2);
  });

  test('点击命令一键填充全部配置并延续批次，重置批次回到第 1 批', () async {
    final service = MemoryFileService();
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..targetDir = 'dst'
      ..batchSize = 2;
    await c.loadSource();
    await c.processCurrentBatch();
    await c.processCurrentBatch();
    final cmd = c.commandStore.commands.first;
    expect(cmd.batchCount, 2);

    // 故意改动所有配置，模拟下次启动时状态不同
    c
      ..sourceDir = 'dst'
      ..targetDir = 'src'
      ..batchSize = 5
      ..sortField = SortField.created
      ..sortOrder = SortOrder.descending
      ..action = BatchAction.delete
      ..conflictPolicy = ConflictPolicy.skip
      ..includeSubfolders = true
      ..batchOffset = 0
      ..activeCommandId = null;

    await c.applyCommand(cmd);
    expect(c.sourceDir, 'src');
    expect(c.targetDir, 'dst');
    expect(c.batchSize, 2);
    expect(c.sortField, SortField.name);
    expect(c.sortOrder, SortOrder.ascending);
    expect(c.action, BatchAction.move);
    expect(c.conflictPolicy, ConflictPolicy.rename);
    expect(c.includeSubfolders, isFalse);
    expect(c.batchOffset, 2);
    expect(c.batchesDone, 2);

    // 重置批次后命令累计归零、当前批次回到第 1 批
    await c.resetBatchCount();
    expect(c.batchOffset, 0);
    expect(c.batchesDone, 0);
    expect(c.commandStore.commands.first.batchCount, 0);
    expect(c.pending.length, 1); // 此前已处理 4 个，源目录剩 1 个
    expect(c.notice, contains('第 1 批'));
  });

  test('重启后从持久化设置恢复命令并自动延续累计批次', () async {
    final service = MemoryFileService();
    final first = BatchController(service)..batchSize = 2;
    await first.setSourceDir('src');
    await first.setTargetDir('dst');
    await first.processCurrentBatch();
    await first.processCurrentBatch();

    final restarted = BatchController(service);
    await restarted.init();
    expect(restarted.commandStore.commands.length, 1);
    expect(restarted.activeCommandId, isNotNull);
    expect(restarted.batchOffset, 2);
    expect(restarted.batchesDone, 2);
  });

  testWidgets('更多入口打开命令列表，支持点击填充与重置批次', (tester) async {
    final service = MemoryFileService();
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..targetDir = 'dst'
      ..batchSize = 2;
    await c.loadSource();
    await c.processCurrentBatch();
    final cmd = c.commandStore.commands.first;

    c
      ..action = BatchAction.delete
      ..batchSize = 7;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCommandsDialog(context, c),
            child: const Text('更多'),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('处理命令'), findsNothing); // 主界面不再常驻命令卡片
    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();

    expect(find.text('处理命令'), findsOneWidget);
    expect(find.textContaining('已处理 1 批'), findsOneWidget);

    await tester.tap(find.textContaining('src → dst'));
    await tester.pumpAndSettle();
    expect(c.action, BatchAction.move);
    expect(c.batchSize, 2);
    expect(c.batchOffset, 1);
    expect(find.text('处理命令'), findsNothing); // 填充后自动关闭

    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重置当前批次'));
    await tester.pumpAndSettle();
    expect(c.batchOffset, 0);
    expect(c.commandStore.commands.first.batchCount, 0);
    expect(cmd.batchCount, 0);
  });
}
