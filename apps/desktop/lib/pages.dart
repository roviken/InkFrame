part of 'main.dart';

extension Pages on _StudioState {
  bool get busy =>
      printProgress > 0 && printProgress < 1 ||
      otaProgress > 0 && otaProgress < 1;
  Future<void> connect() async {
    if (connecting) return;
    if (busy) {
      toast(tr('请等待模拟任务结束'));
      return;
    }
    if (!connected) {
      connecting = true;
      try {
        final info = await negotiate(DemoTransport(demoPanel));
        if (!mounted) return;
        device = info;
      } catch (_) {
        toast(tr('设备能力不兼容'));
        return;
      } finally {
        connecting = false;
      }
    } else {
      device = null;
    }
    update(() {
      connected = !connected;
      found = true;
      printProgress = otaProgress = 0;
    });
    toast(connected ? tr('已连接演示设备') : tr('已断开连接'));
  }

  Future<void> simulate(bool ota) async {
    if (!connected) {
      toast(tr('请先连接演示设备'));
      return;
    }
    if (!ota && device?.panel != art.profile) {
      toast(tr('作品与演示设备的面板不匹配，请在设备连接页核对屏幕型号'));
      return;
    }
    if (busy) return;
    for (int i = 1; i <= 20; i++) {
      if (!mounted) return;
      update(() {
        if (ota) {
          otaProgress = i / 20;
        } else {
          printProgress = i / 20;
        }
      });
      await Future.delayed(const Duration(milliseconds: 110));
    }
    if (ota || notify) toast(ota ? tr('模拟升级完成') : tr('模拟打印完成'));
  }

  Widget devices() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        panel(Row(children: [
          const Icon(Icons.bluetooth_searching, color: blue),
          gap,
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                label(tr('蓝牙设备发现'), bold: true),
                label(tr('演示模式 · 不会访问真实蓝牙设备'), color: muted, size: 12)
              ])),
          button(
              scanning ? tr('扫描中…') : tr('开始扫描'),
              scanning
                  ? null
                  : () async {
                      update(() => scanning = true);
                      await Future.delayed(const Duration(seconds: 1));
                      if (mounted)
                        update(() {
                          scanning = false;
                          found = true;
                        });
                    },
              primary: true)
        ])),
        gap,
        panel(Column(children: [
          heading(
              tr('发现的设备'),
              scanning
                  ? tr('正在扫描')
                  : found
                      ? tr('1 台演示设备')
                      : tr('等待扫描')),
          gap,
          if (found)
            Row(children: [
              const Icon(Icons.developer_board, color: blue),
              gap,
              Expanded(
                  child: label(tr('InkFrame_C3A7   ·   ESP32-C3   ·   演示'))),
              button(connected ? tr('断开连接') : tr('连接'), connect)
            ])
          else
            label(tr('开始扫描以查看演示设备'), color: muted)
        ])),
        gap,
        panel(Column(children: [
          if (!connected) ...[
            heading(tr('演示设备面板'), tr('独立于作品')),
            gap,
            picker(models, DisplayProfile.values.indexOf(demoPanel),
                (i) => update(() => demoPanel = DisplayProfile.values[i])),
            gap
          ],
          heading(tr('设备状态'), connected ? tr('已连接') : tr('未连接')),
          gap,
          heading(tr('固件版本'), tr('v1.0.0 · 演示')),
          gap,
          heading(tr('屏幕类型'),
              device != null ? describe(device!.panel) : tr('等待连接')),
          gap,
          heading(tr('电池状态'), tr('待设备上报')),
          gap,
          heading(tr('信号强度'), tr('待设备上报'))
        ]))
      ]);
  Widget ota() =>
      panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        heading('InkFrame Firmware', 'ESP32-C3   ·   BLE'),
        gap,
        label(tr('演示模式仅展示升级进度，不会上传文件或写入设备。'), color: muted),
        gap,
        heading(tr('当前版本'), tr('v1.0.0 · 演示')),
        gap,
        const Divider(color: line),
        gap,
        Row(children: [
          Expanded(
              child: label(firmware.isEmpty ? tr('请选择 .ifw 或 .bin 固件文件') : firmware)),
          button(
              tr('选择固件'),
              busy
                  ? null
                  : () async {
                      final file = await openFile(acceptedTypeGroups: [
                        XTypeGroup(
                            label: tr('Firmware'), extensions: ['ifw', 'bin'])
                      ]);
                      if (file != null && mounted)
                        update(() {
                          firmware = file.name;
                          otaProgress = 0;
                        });
                    })
        ]),
        gap,
        LinearProgressIndicator(value: otaProgress),
        gap,
        Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              button(tr('模拟升级'),
                  !busy && firmware.isNotEmpty ? () => simulate(true) : null,
                  primary: true),
              if (!connected) button(tr('连接设备'), () => update(() => page = 3)),
              label(
                  otaProgress == 1
                      ? tr('模拟升级完成')
                      : '${(otaProgress * 100).round()}%',
                  color: muted)
            ])
      ]));

  Widget templatePage() => Wrap(spacing: 14, runSpacing: 14, children: [
        for (int i = 0; i < templates.length; i++)
          SizedBox(
              width: 260,
              child: panel(Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Thumbnail(i),
                    gap,
                    button(
                        tr(templates[i]),
                        () => replace(Artwork()
                          ..template = i
                          ..name = tr(templates[i])
                          ..profile = art.profile),
                        icon: Icons.add)
                  ])))
      ]);
  Future<void> preference(VoidCallback change) async {
    update(change);
    if (library == null) return;
    draftTimer?.cancel();
    try {
      await library!.store('settings', {
        'locale': language.locale.toLanguageTag(),
        'profile': defaultProfile.id,
        'auto': autoSave,
        'notify': notify
      });
      if (autoSave) await saveDraft();
    } catch (_) {
      toast(tr('设置写入失败'));
    }
  }

  Widget settings() =>
      panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Image.asset('assets/inkframe.png',
              width: 54, height: 54, excludeFromSemantics: true),
          gap,
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                label('InkFrame Studio', size: 17, bold: true),
                label('Create. Preview. Print.', color: muted, size: 12)
              ]))
        ]),
        gap,
        const Divider(color: line),
        gap,
        label(tr('界面语言'), bold: true),
        gap,
        SizedBox(
            key: const ValueKey('language-picker'),
            width: 260,
            child: picker(
                StudioLanguage.values.map((v) => v.nativeName).toList(),
                language.index,
                (i) =>
                    preference(() => setLanguage(StudioLanguage.values[i])))),
        gap,
        const Divider(color: line),
        gap,
        label(tr('新建画布默认屏幕'), bold: true),
        gap,
        SizedBox(
            width: 260,
            child: picker(
                models,
                DisplayProfile.values.indexOf(defaultProfile),
                (i) => preference(
                    () => defaultProfile = DisplayProfile.values[i]))),
        gap,
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: label(tr('自动保存并恢复上次草稿')),
            value: autoSave,
            onChanged: (v) => preference(() => autoSave = v)),
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: label(tr('模拟打印完成通知')),
            value: notify,
            onChanged: (v) => preference(() => notify = v))
      ]));
}

class _Thumbnail extends StatefulWidget {
  final int id;
  const _Thumbnail(this.id);
  @override
  State<_Thumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends State<_Thumbnail> {
  late final ui.Image image = templateImage(widget.id);
  @override
  Widget build(BuildContext context) =>
      RawImage(image: image, fit: BoxFit.contain);
  @override
  void dispose() {
    image.dispose();
    super.dispose();
  }
}
