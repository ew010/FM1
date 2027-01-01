import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/platform/file_service.dart';
import 'package:batch_mover/state/batch_controller.dart';
import 'package:batch_mover/ui/app.dart';

void main() {
  testWidgets('主界面可正常渲染并展示核心配置项', (tester) async {
    await tester.pumpWidget(const BatchMoverApp());
    await tester.pumpAndSettle();

    expect(find.text('FM1'), findsOneWidget);
    expect(find.text('更多'), findsOneWidget);
    expect(find.text('处理命令'), findsNothing);
    expect(find.text('源目录'), findsOneWidget);
    expect(find.text('目标目录'), findsOneWidget);
    expect(find.text('排序方式'), findsOneWidget);
    expect(find.text('批次设置'), findsOneWidget);
    expect(find.text('处理动作'), findsOneWidget);
    expect(find.text('复制'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    expect(find.text('文件名'), findsOneWidget);
    expect(find.text('创建时间'), findsOneWidget);
    expect(find.text('文件大小'), findsOneWidget);
  });

  testWidgets('点击跳过本批不弹出提示', (tester) async {
    _setupLargeView(tester);
    final service = _SlowCopyService();
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..targetDir = 'dst'
      ..batchSize = 3;
    await c.loadSource(showToast: false);

    await tester.pumpWidget(MaterialApp(home: HomePage(controller: c)));
    await tester.pumpAndSettle();

    expect(c.busy, isFalse);
    await tester.tap(find.text('跳过本批'));
    await tester.pumpAndSettle();

    expect(c.batchesSkipped, 1);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('点击复制本批显示执行进度条，完成后自动隐藏', (tester) async {
    _setupLargeView(tester);
    final service = _SlowCopyService();
    final c = BatchController(service)
      ..sourceDir = 'src'
      ..targetDir = 'dst'
      ..action = BatchAction.copy
      ..batchSize = 3;
    await c.loadSource(showToast: false);

    await tester.pumpWidget(MaterialApp(home: HomePage(controller: c)));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('复制本批'));
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('正在复制本批'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsWidgets);

    service.gate.complete();
    await tester.pumpAndSettle();

    expect(find.textContaining('正在复制本批'), findsNothing);
    expect(c.processedCount, 3);
  });
}

void _setupLargeView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

class _SlowCopyService extends FileService {
  final Completer<void> gate = Completer<void>();

  @override
  bool get supportsCreationTime => true;

  @override
  String displayName(String dirId) => dirId;

  @override
  Future<String?> pickDirectory({String? initialPath}) async => null;

  @override
  Future<List<FileEntry>> listFiles(String dirId,
          {required bool recursive}) async =>
      List.generate(
        3,
        (i) => FileEntry(
          id: 'src/f$i.txt',
          name: 'f$i.txt',
          size: 10,
          createdAtMs: i,
          modifiedAtMs: i,
        ),
      );

  @override
  Future<MoveBatchResult> moveFiles({
    required String sourceDir,
    required String targetDir,
    required List<FileEntry> files,
    required ConflictPolicy conflictPolicy,
  }) async =>
      MoveBatchResult(const []);

  @override
  Future<MoveBatchResult> copyFiles({
    required String sourceDir,
    required String targetDir,
    required List<FileEntry> files,
    required ConflictPolicy conflictPolicy,
  }) async {
    await gate.future;
    return MoveBatchResult(
      files
          .map(
            (f) => MoveRecord(
              sourceId: f.id,
              targetId: '$targetDir/${f.name}',
              originalName: f.name,
              finalName: f.name,
              size: f.size,
              sourceDir: sourceDir,
              targetDir: targetDir,
            ),
          )
          .toList(),
    );
  }

  @override
  Future<DeleteBatchResult> deleteFiles(List<FileEntry> files) async =>
      DeleteBatchResult(const []);

  @override
  Future<List<MoveRecord>> restoreFiles(List<MoveRecord> records) async =>
      const [];

  @override
  Future<SavedDirectories> loadSavedDirectories() async =>
      const SavedDirectories('src', 'dst');

  @override
  Future<void> saveDirectories({String? source, String? target}) async {}
}
