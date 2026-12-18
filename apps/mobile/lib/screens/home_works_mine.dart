import 'package:flutter/material.dart';

import '../ble_controller.dart';
import '../theme.dart';

class HomeScreen extends StatelessWidget {
  final MobileStudioController ctrl;
  final VoidCallback onPickImage;
  final ValueChanged<int> onNavigateTab;
  final VoidCallback onOpenEditor;
  final ValueChanged<String> onToast;

  const HomeScreen({
    super.key,
    required this.ctrl,
    required this.onPickImage,
    required this.onNavigateTab,
    required this.onOpenEditor,
    required this.onToast,
  });

  @override
  Widget build(BuildContext context) {
    final dev = ctrl.connectedDevice;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('InkFrame',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                SizedBox(height: 3),
                Text('让灵感，停留在纸上。',
                    style: TextStyle(fontSize: 12, color: AppTheme.muted)),
              ],
            ),
            IconButton(
              onPressed: () => onNavigateTab(3),
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xFFF0F2F9),
              ),
              icon: const Icon(Icons.settings_outlined,
                  size: 19, color: Color(0xFF586078)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        mobileCard(
          onTap: () => onNavigateTab(2),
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
                    Row(
                      children: [
                        Text(
                          dev != null ? '● 已连接' : '○ 未连接',
                          style: TextStyle(
                            fontSize: 11,
                            color: dev != null ? AppTheme.green : AppTheme.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Text(' · BLE',
                            style: TextStyle(fontSize: 11, color: AppTheme.muted)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text('4.2″ · 400 × 300',
                        style: TextStyle(fontSize: 11, color: AppTheme.muted)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppTheme.muted),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _ActionTile(
                icon: Icons.photo_library_outlined,
                label: '选择图片',
                primary: true,
                onTap: onPickImage,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ActionTile(
                icon: Icons.camera_alt_outlined,
                label: '相机拍摄',
                onTap: () => onToast('请通过「选择图片」从相册导入'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _ActionTile(
                icon: Icons.grid_view_rounded,
                label: '作品',
                onTap: () => onNavigateTab(1),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: _ActionTile(
                icon: Icons.dashboard_customize_outlined,
                label: '模板',
                onTap: () => onToast('模板库即将开放'),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: _ActionTile(
                icon: Icons.palette_outlined,
                label: '四色预览',
                onTap: onOpenEditor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('最近作品',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            GestureDetector(
              onTap: () => onNavigateTab(1),
              child: const Text('查看全部 ›',
                  style: TextStyle(fontSize: 11, color: AppTheme.muted)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: List.generate(3, (i) {
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: i < 2 ? 8 : 0),
                child: GestureDetector(
                  onTap: onOpenEditor,
                  child: _SampleThumb(index: i, height: 76),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 18),
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('快速信息',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            Text('4.2″ · 400 × 300',
                style: TextStyle(fontSize: 11, color: AppTheme.muted)),
          ],
        ),
        const SizedBox(height: 10),
        mobileCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: const Column(
            children: [
              _InfoLine(title: '当前屏幕', value: '四色 C4'),
              Divider(height: 1, color: Color(0xFFF0F1F5)),
              _InfoLine(title: '连接方式', value: 'Bluetooth LE'),
            ],
          ),
        ),
      ],
    );
  }
}

class WorksScreen extends StatelessWidget {
  final VoidCallback onPickImage;
  final VoidCallback onOpenEditor;

  const WorksScreen({
    super.key,
    required this.onPickImage,
    required this.onOpenEditor,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('我的作品',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                SizedBox(height: 3),
                Text('保存的墨水屏创作',
                    style: TextStyle(fontSize: 12, color: AppTheme.muted)),
              ],
            ),
            IconButton(
              onPressed: onPickImage,
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xFFF0F2F9),
              ),
              icon: const Icon(Icons.add, color: Color(0xFF586078)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.25,
          children: List.generate(
            4,
            (i) => GestureDetector(
              onTap: onOpenEditor,
              child: _SampleThumb(index: i, height: 125),
            ),
          ),
        ),
        const SizedBox(height: 14),
        gradientButton(label: '＋ 导入新图片', onTap: onPickImage),
      ],
    );
  }
}

class MineScreen extends StatelessWidget {
  final MobileStudioController ctrl;
  final ValueChanged<int> onNavigateTab;
  final VoidCallback onOpenOta;
  final ValueChanged<String> onToast;

  const MineScreen({
    super.key,
    required this.ctrl,
    required this.onNavigateTab,
    required this.onOpenOta,
    required this.onToast,
  });

  @override
  Widget build(BuildContext context) {
    final devName = ctrl.connectedDevice?.name ?? 'InkFrame C4';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        const Text('我的',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 3),
        const Text('InkFrame 创作空间',
            style: TextStyle(fontSize: 12, color: AppTheme.muted)),
        const SizedBox(height: 16),
        mobileCard(
          child: Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: AppTheme.primaryGradient,
                ),
                alignment: Alignment.center,
                child: const Text('I',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('InkFrame 用户',
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700)),
                    SizedBox(height: 4),
                    Text('创作与设备管理',
                        style: TextStyle(fontSize: 11, color: AppTheme.muted)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppTheme.muted),
            ],
          ),
        ),
        const SizedBox(height: 14),
        mobileCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            children: [
              _InfoLine(
                  title: '我的设备',
                  value: '$devName ›',
                  onTap: () => onNavigateTab(2)),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _InfoLine(
                  title: '我的作品',
                  value: '查看作品 ›',
                  onTap: () => onNavigateTab(1)),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _InfoLine(title: '固件升级', value: 'OTA 管理 ›', onTap: onOpenOta),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _InfoLine(
                  title: '使用帮助',
                  value: '查看 ›',
                  onTap: () => onToast('请参考项目 docs/guide.md')),
            ],
          ),
        ),
        const SizedBox(height: 14),
        mobileCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: const Column(
            children: [
              _InfoLine(title: '外观', value: '跟随系统'),
              Divider(height: 1, color: Color(0xFFF0F1F5)),
              _InfoLine(title: '语言', value: '简体中文'),
              Divider(height: 1, color: Color(0xFFF0F1F5)),
              _InfoLine(title: '关于 InkFrame', value: 'v1.2.0'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Center(
          child: Text('InkFrame Studio · Made for your e-paper',
              style: TextStyle(fontSize: 11, color: Color(0xFFA0A4B1))),
        ),
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool primary;
  final VoidCallback onTap;

  const _ActionTile({
    required this.icon,
    required this.label,
    this.primary = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Ink(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        decoration: BoxDecoration(
          gradient: primary ? AppTheme.primaryGradient : null,
          color: primary ? null : AppTheme.tileBg,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Icon(icon,
                size: 22, color: primary ? Colors.white : const Color(0xFF30364A)),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: primary ? Colors.white : const Color(0xFF30364A),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SampleThumb extends StatelessWidget {
  final int index;
  final double height;
  const _SampleThumb({required this.index, required this.height});

  @override
  Widget build(BuildContext context) {
    final gradients = [
      const [Color(0xFFF8D6A8), Color(0xFFE94E39), Color(0xFF143E3B)],
      const [Color(0xFFD9B48D), Color(0xFFE8D8C5), Color(0xFFA7A1A0)],
      const [Color(0xFFF4B72E), Color(0xFFFFF0A1), Color(0xFFC56D22)],
      const [Color(0xFF123454), Color(0xFFF8D7AA), Color(0xFFE74B38)],
    ];
    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradients[index % gradients.length],
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  final String title;
  final String value;
  final VoidCallback? onTap;
  const _InfoLine({required this.title, required this.value, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(title, style: const TextStyle(fontSize: 12)),
            Text(value,
                style: const TextStyle(fontSize: 12, color: AppTheme.muted)),
          ],
        ),
      ),
    );
  }
}
