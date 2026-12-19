import 'dart:ui' show Tristate;

// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkframe_mobile/main.dart';
import 'package:inkframe_mobile/theme.dart';
import 'package:inkframe_mobile/widgets/inkframe_bottom_nav.dart';
import 'package:inkframe_mobile/widgets/inkframe_tab_stack.dart';

const _items = InkFrameBottomNav.defaultItems;

Widget _harness({
  required Widget child,
  Brightness brightness = Brightness.light,
  double textScale = 1,
  bool disableAnimations = false,
  Size size = const Size(390, 844),
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: size,
      devicePixelRatio: 1,
      textScaler: TextScaler.linear(textScale),
      disableAnimations: disableAnimations,
      platformBrightness: brightness,
    ),
    child: MaterialApp(
      theme: ThemeData(
        brightness: brightness,
        colorSchemeSeed: AppTheme.blue,
        useMaterial3: true,
      ),
      home: Scaffold(
        body: const SizedBox.expand(),
        bottomNavigationBar: child,
      ),
    ),
  );
}

Finder _item(int index) =>
    find.byKey(ValueKey<String>('inkframe-bottom-nav-item-$index'));

Finder _indicator() =>
    find.byKey(const ValueKey<String>('inkframe-bottom-nav-indicator'));

void main() {
  testWidgets('four equal items fill the bar and the whole item is tappable',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    var selected = 0;
    await tester.pumpWidget(_harness(
      child: InkFrameBottomNav(
        selectedIndex: selected,
        onSelected: (i) => selected = i,
        items: _items,
      ),
    ));

    final bar = tester.getRect(find.byType(InkFrameBottomNav));
    final widths = <double>[];
    for (var i = 0; i < 4; i++) {
      final rect = tester.getRect(_item(i));
      widths.add(rect.width);
      expect(rect.height, greaterThanOrEqualTo(48));
      expect(rect.top, greaterThanOrEqualTo(bar.top - 0.5));
      expect(rect.bottom, lessThanOrEqualTo(bar.bottom + 0.5));
    }
    for (final width in widths) {
      expect(width, closeTo(bar.width / 4, 1.0));
    }

    final works = tester.getRect(_item(1));
    await tester.tapAt(Offset(works.center.dx, works.top + 3));
    await tester.pump();
    expect(selected, 1);

    selected = 0;
    await tester.pumpWidget(_harness(
      child: InkFrameBottomNav(
        selectedIndex: selected,
        onSelected: (i) => selected = i,
        items: _items,
      ),
    ));
    final mine = tester.getRect(_item(3));
    await tester.tapAt(Offset(mine.left + 4, mine.center.dy));
    await tester.pump();
    expect(selected, 3);
  });

  testWidgets(
      'selected item wraps icon and label in a light rounded pill with blue ink',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_harness(
      child: InkFrameBottomNav(
        selectedIndex: 0,
        onSelected: (_) {},
        items: _items,
      ),
    ));

    final indicator = tester.widget<DecoratedBox>(_indicator());
    final decoration = indicator.decoration as BoxDecoration;
    expect(decoration.borderRadius, isNotNull);
    expect(decoration.color, isNotNull);
    expect(decoration.color!.a, lessThan(1));
    expect(
      decoration.color!.computeLuminance(),
      greaterThan(0.7),
    );

    final pill = tester.getRect(_indicator());
    final icon = tester.getRect(find.descendant(
      of: _item(0),
      matching: find.byIcon(Icons.home_outlined),
    ));
    final label = tester.getRect(find.descendant(
      of: _item(0),
      matching: find.text('首页'),
    ));
    expect(pill.contains(icon.center), isTrue);
    expect(pill.contains(label.center), isTrue);
    expect(pill.top, lessThanOrEqualTo(icon.top));
    expect(pill.bottom, greaterThanOrEqualTo(label.bottom));

    final selectedIcon = tester.widget<Icon>(find.descendant(
      of: _item(0),
      matching: find.byType(Icon),
    ));
    final selectedLabel = tester.widget<Text>(find.descendant(
      of: _item(0),
      matching: find.text('首页'),
    ));
    expect(selectedIcon.color, AppTheme.blue);
    expect(selectedLabel.style?.color, AppTheme.blue);

    final idleIcon = tester.widget<Icon>(find.descendant(
      of: _item(1),
      matching: find.byType(Icon),
    ));
    expect(idleIcon.color, isNot(AppTheme.blue));
  });

  testWidgets('selection indicator slides for about 240ms', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    var selected = 0;
    await tester.pumpWidget(_harness(
      child: StatefulBuilder(
        builder: (context, setState) {
          return InkFrameBottomNav(
            selectedIndex: selected,
            onSelected: (i) => setState(() => selected = i),
            items: _items,
          );
        },
      ),
    ));

    final start = tester.getRect(_indicator()).center.dx;
    await tester.tap(_item(3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final mid = tester.getRect(_indicator()).center.dx;
    final endTarget = tester.getRect(_item(3)).center.dx;
    expect(mid, greaterThan(start + 8));
    expect(mid, lessThan(endTarget - 8));

    await tester.pump(const Duration(milliseconds: 120));
    final end = tester.getRect(_indicator()).center.dx;
    expect(end, closeTo(endTarget, 2));
    expect(InkFrameBottomNav.switchDuration, const Duration(milliseconds: 240));
  });

  testWidgets('reduce motion jumps the indicator without a 240ms slide',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    var selected = 0;
    await tester.pumpWidget(_harness(
      disableAnimations: true,
      child: StatefulBuilder(
        builder: (context, setState) {
          return InkFrameBottomNav(
            selectedIndex: selected,
            onSelected: (i) => setState(() => selected = i),
            items: _items,
          );
        },
      ),
    ));

    await tester.tap(_item(2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      tester.getRect(_indicator()).center.dx,
      closeTo(tester.getRect(_item(2)).center.dx, 2),
    );
  });

  testWidgets('dark theme keeps a readable selected pill and blue label',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_harness(
      brightness: Brightness.dark,
      child: InkFrameBottomNav(
        selectedIndex: 1,
        onSelected: (_) {},
        items: _items,
      ),
    ));

    final decoration =
        tester.widget<DecoratedBox>(_indicator()).decoration as BoxDecoration;
    expect(decoration.color, isNotNull);
    expect(decoration.color!.computeLuminance(), lessThan(0.45));

    final selectedLabel = tester.widget<Text>(find.descendant(
      of: _item(1),
      matching: find.text('作品'),
    ));
    expect(selectedLabel.style?.color, AppTheme.blue);
  });

  testWidgets('narrow width and large text do not overflow', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_harness(
      size: const Size(320, 640),
      textScale: 1.8,
      child: InkFrameBottomNav(
        selectedIndex: 0,
        onSelected: (_) {},
        items: _items,
      ),
    ));

    expect(tester.takeException(), isNull);
    for (var i = 0; i < 4; i++) {
      expect(tester.getRect(_item(i)).width, closeTo(80, 1.5));
    }
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
  });

  testWidgets('screen reader announces each tab as a selected or idle button',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final handle = tester.ensureSemantics();

    await tester.pumpWidget(_harness(
      child: InkFrameBottomNav(
        selectedIndex: 2,
        onSelected: (_) {},
        items: _items,
      ),
    ));

    final selected = tester.getSemantics(_item(2));
    expect(selected.label, contains('设备'));
    expect(selected.flagsCollection.isButton, isTrue);
    expect(selected.flagsCollection.isSelected, Tristate.isTrue);

    final idle = tester.getSemantics(_item(0));
    expect(idle.label, contains('首页'));
    expect(idle.flagsCollection.isButton, isTrue);
    expect(idle.flagsCollection.isSelected, isNot(Tristate.isTrue));
    handle.dispose();
  });

  testWidgets('screen reader tap action selects a tab', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final handle = tester.ensureSemantics();
    var selected = 0;
    await tester.pumpWidget(_harness(
      child: StatefulBuilder(
        builder: (context, setState) {
          return InkFrameBottomNav(
            selectedIndex: selected,
            onSelected: (i) => setState(() => selected = i),
            items: _items,
          );
        },
      ),
    ));

    final works = tester.getSemantics(_item(1));
    expect(works.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    tester.semantics.tap(find.semantics.byLabel('作品'));
    await tester.pump();
    expect(selected, 1);
    handle.dispose();
  });

  testWidgets('rapid retarget continues from the current indicator position',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    var selected = 0;
    await tester.pumpWidget(_harness(
      child: StatefulBuilder(
        builder: (context, setState) {
          return InkFrameBottomNav(
            selectedIndex: selected,
            onSelected: (i) => setState(() => selected = i),
            items: _items,
          );
        },
      ),
    ));

    await tester.tap(_item(3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final mid = tester.getRect(_indicator()).center.dx;
    final destination = tester.getRect(_item(3)).center.dx;
    expect(mid, lessThan(destination - 8));

    await tester.tap(_item(1));
    await tester.pump();
    final afterRetarget = tester.getRect(_indicator()).center.dx;
    expect(afterRetarget, closeTo(mid, 2));
  });

  testWidgets('tab stack keeps each page scroll offset when switching',
      (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 560);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const InkFrameMobileApp(persistent: false));
    await tester.pumpAndSettle();

    final homeScrollable = find.byType(Scrollable).first;
    final homeState = tester.state<ScrollableState>(homeScrollable);
    expect(homeState.position.maxScrollExtent, greaterThan(80));
    homeState.position.jumpTo(120);
    await tester.pump();
    expect(homeState.position.pixels, closeTo(120, 0.5));

    await tester.tap(_item(1));
    await tester.pumpAndSettle();
    expect(find.text('我的作品'), findsOneWidget);

    final worksState =
        tester.state<ScrollableState>(find.byType(Scrollable).first);
    if (worksState.position.maxScrollExtent > 40) {
      worksState.position.jumpTo(40);
      await tester.pump();
    }

    await tester.tap(_item(0));
    await tester.pumpAndSettle();
    final restored =
        tester.state<ScrollableState>(find.byType(Scrollable).first);
    expect(restored.position.pixels, closeTo(120, 1));

    if (worksState.position.maxScrollExtent > 40) {
      await tester.tap(_item(1));
      await tester.pumpAndSettle();
      final worksRestored =
          tester.state<ScrollableState>(find.byType(Scrollable).first);
      expect(worksRestored.position.pixels, closeTo(40, 1));
    }
  });

  testWidgets('InkFrameTabStack preserves independent child state',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 560);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    var index = 0;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(
        builder: (context, setState) {
          return Scaffold(
            body: InkFrameTabStack(
              index: index,
              children: [
                ListView(
                  key: const PageStorageKey<String>('page-a'),
                  children: [
                    for (var i = 0; i < 30; i++)
                      SizedBox(height: 48, child: Text('A$i')),
                  ],
                ),
                ListView(
                  key: const PageStorageKey<String>('page-b'),
                  children: [
                    for (var i = 0; i < 30; i++)
                      SizedBox(height: 48, child: Text('B$i')),
                  ],
                ),
              ],
            ),
            bottomNavigationBar: InkFrameBottomNav(
              selectedIndex: index,
              onSelected: (i) => setState(() => index = i),
            ),
          );
        },
      ),
    ));

    final first = tester.state<ScrollableState>(find.byType(Scrollable).first);
    first.position.jumpTo(160);
    await tester.pump();

    await tester.tap(_item(1));
    await tester.pumpAndSettle();
    expect(find.text('B0'), findsOneWidget);
    final second = tester.state<ScrollableState>(find.byType(Scrollable).first);
    second.position.jumpTo(96);
    await tester.pump();

    await tester.tap(_item(0));
    await tester.pumpAndSettle();
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels,
      closeTo(160, 1),
    );

    await tester.tap(_item(1));
    await tester.pumpAndSettle();
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels,
      closeTo(96, 1),
    );
  });

  testWidgets('shell uses the independent bottom nav and tab stack',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const InkFrameMobileApp(persistent: false));
    await tester.pumpAndSettle();

    expect(find.byType(InkFrameBottomNav), findsOneWidget);
    expect(find.byType(InkFrameTabStack), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });
}
