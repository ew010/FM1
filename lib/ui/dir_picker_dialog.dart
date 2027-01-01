import 'package:flutter/material.dart';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/platform/file_service.dart';

/// 应用内目录浏览对话框（Android 文件模式，交互参考 FTP1 的目录选择器）：
/// 顶部切换「内部存储 / 外置存储卡」，逐级进入子目录，可直接选择当前目录。
Future<String?> showInAppDirPicker(
  BuildContext context,
  FileService service, {
  String? initialPath,
  bool requireWritable = false,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DirPickerDialog(
      service: service,
      initialPath: initialPath,
      requireWritable: requireWritable,
    ),
  );
}

class _DirPickerDialog extends StatefulWidget {
  const _DirPickerDialog({
    required this.service,
    this.initialPath,
    this.requireWritable = false,
  });

  final FileService service;
  final String? initialPath;
  final bool requireWritable;

  @override
  State<_DirPickerDialog> createState() => _DirPickerDialogState();
}

class _DirPickerDialogState extends State<_DirPickerDialog> {
  bool _loading = true;
  bool _checkingWrite = false;
  bool _hasAccess = false;
  bool _readable = false;
  String? _error;
  String _current = '';
  List<StorageVolume> _volumes = [];
  List<SubDirectory> _dirs = [];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    setState(() => _loading = true);
    try {
      final access = await widget.service.hasFullStorageAccess();
      if (!mounted) return;
      if (!access) {
        setState(() {
          _hasAccess = false;
          _loading = false;
        });
        return;
      }
      final volumes = await widget.service.listStorageVolumes();
      if (!mounted) return;
      _volumes = volumes;
      final initial = widget.initialPath;
      String start;
      if (initial != null &&
          initial.startsWith('/') &&
          volumes.any((v) => _isSameOrInside(initial, v.path))) {
        start = initial;
      } else if (volumes.isNotEmpty) {
        start = volumes.first.path;
      } else {
        start = '';
      }
      _hasAccess = true;
      await _loadDir(start);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '初始化目录失败：$e';
        _loading = false;
      });
    }
  }

  Future<void> _loadDir(String path) async {
    if (path.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.service.listSubDirectories(path);
      if (!mounted) return;
      setState(() {
        _current = path;
        _dirs = res.dirs;
        _readable = res.readable;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _current = path;
        _dirs = const [];
        _readable = false;
        _error = '无法读取目录：$e';
        _loading = false;
      });
    }
  }

  String? get _activeVolumePath {
    for (final v in _volumes) {
      if (_isSameOrInside(_current, v.path)) return v.path;
    }
    return null;
  }

  String? get _parentPath {
    final active = _activeVolumePath;
    if (active == null || _current == active) return null;
    final idx = _current.lastIndexOf('/');
    if (idx <= 0) return active;
    final parent = _current.substring(0, idx);
    return _isSameOrInside(parent, active) ? parent : active;
  }

  static bool _isSameOrInside(String path, String root) =>
      path == root || path.startsWith('$root/');

  String _displayPath(String path) {
    const internal = '/storage/emulated/0';
    if (path == internal) return '内部存储';
    if (path.startsWith('$internal/')) {
      return '内部存储/${path.substring(internal.length + 1)}';
    }
    return path;
  }

  Future<void> _requestAccess() async {
    try {
      await widget.service.requestFullStorageAccess();
      if (!mounted) return;
      // 从系统设置返回时重新检测授权状态
      await Future<void>.delayed(const Duration(milliseconds: 800));
      if (mounted) await _init();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '无法打开权限设置：$e');
    }
  }

  Future<void> _useSystemPicker() async {
    final picked = await widget.service.pickDirectory(initialPath: _current);
    if (!mounted) return;
    Navigator.of(context).pop(picked);
  }

  Future<void> _confirmSelect() async {
    if (widget.requireWritable) {
      setState(() => _checkingWrite = true);
      bool writable;
      try {
        writable = await widget.service.isDirectoryWritable(_current);
      } catch (_) {
        writable = false;
      }
      if (!mounted) return;
      setState(() => _checkingWrite = false);
      if (!writable) {
        await _showNotWritableDialog();
        return;
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop(_current);
  }

  Future<void> _showNotWritableDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('该目录不可写'),
        content: Text(
          '无法向「${_displayPath(_current)}」写入文件。'
          '部分 Android 版本会限制 App 直接写入内部存储目录，'
          '推荐使用系统目录选择器授权该目录后再执行复制/移动。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('返回'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              Navigator.of(context).pop(_current);
            },
            child: const Text('仍然选择'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _useSystemPicker();
            },
            icon: const Icon(Icons.folder_shared_outlined, size: 18),
            label: const Text('系统选择器'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: MediaQuery.of(context).size.height - 80,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 14, 12),
              child: Row(
                children: [
                  Icon(Icons.folder_open_rounded,
                      color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Text('选择目录', style: theme.textTheme.titleLarge),
                  const Spacer(),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            if (!_hasAccess) _buildPermissionHint(theme) else _buildBrowser(theme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPermissionHint(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.amber.shade50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.amber.shade200),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_open_rounded, color: Colors.amber.shade800),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('需要存储访问权限',
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Colors.amber.shade900)),
                      const SizedBox(height: 4),
                      Text(
                        'Android 11 及以上需开启「所有文件访问权限」，'
                        'Android 10 及以下需授予存储读写权限。授权后可在 App 内直接浏览'
                        '内部存储与外置 SD 卡；也可改用系统目录选择器。',
                        style: TextStyle(
                            fontSize: 12, color: Colors.amber.shade900),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _loading ? null : _useSystemPicker,
                child: const Text('改用系统选择器'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _loading ? null : _requestAccess,
                icon: const Icon(Icons.security_rounded, size: 18),
                label: const Text('去授权'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBrowser(ThemeData theme) {
    final activeVolume = _activeVolumePath;
    final parent = _parentPath;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_volumes.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Wrap(
              spacing: 8,
              children: _volumes.map((v) {
                final selected = activeVolume == v.path;
                return ChoiceChip(
                  avatar: Icon(
                    v.removable
                        ? Icons.sd_card_rounded
                        : Icons.smartphone_rounded,
                    size: 16,
                    color: selected ? Colors.white : theme.colorScheme.primary,
                  ),
                  label: Text(v.label),
                  selected: selected,
                  onSelected: (_) => _loadDir(v.path),
                );
              }).toList(),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Row(
            children: [
              IconButton.outlined(
                tooltip: '上一级',
                onPressed: parent == null || _loading ? null : () => _loadDir(parent),
                icon: const Icon(Icons.arrow_upward_rounded, size: 18),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest
                        .withOpacity(0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _displayPath(_current),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: theme.hintColor),
                  ),
                ),
              ),
              IconButton.outlined(
                tooltip: '重新读取',
                onPressed: _loading ? null : () => _loadDir(_current),
                icon: const Icon(Icons.refresh_rounded, size: 18),
              ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(_error!,
                style: TextStyle(fontSize: 12, color: theme.colorScheme.error)),
          ),
        SizedBox(
          height: 220,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _dirs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Text(
                          _readable
                              ? '此目录下没有子目录，可直接选择当前目录'
                              : '无法读取此目录，请确认已授予存储访问权限',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 13, color: theme.hintColor),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: _dirs.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final dir = _dirs[index];
                        return ListTile(
                          dense: true,
                          leading: Icon(Icons.folder_outlined,
                              color: Colors.amber.shade700),
                          title: Text(dir.name,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: const Icon(Icons.chevron_right_rounded,
                              size: 18),
                          onTap: () => _loadDir(dir.path),
                        );
                      },
                    ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Row(
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('取消'),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _useSystemPicker,
                icon: const Icon(Icons.folder_shared_outlined, size: 17),
                label: const Text('系统选择器'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _loading || _checkingWrite || !_readable
                    ? null
                    : _confirmSelect,
                icon: _checkingWrite
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_rounded, size: 18),
                label: const Text('选择当前目录'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
