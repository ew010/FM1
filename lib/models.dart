import 'package:flutter/material.dart';

/// 排序字段。
enum SortField {
  name('文件名'),
  created('创建时间'),
  size('文件大小');

  const SortField(this.label);
  final String label;
}

/// 排序方向。
enum SortOrder {
  ascending('升序'),
  descending('降序');

  const SortOrder(this.label);
  final String label;
}

/// 目标目录出现同名文件时的处理策略。
enum ConflictPolicy {
  rename('自动改名'),
  skip('跳过该文件');

  const ConflictPolicy(this.label);
  final String label;
}

/// 批次处理动作。
enum BatchAction {
  move('移动', Icons.move_down_rounded, Color(0xFF4F46E5)),
  copy('复制', Icons.copy_all_rounded, Color(0xFF0284C7)),
  delete('删除', Icons.delete_outline_rounded, Color(0xFFDC2626));

  const BatchAction(this.label, this.icon, this.color);
  final String label;
  final IconData icon;
  final Color color;
}

/// 删除批次结果。
class DeleteBatchResult {
  const DeleteBatchResult(this.deletedIds, [this.errors = const []]);

  final List<String> deletedIds;
  final List<String> errors;
}

/// 一条待处理文件记录。
///
/// [id] 在桌面端是绝对路径，在 Android SAF 下是 document Uri。
class FileEntry {
  const FileEntry({
    required this.id,
    required this.name,
    required this.size,
    required this.createdAtMs,
    required this.modifiedAtMs,
    this.relativePath = '',
    this.parentId,
  });

  final String id;
  final String name;
  final int size;
  final int createdAtMs;
  final int modifiedAtMs;
  final String relativePath;
  /// 文件所在父目录标识（Android SAF 移动时需要）。
  final String? parentId;

  String get formattedSize => formatBytes(size);

  /// 手机窄屏使用的精简时间（月-日 时:分），避免挤占文件名空间。
  String get formattedShortTime {
    final ms = createdAtMs > 0 ? createdAtMs : modifiedAtMs;
    if (ms <= 0) return '未知';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}';
  }

  String get formattedTime {
    final ms = createdAtMs > 0 ? createdAtMs : modifiedAtMs;
    if (ms <= 0) return '未知';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${dt.year.toString().padLeft(4, '0')}-'
        '${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}';
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'size': size,
        'createdAtMs': createdAtMs,
        'modifiedAtMs': modifiedAtMs,
        'relativePath': relativePath,
        'parentId': parentId,
      };

  factory FileEntry.fromMap(Map<dynamic, dynamic> map) => FileEntry(
        id: map['id'] as String,
        name: map['name'] as String,
        size: (map['size'] as num?)?.toInt() ?? 0,
        createdAtMs: (map['createdAtMs'] as num?)?.toInt() ?? 0,
        modifiedAtMs: (map['modifiedAtMs'] as num?)?.toInt() ?? 0,
        relativePath: (map['relativePath'] as String?) ?? '',
        parentId: map['parentId'] as String?,
      );
}

/// 单个文件的移动结果。
class MoveRecord {
  const MoveRecord({
    required this.sourceId,
    required this.targetId,
    required this.originalName,
    required this.finalName,
    required this.size,
    required this.sourceDir,
    required this.targetDir,
  });

  final String sourceId;
  final String targetId;
  final String originalName;
  final String finalName;
  final int size;
  final String sourceDir;
  final String targetDir;

  bool get wasRenamed => originalName != finalName;

  Map<String, dynamic> toMap() => {
        'sourceId': sourceId,
        'targetId': targetId,
        'originalName': originalName,
        'finalName': finalName,
        'size': size,
        'sourceDir': sourceDir,
        'targetDir': targetDir,
      };

  factory MoveRecord.fromMap(Map<dynamic, dynamic> map) => MoveRecord(
        sourceId: map['sourceId'] as String,
        targetId: map['targetId'] as String,
        originalName: map['originalName'] as String,
        finalName: map['finalName'] as String,
        size: (map['size'] as num?)?.toInt() ?? 0,
        sourceDir: map['sourceDir'] as String,
        targetDir: map['targetDir'] as String,
      );
}

/// 一批移动的结果。
class MoveBatchResult {
  const MoveBatchResult(this.moved, [this.errors = const []]);

  final List<MoveRecord> moved;
  final List<String> errors;
}

/// 一次批次处理的历史记录，用于展示与撤销。
class BatchRecord {
  BatchRecord({
    required this.batchNumber,
    required this.action,
    required this.sourceDir,
    required this.targetDir,
    required this.records,
    required this.entries,
    required this.skippedEntries,
    required this.timestamp,
  });

  final int batchNumber;
  final BatchAction action;
  final String sourceDir;
  final String targetDir;
  final List<MoveRecord> records;
  final List<FileEntry> entries;
  final List<FileEntry> skippedEntries;
  final DateTime timestamp;
}

/// 对文件列表应用排序。
///
/// 文件名使用自然排序（数字按数值比较，如 file2 < file10）。
List<FileEntry> sortEntries(
  List<FileEntry> entries,
  SortField field,
  SortOrder order,
) {
  final sorted = List<FileEntry>.from(entries);
  int compare(FileEntry a, FileEntry b) {
    switch (field) {
      case SortField.name:
        return compareNatural(a.name.toLowerCase(), b.name.toLowerCase());
      case SortField.created:
        final ta = a.createdAtMs > 0 ? a.createdAtMs : a.modifiedAtMs;
        final tb = b.createdAtMs > 0 ? b.createdAtMs : b.modifiedAtMs;
        return ta.compareTo(tb);
      case SortField.size:
        return a.size.compareTo(b.size);
    }
  }

  sorted.sort((a, b) {
    final c = compare(a, b);
    if (c != 0) return order == SortOrder.ascending ? c : -c;
    return compareNatural(a.name.toLowerCase(), b.name.toLowerCase());
  });
  return sorted;
}

