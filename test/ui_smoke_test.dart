import 'package:flutter_test/flutter_test.dart';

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
}
