import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/platform/file_service.dart';
import 'package:batch_mover/ui/dir_picker_dialog.dart';

class FakePickerService extends FileService {
  FakePickerService({this.hasAccess = true, this.writable = true});

  bool hasAccess;
  bool writable;

  @override
  bool get supportsCreationTime => true;

  @override
  bool get supportsInAppPicker => true;

  @override
  Future<bool> hasFullStorageAccess() async => hasAccess;

  @override
  Future<void> requestFullStorageAccess() async {
    hasAccess = true;
  }

  @override
  Future<List<StorageVolume>> listStorageVolumes() async => const [
        StorageVolume(
            label: '内部存储', path: '/storage/emulated/0', removable: false),
        StorageVolume(
            label: '外置存储卡', path: '/storage/SDCARD', removable: true),
      ];

  @override
  Future<SubDirectoryResult> listSubDirectories(String path) async {
    switch (path) {
      case '/storage/emulated/0':
        return const SubDirectoryResult(readable: true, dirs: [
          SubDirectory(name: 'DCIM', path: '/storage/emulated/0/DCIM'),
          SubDirectory(name: 'Download', path: '/storage/emulated/0/Download'),
        ]);
      case '/storage/emulated/0/DCIM':
        return const SubDirectoryResult(readable: true, dirs: [
          SubDirectory(name: 'Camera', path: '/storage/emulated/0/DCIM/Camera'),
        ]);
      case '/storage/SDCARD':
        return const SubDirectoryResult(readable: true, dirs: [
          SubDirectory(name: 'Photos', path: '/storage/SDCARD/Photos'),
        ]);
      default:
        return const SubDirectoryResult(readable: true, dirs: []);
    }
  }

  @override
  Future<bool> isDirectoryWritable(String path) async => writable;

  @override
  Future<String?> pickDirectory({String? initialPath}) async => '/picked';

  @override
  Future<List<FileEntry>> listFiles(String dirId,
          {required bool recursive}) async =>
      const [];

  @override
  Future<MoveBatchResult> moveFiles({
    required String sourceDir,
    required String targetDir,
    required List<FileEntry> files,
    required ConflictPolicy conflictPolicy,
  }) async =>
      const MoveBatchResult([]);

  @override
  Future<MoveBatchResult> copyFiles({
    required String sourceDir,
    required String targetDir,
    required List<FileEntry> files,
    required ConflictPolicy conflictPolicy,
  }) async =>
      const MoveBatchResult([]);

  @override
  Future<DeleteBatchResult> deleteFiles(List<FileEntry> files) async =>
      const DeleteBatchResult([], []);

  @override
  Future<List<MoveRecord>> restoreFiles(List<MoveRecord> records) async =>
      const [];

  @override
  String displayName(String dirId) => dirId;

  @override
  Future<SavedDirectories> loadSavedDirectories() async =>
      const SavedDirectories(null, null);

  @override
  Future<void> saveDirectories({String? source, String? target}) async {}
}

void main() {
  testWidgets('目录选择器可切换卷、进入子目录并选择当前目录', (tester) async {
    final service = FakePickerService();
    String? picked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              picked = await showInAppDirPicker(context, service);
            },
            child: const Text('打开'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('选择目录'), findsOneWidget);
    expect(find.text('内部存储'), findsWidgets);
    expect(find.text('外置存储卡'), findsOneWidget);
    expect(find.text('DCIM'), findsOneWidget);
    expect(find.text('选择当前目录'), findsOneWidget);

    // 进入 DCIM，再进入 Camera
    await tester.tap(find.text('DCIM'));
    await tester.pumpAndSettle();
    expect(find.text('Camera'), findsOneWidget);
    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    expect(find.text('此目录下没有子目录，可直接选择当前目录'), findsOneWidget);

    // 切到外置存储卡
    await tester.tap(find.text('外置存储卡'));
    await tester.pumpAndSettle();
    expect(find.text('Photos'), findsOneWidget);

    await tester.tap(find.text('选择当前目录'));
    await tester.pumpAndSettle();
    expect(picked, '/storage/SDCARD');
  });

  testWidgets('未授权时显示权限引导与系统选择器备选', (tester) async {
    final service = FakePickerService(hasAccess: false);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showInAppDirPicker(context, service),
            child: const Text('打开'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('需要「所有文件访问权限」'), findsOneWidget);
    expect(find.text('去授权'), findsOneWidget);
    expect(find.text('改用系统选择器'), findsOneWidget);
  });

  testWidgets('选择目标目录时若不可写会提示并允许改用系统选择器', (tester) async {
    final service = FakePickerService(writable: false);
    String? picked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              picked = await showInAppDirPicker(
                context,
                service,
                requireWritable: true,
              );
            },
            child: const Text('打开'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择当前目录'));
    await tester.pumpAndSettle();

    expect(find.text('该目录不可写'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '系统选择器'), findsWidgets);
    expect(picked, isNull);

    await tester.tap(find.text('仍然选择'));
    await tester.pumpAndSettle();
    expect(picked, '/storage/emulated/0');
  });
}
