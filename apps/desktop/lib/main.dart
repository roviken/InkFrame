import 'package:ble_protocol/ble_protocol.dart';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'dart:async';
import 'package:flutter/services.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:file_selector/file_selector.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:flutter/foundation.dart';
// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:inkframe_engine/inkframe_engine.dart';
import 'artwork.dart';
import 'library.dart';
import 'edits.dart';
part 'shell.dart';
part 'editor.dart';
part 'canvas_editor.dart';
part 'pages.dart';
part 'tools.dart';
part 'collection.dart';

void main() => runApp(const InkFrameStudio());

class InkFrameStudio extends StatelessWidget {
  final bool persistent;
  const InkFrameStudio({super.key, this.persistent = true});
  @override
  Widget build(BuildContext context) => MaterialApp(
      title: 'InkFrame Studio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
          scaffoldBackgroundColor: bg,
          fontFamilyFallback: const ['Microsoft YaHei', 'PingFang SC'],
          colorScheme: ColorScheme.fromSeed(seedColor: blue)
              .copyWith(primary: blue, surface: Colors.white),
          sliderTheme: const SliderThemeData(
              trackHeight: 4,
              thumbShape: RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: RoundSliderOverlayShape(overlayRadius: 13))),
      home: Studio(persistent));
}

class Studio extends StatefulWidget {
  final bool persistent;
  const Studio(this.persistent, {super.key});
  @override
  State<Studio> createState() => _StudioState();
}

