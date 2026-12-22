import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_studio/main.dart';
import 'package:inkframe_studio/library.dart';

class TestLibrary extends Library {
  TestLibrary(super.folder);
  Map? catalog;
  @override
  Future<Set<String>> purge(Set<String> keys) async => keys;
  @override
  Future<Map<String, dynamic>> summary(String key) async =>
      {'name': 'Demo', 'profile': 'c4', 'preview': Uint8List(0)};
  @override
  Future<void> store(String key, Object data) async {
    catalog = data as Map;
  }
}

void main() {
  test('purge protects unselected works and drafts and clears cached previews',
      () async {
    final temp = await Directory.systemTemp.createTemp('inkframe_bin');
    addTearDown(() => temp.delete(recursive: true));
    final db = Library(temp);
    for (final k in ['1.inkframe', '2.inkframe', '3.inkframe', 'draft']) {
      await db.store(k, {'name': 'old', 'profile': 'c4', 'preview': ''});
    }
    await db.summary('1.inkframe');
    await db.store('catalog', {
      '1.inkframe': {'trash': true},
      '2.inkframe': {'trash': false},
      '3.inkframe': {'trash': true},
      'draft': {'trash': true}
    });
    expect(
        await db.purge({'1.inkframe', '2.inkframe', 'draft'}), {'1.inkframe'});
    expect(await db.list(), ['3.inkframe', '2.inkframe']);
    expect(await db.file('draft').exists(), true);
    await db
        .store('1.inkframe', {'name': 'new', 'profile': 'c4', 'preview': ''});
    expect((await db.summary('1.inkframe'))['name'], 'new');
  });

  testWidgets('history can filter, rename, favorite, trash and restore',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1500, 1100);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const InkFrameStudio(persistent: false));
    final dynamic state = tester.state(find.byType(Studio));
    final db = TestLibrary(Directory.current);
    state.library = db;
    state.history.add('12.inkframe');
    Future<void> press(Finder finder) async {
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
    }

    await press(find.text('作品历史'));
    await press(find.byTooltip('收藏'));
    expect(db.catalog!['12.inkframe']['star'], true);
    await press(find.byTooltip('作品管理'));
    await press(find.text('重命名'));
    await tester.enterText(find.byType(EditableText).last, 'House');
    await press(find.text('确定'));
    expect(find.text('House'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'Other');
    await tester.pump();
    expect(find.text('House'), findsNothing);
    await tester.enterText(find.byType(EditableText), '');
    await tester.pump();
    await tester.pump();
    await press(find.byTooltip('作品管理'));
    await press(find.text('移入回收站'));
    await press(find.text('移入回收站').last);
    await tester.pump();
    expect(find.text('House'), findsNothing);
    await press(find.text('回收站'));
    await press(find.text('恢复'));
    await press(find.text('恢复').last);
    await tester.pump();
    expect(db.catalog!['12.inkframe']['trash'], false);
    state.history.add('13.inkframe');
    await press(find.text('回收站'));
    await press(find.text('批量管理'));
    await press(find.text('全选'));
    await press(find.text('移入回收站'));
    await press(find.text('确定'));
    await press(find.text('回收站'));
    await press(find.text('清空回收站 (2)'));
    await press(find.text('取消'));
    expect(state.history.length, 2);
    await press(find.text('批量管理'));
    await press(find.text('全选'));
    await press(find.text('彻底删除'));
    await press(find.text('确定'));
    expect(state.history, isEmpty);
    expect(db.catalog, isEmpty);
    expect(find.text('回收站为空'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
