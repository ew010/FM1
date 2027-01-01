import 'dart:convert';
import 'dart:io';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/platform/file_service.dart';

/// Windows / Linux / macOS 文件系统实现，基于 dart:io。
class DesktopFileService extends FileService {
  DesktopFileService() {
    _settingsFile = File(_settingsPath);
    _extraFile = File(_settingsPath.replaceFirst('settings.json', 'settings_extra.json'));
  }

  late final File _settingsFile;
  late final File _extraFile;

  static String get _homeDir =>
      Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      Platform.environment['LOCALAPPDATA'] ??
      '.';

  static String get _settingsPath => joinPath(_homeDir, '.batch_mover', 'settings.json');

  @override
  bool get supportsCreationTime => Platform.isWindows;

  @override
  String displayName(String dirId) => dirId;

  @override
  Future<String?> pickDirectory({String? initialPath}) async {
    try {
      if (Platform.isWindows) {
        return await _pickWindowsDirectory(initialPath);
      }
      if (Platform.isMacOS) {
        final res = await Process.run('osascript', [
          '-e',
          'POSIX path of (choose folder with prompt "选择目录")',
        ]);
        final out = (res.stdout as String).trim();
        return out.isEmpty ? null : out;
      }
      return await _pickLinuxDirectory(initialPath);
    } catch (_) {
      return null;
    }
  }

  Future<String?> _pickWindowsDirectory(String? initialPath) async {
    final escaped = (initialPath ?? '').replaceAll("'", "''");
    final script = '''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
\$d = New-Object System.Windows.Forms.FolderBrowserDialog
\$d.Description = "选择目录"
\$d.ShowNewFolderButton = \$true
\$d.SelectedPath = '$escaped'
if (\$d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  Write-Output \$d.SelectedPath
}
''';
    final res = await Process.run('powershell.exe', [
      '-NoProfile',
      '-STA',
      '-WindowStyle',
      'Hidden',
      '-Command',
      script,
    ], stdoutEncoding: utf8);
    final out = (res.stdout as String).trim();
    return out.isEmpty ? null : out;
  }

  Future<String?> _pickLinuxDirectory(String? initialPath) async {
    final cmd = _which('zenity') != null
        ? 'zenity'
        : (_which('kdialog') != null ? 'kdialog' : null);
    if (cmd == null) return null;
    final args = cmd == 'zenity'
        ? ['--file-selection', '--directory', if (initialPath != null) '--filename=$initialPath']
        : ['--getexistingdirectory', initialPath ?? _homeDir];
    final res = await Process.run(cmd, args);
    final out = (res.stdout as String).trim();
    return out.isEmpty ? null : out;
  }

  static String? _which(String name) {
    final path = Platform.environment['PATH'] ?? '';
    for (final folder in path.split(Platform.isWindows ? ';' : ':')) {
      if (File(joinPath(folder, name)).existsSync()) return folder;
    }
    return null;
  }

  @override
  Future<List<FileEntry>> listFiles(String dirId, {required bool recursive}) async {
    final dir = Directory(dirId);
    if (!dir.existsSync()) {
      throw FileSystemException('目录不存在或无法访问', dirId);
    }
    final result = <FileEntry>[];
    await for (final entity in dir.list(recursive: recursive, followLinks: false)) {
      if (entity is! File) continue;
      FileStat stat;
      try {
        stat = entity.statSync();
      } catch (_) {
        continue;
      }
      // Windows 上 FileStat.changed 即创建时间；其他平台退化为修改时间。
      final createdMs = Platform.isWindows
          ? (stat.changed.millisecondsSinceEpoch > 0
              ? stat.changed.millisecondsSinceEpoch
              : stat.modified.millisecondsSinceEpoch)
          : stat.modified.millisecondsSinceEpoch;
      final relative = recursive
          ? entity.path
              .replaceFirst(dir.path.replaceFirst(RegExp(r'[\\/]+$'), ''), '')
              .replaceFirst(RegExp(r'^[\\/]+'), '')
          : '';
      result.add(FileEntry(
        id: entity.absolute.path,
        name: _baseName(entity.path),
        size: stat.size,
        createdAtMs: createdMs,
        modifiedAtMs: stat.modified.millisecondsSinceEpoch,
        relativePath: relative,
        parentId: dir.absolute.path,
      ));
    }
    return result;
  }

