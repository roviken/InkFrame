import 'dart:io';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_studio/main.dart';

void main() {
  testWidgets('drop and paste import actual PNG bytes through desktop handlers',
      (tester) async {
    await tester.pumpWidget(const InkFrameStudio(persistent: false));
    final dynamic state = tester.state(find.byType(Studio));
    final target = tester.widget<DropTarget>(find.byType(DropTarget));
    final file = File('assets/inkframe.png').absolute;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('pasteboard');
    messenger.setMockMethodCallHandler(
        channel, (call) async => call.method == 'files' ? [file.path] : null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.runAsync(() async {
      final bytes = await file.readAsBytes();
      target.onDragDone!(DropDoneDetails(files: [
        DropItemFile.fromData(bytes, name: 'drop.png', path: 'drop.png')
      ], localPosition: Offset.zero, globalPosition: Offset.zero));
      for (int i = 0; i < 100 && state.art.bytes == null; i++)
        await Future.delayed(const Duration(milliseconds: 15));
      expect(state.art.bytes, bytes);
      expect(state.art.name, 'drop.png');
      final shortcuts =
          tester.widgetList<CallbackShortcuts>(find.byType(CallbackShortcuts));
      const paste = SingleActivator(LogicalKeyboardKey.keyV, control: true);
      final callback = shortcuts
          .firstWhere((s) => s.bindings.containsKey(paste))
          .bindings[paste]!;
      callback();
      for (int i = 0; i < 100 && state.art.name != 'inkframe.png'; i++) {
        await Future.delayed(const Duration(milliseconds: 15));
      }
      expect(state.art.name, 'inkframe.png');
      expect(state.art.bytes, bytes);
    });
    await tester.pumpWidget(const SizedBox());
  });
}
