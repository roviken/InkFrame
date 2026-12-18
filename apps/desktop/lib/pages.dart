part of 'main.dart';

bool inkFrameCandidate(BleDevice d) =>
    d.services.contains(RealBleOtaTransport.serviceUuid) ||
    RegExp(r'^InkFrame(?:[-_]|$)', caseSensitive: false).hasMatch(d.name ?? '');

bool supportsInkFrameOta(List<BleService> services) => services.any((s) {
      if (s.uuid != RealBleOtaTransport.serviceUuid) return false;
      final ids = s.characteristics.map((c) => c.uuid).toSet();
      return ids.containsAll(
          [RealBleOtaTransport.ctrlCharUuid, RealBleOtaTransport.dataCharUuid]);
    });

String bleName(BleDevice d) =>
    (d.rawName ?? '').trim().isEmpty ? d.deviceId : d.rawName!.trim();

// The advertised model is a selection hint. Firmware verifies the IFW target.
String? advertisedModel(BleDevice? d) =>
    RegExp(r'^InkFrame-([A-Za-z0-9]+)-[0-9a-fA-F]{8}$')
        .firstMatch(d?.name ?? '')
        ?.group(1);

extension Pages on _StudioState {
  bool get connected => connectedBleDevice != null;
  String get currentName =>
      connected ? bleName(connectedBleDevice!) : tr('未连接');
  String get connectionLabel => connecting
      ? tr('连接处理中…')
      : connected
          ? tr('已连接')
          : tr('未连接');
  String get reportedVersion =>
      connected ? (bleVersion ?? tr('未上报')) : tr('等待连接');
  bool get busy => upgrading || checkingUpdate;
  bool get canUpgrade =>
      connected &&
      !connecting &&
      !busy &&
      advertisedModel(connectedBleDevice) != null;

  void clearConnection() {
    linkSub?.cancel();
    linkSub = null;
    connectedBleDevice = null;
    bleVersion = null;
    onlineRelease = null;
    activeOtaTransport?.requestAbort();
    otaProgress = 0;
    otaState = const OtaProgressState();
  }

  Future<void> toggleRealBleDevice(BleDevice target) async {
    if (connecting || busy || scanning) return;
    update(() => connecting = true);
    final id = target.deviceId;
    bool opening = false;
    try {
      final old = connectedBleDevice;
      if (old != null) {
        await UniversalBle.disconnect(old.deviceId);
        if (!mounted) return;
        update(clearConnection);
        if (old.deviceId == id) return;
      }
      opening = true;
      await UniversalBle.connect(id);
      final services = await UniversalBle.discoverServices(id);
      if (!supportsInkFrameOta(services)) throw FormatException(tr('设备不兼容'));
      String? version;
      if (services.any((s) =>
          s.uuid == BleUuidParser.string('180a') &&
          s.characteristics
              .any((c) => c.uuid == BleUuidParser.string('2a26')))) {
        try {
          final bytes = await UniversalBle.read(id, '180a', '2a26',
              timeout: const Duration(seconds: 3));
          final value = utf8.decode(bytes).trim();
          if (value.isNotEmpty) version = value;
        } catch (_) {/* Optional Device Information Service. */}
      }
      if (!mounted) {
        await UniversalBle.disconnect(id);
        return;
      }
      var lost = false;
      linkSub = UniversalBle.connectionStream(id).listen((up) {
        if (up) return;
        lost = true;
        if (mounted && connectedBleDevice?.deviceId == id)
          update(clearConnection);
      });
      final status = await target.connectionState;
      if (!mounted || lost || status != BleConnectionState.connected)
        throw StateError(tr('已断开连接'));
      update(() {
        connectedBleDevice = target;
        bleVersion = version;
        otaProgress = 0;
        otaState = const OtaProgressState();
      });
    } catch (e) {
      if (opening) {
        await linkSub?.cancel();
        linkSub = null;
        try {
          await UniversalBle.disconnect(id);
        } catch (_) {}
      }
      if (mounted) toast('${tr('连接失败')} · $e');
    } finally {
      if (mounted) update(() => connecting = false);
    }
  }