  @override
  Future<MoveBatchResult> moveFiles({
    required String sourceDir,
    required String targetDir,
    required List<FileEntry> files,
    required ConflictPolicy conflictPolicy,
  }) async {
    final target = Directory(targetDir);
    if (!target.existsSync()) {
      return MoveBatchResult(
        const [],
        ['目标目录不存在或无法访问：$targetDir'],
      );
    }
    final moved = <MoveRecord>[];
    final errors = <String>[];
    final usedNames = <String>{
      ...target.listSync(followLinks: false).map((e) => _baseName(e.path)),
    };

    for (final entry in files) {
      try {
        final sourceFile = File(entry.id);
        if (!sourceFile.existsSync()) {
          errors.add('源文件已不存在：${sourceFile.path.split(RegExp(r'[\\/]')).last}');
          continue;
        }
        final originalName = _baseName(sourceFile.path);
        String finalName = originalName;
        if (usedNames.contains(finalName)) {
          if (conflictPolicy == ConflictPolicy.skip) {
            continue;
          }
          finalName = _uniqueName(originalName, usedNames);
        }
        usedNames.add(finalName);
        final destPath = joinPath(targetDir, finalName);
        final size = sourceFile.statSync().size;
        _moveFile(sourceFile.path, destPath);
        moved.add(MoveRecord(
          sourceId: sourceFile.path,
          targetId: destPath,
          originalName: originalName,
          finalName: finalName,
          size: size,
          sourceDir: sourceDir,
          targetDir: targetDir,
        ));
      } catch (e) {
        errors.add('移动失败：$e');
      }
    }
    return MoveBatchResult(moved, errors);
  }

  void _moveFile(String sourcePath, String destPath) {
    try {
      File(sourcePath).renameSync(destPath);
    } on FileSystemException {
      // 跨磁盘分区时 rename 会失败，退化为复制 + 删除。
      File(sourcePath).copySync(destPath);
      File(sourcePath).deleteSync();
    }
  }

  @override
  Future<MoveBatchResult> copyFiles({
    required String sourceDir,
    required String targetDir,
    required List<FileEntry> files,
    required ConflictPolicy conflictPolicy,
  }) async {
    final target = Directory(targetDir);
    if (!target.existsSync()) {
      return MoveBatchResult(
        const [],
        ['目标目录不存在或无法访问：$targetDir'],
      );
    }
    final copied = <MoveRecord>[];
    final errors = <String>[];
    final usedNames = <String>{
      ...target.listSync(followLinks: false).map((e) => _baseName(e.path)),
    };

    for (final entry in files) {
      try {
        final sourceFile = File(entry.id);
        if (!sourceFile.existsSync()) {
          errors.add('源文件已不存在：${entry.name}');
          continue;
        }
        final originalName = _baseName(sourceFile.path);
        String finalName = originalName;
        if (usedNames.contains(finalName)) {
          if (conflictPolicy == ConflictPolicy.skip) continue;
          finalName = _uniqueName(originalName, usedNames);
        }
        usedNames.add(finalName);
        final destPath = joinPath(targetDir, finalName);
        final size = sourceFile.statSync().size;
        sourceFile.copySync(destPath);
        copied.add(MoveRecord(
          sourceId: sourceFile.path,
          targetId: destPath,
          originalName: originalName,
          finalName: finalName,
          size: size,
          sourceDir: sourceDir,
          targetDir: targetDir,
        ));
      } catch (e) {
        errors.add('复制失败：$e');
      }
    }
    return MoveBatchResult(copied, errors);
  }

  @override
  Future<DeleteBatchResult> deleteFiles(List<FileEntry> files) async {
    final existing = <File>[];
    final errors = <String>[];
    for (final entry in files) {
      final file = File(entry.id);
      if (!file.existsSync()) {
        errors.add('文件已不存在：${entry.name}');
        continue;
      }
      existing.add(file);
    }
    if (Platform.isWindows && existing.isNotEmpty) {
      await _sendToRecycleBinWindows(existing.map((f) => f.path).toList());
    }
    final deleted = <String>[];
    for (final file in existing) {
      try {
        if (file.existsSync()) file.deleteSync();
        deleted.add(file.path);
      } catch (e) {
        errors.add('删除失败：${_baseName(file.path)} · $e');
      }
    }
    return DeleteBatchResult(deleted, errors);
  }

