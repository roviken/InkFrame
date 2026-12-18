import 'package:file_selector/file_selector.dart';
// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'ble_controller.dart';
import 'file_types.dart';
import 'screens/device_ota_screen.dart';
import 'screens/editor_screen.dart';
import 'screens/home_works_mine.dart';
import 'storage/works_store.dart';
import 'theme.dart';

void main() {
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

class _InkFrameMobileAppState extends State<InkFrameMobileApp> {
  late final MobileStudioController _ctrl = MobileStudioController(
    persistent: widget.persistent,
    store: widget.store,
  );

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onUpdate);
    _ctrl.initialize();
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onUpdate);
    _ctrl.dispose();
    super.dispose();
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'InkFrame',
      debugShowCheckedModeBanner: false,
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
      _toast('选择图片失败: $e');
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
      body: SafeArea(child: pages[_tab]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        backgroundColor: ctrl.darkTheme
            ? null
            : Colors.white.withValues(alpha: 0.94),
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: '首页'),
          NavigationDestination(icon: Icon(Icons.grid_view), label: '作品'),
          NavigationDestination(icon: Icon(Icons.bluetooth), label: '设备'),
          NavigationDestination(icon: Icon(Icons.person_outline), label: '我的'),
        ],
      ),
    );
  }
}
