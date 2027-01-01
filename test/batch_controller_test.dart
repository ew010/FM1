import 'package:flutter_test/flutter_test.dart';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/platform/file_service.dart';
import 'package:batch_mover/state/batch_controller.dart';

class MemoryFileService extends FileService {
  final Map<String, List<FileEntry>> dirs = {
    'src': [
      FileEntry(id: 'src/file10.txt', name: 'file10.txt', size: 100,
          createdAtMs: 1000, modifiedAtMs: 1000),
      FileEntry(id: 'src/file2.txt', name: 'file2.txt', size: 300,
          createdAtMs: 3000, modifiedAtMs: 3000),
      FileEntry(id: 'src/file1.txt', name: 'file1.txt', size: 200,
          createdAtMs: 2000, modifiedAtMs: 2000),
      FileEntry(id: 'src/file3.txt', name: 'file3.txt', size: 100,
          createdAtMs: 4000, modifiedAtMs: 4000),
      FileEntry(id: 'src/file4.txt', name: 'file4.txt', size: 400,
          createdAtMs: 5000, modifiedAtMs: 5000),
    ],
    'dst': [],
  };

  @override
  bool get supportsCreationTime => true;

  @override
  String displayName(String dirId) => dirId;

  @override
  Future<String?> pickDirectory({String? initialPath}) async => null;

  @override
  Future<List<FileEntry>> listFiles(String dirId,
          {required bool recursive}) async =>
      List.of(dirs[dirId] ?? const []);

  @override
  Future<MoveBatchResult> moveFiles({
    required String sourceDir,
    required String targetDir,
    required List<FileEntry> files,
    required ConflictPolicy conflictPolicy,
  }) async {
    final moved = <MoveRecord>[];
    final errors = <String>[];
    for (final f in files) {
      final src = dirs[sourceDir]?.firstWhere((e) => e.id == f.id,
          orElse: () => f);
      if (src != f) {
        errors.add('文件不存在：${f.name}');
        continue;
      }
      dirs[sourceDir]?.removeWhere((e) => e.id == f.id);
      var name = f.name;
      if ((dirs[targetDir] ?? []).any((e) => e.name == name)) {
        if (conflictPolicy == ConflictPolicy.skip) continue;
        name = '${f.name} (1)';
      }
      final newEntry = FileEntry(
        id: '$targetDir/$name',
        name: name,
        size: f.size,
        createdAtMs: f.createdAtMs,
        modifiedAtMs: f.modifiedAtMs,
        parentId: targetDir,
      );
      dirs.putIfAbsent(targetDir, () => []).add(newEntry);
      moved.add(MoveRecord(
        sourceId: f.id,
        targetId: newEntry.id,
        originalName: f.name,
        finalName: name,
        size: f.size,
        sourceDir: sourceDir,
        targetDir: targetDir,
      ));
    }
    return MoveBatchResult(moved, errors);
  }

  @override
  Future<MoveBatchResult> copyFiles({
    required String sourceDir,
    required String targetDir,
    required List<FileEntry> files,
    required ConflictPolicy conflictPolicy,
  }) async {
    final copied = <MoveRecord>[];
    final errors = <String>[];
    for (final f in files) {
      final src = dirs[sourceDir]?.firstWhere((e) => e.id == f.id,
          orElse: () => f);
      if (src != f) {
        errors.add('文件不存在：${f.name}');
        continue;
      }
      var name = f.name;
      if ((dirs[targetDir] ?? []).any((e) => e.name == name)) {
        if (conflictPolicy == ConflictPolicy.skip) continue;
        name = '${f.name} (1)';
      }
      final newEntry = FileEntry(
        id: '$targetDir/$name',
        name: name,
        size: f.size,
        createdAtMs: f.createdAtMs,
        modifiedAtMs: f.modifiedAtMs,
        parentId: targetDir,
      );
      dirs.putIfAbsent(targetDir, () => []).add(newEntry);
      copied.add(MoveRecord(
        sourceId: f.id,
        targetId: newEntry.id,
        originalName: f.name,
        finalName: name,
        size: f.size,
        sourceDir: sourceDir,
        targetDir: targetDir,
      ));
    }
    return MoveBatchResult(copied, errors);
  }

  @override
  Future<DeleteBatchResult> deleteFiles(List<FileEntry> files) async {
    final deleted = <String>[];
    final errors = <String>[];
    for (final f in files) {
      var found = false;
      for (final list in dirs.values) {
        final before = list.length;
        list.removeWhere((e) => e.id == f.id);
        if (list.length < before) found = true;
      }
      if (found) {
        deleted.add(f.id);
      } else {
        errors.add('文件不存在：${f.name}');
      }
    }
    return DeleteBatchResult(deleted, errors);
  }

