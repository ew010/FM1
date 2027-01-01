import 'package:flutter/foundation.dart';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/platform/file_service.dart';

/// 维护目录、排序、分批、处理（移动/复制/删除）、跳过与撤销的完整状态。
class BatchController extends ChangeNotifier {
  BatchController(this.service);

  final FileService service;

  String? sourceDir;
  String? targetDir;
  bool includeSubfolders = false;
  SortField sortField = SortField.name;
  SortOrder sortOrder = SortOrder.ascending;
  int batchSize = 20;
  ConflictPolicy conflictPolicy = ConflictPolicy.rename;
  BatchAction action = BatchAction.move;

  /// 剩余待处理文件，始终按当前排序排列。
  List<FileEntry> pending = [];

  /// 当前批次中用户取消勾选的文件 id。
  final Set<String> excludedIds = <String>{};

  /// 已处理批次历史（最新在末尾）。
  final List<BatchRecord> history = <BatchRecord>[];

  /// 已整体跳过的批次数（跳过的文件在 [skipped] 中，不计入历史记录）。
  int batchesSkipped = 0;

  /// 用户主动跳过的文件，可随时放回队列。
  final List<FileEntry> skipped = <FileEntry>[];

  bool busy = false;
  String? notice;
  String? error;

  /// 扫描到的文件总数：待处理 + 已跳过（含批内取消勾选与整批跳过）+ 已成功处理。
  /// 注意批内取消勾选的文件同时记在 [skipped] 与历史批次的 skippedEntries 中，
  /// 因此这里只统计一次 [skipped]，避免重复计数。
  int get totalDiscovered =>
      pending.length +
      skipped.length +
      history.fold<int>(0, (sum, r) => sum + r.entries.length);

  int get processedCount =>
      history.fold<int>(0, (sum, r) => sum + r.entries.length);

  /// 已经翻过去的批次数（含已处理与已跳过），用于计算当前批次号。
  int get batchesDone => history.length + batchesSkipped;

  int get remainingBatches =>
      pending.isEmpty ? 0 : (pending.length + batchSize - 1) ~/ batchSize;

  List<FileEntry> get currentBatch =>
      pending.isEmpty ? const [] : pending.take(batchSize).toList();

  List<FileEntry> get selectedBatch =>
      currentBatch.where((e) => !excludedIds.contains(e.id)).toList(growable: false);

  /// 下一批的全部文件，用于完整展示文件名。
  List<FileEntry> get nextBatchPreview =>
      pending.skip(batchSize).take(batchSize).toList(growable: false);

  bool get isReady => sourceDir != null && targetDir != null;

  bool get needsTargetDir => action != BatchAction.delete;

  bool get canProcess =>
      !busy &&
      selectedBatch.isNotEmpty &&
      (!needsTargetDir || isReady) &&
      (action == BatchAction.delete || sourceDir != targetDir);

  bool get canUndo => history.isNotEmpty && history.last.action != BatchAction.delete;

  Future<void> init() async {
    final saved = await service.loadSavedDirectories();
    sourceDir = saved.source;
    targetDir = saved.target;
    notifyListeners();
    if (sourceDir != null) {
      await loadSource(showToast: false);
    }
  }

  Future<void> setSourceDir(String dir) async {
    sourceDir = dir;
    await service.saveDirectories(source: dir);
    await loadSource();
  }

  Future<void> setTargetDir(String dir) async {
    targetDir = dir;
    await service.saveDirectories(target: dir);
    error = null;
    notifyListeners();
  }

