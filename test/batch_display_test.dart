import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:batch_mover/models.dart';
import 'package:batch_mover/platform/file_service.dart';
import 'package:batch_mover/state/batch_controller.dart';
import 'package:batch_mover/ui/batch_view.dart';
import 'package:batch_mover/ui/history_panel.dart';

class _DisplayService extends FileService {
  _DisplayService() {
    files = List.generate(
      8,
      (i) => FileEntry(
        id: 'src/item_${i + 1}.txt',
        name: 'item_${i + 1}.txt',
        size: 100,
        createdAtMs: i * 1000,
        modifiedAtMs: i * 1000,
        parentId: 'src',
      ),
    );
  }

  late List<FileEntry> files;

  @override
  bool get supportsCreationTime => true;

  @override
  Future<List<FileEntry>> listFiles(String dirId,
          {required bool recursive}) async =>
      List.of(files);

  @override
  Future<MoveBatchResult> moveFiles({
    required String sourceDir,
    required String targetDir,
    required List<FileEntry> files,
    required ConflictPolicy conflictPolicy,
  }) async {
    final moved = <MoveRecord>[];
    for (final f in files) {
      this.files.removeWhere((e) => e.id == f.id);
      moved.add(MoveRecord(
        sourceId: f.id,
        targetId: '$targetDir/${f.name}',
        originalName: f.name,
        finalName: f.name,
        size: f.size,
        sourceDir: sourceDir,
        targetDir: targetDir,
      ));
    }
    return MoveBatchResult(moved);
  }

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
  Future<String?> pickDirectory({String? initialPath}) async => null;

  @override
  String displayName(String dirId) => dirId;

  @override
  Future<SavedDirectories> loadSavedDirectories() async =>
      const SavedDirectories(null, null);

  @override
  Future<void> saveDirectories({String? source, String? target}) async {}
}

Future<BatchController> _preparedController() async {
  final controller = BatchController(_DisplayService())
    ..sourceDir = 'src'
    ..targetDir = 'dst'
    ..batchSize = 2;
  await controller.loadSource();
  await controller.processCurrentBatch(); // item_1, item_2
  await controller.processCurrentBatch(); // item_3, item_4
  // 当前批次 item_5, item_6；下一批 item_7, item_8
  return controller;
}

void main() {
  testWidgets('历史批次完整展示每个文件名', (tester) async {
    final controller = await _preparedController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: HistoryPanel(controller: controller, onUndo: () async {})),
    ));
    await tester.pumpAndSettle();

    expect(find.text('第 1 批'), findsOneWidget);
    expect(find.text('第 2 批'), findsOneWidget);
    expect(find.text('item_1.txt'), findsOneWidget);
    expect(find.text('item_2.txt'), findsOneWidget);
    expect(find.text('item_3.txt'), findsOneWidget);
    expect(find.text('item_4.txt'), findsOneWidget);
    expect(find.textContaining('等共'), findsNothing);
  });

  testWidgets('下一批预览完整展示下一批全部文件名', (tester) async {
    final controller = await _preparedController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BatchView(
          controller: controller,
          onProcess: () async {},
          onSkip: () {},
          onUndo: () async {},
          isWide: false,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('下一批预览（2 个）'), findsOneWidget);
    expect(find.text('• item_7.txt'), findsOneWidget);
    expect(find.text('• item_8.txt'), findsOneWidget);
  });
}
