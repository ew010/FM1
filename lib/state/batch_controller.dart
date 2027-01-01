import 'package:flutter/foundation.dart';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/platform/file_service.dart';
import 'package:batch_mover/state/command_store.dart';

/// 维护目录、排序、分批、处理（移动/复制/删除）、跳过与撤销的完整状态。
class BatchController extends ChangeNotifier {
  BatchController(this.service) : commandStore = CommandStore(service);

  final FileService service;
  final CommandStore commandStore;

  /// 由已保存命令累计的已处理批次数，用于跨会话延续批次号。
  int batchOffset = 0;

  /// 当前绑定的处理命令 id。
  String? activeCommandId;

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

  /// 当前批次执行进度，供界面显示进度条。
  int batchProgressDone = 0;
  int batchProgressTotal = 0;

  bool get isProcessingBatch => busy && batchProgressTotal > 0;
  double get batchProgress =>
      batchProgressTotal == 0 ? 0.0 : batchProgressDone / batchProgressTotal;

  /// 扫描到的文件总数：待处理 + 已跳过（含批内取消勾选与整批跳过）+ 已成功处理。
  /// 注意批内取消勾选的文件同时记在 [skipped] 与历史批次的 skippedEntries 中，
  /// 因此这里只统计一次 [skipped]，避免重复计数。
  int get totalDiscovered =>
      pending.length +
      skipped.length +
      history.fold<int>(0, (sum, r) => sum + r.entries.length);

  int get processedCount =>
      history.fold<int>(0, (sum, r) => sum + r.entries.length);