  Future<void> startRealBleScan() async {
    if (scanning || connecting || busy) return;
    update(() {
      scanning = true;
      scannedBleDevices = [if (connected) connectedBleDevice!];
    });
    try {
      await scanSub?.cancel();
      scanSub = UniversalBle.scanStream.listen((d) {
        if (!mounted || !inkFrameCandidate(d)) return;
        final i = scannedBleDevices.indexWhere((v) => v.deviceId == d.deviceId);
        update(() {
          if (i < 0) {
            scannedBleDevices.add(d);
          } else if ((d.name ?? '').isNotEmpty ||
              scannedBleDevices[i].name == null) {
            scannedBleDevices[i] = d;
          }
        });
      });
      await UniversalBle.startScan();
      await Future.delayed(const Duration(seconds: 4));
      if (mounted) await UniversalBle.stopScan();
    } catch (e) {
      if (mounted) toast('${tr('扫描失败')} · $e');
    } finally {
      await scanSub?.cancel();
      scanSub = null;
      if (mounted) {
        update(() {
          scanning = false;
        });
      }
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
                label(tr('搜索附近的 InkFrame 设备'), color: muted, size: 12)
              ])),
          button(scanning ? tr('扫描中…') : tr('开始扫描'),
              scanning || connecting || busy ? null : startRealBleScan,
              primary: true)
        ])),
        gap,
        panel(Column(children: [
          heading(tr('发现的设备'),
              scanning ? tr('正在扫描') : tr('{0} 台设备', scannedBleDevices.length)),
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
                      '${bleName(d)}  ·  ${d.deviceId}  ${d.rssi != null ? '(${d.rssi} dBm)' : ''}')),
              button(
                connectedBleDevice?.deviceId == d.deviceId
                    ? tr('断开连接')
                    : tr('连接'),
                scanning || connecting || busy
                    ? null
                    : () => toggleRealBleDevice(d),
              )
            ]),
            const SizedBox(height: 6),
          ],
          if (scannedBleDevices.isEmpty)
            label(scanning ? tr('正在扫描') : tr('未发现设备'), color: muted)
        ])),
        gap,
        panel(Column(children: [
          heading(tr('设备状态'), connectionLabel),
          if (connected) ...[
            gap,
            SelectableText(currentName),
            SelectableText(connectedBleDevice!.deviceId)
          ],
          gap,
          heading(tr('固件版本'), reportedVersion),
          gap,
          heading(
              tr('广播型号'),
              advertisedModel(connectedBleDevice) ??
                  (connected ? tr('未上报') : tr('等待连接'))),
          gap,
          heading(
              tr('信号强度'),
              connectedBleDevice?.rssi != null
                  ? '${connectedBleDevice!.rssi} dBm'
                  : tr('等待连接'))
        ]))
      ]);
  Future<void> sendToEpaper() async {
    if (connectedBleDevice == null) {
      toast('请先在设备连接页连接 InkFrame BLE 设备');
      update(() => page = 3);
      return;
    }
    if (busy) return;

    final deviceLabel = connectedBleDevice!.name ?? connectedBleDevice!.deviceId;
    var sentBytes = 0;
    var totalBytes = 30000;
    var refreshing = false;
    StateSetter? dialogSetState;
    BleImageTransport? bleImg;
    final realImg = RealBleImageTransport(connectedBleDevice!.deviceId);

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          dialogSetState = setSt;
          final pct = totalBytes > 0 ? (sentBytes / totalBytes).clamp(0.0, 1.0) : 0.0;
          return AlertDialog(
            title: Text('正在发送到 $deviceLabel', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LinearProgressIndicator(value: refreshing ? null : pct),
                  const SizedBox(height: 10),
                  Text(
                    refreshing
                        ? '传输完成，正在刷新墨水屏（约 15–25 秒）…'
                        : '${(pct * 100).round()}%   已发送 $sentBytes / $totalBytes Bytes',
                    style: const TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: refreshing ? null : () => bleImg?.requestAbort(),
                child: const Text('取消发送'),
              ),
            ],
          );
        },
      ),
    );

    try {
      final composed = compose(art, original);
      final pixels =
          await composed.toByteData(format: ui.ImageByteFormat.rawRgba);
      composed.dispose();
      if (pixels == null) {
        throw StateError('Failed to read composed canvas pixels');
      }
      final quantized = convertFrame(
          pixels.buffer.asUint8List(), art.profile, art.method);
      final encoded = encodeJd79668Bwry(quantized,
          width: art.profile.width, height: art.profile.height);
      totalBytes = encoded.length;
      dialogSetState?.call(() {});

      await realImg.prepare();
      bleImg = BleImageTransport(realImg);
      await bleImg.sendFrame(
        encodedBytes: encoded,
        width: art.profile.width,
        height: art.profile.height,
        onProgress: (sent, total) {
          sentBytes = sent;
          totalBytes = total;
          dialogSetState?.call(() {});
        },
        onRefreshing: () {
          refreshing = true;
          dialogSetState?.call(() {});
        },
      );
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        toast('墨水屏刷新完成');
      }
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        toast('发送失败: $e');
      }
    } finally {
      await realImg.dispose();
    }
  }

  Future<void> checkOnlineOta() async {
    if (!canUpgrade) return;
    final target = connectedBleDevice;
    update(() {
      checkingUpdate = true;
      otaState = const OtaProgressState(
          stage: OtaStage.checkingUpdate,
          message: 'Checking GitHub Releases...');
    });
    try {
      final rel = await OtaDownloader()
          .fetchLatestRelease(model: advertisedModel(target)!);
      if (!mounted || target != connectedBleDevice) return;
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
    if (!canUpgrade) return;
    final target = connectedBleDevice!;
    if (otaPubKeyPem == null || otaPubKeyPem!.isEmpty) {
      toast(tr('请先选择验签公钥 (.pem)'));
      return;
    }
    if (release == null && otaIfwBytes == null) {
      toast(tr('请选择 .ifw 固件包'));
      return;
    }
    update(() => upgrading = true);
    final realTransport = RealBleOtaTransport(connectedBleDevice!.deviceId);
    try {
      final verifier = EcdsaP256Verifier.fromPem(otaPubKeyPem!);
      final service = OtaService(verifier: verifier);
      final model = advertisedModel(target)!;

      await realTransport.prepare();
      final transport = BleOtaTransport(realTransport);
      activeOtaTransport = transport;

      void onState(OtaProgressState st) {
        if (!mounted || connectedBleDevice != target) return;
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
      if (mounted) toast(tr('固件已提交，请重连确认版本'));
    } catch (e) {
      if (mounted) toast('OTA · $e');
    } finally {
      await realTransport.dispose();
      activeOtaTransport = null;
      if (mounted) update(() => upgrading = false);
    }
  }

  Widget ota() =>
      panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        heading('InkFrame Firmware', 'ESP32-C3   ·   BLE OTA'),
        gap,
        label(
            connected
                ? (advertisedModel(connectedBleDevice) == null
                    ? tr('无法识别设备型号')
                    : currentName)
                : tr('请先连接设备'),
            color: muted),
        gap,
        heading(tr('当前版本'), reportedVersion),
        gap,
        const Divider(color: line),
        gap,
        Row(children: [
          Expanded(
              child: label(onlineRelease != null
                  ? '${onlineRelease!.tagName} · ${onlineRelease!.assetName}'
                  : tr('GitHub Releases 在线检查'))),
          button(tr('检查更新'), !canUpgrade ? null : checkOnlineOta),
          if (onlineRelease != null) ...[
            const SizedBox(width: 8),
            button(
                tr('在线升级'),
                !canUpgrade
                    ? null
                    : () => runIfwOtaUpgrade(release: onlineRelease),
                primary: true),
          ],
        ]),
        gap,
        Row(children: [
          Expanded(
              child: label(firmware.isEmpty ? tr('请选择 .ifw 固件包') : firmware)),
          button(
              tr('选择固件'),
              busy
                  ? null
                  : () async {
                      final file = await openFile(acceptedTypeGroups: [
                        XTypeGroup(label: tr('Firmware'), extensions: ['ifw'])
                      ]);
                      if (file != null && mounted) {
                        final bytes = await file.readAsBytes();
                        if (!mounted) return;
                        update(() {
                          firmware = file.name;
                          otaIfwBytes = file.name.toLowerCase().endsWith('.ifw')
                              ? bytes
                              : null;
                          otaProgress = 0;
                          otaState = const OtaProgressState();
                        });
                      }
                    }),
          const SizedBox(width: 8),
          button(
              otaPubKeyPem == null ? tr('选择公钥 (.pem)') : tr('已加载公钥'),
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
        if (otaState.message.isNotEmpty &&
            otaState.stage != OtaStage.completed) ...[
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
              button(
                  tr('开始 IFW 升级'),
                  canUpgrade && otaIfwBytes != null
                      ? () => runIfwOtaUpgrade()
                      : null,
                  primary: true),
              if (busy && activeOtaTransport != null) ...[
                button(tr('暂停'), () => activeOtaTransport?.requestPause()),
                button(tr('中止'), () => activeOtaTransport?.requestAbort()),
              ],
              if (connectedBleDevice == null)
                button(tr('连接设备'), () => update(() => page = 3)),
              label(
                  otaProgress == 1
                      ? tr('固件已提交，请重连确认版本')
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
