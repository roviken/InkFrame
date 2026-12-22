import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:inkframe_engine/inkframe_engine.dart';

import '../ble_controller.dart';
import '../models/artwork.dart';
import '../storage/png_exporter.dart';
import '../theme.dart';

enum _EditorPanelTab { adjust, crop, dither, text }

enum _PreviewViewMode { epaper, original, compare }

class EditorScreen extends StatefulWidget {
  final MobileStudioController ctrl;
  final VoidCallback onPickImage;
  final ValueChanged<String> onToast;
  @visibleForTesting
  final Future<ui.Image> Function(Uint8List rgba, int width, int height)?
      rgbaDecoder;
  final PngExporter? exporter;

  const EditorScreen({
    super.key,
    required this.ctrl,
    required this.onPickImage,
    required this.onToast,
    this.rgbaDecoder,
    this.exporter,
  });

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  ui.Image? _previewImage;
  ui.Image? _composedImage;
  Uint8List? _lastPreviewBytes;
  Uint8List? _lastComposedBytes;
  int _previewDecodeToken = 0;
  int _composedDecodeToken = 0;
  _EditorPanelTab _activeTab = _EditorPanelTab.adjust;
  _PreviewViewMode _viewMode = _PreviewViewMode.epaper;
  String? _draggingLayerId;
  bool _exportingPng = false;