  Future<void> loadSource({bool showToast = true}) async {
    final dir = sourceDir;
    if (dir == null) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final entries = await service.listFiles(dir, recursive: includeSubfolders);
      pending = sortEntries(entries, sortField, sortOrder);
      excludedIds.clear();
      history.clear();
      batchesSkipped = 0;
      skipped.clear();
      notice = showToast
          ? '已读取 ${pending.length} 个文件，按「${sortField.label} · ${sortOrder.label}」排列'
          : null;
    } catch (e) {
      error = '读取目录失败：$e';
      pending = [];
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void setSort(SortField field, SortOrder order) {
    if (sortField == field && sortOrder == order) return;
    sortField = field;
    sortOrder = order;
    pending = sortEntries(pending, field, order);
    excludedIds.clear();
    notice = '已按「${field.label} · ${order.label}」重新排序，待处理文件已重新分批';
    notifyListeners();
  }

  void setBatchSize(int size) {
    final clamped = size.clamp(1, 1000);
    if (clamped == batchSize) return;
    batchSize = clamped;
    excludedIds.clear();
    notice = '每批数量已设为 $batchSize，已重新分批';
    notifyListeners();
  }

  void setIncludeSubfolders(bool value) {
    if (includeSubfolders == value) return;
    includeSubfolders = value;
    loadSource();
  }

  void setConflictPolicy(ConflictPolicy policy) {
    conflictPolicy = policy;
    notifyListeners();
  }

  void setAction(BatchAction value) {
    if (action == value) return;
    action = value;
    notifyListeners();
  }

  void toggleExclude(String id) {
    if (excludedIds.contains(id)) {
      excludedIds.remove(id);
    } else {
      excludedIds.add(id);
    }
    notifyListeners();
  }

  void selectAll() {
    excludedIds.clear();
    notifyListeners();
  }

  void deselectAll() {
    excludedIds.addAll(currentBatch.map((e) => e.id));
    notifyListeners();
  }

  /// 按当前动作处理本批选中文件，未选中的放入「已跳过」，完成后自动进入下一批。
  Future<String?> processCurrentBatch() async {
    final src = sourceDir;
    final dst = targetDir;
    if (action != BatchAction.delete && (src == null || dst == null)) {
      return '请先选择源目录和目标目录';
    }
    if (action != BatchAction.delete && src == dst) {
      return '源目录和目标目录不能相同';
    }
    final batch = currentBatch;
    if (batch.isEmpty) return '没有待处理文件';

    final selected = selectedBatch;
    if (selected.isEmpty) return '本批未选中任何文件，请勾选后再${action.label}';

    busy = true;
    error = null;
    notifyListeners();

    try {
      final List<String> succeededIds;
      final List<MoveRecord> records;
      final List<String> errors;

      switch (action) {
        case BatchAction.move:
          final res = await service.moveFiles(
            sourceDir: src!,
            targetDir: dst!,
            files: selected,
            conflictPolicy: conflictPolicy,
          );
          records = res.moved;
          succeededIds = res.moved.map((r) => r.sourceId).toList();
          errors = res.errors;
          break;
        case BatchAction.copy:
          final res = await service.copyFiles(
            sourceDir: src!,
            targetDir: dst!,
            files: selected,
            conflictPolicy: conflictPolicy,
          );
          records = res.moved;
          succeededIds = res.moved.map((r) => r.sourceId).toList();
          errors = res.errors;
          break;
        case BatchAction.delete:
          final res = await service.deleteFiles(selected);
          succeededIds = res.deletedIds;
          records = const [];
          errors = res.errors;
          break;
      }

      final succeededSet = succeededIds.toSet();
      final succeededEntries =
          selected.where((e) => succeededSet.contains(e.id)).toList();
      final skippedEntries = batch
          .where((e) => !succeededSet.contains(e.id))
          .toList(growable: false);

      // 移除本批全部文件，界面自然呈现下一批。
      pending.removeRange(0, batch.length);
      skipped.addAll(skippedEntries);
      excludedIds.clear();

      if (succeededEntries.isNotEmpty) {
        history.add(BatchRecord(
          batchNumber: history.length + 1,
          action: action,
          sourceDir: src ?? '',
          targetDir: dst ?? '',
          records: records,
          entries: succeededEntries,
          skippedEntries: skippedEntries,
          timestamp: DateTime.now(),
        ));
      }

      final parts = <String>['已${action.label} ${succeededEntries.length} 个文件'];
      if (skippedEntries.isNotEmpty) parts.add('跳过 ${skippedEntries.length} 个');
      if (errors.isNotEmpty) parts.add('失败 ${errors.length} 个');
      if (pending.isNotEmpty) {
        parts.add('已进入第 ${batchesDone + 1} 批');
      } else {
        parts.add('全部处理完成');
      }
      notice = parts.join(' · ');
      if (errors.isNotEmpty) {
        error = errors.take(3).join('\n');
      }
      return notice;
    } catch (e) {
      error = '${action.label}失败：$e';
      return error;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// 兼容旧调用名。
  Future<String?> moveCurrentBatch() => processCurrentBatch();

  /// 不处理，直接把本批放入「已跳过」并进入下一批。
  void skipCurrentBatch() {
    final batch = currentBatch;
    if (batch.isEmpty) return;
    pending.removeRange(0, batch.length);
    skipped.addAll(batch);
    batchesSkipped++;
    excludedIds.clear();
    notice = pending.isEmpty
        ? '已跳过 ${batch.length} 个文件，全部处理完成'
        : '已跳过 ${batch.length} 个文件，进入第 ${batchesDone + 1} 批';
    notifyListeners();
  }

  /// 撤销最近一次批次（删除不可撤销；复制通过删除副本撤销）。
  Future<String> undoLastBatch() async {
    if (history.isEmpty) return '没有可撤销的批次';
    final record = history.last;
    if (record.action == BatchAction.delete) {
      return '删除操作无法撤销（Windows 可从回收站还原，Android 为永久删除）';
    }
    busy = true;
    notifyListeners();
    try {
      final List<FileEntry> entries;
      if (record.action == BatchAction.copy) {
        final copies = record.records
            .map((r) => FileEntry(
                  id: r.targetId,
                  name: r.finalName,
                  size: r.size,
                  createdAtMs: 0,
                  modifiedAtMs: 0,
                ))
            .toList();
        final res = await service.deleteFiles(copies);
        final deletedSet = res.deletedIds.toSet();
        entries = record.entries
            .where((e) => record.records.any(
                (r) => r.sourceId == e.id && deletedSet.contains(r.targetId)))
            .toList();
      } else {
        final restored = await service.restoreFiles(record.records);
        final byId = {for (final r in restored) r.sourceId: r};
        entries = <FileEntry>[];
        for (final entry in record.entries) {
          final r = byId[entry.id];
          if (r == null) continue;
          entries.add(FileEntry(
            id: r.targetId,
            name: r.finalName,
            size: entry.size,
            createdAtMs: entry.createdAtMs,
            modifiedAtMs: entry.modifiedAtMs,
            relativePath: entry.relativePath,
            parentId: r.sourceDir,
          ));
        }
      }
      pending.insertAll(0, entries);
      history.removeLast();
      notice = '已撤销第 ${record.batchNumber} 批（${record.action.label}），'
          '${entries.length} 个文件回到待处理队列';
      return notice!;
    } catch (e) {
      error = '撤销失败：$e';
      return error!;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// 把单个已跳过文件放回待处理队列。
  void restoreSkipped(FileEntry entry) {
    final idx = skipped.indexWhere((e) => e.id == entry.id);
    if (idx < 0) return;
    skipped.removeAt(idx);
    pending.add(entry);
    pending = sortEntries(pending, sortField, sortOrder);
    excludedIds.clear();
    notice = '已将「${entry.name}」放回待处理队列';
    notifyListeners();
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  void resetAll() {
    history.clear();
    skipped.clear();
    excludedIds.clear();
    loadSource();
  }
}
