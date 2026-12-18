part of 'main.dart';

extension Editor on _StudioState {
  String describe(DisplayProfile p) =>
      'InkFrame ${p.display.inches}″ · ${tr("{0} · {1} 色", p.colors.id, p.palette.length)}';
  List<String> get models => DisplayProfile.values.map(describe).toList();
  Widget editor() => LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 860;
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    panel(
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          gap,
                          label(tr('屏幕型号'), size: 12, color: muted),
                          gap,
                          SizedBox(
                              width: 204,
                              child: picker(models,
                                  DisplayProfile.values.indexOf(art.profile),
                                  (i) {
                                if (editing) finishTyping();
                                try {
                                  art.switchPanel(DisplayProfile.values[i]);
                                } on StateError {
                                  toast(tr('图层超出目标画布范围'));
                                  return;
                                }
                                selected = doubleTarget = null;
                                render();
                              }))
                        ]),
                        padding: 5),
                    panel(
                        label(tr('分辨率   {0}', art.profile.display.resolution),
                            size: 12),
                        padding: 14),
                    panel(
                        label(tr('尺寸   {0} inch', art.profile.display.inches),
                            size: 12),
                        padding: 14),
                    label(tr('  ●  本地预览引擎'), size: 12, color: green)
                  ]),
              gap,
              if (wide)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: preview()),
                  gap,
                  SizedBox(
                      width: box.maxWidth > 1080 ? 330 : 284, child: controls())
                ])
              else ...[preview(), gap, controls()]
            ]);
      });
  Widget screen(bool source) => Column(children: [
        Row(children: [
          Expanded(
              child: label(source ? tr('SOURCE IMAGE') : tr('E-PAPER OUTPUT'),
                  color: muted, size: 10, bold: true)),
          label(source ? 'RGB' : tr('{0} COLORS', art.palette.length),
              color: muted, size: 10)
        ]),
        gap,
        Container(
            padding: const EdgeInsets.all(10),
            constraints: const BoxConstraints(minHeight: 300, maxHeight: 424),
            decoration: BoxDecoration(
                color: const Color(0xfff1f1f4),
                border: Border.all(color: line),
                borderRadius: BorderRadius.circular(9)),
            child: Center(
                heightFactor: 1,
                child: AspectRatio(
                    aspectRatio: art.canvas.aspectRatio,
                    child: source
                        ? MediaQuery(
                            data: MediaQuery.of(context).copyWith(
                                gestureSettings:
                                    const DeviceGestureSettings(touchSlop: 3)),
                            child: editableImage())
                        : RawImage(
                            image: simulation ?? output,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.none)))),
        if (!source && !ready) const LinearProgressIndicator(minHeight: 2)
      ]);

  Widget preview() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        panel(Column(children: [
          Row(children: [
            label(tr('画布预览'), bold: true),
            gap,
            Expanded(child: label(art.name, size: 11, color: muted)),
            Container(
                decoration: BoxDecoration(
                    color: bg, borderRadius: BorderRadius.circular(8)),
                padding: const EdgeInsets.all(3),
                child: Row(children: [
                  for (int i = 0; i < 3; i++)
                    InkWell(
                        onTap: () => update(() => view = i),
                        child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 6),
                            decoration: BoxDecoration(
                                color: i == view ? Colors.white : null,
                                borderRadius: BorderRadius.circular(6)),
                            child: label([tr('对比'), tr('原图'), tr('墨水屏效果')][i],
                                color: i == view ? blue : muted,
                                size: 11,
                                bold: i == view)))
                ]))
          ]),
          gap,
          LayoutBuilder(builder: (ctx, box) {
            if (view != 0) return screen(view == 1);
            return box.maxWidth < 440
                ? Column(children: [screen(true), gap, screen(false)])
                : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: screen(true)),
                    gap,
                    Expanded(child: screen(false))
                  ]);
          }),
          gap,
          Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (int i = 0; i < art.palette.length; i++) ...[
                  Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                          color: Color(art.palette[i]),
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: line))),
                  label('  ${tr(art.profile.colors.inks[i].label)}',
                      size: 11, color: muted),
                  gap
                ]
              ]),
          gap,
          const Divider(color: line),
          Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton(
                        tooltip: tr('撤销'),
                        onPressed: edits.canUndo ? () => step(false) : null,
                        icon: const Icon(Icons.undo, size: 18)),
                    IconButton(
                        tooltip: tr('重做'),
                        onPressed: edits.canRedo ? () => step(true) : null,
                        icon: const Icon(Icons.redo, size: 18)),
                    button(tr('旋转'), () {
                      art.rotation = (art.rotation + 1) % 4;
                      art.move(sourceSize, Offset(-art.pan.dy, art.pan.dx));
                      render();
                    }, icon: Icons.rotate_right, flat: true),
                    button(tr('适配画布'), () {
                      art.resetFrame(0);
                      render();
                    }, icon: Icons.fit_screen_outlined, flat: true),
                    button(tr('添加文字'), addText, icon: Icons.title, flat: true),
                    insertMenu(),
                    button(
                        tr('导出 PNG'), ready ? () => save(export: true) : null,
                        icon: Icons.download_outlined, flat: true),
                    label('  ${art.profile.display.resolution} px',
                        size: 11, color: muted)
                  ])),
          framingTools(),
          transformTools()
        ])),
        gap,
        panel(Row(children: [
          const Icon(Icons.add_photo_alternate_outlined, size: 28, color: blue),
          gap,
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                label(tr('导入你的图片'), bold: true),
                label(tr('拖入图片或 Ctrl+V 粘贴 · PNG / JPG / WebP'),
                    color: muted, size: 11)
              ])),
          button(tr('粘贴'), pasteImage, flat: true),
          button(tr('选择文件'), importImage)
        ])),
        gap,
        panel(Row(children: [
          SizedBox(
              width: 80,
              height: 60,
              child: RawImage(image: simulation ?? output)),
          gap,
          Expanded(
              child: label(
                  '${art.profile.display.resolution} px  ·  ${art.profile.colors.id}  ·  ${art.profile.display.inches} inch',
                  color: muted,
                  size: 12)),
          button('', importImage, icon: Icons.add)
        ]))
      ]);

  Widget controls() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          heading(tr('图像调整'), tr('ADJUST')),
          gap,
          for (int i = 0; i < 3; i++) ...[
            heading([tr('亮度'), tr('对比度'), tr('饱和度')][i],
                art.levels[i].round().toString()),
            Slider(
                value: art.levels[i],
                onChangeEnd: (_) => edits.endGroup(),
                min: -100,
                max: 100,
                onChanged: (v) {
                  art.levels[i] = v.roundToDouble();
                  render(group: 'adjust$i');
                })
          ],
          gap,
          label(tr('抖动算法'), size: 12, color: muted),
          const SizedBox(height: 5),
          picker(
              art.profile.colors.methods
                  .map((m) => tr(algorithms[m.index]))
                  .toList(),
              art.profile.colors.methods.indexOf(art.method), (v) {
            art.method = art.profile.colors.methods[v];
            render();
          }),
          gap,
          label(tr('图像适配'), size: 12, color: muted),
          const SizedBox(height: 5),
          picker(fits.map((v) => tr(v)).toList(), art.fit, (v) {
            art.resetFrame(v);
            render();
          }),
          gap,
          button(tr('重置调整'), () {
            art.levels = [0, 0, 0];
            art.method = art.profile.colors.methods.first;
            art.resetFrame(0);
            render();
          })
        ])),
        gap,
        panel(Column(children: [
          heading(
              art.calibration.containsKey(art.profile.id)
                  ? tr('自定义预览')
                  : tr('颜色预览'),
              tr('{0} · {1} 色', art.profile.colors.id, art.palette.length)),
          gap,
          Row(children: [
            for (int i = 0; i < art.palette.length; i++)
              Expanded(
                  child: Column(children: [
                Container(
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    height: 30,
                    decoration: BoxDecoration(
                        color: Color(art.palette[i]),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: line))),
                label(tr(art.profile.colors.inks[i].label),
                    size: 11, color: muted)
              ]))
          ]),
          button(tr('校准预览色'), calibrate, flat: true, icon: Icons.tune)
        ])),
        gap,
        layers(),
        gap,
        panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          heading(tr('输出设备'), connected ? tr('已连接 · 演示') : tr('未连接 · 演示')),
          gap,
          Row(children: [
            const Icon(Icons.developer_board, color: blue),
            gap,
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  label('ESP32-C3', bold: true),
                  label(device?.panel.label ?? tr('BLE · 演示'),
                      size: 11, color: muted)
                ])),
            button(connected ? tr('断开连接') : tr('连接设备'), connect)
          ]),
          gap,
          const Divider(color: line),
          gap,
          heading(tr('准备打印'), tr('PRINT')),
          gap,
          button(
              tr('发送到墨水屏（模拟）'), ready && !busy ? () => simulate(false) : null,
              primary: true, icon: Icons.print_outlined),
          if (printProgress > 0) ...[
            gap,
            LinearProgressIndicator(value: printProgress),
            label(printProgress == 1 ? tr('模拟打印完成') : tr('正在模拟发送…'), size: 11)
          ]
        ]))
      ]);
}

Widget heading(String title, String note) => Row(children: [
      Expanded(child: label(title, bold: true)),
      label(note, size: 11, color: muted)
    ]);