  /// Windows 上把文件移入回收站；失败或未处理的文件随后由 deleteSync 兜底。
  Future<void> _sendToRecycleBinWindows(List<String> paths) async {
    for (var start = 0; start < paths.length; start += 80) {
      final chunk = paths.skip(start).take(80).toList();
      final listLiteral = chunk
          .map((p) => "'${p.replaceAll("'", "''")}'")
          .join(',');
      final script = '''
Add-Type -AssemblyName Microsoft.VisualBasic
foreach (\$p in @($listLiteral)) {
  if (Test-Path -LiteralPath \$p -PathType Leaf) {
    try {
      [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
        \$p,
        [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
        [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin)
    } catch {}
  }
}
''';
      try {
        await Process.run('powershell.exe', [
          '-NoProfile',
          '-STA',
          '-WindowStyle',
          'Hidden',
          '-Command',
          script,
        ], stdoutEncoding: utf8);
      } catch (_) {
        // 回收站失败时交由 deleteSync 兜底
      }
    }
  }

  @override
  Future<List<MoveRecord>> restoreFiles(List<MoveRecord> records) async {
    final restored = <MoveRecord>[];
    for (final record in records.reversed) {
      try {
        final sourceDir = Directory(record.sourceDir);
        if (!sourceDir.existsSync()) continue;
        final current = File(record.targetId);
        if (!current.existsSync()) continue;
        final existing = <String>{
          ...sourceDir.listSync(followLinks: false).map((e) => _baseName(e.path)),
        };
        var name = record.originalName;
        if (existing.contains(name)) {
          name = _uniqueName(name, existing);
        }
        final destPath = joinPath(record.sourceDir, name);
        _moveFile(current.path, destPath);
        restored.add(MoveRecord(
          sourceId: record.sourceId,
          targetId: destPath,
          originalName: record.originalName,
          finalName: name,
          size: record.size,
          sourceDir: record.sourceDir,
          targetDir: record.targetDir,
        ));
      } catch (_) {
        // 单个文件撤销失败则跳过，其余继续。
      }
    }
    return restored;
  }

  static String _baseName(String path) =>
      path.replaceFirst(RegExp(r'[\\/]+$'), '').split(RegExp(r'[\\/]')).last;

  static String _uniqueName(String name, Set<String> used) {
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    for (var i = 1; i < 100000; i++) {
      final candidate = '$stem ($i)$ext';
      if (!used.contains(candidate)) return candidate;
    }
    return '${stem}_${DateTime.now().microsecondsSinceEpoch}$ext';
  }

  static String joinPath(String parent, [String? child, String? grandChild]) {
    var result = parent.replaceAll(r'\\', '/').replaceFirst(RegExp(r'/$'), '');
    if (child != null && child.isNotEmpty) result = '$result/${child.replaceAll(r'\\', '/')}';
    if (grandChild != null && grandChild.isNotEmpty) {
      result = '$result/${grandChild.replaceAll(r'\\', '/')}';
    }
    return Platform.isWindows ? result.replaceAll('/', r'\\') : result;
  }

  @override
  Future<SavedDirectories> loadSavedDirectories() async {
    try {
      if (!_settingsFile.existsSync()) return const SavedDirectories(null, null);
      final map = jsonDecode(_settingsFile.readAsStringSync()) as Map<String, dynamic>;
      return SavedDirectories(map['source'] as String?, map['target'] as String?);
    } catch (_) {
      return const SavedDirectories(null, null);
    }
  }

  @override
  Future<void> saveDirectories({String? source, String? target}) async {
    try {
      final saved = await loadSavedDirectories();
      final map = {
        'source': source ?? saved.source,
        'target': target ?? saved.target,
      };
      _settingsFile.parent.createSync(recursive: true);
      _settingsFile.writeAsStringSync(jsonEncode(map));
    } catch (_) {
      // 设置保存失败不影响主流程。
    }
  }

  @override
  Future<String?> loadSetting(String key) async {
    try {
      if (!_extraFile.existsSync()) return null;
      final map = jsonDecode(_extraFile.readAsStringSync()) as Map<String, dynamic>;
      return map[key] as String?;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveSetting(String key, String? value) async {
    try {
      final map = <String, dynamic>{};
      if (_extraFile.existsSync()) {
        final decoded = jsonDecode(_extraFile.readAsStringSync());
        if (decoded is Map<String, dynamic>) map.addAll(decoded);
      }
      if (value == null) {
        map.remove(key);
      } else {
        map[key] = value;
      }
      _extraFile.parent.createSync(recursive: true);
      _extraFile.writeAsStringSync(jsonEncode(map));
    } catch (_) {
      // 设置保存失败不影响主流程。
    }
  }
}