/// 自然排序：把连续数字作为整数比较。
int compareNatural(String a, String b) {
  var i = 0;
  var j = 0;
  while (i < a.length && j < b.length) {
    final ca = a.codeUnitAt(i);
    final cb = b.codeUnitAt(j);
    final da = ca >= 48 && ca <= 57;
    final db = cb >= 48 && cb <= 57;
    if (da && db) {
      var startA = i;
      var startB = j;
      while (i < a.length && a.codeUnitAt(i) >= 48 && a.codeUnitAt(i) <= 57) {
        i++;
      }
      while (j < b.length && b.codeUnitAt(j) >= 48 && b.codeUnitAt(j) <= 57) {
        j++;
      }
      final numA = BigInt.tryParse(a.substring(startA, i)) ?? BigInt.zero;
      final numB = BigInt.tryParse(b.substring(startB, j)) ?? BigInt.zero;
      final cmp = numA.compareTo(numB);
      if (cmp != 0) return cmp;
      continue;
    }
    if (ca != cb) return ca.compareTo(cb);
    i++;
    j++;
  }
  return a.length.compareTo(b.length);
}

/// 可浏览的存储卷（内部存储 / 外置 SD 卡）。
class StorageVolume {
  const StorageVolume({
    required this.label,
    required this.path,
    required this.removable,
  });

  final String label;
  final String path;
  final bool removable;

  factory StorageVolume.fromMap(Map<dynamic, dynamic> map) => StorageVolume(
        label: map['label'] as String? ?? '存储设备',
        path: map['path'] as String? ?? '',
        removable: map['removable'] == true,
      );
}

/// 目录浏览对话框中的子目录条目。
class SubDirectory {
  const SubDirectory({required this.name, required this.path});

  final String name;
  final String path;

  factory SubDirectory.fromMap(Map<dynamic, dynamic> map) => SubDirectory(
        name: map['name'] as String? ?? '',
        path: map['path'] as String? ?? '',
      );
}

/// 子目录列举结果，[readable] 为 false 表示无权限读取。
class SubDirectoryResult {
  const SubDirectoryResult({required this.readable, required this.dirs});

  final bool readable;
  final List<SubDirectory> dirs;

  factory SubDirectoryResult.fromMap(Map<dynamic, dynamic> map) =>
      SubDirectoryResult(
        readable: map['readable'] == true,
        dirs: (map['dirs'] as List<dynamic>? ?? [])
            .whereType<Map<dynamic, dynamic>>()
            .map(SubDirectory.fromMap)
            .toList(),
      );
}

/// 保存下来的「处理命令」：一键恢复全部配置，并记录累计已处理批次数。
class ProcessCommand {
  ProcessCommand({
    required this.id,
    required this.name,
    required this.sourceDir,
    this.targetDir,
    required this.action,
    required this.sortField,
    required this.sortOrder,
    required this.batchSize,
    required this.conflictPolicy,
    required this.includeSubfolders,
    this.batchCount = 0,
    this.updatedAt = 0,
  });

  final String id;
  final String name;
  final String sourceDir;
  final String? targetDir;
  final BatchAction action;
  final SortField sortField;
  final SortOrder sortOrder;
  final int batchSize;
  final ConflictPolicy conflictPolicy;
  final bool includeSubfolders;

  /// 该命令累计已翻过的批次数；下次点击命令时从 batchCount + 1 批继续。
  int batchCount;
  int updatedAt;

  /// 根据配置生成稳定 id，用于自动保存时去重。
  static String fingerprint({
    required String sourceDir,
    String? targetDir,
    required BatchAction action,
    required SortField sortField,
    required SortOrder sortOrder,
    required int batchSize,
    required ConflictPolicy conflictPolicy,
    required bool includeSubfolders,
  }) =>
      [
        sourceDir,
        targetDir ?? '',
        action.name,
        sortField.name,
        sortOrder.name,
        '$batchSize',
        conflictPolicy.name,
        includeSubfolders ? '1' : '0',
      ].join('|');

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'sourceDir': sourceDir,
        'targetDir': targetDir,
        'action': action.name,
        'sortField': sortField.name,
        'sortOrder': sortOrder.name,
        'batchSize': batchSize,
        'conflictPolicy': conflictPolicy.name,
        'includeSubfolders': includeSubfolders,
        'batchCount': batchCount,
        'updatedAt': updatedAt,
      };

  factory ProcessCommand.fromMap(Map<dynamic, dynamic> map) => ProcessCommand(
        id: map['id'] as String? ?? '',
        name: map['name'] as String? ?? '处理命令',
        sourceDir: map['sourceDir'] as String? ?? '',
        targetDir: map['targetDir'] as String?,
        action: BatchAction.values.firstWhere(
          (v) => v.name == map['action'],
          orElse: () => BatchAction.move,
        ),
        sortField: SortField.values.firstWhere(
          (v) => v.name == map['sortField'],
          orElse: () => SortField.name,
        ),
        sortOrder: SortOrder.values.firstWhere(
          (v) => v.name == map['sortOrder'],
          orElse: () => SortOrder.ascending,
        ),
        batchSize: (map['batchSize'] as num?)?.toInt() ?? 20,
        conflictPolicy: ConflictPolicy.values.firstWhere(
          (v) => v.name == map['conflictPolicy'],
          orElse: () => ConflictPolicy.rename,
        ),
        includeSubfolders: map['includeSubfolders'] == true,
        batchCount: (map['batchCount'] as num?)?.toInt() ?? 0,
        updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
      );
}
