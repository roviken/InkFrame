part of 'main.dart';

final directions = {
  LogicalKeyboardKey.arrowUp: Offset(0, -1),
  LogicalKeyboardKey.arrowDown: Offset(0, 1),
  LogicalKeyboardKey.arrowLeft: Offset(-1, 0),
  LogicalKeyboardKey.arrowRight: Offset(1, 0)
};

Uint8List simulatePalette(
    Uint8List source, List<int> standard, List<int> custom) {
  final copy = Uint8List.fromList(source);
  final pixels = ByteData.sublistView(copy);
  final map = {
    for (int i = 0; i < standard.length; i++)
      ((standard[i] << 8) & 0xffffffff) | 255:
          ((custom[i] << 8) & 0xffffffff) | 255
  };
  for (int i = 0; i < copy.length; i += 4) {
    final value = pixels.getUint32(i);
    pixels.setUint32(i, map[value] ?? value);
  }
  return copy;
}

extension CreativeTools on _StudioState {
  Widget dropSurface(Widget child) => DropTarget(
      enable: page == 0 && widget.persistent,
      onDragEntered: (_) => update(() => draggingFile = true),
      onDragExited: (_) => update(() => draggingFile = false),
      onDragDone: (event) async {
        update(() => draggingFile = false);
        if (event.files.length != 1) {
          toast(tr('请一次拖入一张图片'));
          return;
        }
        final file = event.files.single;
        try {
          await importBytes(file.name, await file.readAsBytes());
        } catch (_) {
          toast(tr('无法读取拖入的图片'));
        }
      },
      child: Stack(fit: StackFit.expand, children: [
        child,
        if (draggingFile)
          IgnorePointer(
              child: ColoredBox(
                  color: const Color(0xAAF1F6FF),
                  child: Center(
                      child: Material(
                          color: Colors.transparent,
                          child: panel(label(tr('松开以导入图片'),
                              size: 18, bold: true, color: blue))))))
      ]));
  Future<void> importBytes(String name, Uint8List bytes) async {
    if (!mounted) return;
    if (bytes.isEmpty) {
      toast(tr('图片为空'));
      return;
    }
    await replace(Artwork()
      ..template = null
      ..name = name
      ..profile = art.profile
      ..bytes = bytes);
  }

  Future<void> pasteImage() async {
    try {
      final data = await Pasteboard.image;
      if (data != null && data.isNotEmpty) {
        await importBytes(tr('剪贴板图片'), data);
        return;
      }
      final files = await Pasteboard.files();
      if (files.length == 1 &&
          RegExp(r'\.(png|jpe?g|webp)$', caseSensitive: false)
              .hasMatch(files.first)) {
        final file = File(files.first);
        await importBytes(file.uri.pathSegments.last, await file.readAsBytes());
        return;
      }
      toast(tr('请先复制图片或单个图片文件'));
    } catch (_) {
      toast(tr('无法读取剪贴板图片'));
    }
  }

  void nudge(Offset delta) {
    final item = selected;
    if (item == null || !item.movable) return;
    item.center += delta;
    item.constrain();
    render();
  }

