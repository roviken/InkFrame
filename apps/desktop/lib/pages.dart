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

  Future<void> startRealBleScan() async {
    if (scanning) return;
    update(() {
      scanning = true;
      scannedBleDevices = [];
    });
    try {
      await scanSub?.cancel();
      scanSub = UniversalBle.scanStream.listen((d) {
        final name = d.name ?? '';
        if (name.isEmpty) return;
        if (!mounted) return;
        final exists = scannedBleDevices.any((e) => e.deviceId == d.deviceId);
        if (!exists) {
          update(() => scannedBleDevices = [...scannedBleDevices, d]);
        }
      });
      await UniversalBle.startScan();
      await Future.delayed(const Duration(seconds: 4));
      await UniversalBle.stopScan();
    } catch (e) {
      if (mounted) toast('BLE 扫描失败: $e');
    } finally {
      await scanSub?.cancel();
      scanSub = null;
      if (mounted) {
        update(() {
          scanning = false;
          found = true;
        });
      }
    }
  }

  Future<void> toggleRealBleDevice(BleDevice target) async {
    if (connecting || busy) return;
    connecting = true;
    try {
      if (connectedBleDevice?.deviceId == target.deviceId) {
        await UniversalBle.disconnect(target.deviceId);
        if (!mounted) return;
        update(() {
          connectedBleDevice = null;
          connected = false;
          device = null;
        });
        toast('已断开真实 BLE 设备');
      } else {
        if (connectedBleDevice != null) {
          await UniversalBle.disconnect(connectedBleDevice!.deviceId);
        }
        await UniversalBle.connect(target.deviceId);
        await UniversalBle.discoverServices(target.deviceId);
        final info = await negotiate(DemoTransport(DisplayProfile.c4));
        if (!mounted) return;
        update(() {
          connectedBleDevice = target;
          connected = true;
          device = info;
          printProgress = otaProgress = 0;
        });
        toast('已连接 ${target.name ?? target.deviceId}');
      }
    } catch (e) {
      if (mounted) toast('BLE 连接失败: $e');
    } finally {
      connecting = false;
    }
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
                label('扫描并连接周围 InkFrame BLE 设备（ESP32-C3）',
                    color: muted, size: 12)
              ])),
          button(
              scanning ? tr('扫描中…') : tr('开始扫描'),
              scanning ? null : startRealBleScan,
              primary: true)
        ])),
        gap,
        panel(Column(children: [
          heading(
              tr('发现的设备'),
              scanning
                  ? tr('正在扫描')
                  : '${scannedBleDevices.length} 台 BLE 设备'),
          gap,
          for (final d in scannedBleDevices) ...[
            Row(children: [
              Icon(
                Icons.bluetooth,
                color: (d.name ?? '').startsWith('InkFrame') ? blue : muted,
              ),
              gap,
              Expanded(
                  child: label(
                      '${d.name ?? 'Unknown'}  ·  ${d.deviceId}  ${d.rssi != null ? '(${d.rssi} dBm)' : ''}')),
              button(
                connectedBleDevice?.deviceId == d.deviceId
                    ? tr('断开连接')
                    : tr('连接'),
                () => toggleRealBleDevice(d),
              )
            ]),
            const SizedBox(height: 6),
          ],
          if (scannedBleDevices.isEmpty)
            label('点击“开始扫描”搜索周围 InkFrame BLE 设备', color: muted)
        ])),
        gap,
        panel(Column(children: [
          heading(
              tr('设备状态'),
              connectedBleDevice != null
                  ? '${tr('已连接')} · ${connectedBleDevice!.name ?? connectedBleDevice!.deviceId}'
                  : tr('未连接')),
          gap,
          heading(tr('固件版本'), connected ? 'v1.0.0' : tr('等待连接')),
          gap,
          heading(tr('屏幕类型'),
              device != null ? describe(device!.panel) : tr('等待连接')),
          gap,
          heading(tr('信号强度'),
              connectedBleDevice?.rssi != null ? '${connectedBleDevice!.rssi} dBm' : tr('等待连接'))
        ]))
      ]);
  Future<void> checkOnlineOta() async {
    if (checkingUpdate || busy) return;
    update(() {
      checkingUpdate = true;
      otaState = const OtaProgressState(
          stage: OtaStage.checkingUpdate, message: 'Checking GitHub Releases...');
    });
    try {
      final rel = await OtaDownloader().fetchLatestRelease(
          model: device?.panel.colors.id ?? 'C4');
      if (!mounted) return;
      update(() {
        onlineRelease = rel;
        otaState = OtaProgressState(
          stage: OtaStage.idle,
          message: rel != null
              ? 'Found ${rel.tagName} (${rel.assetName})'
              : 'No matching .ifw release found',
        );
      });
    } catch (e) {
      if (!mounted) return;
      update(() {
        otaState = OtaProgressState(
            stage: OtaStage.failed,
            message: 'Online check failed',
            error: e.toString());
      });
    } finally {
      if (mounted) update(() => checkingUpdate = false);
    }
  }

  Future<void> runIfwOtaUpgrade({GitHubReleaseInfo? release}) async {
    if (connectedBleDevice == null) {
      toast('请先在设备页扫描并连接真实的 InkFrame BLE 设备');
      return;
    }
    if (busy) return;
    if (otaPubKeyPem == null || otaPubKeyPem!.isEmpty) {
      toast('请先选择验签公钥 (.pem)');
      return;
    }
    if (release == null && otaIfwBytes == null) {
      toast('请先选择 .ifw 固件包');
      return;
    }
    final realTransport = RealBleOtaTransport(connectedBleDevice!.deviceId);
    try {
      final verifier = EcdsaP256Verifier.fromPem(otaPubKeyPem!);
      final service = OtaService(verifier: verifier);
      final model = device?.panel.colors.id ?? 'C4';

      await realTransport.prepare();
      final transport = BleOtaTransport(realTransport);
      activeOtaTransport = transport;

      void onState(OtaProgressState st) {
        if (!mounted) return;
        update(() {
          otaState = st;
          otaProgress = st.progress;
        });
      }

      if (release != null) {
        await service.upgradeFromOnlineRelease(
          release: release,
          transport: transport,
          expectedModel: model,
          onState: onState,
        );
      } else {
        await service.upgradeFromLocalIfw(
          ifwBytes: otaIfwBytes!,
          transport: transport,
          expectedModel: model,
          onState: onState,
        );
      }
      if (mounted) toast('OTA 升级完成');
    } catch (e) {
      if (mounted) toast('OTA 失败: $e');
    } finally {
      await realTransport.dispose();
      activeOtaTransport = null;
    }
  }

  Widget ota() =>
      panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        heading('InkFrame Firmware', 'ESP32-C3   ·   BLE OTA'),
        gap,
        label(
            '支持本地 .ifw 固件包验签与真实 BLE OTA 传输，也可从 GitHub Releases 检查更新。',
            color: muted),
        gap,
        heading(tr('当前版本'), 'v1.0.0 · 4MB Dual-OTA'),
        gap,
        const Divider(color: line),
        gap,
        Row(children: [
          Expanded(
              child: label(onlineRelease != null
                  ? '${onlineRelease!.tagName} · ${onlineRelease!.assetName}'
                  : 'GitHub Releases 在线检查')),
          button('检查更新',
              checkingUpdate || busy ? null : checkOnlineOta),
          if (onlineRelease != null) ...[
            const SizedBox(width: 8),
            button('在线升级',
                busy ? null : () => runIfwOtaUpgrade(release: onlineRelease),
                primary: true),
          ],
        ]),
        gap,
        Row(children: [
          Expanded(
              child: label(firmware.isEmpty
                  ? '请选择 .ifw 或 .bin 固件文件'
                  : firmware)),
          button(
              tr('选择固件'),
              busy
                  ? null
                  : () async {
                      final file = await openFile(acceptedTypeGroups: [
                        XTypeGroup(
                            label: tr('Firmware'), extensions: ['ifw', 'bin'])
                      ]);
                      if (file != null && mounted) {
                        final bytes = await file.readAsBytes();
                        if (!mounted) return;
                        update(() {
                          firmware = file.name;
                          otaIfwBytes =
                              file.name.toLowerCase().endsWith('.ifw')
                                  ? bytes
                                  : null;
                          otaProgress = 0;
                          otaState = const OtaProgressState();
                        });
                      }
                    }),
          const SizedBox(width: 8),
          button(
              otaPubKeyPem == null ? '选择公钥 (.pem)' : '已加载公钥',
              busy
                  ? null
                  : () async {
                      final keyFile = await openFile(acceptedTypeGroups: [
                        XTypeGroup(label: 'PEM Public Key', extensions: ['pem'])
                      ]);
                      if (keyFile != null && mounted) {
                        final pem = await keyFile.readAsString();
                        if (!mounted) return;
                        update(() => otaPubKeyPem = pem);
                      }
                    }),
        ]),
        gap,
        LinearProgressIndicator(value: otaProgress),
        if (otaState.message.isNotEmpty) ...[
          const SizedBox(height: 6),
          label(
            otaState.error != null
                ? '${otaState.message}: ${otaState.error}'
                : '[${otaState.stage.name}] ${otaState.message}',
            color: otaState.stage == OtaStage.failed ? Colors.red : muted,
          ),
        ],
        if (otaState.manifest != null) ...[
          const SizedBox(height: 4),
          label(
            'IFW: ${otaState.manifest!.model} v${otaState.manifest!.firmwareVersion} · ${otaState.manifest!.firmwareSize} B · ${otaState.manifest!.display.driver}',
            color: muted,
          ),
        ],
        gap,
        Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              button('开始 IFW 升级',
                  !busy && otaIfwBytes != null ? () => runIfwOtaUpgrade() : null,
                  primary: true),
              if (busy && activeOtaTransport != null) ...[
                button('暂停', () => activeOtaTransport?.requestPause()),
                button('中止', () => activeOtaTransport?.requestAbort()),
              ],
              if (connectedBleDevice == null)
                button(tr('连接设备'), () => update(() => page = 3)),
              label(
                  otaProgress == 1
                      ? '升级完成'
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
