import 'dart:convert';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/platform/file_service.dart';

/// 持久化管理「处理命令」列表：按配置指纹去重，记录每条命令的累计处理批次数。
class CommandStore {
  CommandStore(this.service);

  final FileService service;
  static const storageKey = 'fm1_saved_commands_v1';

  List<ProcessCommand> commands = <ProcessCommand>[];

  Future<void> load() async {
    final raw = await service.loadSetting(storageKey);
    if (raw == null || raw.isEmpty) {
      commands = <ProcessCommand>[];
      return;
    }
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      commands = decoded
          .whereType<Map<String, dynamic>>()
          .map(ProcessCommand.fromMap)
          .where((c) => c.id.isNotEmpty && c.sourceDir.isNotEmpty)
          .toList();
    } catch (_) {
      commands = <ProcessCommand>[];
    }
  }

  Future<void> _persist() async {
    await service.saveSetting(
      storageKey,
      jsonEncode(commands.map((c) => c.toMap()).toList()),
    );
  }

  /// 按配置指纹新增或更新命令；相同配置保留原有累计批次数。
  Future<ProcessCommand> upsert(ProcessCommand command) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final idx = commands.indexWhere((c) => c.id == command.id);
    final entry = ProcessCommand(
      id: command.id,
      name: command.name,
      sourceDir: command.sourceDir,
      targetDir: command.targetDir,
      action: command.action,
      sortField: command.sortField,
      sortOrder: command.sortOrder,
      batchSize: command.batchSize,
      conflictPolicy: command.conflictPolicy,
      includeSubfolders: command.includeSubfolders,
      batchCount: command.batchCount,
      updatedAt: now,
    );
    if (idx >= 0) {
      commands[idx] = entry;
      await _persist();
      return entry;
    }
    commands.insert(0, entry);
    await _persist();
    return entry;
  }

  Future<void> remove(String id) async {
    commands.removeWhere((c) => c.id == id);
    await _persist();
  }

  Future<void> setBatchCount(String id, int count) async {
    final idx = commands.indexWhere((c) => c.id == id);
    if (idx < 0) return;
    commands[idx].batchCount = count < 0 ? 0 : count;
    commands[idx].updatedAt = DateTime.now().millisecondsSinceEpoch;
    await _persist();
  }
}