  @override
  void initState() {
    super.initState();
    widget.ctrl.addListener(_onControllerChanged);
    _syncImages();
    if (widget.ctrl.previewRgba == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            widget.ctrl.previewRgba == null &&
            !widget.ctrl.rendering) {
          widget.ctrl.recomputePreview();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant EditorScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.ctrl, widget.ctrl)) {
      oldWidget.ctrl.removeListener(_onControllerChanged);
      widget.ctrl.addListener(_onControllerChanged);
      _previewDecodeToken++;
      _composedDecodeToken++;
      _lastPreviewBytes = null;
      _lastComposedBytes = null;
      _previewImage?.dispose();
      _previewImage = null;
      _composedImage?.dispose();
      _composedImage = null;
      _syncImages();
    }
  }

  @override
  void dispose() {
    _previewDecodeToken++;
    _composedDecodeToken++;
    widget.ctrl.removeListener(_onControllerChanged);
    _previewImage?.dispose();
    if (!identical(_composedImage, _previewImage)) {
      _composedImage?.dispose();
    }
    _previewImage = null;
    _composedImage = null;
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) {
      _syncImages();
      setState(() {});
    }
  }

  void _syncImages() {
    final c = widget.ctrl;
    final profile = c.renderedProfile ?? c.artwork.profile;
    final w = profile.width;
    final h = profile.height;
    final pBytes = c.previewRgba;
    final cBytes = c.composedRgba;

    if (pBytes == null) {
      if (_lastPreviewBytes != null || _previewImage != null) {
        _previewDecodeToken++;
        _lastPreviewBytes = null;
        _previewImage?.dispose();
        _previewImage = null;
      }
    } else if (!identical(pBytes, _lastPreviewBytes)) {
      _lastPreviewBytes = pBytes;
      final token = ++_previewDecodeToken;
      _decodePreviewImage(pBytes, w, h, token);
    }

    if (cBytes == null) {
      if (_lastComposedBytes != null || _composedImage != null) {
        _composedDecodeToken++;
        _lastComposedBytes = null;
        _composedImage?.dispose();
        _composedImage = null;
      }
    } else if (!identical(cBytes, _lastComposedBytes)) {
      _lastComposedBytes = cBytes;
      final token = ++_composedDecodeToken;
      _decodeComposedImage(cBytes, w, h, token);
    }
  }

  Future<void> _decodePreviewImage(
    Uint8List bytes,
    int width,
    int height,
    int token,
  ) async {
    try {
      final img =
          await (widget.rgbaDecoder ?? rgbaToUiImage)(bytes, width, height);
      if (!mounted || token != _previewDecodeToken) {
        img.dispose();
        return;
      }
      setState(() {
        _previewImage?.dispose();
        _previewImage = img;
      });
    } catch (e) {
      if (!mounted || token != _previewDecodeToken) return;
      _lastPreviewBytes = null;
      widget.onToast('预览解码失败: $e');
    }
  }

  Future<void> _decodeComposedImage(
    Uint8List bytes,
    int width,
    int height,
    int token,
  ) async {
    try {
      final img =
          await (widget.rgbaDecoder ?? rgbaToUiImage)(bytes, width, height);
      if (!mounted || token != _composedDecodeToken) {
        img.dispose();
        return;
      }
      setState(() {
        _composedImage?.dispose();
        _composedImage = img;
      });
    } catch (e) {
      if (!mounted || token != _composedDecodeToken) return;
      _lastComposedBytes = null;
      widget.onToast('原图解码失败: $e');
    }
  }

  Future<void> _sendToDevice() async {
    try {
      await widget.ctrl.sendToInkFrame();
      if (mounted) widget.onToast(widget.ctrl.t('墨水屏刷新完成'));
    } catch (e) {
      if (mounted) {
        widget
            .onToast(widget.ctrl.t('发送失败: {0}', widget.ctrl.localizeError(e)));
      }
    }
  }

  Future<void> _saveWork() async {
    try {
      final entry = await widget.ctrl.saveCurrentWork();
      if (mounted) widget.onToast(widget.ctrl.t('已保存作品「{0}」', entry.name));
    } catch (e) {
      if (mounted) {
        widget
            .onToast(widget.ctrl.t('保存失败: {0}', widget.ctrl.localizeError(e)));
      }
    }
  }

  Future<void> _exportPng() async {
    if (_exportingPng) return;
    setState(() => _exportingPng = true);
    try {
      final bytes = await widget.ctrl.exportPreviewPngBytes();
      final exporter = widget.exporter ?? const PngExporter();
      final result = await exporter.exportPng(
        bytes: bytes,
        suggestedName: widget.ctrl.artwork.name,
      );
      if (!mounted) return;
      if (result.isCancelled) {
        widget.onToast(widget.ctrl.t('已取消导出'));
        return;
      }
      final loc = result.location;
      widget.onToast(
        (loc != null && loc.isNotEmpty)
            ? widget.ctrl.t('已导出 PNG 到 {0}', loc)
            : widget.ctrl.t('已导出 PNG'),
      );
    } on PngExportException catch (e) {
      if (mounted) {
        widget.onToast(widget.ctrl.t('导出失败: {0}', e.message));
      }
    } catch (e) {
      if (mounted) {
        widget
            .onToast(widget.ctrl.t('导出失败: {0}', widget.ctrl.localizeError(e)));
      }
    } finally {
      if (mounted) setState(() => _exportingPng = false);
    }
  }

  Future<void> _showRenameDialog() async {
    final ctrl = TextEditingController(text: widget.ctrl.artwork.name);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(widget.ctrl.t('重命名作品')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 32,
          decoration: InputDecoration(hintText: widget.ctrl.t('输入作品名称')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(widget.ctrl.t('取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(widget.ctrl.t('确定')),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null && result.isNotEmpty) {
      await widget.ctrl.renameCurrentArtwork(result);
    }
  }

  Future<void> _showTemplateSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.ctrl.t('选择内置模板'),
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              for (final tpl in mobileTemplates)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.dashboard_customize_outlined,
                      color: AppTheme.blue),
                  title: Text(widget.ctrl.t(tpl.title),
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600)),
                  subtitle: Text(widget.ctrl.t(tpl.subtitle),
                      style:
                          const TextStyle(fontSize: 12, color: AppTheme.muted)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.ctrl.loadTemplate(tpl.id);
                    widget.onToast(
                        widget.ctrl.t('已载入模板「{0}」', widget.ctrl.t(tpl.title)));
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openTextLayerDialog({MobileTextLayer? existing}) async {
    final c = widget.ctrl;
    final textCtrl = TextEditingController(text: existing?.text ?? '');
    var fontSize = existing?.fontSize ?? 28.0;
    var color = existing?.color ??
        c.artwork.profile.colors.ink(c.artwork.profile.colors.darkInk);
    var bold = existing?.bold ?? true;
    var align = existing?.align ?? 1;
    final palette = c.artwork.profile.palette;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(existing == null ? c.t('添加文字图层') : c.t('编辑文字图层')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: textCtrl,
                  autofocus: true,
                  maxLines: 4,
                  maxLength: 120,
                  decoration: InputDecoration(
                    hintText: c.t('输入要在墨水屏显示的文字…'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(c.t('字号'), style: const TextStyle(fontSize: 12)),
                    Text('${fontSize.round()} px',
                        style: const TextStyle(
                            fontSize: 12, color: AppTheme.muted)),
                  ],
                ),
                Slider(
                  min: 14,
                  max: 72,
                  value: fontSize.clamp(14.0, 72.0),
                  onChanged: (v) => setDlgState(() => fontSize = v),
                ),
                Text(c.t('墨水颜色'), style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  children: [
                    for (final hex in palette)
                      GestureDetector(
                        onTap: () => setDlgState(() => color = hex),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: Color(hex),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: color == hex
                                  ? AppTheme.blue
                                  : const Color(0xFFD0D4E0),
                              width: color == hex ? 3 : 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    FilterChip(
                      label: Text(c.t('粗体')),
                      selected: bold,
                      onSelected: (v) => setDlgState(() => bold = v),
                    ),
                    const SizedBox(width: 8),
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(
                            value: 0,
                            icon: Icon(Icons.format_align_left, size: 16)),
                        ButtonSegment(
                            value: 1,
                            icon: Icon(Icons.format_align_center, size: 16)),
                        ButtonSegment(
                            value: 2,
                            icon: Icon(Icons.format_align_right, size: 16)),
                      ],
                      selected: {align},
                      onSelectionChanged: (s) =>
                          setDlgState(() => align = s.first),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(c.t('取消')),
            ),
            FilledButton(
              onPressed: () {
                if (textCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: Text(c.t('确定')),
            ),
          ],
        ),
      ),
    );

    final text = textCtrl.text.trim();
    textCtrl.dispose();
    if (confirmed != true || text.isEmpty) return;

    if (existing == null) {
      await c.addTextLayer(
        text: text,
        fontSize: fontSize,
        color: color,
        bold: bold,
        align: align,
      );
      if (!mounted) return;
      setState(() => _activeTab = _EditorPanelTab.text);
    } else {
      await c.updateTextLayer(
        existing.id,
        text: text,
        fontSize: fontSize,
        color: color,
        bold: bold,
        align: align,
      );
    }
  }

  Offset _toCanvasPoint(Offset local, Size widgetSize) {
    final cSize = widget.ctrl.artwork.canvasSize;
    return Offset(
      local.dx / widgetSize.width * cSize.width,
      local.dy / widgetSize.height * cSize.height,
    );
  }

  MobileTextLayer? _hitTestLayer(Offset canvasPt) {
    final layers = widget.ctrl.artwork.layers;
    final cSize = widget.ctrl.artwork.canvasSize;
    for (var i = layers.length - 1; i >= 0; i--) {
      if (layers[i].contains(canvasPt, cSize)) {
        return layers[i];
      }
    }
    return null;
  }

  Widget _buildInteractiveCanvas() {
    final c = widget.ctrl;
    final canvasSize = c.artwork.canvasSize;
    final selected = c.selectedLayer;

    Widget renderBox(ui.Image? img, {bool interactive = true}) {
      return LayoutBuilder(
        builder: (ctx, constraints) {
          final boxSize = Size(constraints.maxWidth, constraints.maxHeight);
          final content = Stack(
            fit: StackFit.expand,
            children: [
              if (img != null)
                RawImage(
                  image: img,
                  fit: BoxFit.fill,
                  filterQuality: _viewMode == _PreviewViewMode.epaper
                      ? FilterQuality.none
                      : FilterQuality.medium,
                )
              else
                Container(
                  color: const Color(0xFFFAF4DF),
                  child: Center(
                    child: Text(
                      widget.ctrl.t('正在生成墨水屏预览…'),
                      style:
                          const TextStyle(fontSize: 12, color: AppTheme.muted),
                    ),
                  ),
                ),
              if (interactive && selected != null && selected.visible)
                Builder(builder: (_) {
                  final rect = selected.bounds(canvasSize);
                  final sx = boxSize.width / canvasSize.width;
                  final sy = boxSize.height / canvasSize.height;
                  return Positioned(
                    left: rect.left * sx,
                    top: rect.top * sy,
                    width: rect.width * sx,
                    height: rect.height * sy,
                    child: IgnorePointer(
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: AppTheme.blue, width: 1.5),
                          borderRadius: BorderRadius.circular(4),
                          color: AppTheme.blue.withValues(alpha: 0.08),
                        ),
                      ),
                    ),
                  );
                }),
            ],
          );

          if (!interactive) return content;

          return GestureDetector(
            onTapDown: (d) {
              final pt = _toCanvasPoint(d.localPosition, boxSize);
              final hit = _hitTestLayer(pt);
              c.selectLayer(hit?.id);
            },
            onDoubleTapDown: (d) {
              final pt = _toCanvasPoint(d.localPosition, boxSize);
              final hit = _hitTestLayer(pt);
              if (hit != null) {
                _openTextLayerDialog(existing: hit);
              }
            },
            onPanStart: (d) {
              final pt = _toCanvasPoint(d.localPosition, boxSize);
              final hit = _hitTestLayer(pt);
              if (hit != null) {
                c.selectLayer(hit.id);
                _draggingLayerId = hit.id;
              } else {
                _draggingLayerId = null;
              }
            },
            onPanUpdate: (d) {
              final dx = d.delta.dx / boxSize.width * canvasSize.width;
              final dy = d.delta.dy / boxSize.height * canvasSize.height;
              if (_draggingLayerId != null) {
                c.moveTextLayer(_draggingLayerId!, Offset(dx, dy));
              } else {
                c.panBy(Offset(dx, dy));
              }
            },
            onPanEnd: (_) => _draggingLayerId = null,
            child: content,
          );
        },
      );
    }

    if (_viewMode == _PreviewViewMode.compare) {
      return Row(
        children: [
          Expanded(
            child: Column(
              children: [
                Text(widget.ctrl.t('原图合成'),
                    style:
                        const TextStyle(fontSize: 10, color: AppTheme.muted)),
                const SizedBox(height: 4),
                AspectRatio(
                  aspectRatio: canvasSize.aspectRatio,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: renderBox(_composedImage, interactive: false),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              children: [
                Text(widget.ctrl.t('墨水屏效果'),
                    style:
                        const TextStyle(fontSize: 10, color: AppTheme.muted)),
                const SizedBox(height: 4),
                AspectRatio(
                  aspectRatio: canvasSize.aspectRatio,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: renderBox(_previewImage),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final displayImg =
        _viewMode == _PreviewViewMode.original ? _composedImage : _previewImage;
    return AspectRatio(
      aspectRatio: canvasSize.aspectRatio,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: renderBox(displayImg),
      ),
    );
  }

  Widget _buildAdjustPanel() {
    final c = widget.ctrl;
    final art = c.artwork;
    return mobileCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        children: [
          _SliderRow(
            label: widget.ctrl.t('亮度'),
            valueText: art.brightness.round().toString(),
            min: -80,
            max: 80,
            value: art.brightness,
            onChanged: c.setBrightness,
          ),
          _SliderRow(
            label: widget.ctrl.t('对比度'),
            valueText: art.contrast.round().toString(),
            min: -80,
            max: 80,
            value: art.contrast,
            onChanged: c.setContrast,
          ),
          _SliderRow(
            label: widget.ctrl.t('饱和度'),
            valueText: art.saturation.round().toString(),
            min: -80,
            max: 80,
            value: art.saturation,
            onChanged: c.setSaturation,
          ),
          const Divider(height: 1, color: Color(0xFFF0F1F5)),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(widget.ctrl.t('细节增强'),
                style: const TextStyle(fontSize: 12)),
            subtitle: Text(widget.ctrl.t('锐化边缘纹理，提升抖动后清晰度'),
                style: const TextStyle(fontSize: 10, color: AppTheme.muted)),
            value: art.detailBoost,
            onChanged: c.setDetailBoost,
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: c.resetColorAdjustments,
              icon: const Icon(Icons.refresh, size: 15),
              label: Text(widget.ctrl.t('重置调色'),
                  style: const TextStyle(fontSize: 12)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCropPanel() {
    final c = widget.ctrl;
    final art = c.artwork;
    return mobileCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.ctrl.t('适配方式'),
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final mode in MobileFitMode.values)
                ChoiceChip(
                  label: Text(widget.ctrl.t(mode.label),
                      style: const TextStyle(fontSize: 11)),
                  selected: art.fitMode == mode,
                  onSelected: (_) => c.setFitMode(mode),
                ),
            ],
          ),
          const SizedBox(height: 10),
          _SliderRow(
            label: widget.ctrl.t('缩放'),
            valueText: '${(art.zoom * 100).round()}%',
            min: 0.4,
            max: 4.0,
            value: art.zoom,
            onChanged: c.setZoom,
          ),
          _SliderRow(
            label: widget.ctrl.t('微调旋转'),
            valueText: '${art.angle.round()}°',
            min: -45,
            max: 45,
            value: art.angle,
            onChanged: c.setFineAngle,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => c.rotateQuarterTurns(-1),
                icon: const Icon(Icons.rotate_left, size: 16),
                label: Text(widget.ctrl.t('左转90°'),
                    style: const TextStyle(fontSize: 11)),
              ),
              OutlinedButton.icon(
                onPressed: () => c.rotateQuarterTurns(1),
                icon: const Icon(Icons.rotate_right, size: 16),
                label: Text(widget.ctrl.t('右转90°'),
                    style: const TextStyle(fontSize: 11)),
              ),
              FilterChip(
                label: Text(widget.ctrl.t('水平翻转'),
                    style: const TextStyle(fontSize: 11)),
                selected: art.flipX,
                onSelected: (_) => c.toggleFlipX(),
              ),
              FilterChip(
                label: Text(widget.ctrl.t('垂直翻转'),
                    style: const TextStyle(fontSize: 11)),
                selected: art.flipY,
                onSelected: (_) => c.toggleFlipY(),
              ),
              TextButton.icon(
                onPressed: c.resetTransform,
                icon: const Icon(Icons.center_focus_strong, size: 16),
                label: Text(widget.ctrl.t('重置构图'),
                    style: const TextStyle(fontSize: 11)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDitherPanel() {
    final c = widget.ctrl;
    final art = c.artwork;
    final methods = art.profile.colors.methods;
    return mobileCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(widget.ctrl.t(widget.ctrl.artwork.profile==DisplayProfile.c3?'三色抖动':'四色抖动'),
                style: const TextStyle(fontSize: 12)),
            subtitle: Text(
              art.ditherEnabled
                  ? widget.ctrl.t(
                      '当前算法: {0}', widget.ctrl.t(ditherDisplayName(art.dither)))
                  : widget.ctrl.t('已关闭抖动，使用最近色直出'),
              style: const TextStyle(fontSize: 10, color: AppTheme.muted),
            ),
            value: art.ditherEnabled,
            onChanged: c.setDitherEnabled,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in methods)
                ChoiceChip(
                  label: Text(widget.ctrl.t(ditherDisplayName(d)),
                      style: const TextStyle(fontSize: 11)),
                  selected: art.effectiveDither == d,
                  onSelected: (_) => c.setDither(d),
                ),
            ],
          ),
          const Divider(height: 20, color: Color(0xFFF0F1F5)),
          Text(widget.ctrl.t('屏幕配置（预览）'),
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final profile in DisplayProfile.values)
                ChoiceChip(
                  label: Text(
                    '${profile.colors.id} · ${profile.display.resolution}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  selected: art.profile == profile,
                  onSelected: (_) => c.setDisplayProfile(profile),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTextPanel() {
    final c = widget.ctrl;
    final layers = c.artwork.layers;
    return mobileCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(widget.ctrl.t('文字图层 ({0})', layers.length),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600)),
              FilledButton.icon(
                onPressed: () => _openTextLayerDialog(),
                icon: const Icon(Icons.add, size: 16),
                label: Text(widget.ctrl.t('添加文字'),
                    style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (layers.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(widget.ctrl.t('暂无文字图层，点击上方「添加文字」可在画布中自由拖动排版'),
                    style:
                        const TextStyle(fontSize: 11, color: AppTheme.muted)),
              ),
            )
          else
            for (final layer in layers)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: c.selectedLayerId == layer.id
                      ? AppTheme.blue.withValues(alpha: 0.08)
                      : AppTheme.tileBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: c.selectedLayerId == layer.id
                        ? AppTheme.blue
                        : Colors.transparent,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: Color(layer.color),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFD0D4E0)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => c.selectLayer(layer.id),
                        child: Text(
                          layer.text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        layer.visible
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 18,
                      ),
                      onPressed: () =>
                          c.updateTextLayer(layer.id, visible: !layer.visible),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () => _openTextLayerDialog(existing: layer),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.delete_outline,
                          size: 18, color: Colors.redAccent),
                      onPressed: () => c.deleteTextLayer(layer.id),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.ctrl;
    final inks = c.artwork.profile.colors.inks;
    return Scaffold(
      backgroundColor: AppTheme.surface,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.chevron_left, size: 28),
                ),
                Expanded(
                  child: GestureDetector(
                    onTap: _showRenameDialog,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.t('图片编辑'),
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w700)),
                        Text(
                          c.hasUnsavedChanges
                              ? c.t('{0} · 未保存', c.artwork.name)
                              : c.artwork.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 11, color: AppTheme.muted),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: c.t('撤销'),
                  onPressed: c.canUndo ? c.undo : null,
                  icon: const Icon(Icons.undo, size: 20),
                ),
                IconButton(
                  tooltip: c.t('重做'),
                  onPressed: c.canRedo ? c.redo : null,
                  icon: const Icon(Icons.redo, size: 20),
                ),
                IconButton(
                  tooltip: c.t('保存作品'),
                  onPressed: _saveWork,
                  icon: const Icon(Icons.bookmark_add_outlined, size: 20),
                ),
                InkWell(
                  onTap: c.transferring ? null : _sendToDevice,
                  borderRadius: BorderRadius.circular(18),
                  child: Ink(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      gradient: AppTheme.primaryGradient,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(c.t('打印'),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                SegmentedButton<_PreviewViewMode>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  segments: [
                    ButtonSegment(
                        value: _PreviewViewMode.epaper,
                        label: Text(c.t('墨水屏'),
                            style: const TextStyle(fontSize: 11))),
                    ButtonSegment(
                        value: _PreviewViewMode.original,
                        label: Text(c.t('原图'),
                            style: const TextStyle(fontSize: 11))),
                    ButtonSegment(
                        value: _PreviewViewMode.compare,
                        label: Text(c.t('对比'),
                            style: const TextStyle(fontSize: 11))),
                  ],
                  selected: {_viewMode},
                  onSelectionChanged: (v) =>
                      setState(() => _viewMode = v.first),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton.icon(
                      onPressed: widget.onPickImage,
                      icon: const Icon(Icons.photo_library_outlined, size: 16),
                      label:
                          Text(c.t('导入'), style: const TextStyle(fontSize: 12)),
                    ),
                    TextButton.icon(
                      onPressed: _showTemplateSheet,
                      icon: const Icon(Icons.dashboard_customize_outlined,
                          size: 16),
                      label:
                          Text(c.t('模板'), style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF262A3B)
                    : const Color(0xFFF0F2F9),
                borderRadius: BorderRadius.circular(18),
              ),
              child: _buildInteractiveCanvas(),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _ToolBtn(
                  icon: Icons.tune,
                  label: c.t('调色'),
                  active: _activeTab == _EditorPanelTab.adjust,
                  onTap: () =>
                      setState(() => _activeTab = _EditorPanelTab.adjust),
                ),
                const SizedBox(width: 7),
                _ToolBtn(
                  icon: Icons.crop_rotate,
                  label: c.t('构图'),
                  active: _activeTab == _EditorPanelTab.crop,
                  onTap: () =>
                      setState(() => _activeTab = _EditorPanelTab.crop),
                ),
                const SizedBox(width: 7),
                _ToolBtn(
                  icon: Icons.blur_on,
                  label: c.t('抖动'),
                  active: _activeTab == _EditorPanelTab.dither,
                  onTap: () =>
                      setState(() => _activeTab = _EditorPanelTab.dither),
                ),
                const SizedBox(width: 7),
                _ToolBtn(
                  icon: Icons.text_fields,
                  label: c.t('文字'),
                  active: _activeTab == _EditorPanelTab.text,
                  onTap: () =>
                      setState(() => _activeTab = _EditorPanelTab.text),
                ),
              ],
            ),
            const SizedBox(height: 12),
            switch (_activeTab) {
              _EditorPanelTab.adjust => _buildAdjustPanel(),
              _EditorPanelTab.crop => _buildCropPanel(),
              _EditorPanelTab.dither => _buildDitherPanel(),
              _EditorPanelTab.text => _buildTextPanel(),
            },
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    c.t(c.artwork.profile == DisplayProfile.c4
                        ? '四色墨水屏预览'
                        : '三色墨水屏预览'),
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
                Text(c.artwork.profile.display.resolution,
                    style:
                        const TextStyle(fontSize: 11, color: AppTheme.muted)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                for (var i = 0; i < inks.length; i++) ...[
                  if (i > 0) const SizedBox(width: 7),
                  _Swatch(
                    color: Color(inks[i].argb),
                    label: c.t('${inks[i].label}色'),
                    dark: Color(inks[i].argb).computeLuminance() < 0.45,
                  ),
                ],
              ],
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
                        Expanded(
                          child: Text(c.transferStatus,
                              style: const TextStyle(
                                  fontSize: 12, color: AppTheme.muted)),
                        ),
                        TextButton(
                          onPressed: c.cancelImageSend,
                          child: Text(c.t('取消发送')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _saveWork,
                    icon: const Icon(Icons.save_outlined, size: 17),
                    label: Text(c.t('保存到作品')),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _exportingPng ? null : _exportPng,
                    icon: const Icon(Icons.download_outlined, size: 17),
                    label: Text(_exportingPng ? c.t('导出中…') : c.t('导出 PNG')),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            gradientButton(
              label: c.transferring ? c.t('正在发送…') : c.t('发送到 InkFrame →'),
              onTap: c.transferring ? null : _sendToDevice,
            ),
          ],
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  final String label;
  final String valueText;
  final double min;
  final double max;
  final double value;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.label,
    required this.valueText,
    required this.min,
    required this.max,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 56,
          child: Text(label, style: const TextStyle(fontSize: 12)),
        ),
        Expanded(
          child: Slider(
            min: min,
            max: max,
            value: value.clamp(min, max),
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            valueText,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 11, color: AppTheme.muted),
          ),
        ),
      ],
    );
  }
}

class _ToolBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _ToolBtn({
    required this.icon,
    required this.label,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = active
        ? Colors.white
        : (isDark ? const Color(0xFFC5CAE0) : const Color(0xFF596074));
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            gradient: active ? AppTheme.primaryGradient : null,
            color: active
                ? null
                : (isDark ? const Color(0xFF262A3B) : const Color(0xFFF4F5FB)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              Icon(icon, size: 18, color: fg),
              const SizedBox(height: 4),
              Text(label, style: TextStyle(fontSize: 11, color: fg)),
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