  /// 已经翻过去的批次数（含命令累计、已处理与已跳过），用于计算当前批次号。
  int get batchesDone => batchOffset + history.length + batchesSkipped;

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
    await commandStore.load();
    final saved = await service.loadSavedDirectories();
    sourceDir = saved.source;
    targetDir = saved.target;
    // 启动时若存在与当前目录匹配的命令，自动延续它的累计批次号。
    _bindMatchingCommand();
    notifyListeners();
    if (sourceDir != null) {
      await loadSource(showToast: false);
    }
  }

  void _bindMatchingCommand() {
    final src = sourceDir;
    if (src == null) return;
    for (final cmd in commandStore.commands) {
      if (cmd.sourceDir == src && cmd.targetDir == targetDir) {
        activeCommandId = cmd.id;
        batchOffset = cmd.batchCount;
        return;
      }
    }
  }

  /// 根据当前配置构造命令指纹与名称。
  String _currentCommandId() => ProcessCommand.fingerprint(
        sourceDir: sourceDir ?? '',
        targetDir: action == BatchAction.delete ? null : targetDir,
        action: action,
        sortField: sortField,
        sortOrder: sortOrder,
        batchSize: batchSize,
        conflictPolicy: conflictPolicy,
        includeSubfolders: includeSubfolders,
      );

  String _currentCommandName() {
    final src = displayName(sourceDir ?? '');
    final dst = displayName(targetDir ?? '');
    return action == BatchAction.delete
        ? '${action.label} · $src'
        : '$src → $dst · ${action.label}';
  }

  String displayName(String dirId) {
    if (dirId.isEmpty) return '未选择';
    final name = service.displayName(dirId);
    return name.isEmpty ? dirId : name;
  }

  /// 手动将当前配置保存为处理命令（不改变累计批次数）。
  Future<ProcessCommand?> saveCurrentCommand() async {
    final src = sourceDir;
    if (src == null) return null;
    final id = _currentCommandId();
    final existing = commandStore.commands
        .where((c) => c.id == id)
        .firstOrNull;
    final command = ProcessCommand(
      id: id,
      name: _currentCommandName(),
      sourceDir: src,
      targetDir: action == BatchAction.delete ? null : targetDir,
      action: action,
      sortField: sortField,
      sortOrder: sortOrder,
      batchSize: batchSize,
      conflictPolicy: conflictPolicy,
      includeSubfolders: includeSubfolders,
      batchCount: existing?.batchCount ?? batchOffset,
    );
    final saved = await commandStore.upsert(command);
    activeCommandId = saved.id;
    notice = '已保存处理命令「${saved.name}」';
    notifyListeners();
    return saved;
  }

  /// 一键应用已保存命令：填充全部配置并从累计批次的下一批继续。
  Future<void> applyCommand(ProcessCommand command) async {
    sourceDir = command.sourceDir;
    targetDir = command.targetDir;
    action = command.action;
    sortField = command.sortField;
    sortOrder = command.sortOrder;
    batchSize = command.batchSize;
    conflictPolicy = command.conflictPolicy;
    includeSubfolders = command.includeSubfolders;
    batchOffset = command.batchCount;
    activeCommandId = command.id;
    await service.saveDirectories(source: sourceDir, target: targetDir);
    await loadSource(showToast: false);
    notice = '已应用命令「${command.name}」，从第 ${batchesDone + 1} 批继续';
    notifyListeners();
  }

  /// 删除一条已保存命令。
  Future<void> removeCommand(String id) async {
    await commandStore.remove(id);
    if (activeCommandId == id) {
      activeCommandId = null;
      batchOffset = 0;
    }
    notice = '已删除处理命令';
    notifyListeners();
  }

  /// 重置当前命令的累计批次号，回到第 1 批并重新扫描。
  Future<void> resetBatchCount() async {
    final id = activeCommandId;
    if (id != null) {
      await commandStore.setBatchCount(id, 0);
    }
    batchOffset = 0;
    history.clear();
    batchesSkipped = 0;
    skipped.clear();
    excludedIds.clear();
    await loadSource(showToast: false);
    notice = '处理批次已重置，从第 1 批开始';
    notifyListeners();
  }

  /// 重置指定命令的累计批次号；若是当前命令则同步重置界面。
  Future<void> resetCommandBatch(String id) async {
    await commandStore.setBatchCount(id, 0);
    if (activeCommandId == id) {
      await resetBatchCount();
    } else {
      notice = '已重置该命令的处理批次';
      notifyListeners();
    }
  }

  /// 每翻过一批后自动保存/更新命令，并让累计批次号自动加一。
  Future<void> _recordCommandProgress() async {
    final src = sourceDir;
    if (src == null) return;
    final command = ProcessCommand(
      id: _currentCommandId(),
      name: _currentCommandName(),
      sourceDir: src,
      targetDir: action == BatchAction.delete ? null : targetDir,
      action: action,
      sortField: sortField,
      sortOrder: sortOrder,
      batchSize: batchSize,
      conflictPolicy: conflictPolicy,
      includeSubfolders: includeSubfolders,
      batchCount: batchesDone,
    );
    try {
      final saved = await commandStore.upsert(command);
      activeCommandId = saved.id;
    } catch (_) {
      // 命令保存失败不影响文件处理主流程。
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
    batchProgressDone = 0;
    batchProgressTotal = selected.length;
    notifyListeners();

    try {
      final records = <MoveRecord>[];
      final deletedIds = <String>[];
      final errors = <String>[];

      // 将本批拆成若干小段依次执行，每完成一段就刷新进度条。
      // 小批次逐文件更新，大批次最多分 20 段，兼顾进度反馈与调用开销。
      final step = selected.length <= 20 ? 1 : (selected.length / 20).ceil();
      for (var i = 0; i < selected.length; i += step) {
        final end = i + step < selected.length ? i + step : selected.length;
        final chunk = selected.sublist(i, end);
        try {
          switch (action) {
            case BatchAction.move:
              final res = await service.moveFiles(
                sourceDir: src!,
                targetDir: dst!,
                files: chunk,
                conflictPolicy: conflictPolicy,
              );
              records.addAll(res.moved);
              errors.addAll(res.errors);
              break;
            case BatchAction.copy:
              final res = await service.copyFiles(
                sourceDir: src!,
                targetDir: dst!,
                files: chunk,
                conflictPolicy: conflictPolicy,
              );
              records.addAll(res.moved);
              errors.addAll(res.errors);
              break;
            case BatchAction.delete:
              final res = await service.deleteFiles(chunk);
              deletedIds.addAll(res.deletedIds);
              errors.addAll(res.errors);
              break;
          }
        } catch (e) {
          // 单次调用异常时停止后续分段，避免重复弹错；已完成的文件仍计入历史。
          errors.add('${action.label}失败：$e');
          batchProgressDone = end;
          notifyListeners();
          break;
        }
        batchProgressDone = end;
        notifyListeners();
      }

      final succeededIds = action == BatchAction.delete
          ? deletedIds
          : records.map((r) => r.sourceId).toList();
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
          batchNumber: batchesDone + 1,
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
      await _recordCommandProgress();
      return notice;
    } catch (e) {
      error = '${action.label}失败：$e';
      return error;
    } finally {
      busy = false;
      batchProgressDone = 0;
      batchProgressTotal = 0;
      notifyListeners();
    }
  }

  /// 兼容旧调用名。
  Future<String?> moveCurrentBatch() => processCurrentBatch();

  /// 不处理，直接把本批放入「已跳过」并进入下一批（静默，不弹提示）。
  void skipCurrentBatch() {
    final batch = currentBatch;
    if (batch.isEmpty) return;
    pending.removeRange(0, batch.length);
    skipped.addAll(batch);
    batchesSkipped++;
    excludedIds.clear();
    notice = null;
    _recordCommandProgress();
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

  Future<void> resetAll() => resetBatchCount();
}
