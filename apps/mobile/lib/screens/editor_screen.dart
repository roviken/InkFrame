import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:inkframe_engine/inkframe_engine.dart';

import '../ble_controller.dart';
import '../theme.dart';

class EditorScreen extends StatefulWidget {
  final MobileStudioController ctrl;
  final VoidCallback onPickImage;
  final ValueChanged<String> onToast;

  const EditorScreen({
    super.key,
    required this.ctrl,
    required this.onPickImage,
    required this.onToast,
  });

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  ui.Image? _previewImage;

  @override
  void initState() {
    super.initState();
    widget.ctrl.addListener(_syncPreview);
    _syncPreview();
  }

  @override
  void dispose() {
    widget.ctrl.removeListener(_syncPreview);
    _previewImage?.dispose();
    super.dispose();
  }

  Future<void> _syncPreview() async {
    final rgba = widget.ctrl.previewRgba;
    if (rgba == null) return;
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      400,
      300,
      ui.PixelFormat.rgba8888,
      c.complete,
    );
    final img = await c.future;
    if (!mounted) {
      img.dispose();
      return;
    }
    setState(() {
      _previewImage?.dispose();
      _previewImage = img;
    });
  }

  Future<void> _sendToDevice() async {
    try {
      await widget.ctrl.sendToInkFrame();
      if (mounted) widget.onToast('墨水屏刷新完成');
    } catch (e) {
      if (mounted) widget.onToast('发送失败: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.ctrl;
    return Scaffold(
      backgroundColor: AppTheme.surface,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.chevron_left, size: 28),
                ),
                const Text('图片编辑',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                InkWell(
                  onTap: c.transferring ? null : _sendToDevice,
                  borderRadius: BorderRadius.circular(18),
                  child: Ink(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      gradient: AppTheme.primaryGradient,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Text('打印',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: const Color(0xFFF0F2F9),
                borderRadius: BorderRadius.circular(18),
              ),
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: _previewImage != null
                      ? RawImage(image: _previewImage, fit: BoxFit.cover)
                      : Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0xFF123454),
                                Color(0xFFF8D7AA),
                                Color(0xFFE74B38),
                                Color(0xFF173D3B),
                              ],
                            ),
                          ),
                          child: const Center(
                            child: Text('点击「选择图片」导入照片',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600)),
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _ToolBtn(
                    icon: Icons.crop,
                    label: '导入',
                    onTap: widget.onPickImage),
                const SizedBox(width: 7),
                _ToolBtn(
                    icon: Icons.tune,
                    label: '调整',
                    onTap: () => widget.onToast('请使用下方滑块调节对比度')),
                const SizedBox(width: 7),
                _ToolBtn(
                    icon: Icons.blur_on,
                    label: '抖动',
                    onTap: () async {
                      final values = Dither.values;
                      c.dither =
                          values[(values.indexOf(c.dither) + 1) % values.length];
                      await c.recomputePreview();
                      widget.onToast('抖动算法: ${c.dither.name}');
                    }),
                const SizedBox(width: 7),
                _ToolBtn(
                    icon: Icons.text_fields,
                    label: '文字',
                    onTap: () => widget.onToast('文字图层即将开放')),
              ],
            ),
            const SizedBox(height: 14),
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('四色墨水屏预览',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                Text('400 × 300',
                    style: TextStyle(fontSize: 11, color: AppTheme.muted)),
              ],
            ),
            const SizedBox(height: 10),
            const Row(
              children: [
                _Swatch(color: Color(0xFF222222), label: '黑色', dark: true),
                SizedBox(width: 7),
                _Swatch(color: Colors.white, label: '白色', dark: false),
                SizedBox(width: 7),
                _Swatch(color: Color(0xFFE84636), label: '红色', dark: true),
                SizedBox(width: 7),
                _Swatch(color: Color(0xFFF5C72D), label: '黄色', dark: false),
              ],
            ),
            const SizedBox(height: 13),
            mobileCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('对比度', style: TextStyle(fontSize: 12)),
                      Expanded(
                        child: Slider(
                          value: c.contrast,
                          onChanged: (v) => setState(() => c.contrast = v),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 1, color: Color(0xFFF0F1F5)),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('细节增强', style: TextStyle(fontSize: 12)),
                    value: c.detailBoost,
                    onChanged: (v) => setState(() => c.detailBoost = v),
                  ),
                  const Divider(height: 1, color: Color(0xFFF0F1F5)),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('四色抖动', style: TextStyle(fontSize: 12)),
                    value: c.ditherEnabled,
                    onChanged: (v) async {
                      setState(() => c.ditherEnabled = v);
                      await c.recomputePreview();
                    },
                  ),
                ],
              ),
            ),
            if (c.transferring) ...[
              const SizedBox(height: 14),
              mobileCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LinearProgressIndicator(value: c.transferProgress),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(c.transferStatus,
                            style: const TextStyle(
                                fontSize: 12, color: AppTheme.muted)),
                        TextButton(
                          onPressed: c.cancelImageSend,
                          child: const Text('取消发送'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            gradientButton(
              label: c.transferring ? '正在发送…' : '发送到 InkFrame →',
              onTap: c.transferring ? null : _sendToDevice,
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _ToolBtn({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFF4F5FB),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              Icon(icon, size: 18, color: const Color(0xFF596074)),
              const SizedBox(height: 4),
              Text(label,
                  style:
                      const TextStyle(fontSize: 11, color: Color(0xFF596074))),
            ],
          ),
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  final Color color;
  final String label;
  final bool dark;
  const _Swatch({required this.color, required this.label, required this.dark});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        height: 52,
        alignment: Alignment.bottomCenter,
        padding: const EdgeInsets.only(bottom: 5),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: const Color(0xFFEEEEEE)),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 10, color: dark ? Colors.white : AppTheme.ink)),
      ),
    );
  }
}
