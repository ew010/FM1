import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/platform/desktop_file_service.dart';
import 'package:batch_mover/state/batch_controller.dart';

void main() {
  test('桌面文件系统端到端分批移动、冲突改名、跳过与撤销', () async {
    final base = Directory.systemTemp.createTempSync('batch_mover_test_');
    final src = Directory('${base.path}/src')..createSync();
    final dst = Directory('${base.path}/dst')..createSync();
    addTearDown(() => base.deleteSync(recursive: true));

    for (var i = 1; i <= 5; i++) {
      File('${src.path}/item_$i.txt').writeAsStringSync('x' * (i * 10));
    }
    // 目标目录预置同名文件，测试自动改名
    File('${dst.path}/item_1.txt').writeAsStringSync('existing');

    final service = DesktopFileService();
    final controller = BatchController(service)
      ..sourceDir = src.path
      ..targetDir = dst.path
      ..batchSize = 2;
    await controller.loadSource();

    expect(controller.pending.length, 5);
    expect(controller.currentBatch.map((e) => e.name).toList(),
        ['item_1.txt', 'item_2.txt']);

    // 第 1 批：取消 item_2，移动 item_1（同名自动改名）
    controller.toggleExclude(controller.currentBatch[1].id);
    await controller.moveCurrentBatch();
    expect(File('${dst.path}/item_1 (1).txt').existsSync(), isTrue);
    expect(File('${src.path}/item_1.txt').existsSync(), isFalse);
    expect(File('${src.path}/item_2.txt').existsSync(), isTrue);
    expect(controller.skipped.map((e) => e.name).toList(), ['item_2.txt']);
    expect(controller.history.last.records.single.wasRenamed, isTrue);
    expect(controller.currentBatch.map((e) => e.name).toList(),
        ['item_3.txt', 'item_4.txt']);

    // 第 2 批全部移动
    await controller.moveCurrentBatch();
    expect(File('${dst.path}/item_3.txt').existsSync(), isTrue);
    expect(File('${dst.path}/item_4.txt').existsSync(), isTrue);
    expect(controller.currentBatch.map((e) => e.name).toList(), ['item_5.txt']);

    // 撤销第 2 批
    await controller.undoLastBatch();
    expect(File('${src.path}/item_3.txt').existsSync(), isTrue);
    expect(File('${src.path}/item_4.txt').existsSync(), isTrue);
    expect(controller.currentBatch.map((e) => e.name).toList(),
        ['item_3.txt', 'item_4.txt']);

    // 跳过当前批
    controller.skipCurrentBatch();
    expect(controller.skipped.length, 3);
    expect(controller.currentBatch.map((e) => e.name).toList(), ['item_5.txt']);
  });

  test('桌面端复制与删除真实文件', () async {
    final base = Directory.systemTemp.createTempSync('batch_mover_copy_');
    final src = Directory('${base.path}/src')..createSync();
    final dst = Directory('${base.path}/dst')..createSync();
    addTearDown(() => base.deleteSync(recursive: true));

    for (var i = 1; i <= 3; i++) {
      File('${src.path}/doc_$i.txt').writeAsStringSync('content $i');
    }

    final service = DesktopFileService();
    final controller = BatchController(service)
      ..sourceDir = src.path
      ..targetDir = dst.path
      ..batchSize = 2
      ..action = BatchAction.copy;
    await controller.loadSource();

    await controller.processCurrentBatch();
    expect(File('${src.path}/doc_1.txt').existsSync(), isTrue);
    expect(File('${src.path}/doc_2.txt').existsSync(), isTrue);
    expect(File('${dst.path}/doc_1.txt').readAsStringSync(), 'content 1');
    expect(File('${dst.path}/doc_2.txt').readAsStringSync(), 'content 2');

    // 撤销复制应删除目标副本
    await controller.undoLastBatch();
    expect(File('${dst.path}/doc_1.txt').existsSync(), isFalse);
    expect(File('${dst.path}/doc_2.txt').existsSync(), isFalse);
    expect(File('${src.path}/doc_1.txt').existsSync(), isTrue);

    // 删除本批（撤销回来的 doc_1、doc_2 回到队首）
    controller.setAction(BatchAction.delete);
    await controller.processCurrentBatch();
    expect(File('${src.path}/doc_2.txt').existsSync(), isFalse);
    expect(controller.canUndo, isFalse);
    await controller.processCurrentBatch();
    expect(File('${src.path}/doc_3.txt').existsSync(), isFalse);
  });
}
