import 'dart:io';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/platform/android_saf_service.dart';
import 'package:batch_mover/platform/desktop_file_service.dart';

/// 跨平台文件操作抽象。
///
/// 桌面端（Windows/Linux/macOS）使用 dart:io；
/// Android 端通过 MethodChannel 提供 SAF 与「所有文件访问权限」双模式。
abstract class FileService {
  /// 当前平台能否提供真实的文件创建时间。
  bool get supportsCreationTime;

  /// 弹出系统目录选择器，返回目录标识（桌面为路径，Android 为 tree Uri）。
  Future<String?> pickDirectory({String? initialPath});

  /// 读取目录中的文件（不含子目录本身），[recursive] 为 true 时递归子目录。
  Future<List<FileEntry>> listFiles(String dirId, {required bool recursive});

  /// 将 [files] 从 [sourceDir] 移动到 [targetDir]。
  Future<MoveBatchResult> moveFiles({
    required String sourceDir,
    required String targetDir,
    required List<FileEntry> files,
    required ConflictPolicy conflictPolicy,
  });

  /// 将 [files] 从 [sourceDir] 复制到 [targetDir]，不改动源文件。
  /// 返回的记录中 [MoveRecord.targetId] 为新建副本的标识。
  Future<MoveBatchResult> copyFiles({
    required String sourceDir,
    required String targetDir,
    required List<FileEntry> files,
    required ConflictPolicy conflictPolicy,
  });

  /// 删除 [files]；桌面端优先移入回收站，Android SAF 为永久删除。
  Future<DeleteBatchResult> deleteFiles(List<FileEntry> files);

  /// 撤销一批移动，把文件移回原目录，返回实际恢复结果。
  Future<List<MoveRecord>> restoreFiles(List<MoveRecord> records);

  /// 目录的可读显示名称。
  String displayName(String dirId);

  /// 读取上次保存的源/目标目录。
  Future<SavedDirectories> loadSavedDirectories();

  /// 保存源/目标目录以便下次启动恢复。
  Future<void> saveDirectories({String? source, String? target});

  /// 读取任意持久化字符串设置（用于保存处理命令等）。
  Future<String?> loadSetting(String key) async => null;

  /// 保存任意持久化字符串设置；[value] 为 null 时删除。
  Future<void> saveSetting(String key, String? value) async {}

  /// 是否支持 App 内目录浏览（Android 文件模式）。
  bool get supportsInAppPicker => false;

  /// 是否已具备应用内浏览与直接文件操作所需权限。
  Future<bool> hasFullStorageAccess() async => true;

  /// 引导用户授予所需权限。
  Future<void> requestFullStorageAccess() async {}

  /// 获取可浏览的存储卷（内部存储 / 外置 SD 卡）。
  Future<List<StorageVolume>> listStorageVolumes() =>
      throw UnimplementedError('listStorageVolumes');

  /// 列出某目录下的子目录。
  Future<SubDirectoryResult> listSubDirectories(String path) =>
      throw UnimplementedError('listSubDirectories');

  /// 检测某目录是否可写（Android 文件模式使用实际写入探测）。
  Future<bool> isDirectoryWritable(String path) async => true;
}

class SavedDirectories {
  const SavedDirectories(this.source, this.target);

  final String? source;
  final String? target;
}

FileService createFileService() {
  if (Platform.isAndroid) return AndroidSafService();
  return DesktopFileService();
}
