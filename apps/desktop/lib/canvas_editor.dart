part of 'main.dart';

extension CanvasEditor on _StudioState {
  Size get sourceSize =>
      Size(original.width.toDouble(), original.height.toDouble());

  void addText() {
    if (editing) finishTyping();
    final layer = Lettering('',
        center: Offset(art.center.dx,
            art.canvas.height * (.36 + art.texts.length % 4 * .11)),
        color: art.profile.palette.last)
      ..canvas = art.canvas
      ..constrain();
    art.texts.add(layer);
    selected = layer;
    editing = true;
    if (view == 2) view = 1;
    render();
  }

  void finishTyping() {
    editing = false;
    canvasFocus.requestFocus();
    edits.endGroup();
    if (selected?.text.trim().isEmpty == true) {
      art.texts.remove(selected);
      selected = null;
      render();
    } else {
      update(() {});
    }
  }

  void zoomPhoto(double value, [Offset? point]) {
    art.scaleAt(sourceSize, value, point ?? art.center);
    render(group: 'zoom');
  }

  void resizeText(Lettering layer, double value) {
    layer.size = value;
    layer.constrain();
    render(group: 'size');
  }

  Widget editableImage() => LayoutBuilder(builder: (ctx, box) {
        final scale = box.maxWidth / art.canvas.width;
        final layer = selected;
        final rect = layer?.rect;
        final outline = rect == null
            ? null
            : Rect.fromLTRB(rect.left * scale, rect.top * scale,
                    rect.right * scale, rect.bottom * scale)
                .inflate(3);
        final handle = outline == null
            ? null
            : Offset(outline.right.clamp(9, box.maxWidth - 9),
                outline.bottom.clamp(9, box.maxHeight - 9));
        Lettering? hit(Offset pos) {
          for (final item in art.texts.reversed) {
            if (item.movable && item.contains(pos / scale, 4 / scale))
              return item;
          }
          return null;
        }

        return Stack(fit: StackFit.expand, children: [
          Listener(
              key: const ValueKey('artboard'),
              onPointerSignal: (event) {
                if (event is! PointerScrollEvent || event.scrollDelta.dy == 0)
                  return;
                GestureBinding.instance.pointerSignalResolver.register(event,
                    (_) {
                  final factor = math.exp(-event.scrollDelta.dy * .0017);
                  final target = hit(event.localPosition);
                  if (target != null && target == selected) {
                    resizeText(target, target.size * factor);
                  } else {
                    zoomPhoto(art.zoom * factor, event.localPosition / scale);
                  }
                });
              },
              child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (e) {
                        if (editing) finishTyping();
                        canvasFocus.requestFocus();
                        update(() => selected = hit(e.localPosition));
                      },
                      onDoubleTapDown: (e) {
                        doubleTarget = hit(e.localPosition);
                      },
                      onDoubleTap: () {
                        if (doubleTarget?.isText == true &&
                            doubleTarget!.movable &&
                            art.texts.contains(doubleTarget))
                          update(() {
                            selected = doubleTarget;
                            editing = true;
                          });
                      },
                      dragStartBehavior: DragStartBehavior.down,
                      onPanCancel: () => update(() => draggingLayer = false),
                      onPanEnd: (_) {
                        edits.endGroup();
                        update(() => draggingLayer = false);
                      },
                      onPanStart: (e) {
                        edits.endGroup();
                        if (editing) finishTyping();
                        canvasFocus.requestFocus();
                        update(() => selected = hit(e.localPosition));
                      },
                      onPanUpdate: (e) {
                        final item = selected;
                        if (item == null) {
                          art.move(sourceSize, art.pan + e.delta / scale);
                        } else {
                          if (!draggingLayer) {
                            draggingLayer = true;
                            dragPoint = item.center;
                          }
                          dragPoint += e.delta / scale;
                          item.center = Offset(
                              snap &&
                                      (dragPoint.dx - art.center.dx).abs() <
                                          5 / scale
                                  ? art.center.dx
                                  : dragPoint.dx,
                              snap &&
                                      (dragPoint.dy - art.center.dy).abs() <
                                          5 / scale
                                  ? art.center.dy
                                  : dragPoint.dy);
                          item.constrain();
                        }
                        render(group: 'drag');
                      },
                      child: RawImage(
                          image: input,
                          fit: BoxFit.fill,
                          filterQuality: FilterQuality.none)))),
          if (draggingLayer && snap && layer?.center.dx == art.center.dx)
            Positioned(
                top: 0,
                bottom: 0,
                left: art.center.dx * scale,
                width: 1,
                child: const IgnorePointer(child: ColoredBox(color: blue))),
          if (draggingLayer && snap && layer?.center.dy == art.center.dy)
            Positioned(
                left: 0,
                right: 0,
                top: art.center.dy * scale,
                height: 1,
                child: const IgnorePointer(child: ColoredBox(color: blue))),
          if (outline != null && layer != null && handle != null) ...[
            Positioned.fromRect(
                rect: outline,
                child: IgnorePointer(
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            border: Border.all(color: blue, width: 1.5),
                            borderRadius: BorderRadius.circular(3))))),
            Positioned(
                left: handle.dx - 10,
                top: handle.dy - 10,
                child: MouseRegion(
                    cursor: SystemMouseCursors.resizeUpLeftDownRight,
                    child: GestureDetector(
                        key: const ValueKey('text-resize'),
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: (e) {
                          final radius =
                              (layer.rect.bottomRight - layer.center);
                          final delta = (radius.dx * e.delta.dx +
                                  radius.dy * e.delta.dy) /
                              scale;
                          resizeText(
                              layer,
                              layer.size *
                                  (1 + delta / radius.distanceSquared));
                        },
                        child: const SizedBox.square(
                            dimension: 20,
                            child: CircleAvatar(
                                backgroundColor: blue,
                                child: Icon(Icons.open_in_full,
                                    color: Colors.white, size: 12)))))),
            if (editing)
              Positioned(
                  left: 5,
                  right: 5,
                  top: layer.center.dy > art.center.dy ? 5 : null,
                  bottom: layer.center.dy <= art.center.dy ? 5 : null,
                  child: Material(
                      elevation: 3,
                      borderRadius: BorderRadius.circular(8),
                      color: Colors.white,
                      child: Row(children: [
                        Expanded(
                            child: TextFormField(
                                key: ObjectKey(layer),
                                autofocus: true,
                                initialValue: layer.text,
                                style: const TextStyle(fontSize: 14),
                                maxLength: 160,
                                minLines: 1,
                                maxLines: 3,
                                keyboardType: TextInputType.multiline,
                                textInputAction: TextInputAction.newline,
                                inputFormatters: [
                                  TextInputFormatter.withFunction((old, next) =>
                                      next.text.split('\n').length > 8
                                          ? old
                                          : next)
                                ],
                                decoration: InputDecoration(
                                    counterText: '',
                                    hintText: tr('输入文字'),
                                    isDense: true,
                                    contentPadding: EdgeInsets.all(10),
                                    border: InputBorder.none),
                                onChanged: (s) {
                                  layer.text = s;
                                  layer.constrain();
                                  render(group: 'typing');
                                },
                                onFieldSubmitted: (_) => finishTyping())),
                        IconButton(
                            tooltip: tr('完成输入'),
                            icon:
                                const Icon(Icons.check, color: blue, size: 18),
                            onPressed: finishTyping)
                      ])))
          ]
        ]);
      });

  Widget framingTools() {
    final layer = selected;
    if (view == 2)
      return label(tr('切换到原图或对比视图，可直接拖动和缩放图片。'), size: 12, color: muted);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        label(tr('取景'), bold: true, size: 12),
        IconButton(
            tooltip: tr('缩小图片'),
            onPressed: () => zoomPhoto(art.zoom / 1.2),
            icon: const Icon(Icons.remove, size: 17)),
        Expanded(
            child: Slider(
                key: const ValueKey('zoom'),
                min: -2,
                max: 4,
                value: math.log(art.zoom) / math.ln2,
                onChanged: (v) => zoomPhoto(math.pow(2, v).toDouble()))),
        IconButton(
            tooltip: tr('放大图片'),
            onPressed: () => zoomPhoto(art.zoom * 1.2),
            icon: const Icon(Icons.add, size: 17)),
        SizedBox(
            width: 54,
            child: label('${(art.zoom * 100).round()}%', size: 12, bold: true)),
        button(tr('铺满裁切'), () {
          art.resetFrame(1);
          render();
        }, flat: true),
      ]),
      if (layer != null) ...[
        if (layer.isText) typeTools(layer),
        Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              if (layer.isText)
                button(tr('编辑文字'), () => update(() => editing = true),
                    icon: Icons.edit_outlined, flat: true),
              IconButton(
                  tooltip: layer.isText ? tr('缩小文字') : tr('缩小元素'),
                  onPressed: () => resizeText(layer,
                      layer.size - (layer.isQr ? layer.qr.moduleCount + 8 : 2)),
                  icon: const Icon(Icons.text_decrease, size: 17)),
              label('${layer.size.round()} px', size: 12),
              IconButton(
                  tooltip: layer.isText ? tr('放大文字') : tr('放大元素'),
                  onPressed: () => resizeText(layer,
                      layer.size + (layer.isQr ? layer.qr.moduleCount + 8 : 2)),
                  icon: const Icon(Icons.text_increase, size: 17)),
              if (!layer.isQr)
                for (final color in art.profile.palette)
                  InkWell(
                      onTap: () {
                        layer.color = color;
                        render();
                      },
                      child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(color),
                              border: Border.all(
                                  color: color == layer.color ? blue : line,
                                  width: 2)))),
              IconButton(
                  tooltip: layer.isText ? tr('删除文字') : tr('删除元素'),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () {
                    art.texts.remove(layer);
                    selected = null;
                    editing = false;
                    edits.endGroup();
                    render();
                  }),
              button(tr('完成'), () {
                finishTyping();
                update(() => selected = null);
              }, flat: true)
            ]),
      ],
      Text(
          layer == null
              ? tr('滚轮缩放图片，拖动背景取景。画布边缘即导出范围。')
              : tr('拖动元素移动，方向键微调，按住 Shift 每次移动 10 px。'),
          style: const TextStyle(fontSize: 11, color: muted))
    ]);
  }
}
