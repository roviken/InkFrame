import 'package:file_selector/file_selector.dart';
// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../ble_controller.dart';
import '../file_types.dart';
import '../theme.dart';

class DeviceScreen extends StatelessWidget {
  final MobileStudioController ctrl;
  final VoidCallback onOpenOta;
  final ValueChanged<String> onToast;

  const DeviceScreen({
    super.key,
    required this.ctrl,
    required this.onOpenOta,
    required this.onToast,
  });

  Future<void> _confirmForgetDevice(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctrl.t('清除设备配对记录')),
        content: Text(ctrl.t('将断开当前连接并清除自动连接记录。如需硬件重置，请长按设备物理按键。')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(ctrl.t('取消'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(ctrl.t('确认'))),
        ],
      ),
    );
    if (confirmed == true) {
      await ctrl.forgetSavedDevice();
      onToast(ctrl.t('已清除本地设备配对记录'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final dev = ctrl.connectedDevice;
    final fwVersion = dev != null
        ? (ctrl.connectedFirmwareVersion ?? ctrl.t('未上报'))
        : ctrl.t('等待连接');
    final model = ctrl.deviceModel ?? '4.2″ C4';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(ctrl.t('设备'),
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text(ctrl.t('管理你的墨水屏设备'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(fontSize: 12, color: AppTheme.muted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              onPressed: ctrl.scanning ? null : ctrl.startScan,
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xFFF0F2F9),
              ),
              icon: Icon(
                ctrl.scanning ? Icons.hourglass_top : Icons.bluetooth_searching,
                size: 19,
                color: AppTheme.blue,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        mobileCard(
          child: Row(
            children: [
              const EpaperMiniThumb(),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(dev?.name ?? 'InkFrame C4',
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(
                      ctrl.connecting
                          ? '● ${ctrl.t('正在连接…')}'
                          : dev != null
                              ? '● ${ctrl.t('已连接')}'
                              : '○ ${ctrl.t('未连接（点击右上角扫描）')}',
                      style: TextStyle(
                        fontSize: 11,
                        color: dev != null ? AppTheme.green : AppTheme.muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(dev?.deviceId ?? ctrl.t('等待 BLE 连接'),
                        style: const TextStyle(
                            fontSize: 11, color: AppTheme.muted)),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (ctrl.scannedDevices.isNotEmpty) ...[
          const SizedBox(height: 12),
          mobileCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ctrl.t('发现 {0} 台 BLE 设备', ctrl.scannedDevices.length),
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                for (final d in ctrl.scannedDevices)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.bluetooth,
                        color: isInkFrameBleDevice(d)
                            ? AppTheme.blue
                            : AppTheme.muted),
                    title: Text(d.name ?? 'Unknown',
                        style: const TextStyle(fontSize: 12)),
                    subtitle: Text(
                      '${d.deviceId}${d.rssi != null ? ' · ${d.rssi} dBm' : ''}',
                      style: const TextStyle(fontSize: 10),
                    ),
                    trailing: TextButton(
                      onPressed:
                          ctrl.connecting ? null : () => ctrl.toggleConnect(d),
                      child: Text(dev?.deviceId == d.deviceId
                          ? ctrl.t('断开')
                          : ctrl.t('连接')),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        mobileCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            children: [
              _DevLine(title: ctrl.t('设备型号'), value: model),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _DevLine(
                  title: ctrl.t('分辨率'),
                  value: ctrl.artwork.profile.display.resolution),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _DevLine(title: ctrl.t('驱动 IC'), value: 'JD79668'),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _DevLine(title: ctrl.t('固件版本'), value: fwVersion),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _DevLine(
                  title: ctrl.t('设备 ID'),
                  value: dev?.deviceId ?? ctrl.t('未连接')),
            ],
          ),
        ),
        const SizedBox(height: 14),
        mobileCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(
            children: [
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(ctrl.t('蓝牙自动连接'),
                    style: const TextStyle(fontSize: 12)),
                value: ctrl.autoConnect,
                onChanged: ctrl.setAutoConnect,
              ),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _DevLine(
                  title: ctrl.t('重新配对'),
                  value: ctrl.scanning ? ctrl.t('扫描中…') : ctrl.t('开始 ›'),
                  onTap: ctrl.scanning ? null : () => ctrl.startScan()),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _DevLine(
                  title: ctrl.t('清除配对记录'),
                  value: '›',
                  onTap: () => _confirmForgetDevice(context)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        mobileCard(
          gradient: AppTheme.otaGradient,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(ctrl.t('固件更新 · BLE OTA'),
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.ink)),
              const SizedBox(height: 6),
              Text(ctrl.t('通过蓝牙安全推送 .ifw 固件包至 ESP32-C3 双 OTA 分区，支持失败自动回滚。'),
                  style:
                      const TextStyle(fontSize: 11, color: Color(0xFF77758E))),
              const SizedBox(height: 12),
              gradientButton(label: ctrl.t('检查并升级'), onTap: onOpenOta),
            ],
          ),
        ),
      ],
    );
  }
}

class OtaScreen extends StatelessWidget {
  final MobileStudioController ctrl;
  final ValueChanged<String> onToast;

  const OtaScreen({
    super.key,
    required this.ctrl,
    required this.onToast,
  });

  Future<void> _pickIfw() async {
    try {
      final file = await openFile(acceptedTypeGroups: const [
        InkFrameFileTypes.ifwPackage,
      ]);
      if (file == null) return;
      ctrl.setIfwPackage(await file.readAsBytes(), file.name);
    } catch (e) {
      onToast('选择固件包失败: $e');
    }
  }

  Future<void> _pickPem() async {
    try {
      final file = await openFile(acceptedTypeGroups: const [
        InkFrameFileTypes.pemPublicKey,
      ]);
      if (file == null) return;
      ctrl.setPublicKey(await file.readAsString());
    } catch (e) {
      onToast('选择公钥失败: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final dev = ctrl.connectedDevice;
    final currentFw = dev != null
        ? ctrl.t('当前版本 {0}', ctrl.connectedFirmwareVersion ?? ctrl.t('未上报'))
        : ctrl.t('未连接设备');

    return Scaffold(
      backgroundColor: AppTheme.surface,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.chevron_left, size: 28),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(ctrl.t('OTA 升级'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 20, fontWeight: FontWeight.w800)),
                            Text(ctrl.t('安全更新你的 InkFrame'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 11, color: AppTheme.muted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: ctrl.otaBusy ? null : _pickIfw,
                  style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFF0F2F9)),
                  icon: const Icon(Icons.folder_open, size: 19),
                ),
              ],
            ),
            const SizedBox(height: 14),
            mobileCard(
              child: Row(
                children: [
                  const EpaperMiniThumb(),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(dev?.name ?? 'InkFrame C4',
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Text(
                            dev != null
                                ? '● ${ctrl.t('已连接')}'
                                : '○ ${ctrl.t('未连接')}',
                            style: TextStyle(
                                fontSize: 11,
                                color: dev != null
                                    ? AppTheme.green
                                    : AppTheme.muted)),
                        const SizedBox(height: 4),
                        Text(currentFw,
                            style: const TextStyle(
                                fontSize: 11, color: AppTheme.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            mobileCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Column(
                children: [
                  _DevLine(
                      title: ctrl.t('升级包 (.ifw)'),
                      value: ctrl.ifwFileName.isEmpty
                          ? ctrl.t('点击选择 ›')
                          : ctrl.t('{0} ({1} KB)', ctrl.ifwFileName,
                              (ctrl.ifwBytes!.length / 1024).round()),
                      onTap: ctrl.otaBusy ? null : _pickIfw),
                  const Divider(height: 1, color: Color(0xFFF0F1F5)),
                  _DevLine(
                      title: ctrl.t('验签公钥 (.pem)'),
                      value: ctrl.publicKeyPem == null
                          ? ctrl.t('点击选择 ›')
                          : ctrl.t('已加载 ›'),
                      onTap: ctrl.otaBusy ? null : _pickPem),
                  const Divider(height: 1, color: Color(0xFFF0F1F5)),
                  _DevLine(title: ctrl.t('升级方式'), value: 'BLE OTA'),
                  const Divider(height: 1, color: Color(0xFFF0F1F5)),
                  _DevLine(
                      title: ctrl.t('目标型号'),
                      value: ctrl.deviceModel ?? 'ESP32-C3 (C4)'),
                ],
              ),
            ),
            const SizedBox(height: 14),
            mobileCard(
              gradient: AppTheme.otaGradient,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(ctrl.t('升级前请确认'),
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.ink)),
                  const SizedBox(height: 6),
                  Text(
                    ctrl.t('保持设备电量充足，并在升级期间让手机靠近设备。不要关闭应用或断开设备电源。'),
                    style:
                        const TextStyle(fontSize: 11, color: Color(0xFF77758E)),
                  ),
                  if (ctrl.otaBusy || ctrl.otaStatus.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(value: ctrl.otaProgress),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(ctrl.otaStatus,
                              style: const TextStyle(
                                  fontSize: 11, color: AppTheme.muted)),
                        ),
                        if (ctrl.otaBusy)
                          TextButton(
                            onPressed: ctrl.cancelOtaUpgrade,
                            child: Text(ctrl.t('中止升级')),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  gradientButton(
                    label: ctrl.otaBusy ? ctrl.t('正在升级…') : ctrl.t('开始 OTA 升级'),
                    onTap: ctrl.otaBusy
                        ? null
                        : () async {
                            try {
                              await ctrl.startOtaUpgrade();
                              onToast(ctrl.t('OTA 升级成功'));
                            } catch (e) {
                              onToast(
                                  ctrl.t('OTA 失败: {0}', ctrl.localizeError(e)));
                            }
                          },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DevLine extends StatelessWidget {
  final String title;
  final String value;
  final VoidCallback? onTap;
  const _DevLine({required this.title, required this.value, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Expanded(
              child: Text(title, style: const TextStyle(fontSize: 12)),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: const TextStyle(fontSize: 12, color: AppTheme.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
