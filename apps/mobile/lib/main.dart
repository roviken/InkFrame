import 'package:file_selector/file_selector.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'ble_controller.dart';
import 'file_types.dart';
import 'i18n/mobile_language.dart';
import 'screens/device_ota_screen.dart';
import 'screens/editor_screen.dart';
import 'screens/home_works_mine.dart';
import 'storage/works_store.dart';
import 'theme.dart';
import 'widgets/inkframe_bottom_nav.dart';
import 'widgets/inkframe_tab_stack.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const InkFrameMobileApp());
}

class InkFrameMobileApp extends StatefulWidget {
  final bool persistent;
  final WorksStore? store;

  const InkFrameMobileApp({
    super.key,
    this.persistent = true,
    this.store,
  });

  @override
  State<InkFrameMobileApp> createState() => _InkFrameMobileAppState();
}

class _InkFrameMobileAppState extends State<InkFrameMobileApp>
    with WidgetsBindingObserver {
  late final MobileStudioController _ctrl = MobileStudioController(
    persistent: widget.persistent,
    store: widget.store,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ctrl.addListener(_onUpdate);
    _ctrl.onSystemLocalesChanged(
      WidgetsBinding.instance.platformDispatcher.locales,
    );
    _ctrl.initialize();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ctrl.removeListener(_onUpdate);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    _ctrl.onSystemLocalesChanged(locales);
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final language = _ctrl.resolvedLanguage;
    return MaterialApp(
      title: 'InkFrame',
      debugShowCheckedModeBanner: false,
      locale: language.locale,
      supportedLocales: MobileLanguage.supportedLocales,
      localizationsDelegates: const [
        // Keep compatibility with Flutter SDKs before Material was split out.
        // ignore: deprecated_member_use
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        // ignore: deprecated_member_use
        GlobalCupertinoLocalizations.delegate,
      ],
      themeMode: _ctrl.darkTheme ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        scaffoldBackgroundColor: AppTheme.bg,
        colorSchemeSeed: AppTheme.blue,
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: AppTheme.blue,
        useMaterial3: true,
      ),
      home: MobileShell(ctrl: _ctrl),
    );
  }
}

class MobileShell extends StatefulWidget {
  final MobileStudioController ctrl;
  const MobileShell({super.key, required this.ctrl});

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell> {
  int _tab = 0;

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ));
  }

  Future<void> _pickImageAndEdit() async {
    try {
      final file = await openFile(acceptedTypeGroups: const [
        InkFrameFileTypes.image,
      ]);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      await widget.ctrl.loadImage(bytes, name: file.name);
      if (!mounted) return;
      _openEditor();
    } catch (e) {
      if (!mounted) return;
      _toast(widget.ctrl.t('选择图片失败: {0}', widget.ctrl.localizeError(e)));
    }
  }

  void _openEditor() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EditorScreen(
          ctrl: widget.ctrl,
          onPickImage: _pickImageAndEdit,
          onToast: _toast,
        ),
      ),
    );
  }

  void _openOta() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => OtaScreen(ctrl: widget.ctrl, onToast: _toast),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    final pages = [
      HomeScreen(
        ctrl: ctrl,
        onPickImage: _pickImageAndEdit,
        onNavigateTab: (i) => setState(() => _tab = i),
        onOpenEditor: _openEditor,
        onToast: _toast,
      ),
      WorksScreen(
        ctrl: ctrl,
        onPickImage: _pickImageAndEdit,
        onOpenEditor: _openEditor,
        onToast: _toast,
      ),
      DeviceScreen(
        ctrl: ctrl,
        onOpenOta: _openOta,
        onToast: _toast,
      ),
      MineScreen(
        ctrl: ctrl,
        onNavigateTab: (i) => setState(() => _tab = i),
        onOpenOta: _openOta,
        onToast: _toast,
      ),
    ];

    return Scaffold(
      backgroundColor: ctrl.darkTheme ? null : AppTheme.surface,
      body: SafeArea(
        child: InkFrameTabStack(index: _tab, children: pages),
      ),
      bottomNavigationBar: InkFrameBottomNav(
        selectedIndex: _tab,
        onSelected: (i) => setState(() => _tab = i),
        items: [
          InkFrameBottomNavItem(icon: Icons.home_outlined, label: ctrl.t('首页')),
          InkFrameBottomNavItem(icon: Icons.grid_view, label: ctrl.t('作品')),
          InkFrameBottomNavItem(icon: Icons.bluetooth, label: ctrl.t('设备')),
          InkFrameBottomNavItem(icon: Icons.person_outline, label: ctrl.t('我的')),
        ],
      ),
    );
  }
}
