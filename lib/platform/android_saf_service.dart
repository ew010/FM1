import 'package:flutter/services.dart';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/platform/file_service.dart';

/// Android Storage Access Framework 实现，通过 MethodChannel 调用宿主 Activity。
class AndroidSafService implements FileService {
  static const MethodChannel _channel = MethodChannel('batch_mover/files');

  @override
  bool get supportsCreationTime => false;

  @override
  bool get supportsInAppPicker => true;

  @override
  Future<bool> hasFullStorageAccess() async =>
      await _channel.invokeMethod<bool>('hasFullStorageAccess') ?? false;

  @override
  Future<void> requestFullStorageAccess() async {
    await _channel.invokeMethod('requestFullStorageAccess');
  }

  @override
  Future<List<StorageVolume>> listStorageVolumes() async {
    final raw = await _channel.invokeListMethod<dynamic>('listStorageVolumes');
    return (raw ?? [])
        .whereType<Map<dynamic, dynamic>>()
        .map(StorageVolume.fromMap)
        .toList();
  }

  @override
  Future<SubDirectoryResult> listSubDirectories(String path) async {
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'listSubDirs',
      {'path': path},
    );
    if (raw == null) return const SubDirectoryResult(readable: false, dirs: []);
    return SubDirectoryResult.fromMap(raw);
  }

  @override
  Future<bool> isDirectoryWritable(String path) async =>
      await _channel.invokeMethod<bool>('checkDirWritable', {'path': path}) ?? false;

  @override
  String displayName(String dirId) {
    if (dirId.startsWith('/')) {
      const internal = '/storage/emulated/0';
      if (dirId == internal) return '内部存储';
      if (dirId.startsWith('$internal/')) {
        return '内部存储/${dirId.substring(internal.length + 1)}';
      }
      return dirId;
    }
    // SAF tree Uri 形如 content://.../tree/primary%3ADownload
    final decoded = Uri.tryParse(dirId)?.pathSegments.isNotEmpty == true
        ? Uri.parse(dirId).pathSegments.last
        : dirId;
    final colon = decoded.lastIndexOf(':');
    if (colon >= 0 && colon < decoded.length - 1) {
      return decoded.substring(colon + 1).replaceAll('/', ' › ');
    }
    return decoded.isEmpty ? '已授权目录' : decoded;
  }

  @override
  Future<String?> pickDirectory({String? initialPath}) async {
    return await _channel.invokeMethod<String>('pickDirectory');
  }

  @override
  Future<List<FileEntry>> listFiles(String dirId, {required bool recursive}) async {
    final raw = await _channel.invokeListMethod<dynamic>(
      'listFiles',
      {'dir': dirId, 'recursive': recursive},
    );
    if (raw == null) return const [];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map(FileEntry.fromMap)
        .toList(growable: true);
  }

  @override
  Future<MoveBatchResult> moveFiles({
    required String sourceDir,
    required String targetDir,
    required List<FileEntry> files,
    required ConflictPolicy conflictPolicy,
  }) async {
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'moveFiles',
      {
        'sourceDir': sourceDir,
        'targetDir': targetDir,
        'files': files.map((f) => f.toMap()).toList(),
        'conflictPolicy': conflictPolicy == ConflictPolicy.rename ? 'rename' : 'skip',
      },
    );
    if (raw == null) return const MoveBatchResult([]);
    final moved = (raw['moved'] as List<dynamic>? ?? [])
        .whereType<Map<dynamic, dynamic>>()
        .map(MoveRecord.fromMap)
        .toList();
    final errors = (raw['errors'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toList();
    return MoveBatchResult(moved, errors);
  }

  @override
  Future<MoveBatchResult> copyFiles({
    required String sourceDir,
    required String targetDir,
    required List<FileEntry> files,
    required ConflictPolicy conflictPolicy,
  }) async {
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'copyFiles',
      {
        'targetDir': targetDir,
        'files': files.map((f) => f.toMap()).toList(),
        'conflictPolicy': conflictPolicy == ConflictPolicy.rename ? 'rename' : 'skip',
      },
    );
    if (raw == null) return const MoveBatchResult([]);
    final copied = (raw['moved'] as List<dynamic>? ?? [])
        .whereType<Map<dynamic, dynamic>>()
        .map(MoveRecord.fromMap)
        .toList();
    final errors = (raw['errors'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toList();
    return MoveBatchResult(copied, errors);
  }

  @override
  Future<DeleteBatchResult> deleteFiles(List<FileEntry> files) async {
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'deleteFiles',
      {'ids': files.map((f) => f.id).toList()},
    );
    if (raw == null) return const DeleteBatchResult([]);
    final deleted = (raw['deletedIds'] as List<dynamic>? ?? []).cast<String>();
    final errors = (raw['errors'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toList();
    return DeleteBatchResult(deleted.toList(), errors);
  }

  @override
  Future<List<MoveRecord>> restoreFiles(List<MoveRecord> records) async {
    final raw = await _channel.invokeListMethod<dynamic>(
      'restoreFiles',
      {'records': records.map((r) => r.toMap()).toList()},
    );
    if (raw == null) return const [];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map(MoveRecord.fromMap)
        .toList();
  }

  @override
  Future<SavedDirectories> loadSavedDirectories() async {
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'loadSavedDirectories',
    );
    return SavedDirectories(
      raw?['source'] as String?,
      raw?['target'] as String?,
    );
  }

  @override
  Future<void> saveDirectories({String? source, String? target}) async {
    await _channel.invokeMethod('saveDirectories', {
      'source': source,
      'target': target,
    });
  }

  @override
  Future<String?> loadSetting(String key) async {
    final raw = await _channel.invokeMethod<String>('loadSetting', {'key': key});
    return raw;
  }

  @override
  Future<void> saveSetting(String key, String? value) async {
    await _channel.invokeMethod('saveSetting', {'key': key, 'value': value});
  }
}
