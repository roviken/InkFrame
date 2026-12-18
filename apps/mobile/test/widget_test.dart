import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_mobile/main.dart';

void main() {
  testWidgets('navigates Home, Works, Device, Mine, Editor and OTA screens',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const InkFrameMobileApp());
    expect(find.text('InkFrame'), findsOneWidget);
    expect(find.text('让灵感，停留在纸上。'), findsOneWidget);
    expect(find.text('选择图片'), findsOneWidget);

    await tester.tap(find.text('作品').last);
    await tester.pumpAndSettle();
    expect(find.text('我的作品'), findsOneWidget);

    await tester.tap(find.text('设备').last);
    await tester.pumpAndSettle();
    expect(find.text('管理你的墨水屏设备'), findsOneWidget);

    await tester.tap(find.text('检查并升级'));
    await tester.pumpAndSettle();
    expect(find.text('OTA 升级'), findsOneWidget);
    expect(find.text('开始 OTA 升级'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();

    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    expect(find.text('InkFrame 用户'), findsOneWidget);

    await tester.tap(find.text('首页').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('四色预览'));
    await tester.pumpAndSettle();
    expect(find.text('图片编辑'), findsOneWidget);
    expect(find.text('黑色'), findsOneWidget);
    expect(find.text('黄色'), findsOneWidget);
    expect(find.text('发送到 InkFrame →'), findsOneWidget);
  });
}
