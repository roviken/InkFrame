import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import 'ble_controller.dart';
import 'screens/device_ota_screen.dart';
import 'screens/editor_screen.dart';
import 'screens/home_works_mine.dart';
import 'theme.dart';

void main() {
  runApp(const InkFrameMobileApp());
}

class InkFrameMobileApp extends StatelessWidget {
  const InkFrameMobileApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'InkFrame Mobile',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: AppTheme.bg,
        colorSchemeSeed: AppTheme.blue,
        useMaterial3: true,
      ),
      home: const MobileShell(),
    );
  }
}

class MobileShell extends StatefulWidget {
  const MobileShell({super.key});

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell> {
  final MobileStudioController _ctrl = MobileStudioController();
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onUpdate);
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
    final file = await openFile(acceptedTypeGroups: [
      const XTypeGroup(
          label: 'Images', extensions: ['png', 'jpg', 'jpeg', 'webp']),
    ]);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    await _ctrl.loadImage(bytes);
    if (!mounted) return;
    _openEditor();
  }

  void _openEditor() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EditorScreen(
          ctrl: _ctrl,
          onPickImage: _pickImageAndEdit,
          onToast: _toast,
        ),
      ),
    );
  }

  void _openOta() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => OtaScreen(ctrl: _ctrl, onToast: _toast),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(
        ctrl: _ctrl,
        onPickImage: _pickImageAndEdit,
        onNavigateTab: (i) => setState(() => _tab = i),
        onOpenEditor: _openEditor,
        onToast: _toast,
      ),
      WorksScreen(
        onPickImage: _pickImageAndEdit,
        onOpenEditor: _openEditor,
      ),
      DeviceScreen(
        ctrl: _ctrl,
        onOpenOta: _openOta,
        onToast: _toast,
      ),
      MineScreen(
        ctrl: _ctrl,
        onNavigateTab: (i) => setState(() => _tab = i),
        onOpenOta: _openOta,
        onToast: _toast,
      ),
    ];

    return Scaffold(
      backgroundColor: AppTheme.surface,
      body: SafeArea(child: pages[_tab]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        backgroundColor: Colors.white.withValues(alpha: 0.94),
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