  @override
  Future<List<MoveRecord>> restoreFiles(List<MoveRecord> records) async {
    final restored = <MoveRecord>[];
    for (final r in records.reversed) {
      dirs[r.targetDir]?.removeWhere((e) => e.id == r.targetId);
      final back = FileEntry(
        id: r.sourceId,
        name: r.originalName,
        size: r.size,
        createdAtMs: 1000,
        modifiedAtMs: 1000,
        parentId: r.sourceDir,
      );
      dirs.putIfAbsent(r.sourceDir, () => []).add(back);
      restored.add(MoveRecord(
        sourceId: r.sourceId,
        targetId: back.id,
        originalName: r.originalName,
        finalName: r.originalName,
        size: r.size,
        sourceDir: r.sourceDir,
        targetDir: r.targetDir,
      ));
    }
    return restored;
  }

  final Map<String, String> settings = <String, String>{};
  String? savedSource;
  String? savedTarget;

  @override
  Future<SavedDirectories> loadSavedDirectories() async =>
      SavedDirectories(savedSource, savedTarget);

  @override
  Future<void> saveDirectories({String? source, String? target}) async {
    if (source != null) savedSource = source;
    if (target != null) savedTarget = target;
  }

  @override
  Future<String?> loadSetting(String key) async => settings[key];

  @override
  Future<void> saveSetting(String key, String? value) async {
    if (value == null) {
      settings.remove(key);
    } else {
      settings[key] = value;
    }
  }
}