class _StudioState extends State<Studio> {
  bool draggingFile = false,
      snap = true,
      draggingLayer = false,
      showAngle = false;
  Offset dragPoint = Offset.zero;
  final canvasFocus = FocusNode();
  final searchBox = TextEditingController();
  bool starredOnly = false, trashOnly = false;
  final records = <String, Map<String, dynamic>>{};
  int queryId = 0;
  bool indexing = false;
  ui.Image? simulation;
  final edits = EditStack();
  AppLifecycleListener? lifecycle;
  Timer? groupTimer;
  int historyOffset = 0;
  bool saving = false;
  bool hasSavedVersion = false;
  int draftRevision = -1;
  Artwork art = Artwork();
  Lettering? selected, doubleTarget;
  bool editing = false;
  late ui.Image original;
  ui.Image? input, output;
  Library? library;
  int page = 0, view = 0, revision = 0;
  Timer? debounce, draftTimer;
  bool ready = false,
      saved = false,
      connected = false,
      scanning = false,
      found = false,
      autoSave = true,
      notify = true;
  DeviceCapabilities? device;
  DisplayProfile demoPanel = DisplayProfile.c4;
  bool connecting = false;
  DisplayProfile defaultProfile = DisplayProfile.c4;
  String firmware = '';
  double printProgress = 0, otaProgress = 0;
  List<String> history = [];
  void update(VoidCallback callback) => setState(callback);
  void toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
          content: Text(text),
          width: 310,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2)));
  }

  @override
  void initState() {
    super.initState();
    original = templateImage(0);
    edits.reset(art);
    render(dirty: false);
    if (widget.persistent) {
      lifecycle = AppLifecycleListener(onExitRequested: requestExit);
      restore();
    }
  }

  Future<ui.AppExitResponse> requestExit() async {
    if (saving) return ui.AppExitResponse.cancel;
    if (autoSave &&
        draftRevision != revision &&
        (edits.changed || draftTimer != null)) {
      draftTimer?.cancel();
      if (!await saveDraft()) return ui.AppExitResponse.cancel;
    } else if (!autoSave && !await confirmSwitch()) {
      return ui.AppExitResponse.cancel;
    }
    await library?.pending;
    return ui.AppExitResponse.exit;
  }

  Future<bool> confirmSwitch() async {
    if (!edits.changed) return true;
    final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('保留当前作品？'),
                content: const Text('当前修改还没有保存到作品历史。'),
                actions: [
                  button('取消', () => Navigator.pop(ctx)),
                  button('放弃修改', () => Navigator.pop(ctx, 'discard')),
                  button('保存作品', () => Navigator.pop(ctx, 'save'),
                      primary: true)
                ]));
    if (!mounted) return false;
    if (choice == 'save') {
      if (!ready || saving) {
        toast('正在生成预览或保存，请稍后重试');
        return false;
      }
      await save();
      return mounted && !edits.changed;
    }
    return choice == 'discard';
  }

  void step(bool forward) {
    if (forward ? !edits.canRedo : !edits.canUndo) return;
    selected = doubleTarget = null;
    editing = false;
    art = edits.step(art, forward: forward);
    render(record: false);
  }

  Future<void> restore() async {
    final start = revision;
    try {
      final db = library = await Library.open();
      if (await db.file('settings').exists()) {
        final settings = await db.read('settings');
        autoSave = settings['auto'];
        notify = settings['notify'];
        defaultProfile = DisplayProfile.resolve(settings['profile']);
      }
      history = await db.list();
      if (await db.file('catalog').exists()) {
        final catalog = await db.read('catalog');
        for (final key in history) {
          if (catalog[key] is Map<String, dynamic>) records[key] = catalog[key];
        }
      }
      if (!mounted || revision != start) return;
      if (autoSave && await db.file('draft').exists()) {
        final (draft, changed, archived) = await db.loadDocument('draft');
        if (mounted && revision == start)
          await replace(draft,
              restoring: true, modified: changed, fromHistory: archived);
      } else if (mounted && revision == start) {
        art.profile = defaultProfile;
        edits.reset(art);
        render(dirty: false);
      }
    } catch (_) {
      toast('本地工作区读取失败，仍可编辑和导出');
    }
  }

  Future<void> replace(Artwork next,
      {bool restoring = false,
      bool fromHistory = false,
      bool modified = false}) async {
    final start = revision;
    if (!restoring && !await confirmSwitch()) return;
    if (!mounted || start != revision) return;
    try {
      final decoded = await decodeSource(next);
      if (!mounted || start != revision) {
        decoded.dispose();
        return;
      }
      original.dispose();
      original = decoded;
      selected = doubleTarget = null;
      editing = false;
      art = next;
      edits.reset(art, modified: modified);
      hasSavedVersion = fromHistory;
      if (!restoring) page = 0;
      render(dirty: !restoring, record: false);
      saved = fromHistory;
    } catch (_) {
      toast('无法打开图片，请检查文件格式');
    }
  }

  void render({bool dirty = true, bool record = true, String? group}) {
    final id = ++revision;
    debounce?.cancel();
    if (dirty) {
      if (record) edits.record(art, group);
      groupTimer?.cancel();
      if (group == 'zoom' || group == 'size')
        groupTimer = Timer(const Duration(milliseconds: 450), edits.endGroup);
      saved = hasSavedVersion && !edits.changed;
      draftTimer?.cancel();
      if (autoSave)
        draftTimer = Timer(const Duration(milliseconds: 700), saveDraft);
    }
    setState(() {
      ready = false;
      input?.dispose();
      input = compose(art, original);
    });
    debounce = Timer(const Duration(milliseconds: 55), () async {
      try {
        final pixels = await input!.toByteData();
        if (!mounted || id != revision) return;
        final rgba = await compute(processImage, (
          pixels!.buffer.asUint8List(),
          art.profile,
          art.method,
          List<double>.of(art.levels)
        ));
        if (!mounted || id != revision) return;
        preserveCodes(art, pixels.buffer.asUint8List(), rgba);
        final preview = art.calibration.containsKey(art.profile.id)
            ? await toImage(
                simulatePalette(rgba, art.profile.palette, art.palette),
                art.profile)
            : null;
        final result = await toImage(rgba, art.profile);
        if (!mounted || id != revision) {
          preview?.dispose();
          result.dispose();
          return;
        }
        setState(() {
          simulation?.dispose();
          simulation = preview;
          output?.dispose();
          output = result;
          ready = true;
        });
      } catch (_) {
        if (id == revision) toast('预览生成失败，请重新调整');
      }
    });
  }

  Future<bool> saveDraft() async {
    final start = revision;
    try {
      if (library == null) throw StateError('Workspace unavailable');
      await library!.save(art, 'draft', changed: edits.changed, saved: saved);
      draftRevision = start;
      return start == revision;
    } catch (_) {
      toast('草稿保存失败');
      return false;
    }
  }

  Future<void> save({bool export = false}) async {
    if (!ready || saving) return;
    setState(() => saving = true);
    final id = revision;
    try {
      final bytes = (await output!.toByteData(format: ui.ImageByteFormat.png))!
          .buffer
          .asUint8List();
      if (!mounted || revision != id) return;
      if (export) {
        final target = await getSaveLocation(
            suggestedName: 'inkframe.png',
            acceptedTypeGroups: const [
              XTypeGroup(label: 'PNG', extensions: ['png'])
            ]);
        if (target == null) return;
        await File(target.path).writeAsBytes(bytes);
        toast('已导出 ${art.profile.display.resolution} PNG');
        return;
      }
      final versionName = art.name;
      final key = '${DateTime.now().microsecondsSinceEpoch}.inkframe';
      await library!.save(art, key, preview: bytes);
      if (mounted)
        setState(() {
          history.insert(0, key);
          records[key] = {'name': versionName};
          historyOffset = 0;
          saved = revision == id;
          if (saved) {
            edits.markClean();
            edits.endGroup();
            hasSavedVersion = true;
          }
        });
      if (mounted && saved && autoSave) {
        draftTimer?.cancel();
        draftRevision = -1;
        await saveDraft();
      }
      toast('作品已保存到本地历史');
    } catch (_) {
      toast('保存失败，请检查磁盘和文件权限');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> importImage() async {
    try {
      final file = await openFile(acceptedTypeGroups: const [
        XTypeGroup(label: '图片', extensions: ['png', 'jpg', 'jpeg', 'webp'])
      ]);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (mounted)
        await replace(Artwork()
          ..name = file.name
          ..profile = art.profile
          ..bytes = bytes
          ..template = null);
    } catch (_) {
      toast('图片读取失败');
    }
  }

  @override
  void dispose() {
    canvasFocus.dispose();
    searchBox.dispose();
    simulation?.dispose();
    lifecycle?.dispose();
    groupTimer?.cancel();
    debounce?.cancel();
    draftTimer?.cancel();
    original.dispose();
    input?.dispose();
    output?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
          bindings: {
            if (page == 0 && !editing) ...{
              const SingleActivator(LogicalKeyboardKey.keyV, control: true):
                  pasteImage,
              const SingleActivator(LogicalKeyboardKey.keyV, meta: true):
                  pasteImage,
              if (selected != null && view != 2)
                for (final dir in directions.entries)
                  for (final fast in [true, false])
                    SingleActivator(dir.key, shift: fast): () =>
                        nudge(dir.value * (fast ? 10 : 1)),
              for (final key in [
                LogicalKeyboardKey.control,
                LogicalKeyboardKey.meta
              ])
                SingleActivator(LogicalKeyboardKey.keyZ,
                    control: key == LogicalKeyboardKey.control,
                    meta: key == LogicalKeyboardKey.meta): () => step(false),
              const SingleActivator(LogicalKeyboardKey.keyY, control: true):
                  () => step(true),
              const SingleActivator(LogicalKeyboardKey.keyZ,
                  meta: true, shift: true): () => step(true),
              const SingleActivator(LogicalKeyboardKey.keyZ,
                  control: true, shift: true): () => step(true),
            }
          },
          child: Focus(
              focusNode: canvasFocus,
              autofocus: true,
              child: dropSurface(shell(MediaQuery.sizeOf(context).width))));
}