  Future<String?> askValue(String title, String value, {int limit = 80}) async {
    String input = value;
    return showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(title),
                content: TextFormField(
                    initialValue: value,
                    maxLength: limit,
                    autofocus: true,
                    onChanged: (v) => input = v,
                    onFieldSubmitted: (v) {
                      if (v.trim().isNotEmpty) Navigator.pop(ctx, v.trim());
                    }),
                actions: [
                  button(tr('取消'), () => Navigator.pop(ctx)),
                  button(tr('确定'), () {
                    if (input.trim().isNotEmpty)
                      Navigator.pop(ctx, input.trim());
                  }, primary: true)
                ]));
  }

  Future<void> insert(String choice) async {
    if (editing) finishTyping();
    final date = DateTime.now().toIso8601String().substring(0, 10);
    final item = Lettering(choice,
        center: art.center,
        size: 84,
        color: art.profile.colors.ink(art.profile.colors.darkInk))
      ..canvas = art.canvas;
    switch (choice) {
      case '日期':
        item
          ..text = date
          ..size = 26;
      case '二维码':
        final data = await askValue(tr('二维码内容或网址'), '', limit: 120);
        if (!mounted || data == null) return;
        item
          ..kind = ElementKind.qr
          ..text = data
          ..size = 160;
      case '矩形':
        item.kind = ElementKind.rectangle;
      case '圆形':
        item.kind = ElementKind.circle;
      case '边框':
        item
          ..kind = ElementKind.frame
          ..size = art.canvas.height * .96;
    }
    try {
      item.constrain();
    } catch (_) {
      toast(tr('二维码内容过长'));
      return;
    }
    art.texts.add(item);
    selected = item;
    if (view == 2) view = 1;
    canvasFocus.requestFocus();
    render();
  }

  Widget insertMenu() => PopupMenuButton<String>(
      tooltip: tr('插入元素'),
      onSelected: insert,
      itemBuilder: (_) => [
            for (final name in ['二维码', '日期', '边框', '矩形', '圆形'])
              PopupMenuItem(value: name, child: label(tr(name)))
          ],
      child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            label(tr('＋ 插入'), size: 12, bold: true, color: blue),
            const Icon(Icons.arrow_drop_down, color: blue, size: 16)
          ])));

  Widget transformTools() => Column(children: [
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
          button(tr('水平翻转'), () {
            art.flipX = !art.flipX;
            art.pan = Offset(-art.pan.dx, art.pan.dy);
            render();
          }, flat: true, icon: Icons.flip),
          button(tr('垂直翻转'), () {
            art.flipY = !art.flipY;
            art.pan = Offset(art.pan.dx, -art.pan.dy);
            render();
          }, flat: true, icon: Icons.swap_vert),
          button(tr('自由旋转 {0}°', art.angle.round()),
              () => update(() => showAngle = !showAngle),
              flat: true, icon: Icons.rotate_90_degrees_ccw),
          FilterChip(
              label: label(tr('居中吸附'), size: 11),
              selected: snap,
              onSelected: (v) => update(() => snap = v))
        ]),
        if (showAngle)
          Row(children: [
            label('−180°', size: 11),
            Expanded(
                child: Slider(
                    min: -180,
                    max: 180,
                    divisions: 360,
                    value: art.angle,
                    onChangeEnd: (_) => edits.endGroup(),
                    onChanged: (v) {
                      art.angle = v.roundToDouble();
                      art.move(sourceSize, art.pan);
                      render(group: 'angle');
                    })),
            label('180°', size: 11),
            button(tr('复位'), () {
              art.angle = 0;
              art.rotation = 0;
              art.flipX = art.flipY = false;
              art.resetFrame(0);
              render();
            }, flat: true)
          ])
      ]);

  Widget typeTools(Lettering item) {
    void change(VoidCallback action) {
      action();
      item.constrain();
      render();
    }

    return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          SizedBox(
              width: 123,
              child: picker(fontNames.map((v) => tr(v)).toList(), item.font,
                  (i) => change(() => item.font = i))),
          IconButton(
              tooltip: tr('加粗'),
              isSelected: item.bold,
              color: item.bold ? blue : muted,
              icon: const Icon(Icons.format_bold, size: 18),
              onPressed: () => change(() => item.bold = !item.bold)),
          for (int i = 0; i < 3; i++)
            IconButton(
                tooltip: [tr('左对齐'), tr('居中对齐'), tr('右对齐')][i],
                color: item.alignment == i ? blue : muted,
                icon: Icon(
                    [
                      Icons.format_align_left,
                      Icons.format_align_center,
                      Icons.format_align_right
                    ][i],
                    size: 18),
                onPressed: () => change(() => item.alignment = i))
        ]);
  }

  void layerCommand(Lettering item, String cmd) {
    if (editing) finishTyping();
    final i = art.texts.indexOf(item);
    if (i < 0) return;
    switch (cmd) {
      case '显示':
        item.visible = !item.visible;
      case '锁定':
        item.locked = !item.locked;
      case '上移':
        if (i + 1 < art.texts.length)
          art.texts.insert(i + 1, art.texts.removeAt(i));
      case '下移':
        if (i > 0) art.texts.insert(i - 1, art.texts.removeAt(i));
      case '复制':
        item = Lettering.fromJson(item.toJson())
          ..canvas = art.canvas
          ..locked = false
          ..visible = true;
        item.center += const Offset(12, 12);
        item.constrain();
        art.texts.insert(i + 1, item);
      case '删除':
        art.texts.remove(item);
    }
    selected = item.movable && art.texts.contains(item) ? item : null;
    canvasFocus.requestFocus();
    render();
  }

  Widget layers() =>
      panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        heading(tr('图层'), tr('{0} 个元素', art.texts.length)),
        gap,
        if (art.texts.isEmpty)
          label(tr('添加文字或插入元素后，可在这里管理。'), size: 11, color: muted),
        for (final item in art.texts.reversed)
          Container(
              decoration: BoxDecoration(
                  color: item == selected ? const Color(0xffe9f2ff) : null,
                  borderRadius: BorderRadius.circular(7)),
              child: Row(children: [
                IconButton(
                    tooltip: item.visible ? tr('隐藏') : tr('显示'),
                    icon: Icon(
                        item.visible
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 16),
                    onPressed: () => layerCommand(item, '显示')),
                Expanded(
                    child: InkWell(
                        onTap: !item.movable
                            ? null
                            : () {
                                if (editing) finishTyping();
                                if (!art.texts.contains(item)) return;
                                update(() {
                                  selected = item;
                                  if (view == 2) view = 1;
                                });
                                canvasFocus.requestFocus();
                              },
                        child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            child: label(
                                item.isQr
                                    ? tr('二维码')
                                    : !item.isText
                                        ? tr(item.text)
                                        : item.text.isEmpty
                                            ? tr('文字')
                                            : item.text.replaceAll('\n', ' '),
                                size: 12,
                                color: item.movable ? ink : muted)))),
                IconButton(
                    tooltip: item.locked ? tr('解锁') : tr('锁定'),
                    icon: Icon(item.locked ? Icons.lock : Icons.lock_open,
                        size: 16),
                    onPressed: () => layerCommand(item, '锁定')),
                PopupMenuButton<String>(
                    tooltip: tr('图层操作'),
                    onSelected: (cmd) => layerCommand(item, cmd),
                    itemBuilder: (_) => [
                          for (final cmd in ['上移', '下移', '复制', '删除'])
                            PopupMenuItem(
                                value: cmd,
                                enabled: cmd == '复制' ||
                                    !item.locked &&
                                        (cmd != '上移' ||
                                            item != art.texts.last) &&
                                        (cmd != '下移' ||
                                            item != art.texts.first),
                                child: label(tr(cmd)))
                        ])
              ]))
      ]));
  Future<void> calibrate() async {
    final values = art.palette
        .map((c) => c.toRadixString(16).substring(2).toUpperCase())
        .toList();
    final key = GlobalKey<FormState>();
    final result = await showDialog<List<int>>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(tr('{0} 预览校准', art.profile.label)),
                content: Form(
                    key: key,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(tr('输入实测 RGB 色值。仅影响当前作品预览，PNG 仍使用标准色板。'),
                          style: TextStyle(fontSize: 13)),
                      for (int i = 0; i < values.length; i++)
                        TextFormField(
                            initialValue: values[i],
                            decoration: InputDecoration(
                                labelText: tr(art.profile.colors.inks[i].label),
                                prefixText: '#'),
                            validator: (v) =>
                                RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(v ?? '')
                                    ? null
                                    : tr('请输入六位十六进制颜色'),
                            onChanged: (v) => values[i] = v)
                    ])),
                actions: [
                  button(tr('恢复默认'), () => Navigator.pop(ctx, <int>[])),
                  button(tr('取消'), () => Navigator.pop(ctx)),
                  button(tr('应用'), () {
                    if (key.currentState!.validate())
                      Navigator.pop(
                          ctx,
                          values
                              .map((s) => int.parse('ff$s', radix: 16))
                              .toList());
                  }, primary: true)
                ]));
    if (!mounted || result == null) return;
    if (result.isEmpty) {
      art.calibration.remove(art.profile.id);
    } else {
      art.calibration[art.profile.id] = result;
    }
    render();
  }
}