void main() {
  test('自然排序按文件名正确排列', () async {
    final service = MemoryFileService();
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..targetDir = 'dst';
    await c.loadSource();
    expect(c.pending.map((e) => e.name).toList(),
        ['file1.txt', 'file2.txt', 'file3.txt', 'file4.txt', 'file10.txt']);
  });

  test('按大小与创建时间排序及升降序', () async {
    final service = MemoryFileService();
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..targetDir = 'dst';
    await c.loadSource();
    c.setSort(SortField.size, SortOrder.descending);
    expect(c.pending.map((e) => e.name).toList(),
        ['file4.txt', 'file2.txt', 'file1.txt', 'file3.txt', 'file10.txt']);
    c.setSort(SortField.created, SortOrder.ascending);
    expect(c.pending.map((e) => e.name).toList(),
        ['file10.txt', 'file1.txt', 'file2.txt', 'file3.txt', 'file4.txt']);
  });

  test('分批处理自动进入下一批，取消勾选进入已跳过，并可撤销', () async {
    final service = MemoryFileService();
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..targetDir = 'dst'
      ..batchSize = 2;
    await c.loadSource();

    // 第 1 批：file1, file2；取消 file2
    expect(c.currentBatch.map((e) => e.name).toList(), ['file1.txt', 'file2.txt']);
    c.toggleExclude(c.currentBatch[1].id);
    await c.moveCurrentBatch();
    expect(service.dirs['dst']!.map((e) => e.name).toList(), ['file1.txt']);
    expect(c.skipped.map((e) => e.name).toList(), ['file2.txt']);
    expect(c.currentBatch.map((e) => e.name).toList(), ['file3.txt', 'file4.txt']);

    // 第 2 批：file3, file4
    await c.moveCurrentBatch();
    expect(c.currentBatch.map((e) => e.name).toList(), ['file10.txt']);
    expect(c.batchesDone, 2);

    // 撤销第 2 批后，该批回到队首
    await c.undoLastBatch();
    expect(c.currentBatch.map((e) => e.name).toList(), ['file3.txt', 'file4.txt']);
    expect(c.pending.map((e) => e.name).toList(),
        ['file3.txt', 'file4.txt', 'file10.txt']);
  });

  test('复制批次保留源文件，撤销复制会删除副本', () async {
    final service = MemoryFileService();
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..targetDir = 'dst'
      ..batchSize = 2
      ..action = BatchAction.copy;
    await c.loadSource();

    await c.processCurrentBatch();
    expect(service.dirs['src']!.length, 5);
    expect(service.dirs['dst']!.map((e) => e.name).toList(),
        ['file1.txt', 'file2.txt']);
    expect(c.currentBatch.map((e) => e.name).toList(),
        ['file3.txt', 'file4.txt']);
    expect(c.canUndo, isTrue);

    await c.undoLastBatch();
    expect(service.dirs['dst']!.isEmpty, isTrue);
    expect(c.currentBatch.map((e) => e.name).toList(),
        ['file1.txt', 'file2.txt']);
  });

  test('删除批次移除源文件且不可撤销', () async {
    final service = MemoryFileService();
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..batchSize = 2
      ..action = BatchAction.delete;
    await c.loadSource();

    // 删除模式不需要目标目录
    expect(c.canProcess, isTrue);
    await c.processCurrentBatch();
    expect(service.dirs['src']!.length, 3);
    expect(service.dirs['src']!.map((e) => e.name),
        containsAll(['file3.txt', 'file4.txt', 'file10.txt']));
    expect(c.currentBatch.map((e) => e.name).toList(),
        ['file3.txt', 'file4.txt']);
    expect(c.canUndo, isFalse);
    final msg = await c.undoLastBatch();
    expect(msg, contains('无法撤销'));
  });

  test('跳过本批后批次号递增且不弹出提示', () async {
    final service = MemoryFileService();
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..targetDir = 'dst'
      ..batchSize = 2;
    await c.loadSource();

    expect(c.batchesDone, 0);
    expect(c.currentBatch.map((e) => e.name).toList(), ['file1.txt', 'file2.txt']);

    c.skipCurrentBatch();
    expect(c.batchesSkipped, 1);
    expect(c.batchesDone, 1);
    expect(c.skipped.map((e) => e.name).toList(), ['file1.txt', 'file2.txt']);
    expect(c.currentBatch.map((e) => e.name).toList(), ['file3.txt', 'file4.txt']);
    expect(c.notice, isNull);

    c.skipCurrentBatch();
    expect(c.batchesSkipped, 2);
    expect(c.batchesDone, 2);
    expect(c.currentBatch.map((e) => e.name).toList(), ['file10.txt']);
    expect(c.notice, isNull);

    c.skipCurrentBatch();
    expect(c.batchesDone, 3);
    expect(c.currentBatch, isEmpty);
    expect(c.notice, isNull);

    // 重新读取目录后批次计数归零
    await c.loadSource();
    expect(c.batchesSkipped, 0);
    expect(c.batchesDone, 0);
  });

  test('处理本批时逐段更新执行进度且完成后清空', () async {
    final service = _ProgressRecordingService();
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..targetDir = 'dst'
      ..action = BatchAction.copy
      ..batchSize = 5;
    await c.loadSource();

    final snapshots = <int>[];
    c.addListener(() {
      if (c.isProcessingBatch) snapshots.add(c.batchProgressDone);
    });

    await c.processCurrentBatch();

    expect(service.copyCalls, 5);
    expect(snapshots, [0, 1, 2, 3, 4, 5]);
    expect(c.isProcessingBatch, isFalse);
    expect(c.batchProgressTotal, 0);
    expect(c.processedCount, 5);
  });

  test('总文件数与剩余批次在取消勾选、跳过、处理混合场景下保持一致', () async {
    final service = MemoryFileService();
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..targetDir = 'dst'
      ..batchSize = 2;
    await c.loadSource();

    expect(c.totalDiscovered, 5);
    expect(c.remainingBatches, 3);

    // 第 1 批：取消勾选 file2，只移动 file1
    c.toggleExclude(c.currentBatch[1].id);
    await c.processCurrentBatch();
    expect(c.totalDiscovered, 5);
    expect(c.remainingBatches, 2);
    expect(c.batchesDone, 1);

    // 跳过第 2 批（file3、file4）
    c.skipCurrentBatch();
    expect(c.totalDiscovered, 5);
    expect(c.remainingBatches, 1);
    expect(c.batchesDone, 2);

    // 处理第 3 批（file10）
    await c.processCurrentBatch();
    expect(c.totalDiscovered, 5);
    expect(c.remainingBatches, 0);
    expect(c.batchesDone, 3);
    expect(c.processedCount, 2);
    expect(c.skipped.length, 3);
  });

  test('剩余批次按向上取整计算，不会多算一批', () async {
    final service = MemoryFileService();
    service.dirs['src'] = List.generate(
      14,
      (i) => FileEntry(
        id: 'src/f${i + 1}.txt',
        name: 'f${i + 1}.txt',
        size: 100,
        createdAtMs: i * 1000,
        modifiedAtMs: i * 1000,
      ),
    );
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..targetDir = 'dst'
      ..batchSize = 50;
    await c.loadSource();

    expect(c.pending.length, 14);
    expect(c.remainingBatches, 1);
    expect(c.currentBatch.length, 14);
    expect(c.batchesDone + c.remainingBatches, 1);

    c.setBatchSize(8);
    expect(c.remainingBatches, 2);
    c.setBatchSize(4);
    expect(c.remainingBatches, 4);
    c.setBatchSize(7);
    expect(c.remainingBatches, 2);

    await c.processCurrentBatch();
    expect(c.pending.length, 7);
    expect(c.remainingBatches, 1);
    expect(c.batchesDone, 1);
  });

  test('下一批预览返回下一批全部文件而非固定条数', () async {
    final service = MemoryFileService();
    service.dirs['src'] = List.generate(
      12,
      (i) => FileEntry(
        id: 'src/f${i + 1}.txt',
        name: 'f${i + 1}.txt',
        size: 100,
        createdAtMs: i * 1000,
        modifiedAtMs: i * 1000,
      ),
    );
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..targetDir = 'dst'
      ..batchSize = 5;
    await c.loadSource();

    expect(c.nextBatchPreview.map((e) => e.name).toList(),
        ['f6.txt', 'f7.txt', 'f8.txt', 'f9.txt', 'f10.txt']);
  });
}

class _ProgressRecordingService extends MemoryFileService {
  int copyCalls = 0;

  @override
  Future<MoveBatchResult> copyFiles({
    required String sourceDir,
    required String targetDir,
    required List<FileEntry> files,
    required ConflictPolicy conflictPolicy,
  }) async {
    copyCalls++;
    return super.copyFiles(
      sourceDir: sourceDir,
      targetDir: targetDir,
      files: files,
      conflictPolicy: conflictPolicy,
    );
  }
}
