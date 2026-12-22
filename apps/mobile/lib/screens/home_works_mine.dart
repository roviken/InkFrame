import 'package:inkframe_templates/inkframe_templates.dart';
// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../ble_controller.dart';
import '../i18n/language_picker.dart';
import '../i18n/mobile_language.dart';
import '../models/artwork.dart';
import '../storage/works_store.dart';
import '../theme.dart';

Future<void> showTemplatePickerSheet(
  BuildContext context,
  MobileStudioController ctrl,
  VoidCallback onOpenEditor,
) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(
              ctrl.t('选择创作模板'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            for (final tpl in mobileTemplates)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(
                    height: 42,
                    width: 56,
                    child: TemplateThumb(tpl.id, renderMobileTemplateImage)),
                title: Text(ctrl.t(tpl.title),
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600)),
                subtitle: Text(ctrl.t(tpl.subtitle),
                    style:
                        const TextStyle(fontSize: 12, color: AppTheme.muted)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  Navigator.pop(ctx);
                  await ctrl.loadTemplate(tpl.id);
                  onOpenEditor();
                },
              ),
          ],
        ),
      ),
    ),
  );
}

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
    final profile = ctrl.artwork.profile;
    final recentWorks = ctrl.savedWorks.take(3).toList();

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
                  const Text('InkFrame',
                      style:
                          TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text(ctrl.t('让灵感，停留在纸上。'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(fontSize: 12, color: AppTheme.muted)),
                ],
              ),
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
                    Text(dev?.name ?? ctrl.t('我的设备'),
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          dev != null
                              ? '● ${ctrl.t('已连接')}'
                              : '○ ${ctrl.t('未连接')}',
                          style: TextStyle(
                            fontSize: 11,
                            color:
                                dev != null ? AppTheme.green : AppTheme.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          ctrl.connectedFirmwareVersion != null
                              ? ' · ${ctrl.connectedFirmwareVersion}'
                              : ' · BLE',
                          style: const TextStyle(
                              fontSize: 11, color: AppTheme.muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${profile.display.inches}″ · ${profile.display.resolution}',
                      style:
                          const TextStyle(fontSize: 11, color: AppTheme.muted),
                    ),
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
                label: ctrl.t('选择图片'),
                primary: true,
                onTap: onPickImage,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ActionTile(
                icon: Icons.camera_alt_outlined,
                label: ctrl.t('新建画布'),
                onTap: () async {
                  await ctrl.loadTemplate(-1);
                  onOpenEditor();
                },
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
                label: ctrl.t('作品'),
                onTap: () => onNavigateTab(1),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: _ActionTile(
                icon: Icons.dashboard_customize_outlined,
                label: ctrl.t('模板'),
                onTap: () =>
                    showTemplatePickerSheet(context, ctrl, onOpenEditor),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: _ActionTile(
                icon: Icons.palette_outlined,
                label: ctrl.t(
                    ctrl.artwork.profile.colors.id == 'C3' ? '三色预览' : '四色预览'),
                onTap: onOpenEditor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(ctrl.t(recentWorks.isNotEmpty ? '最近作品' : '精选模板'),
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            GestureDetector(
              onTap: () => onNavigateTab(1),
              child: Text(ctrl.t('查看全部 ›'),
                  style: const TextStyle(fontSize: 11, color: AppTheme.muted)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (recentWorks.isNotEmpty)
          Row(
            children: List.generate(recentWorks.length, (i) {
              final work = recentWorks[i];
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                      right: i < recentWorks.length - 1 ? 8 : 0),
                  child: GestureDetector(
                    onTap: () async {
                      try {
                        await ctrl.loadSavedWork(work);
                        onOpenEditor();
                      } catch (e) {
                        onToast(ctrl.t('打开作品失败: {0}', ctrl.localizeError(e)));
                      }
                    },
                    child: _WorkThumbCard(entry: work, height: 84),
                  ),
                ),
              );
            }),
          )
        else
          SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: List.generate(mobileTemplates.length, (i) {
                  final tpl = mobileTemplates[i];
                  return SizedBox(
                    width: 112,
                    child: Padding(
                      padding: EdgeInsets.only(
                          right: i < mobileTemplates.length - 1 ? 8 : 0),
                      child: GestureDetector(
                        onTap: () async {
                          await ctrl.loadTemplate(tpl.id);
                          onOpenEditor();
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                                height: 76,
                                child: TemplateThumb(
                                    tpl.id, renderMobileTemplateImage)),
                            const SizedBox(height: 4),
                            Text(
                              ctrl.t(tpl.title),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 11, color: AppTheme.muted),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              )),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(ctrl.t('快速信息'),
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            Text('${profile.display.inches}″ · ${profile.display.resolution}',
                style: const TextStyle(fontSize: 11, color: AppTheme.muted)),
          ],
        ),
        const SizedBox(height: 10),
        mobileCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            children: [
              _InfoLine(
                title: ctrl.t('当前屏幕'),
                value: ctrl.t('{0}色 {1}', profile.colors.palette.length,
                    profile.colors.id),
              ),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _InfoLine(
                title: ctrl.t('连接方式'),
                value: dev != null
                    ? ctrl.t('已连接 {0}', dev.name ?? dev.deviceId)
                    : 'Bluetooth LE',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class WorksScreen extends StatefulWidget {
  final MobileStudioController ctrl;
  final VoidCallback onPickImage;
  final VoidCallback onOpenEditor;
  final ValueChanged<String> onToast;

  const WorksScreen({
    super.key,
    required this.ctrl,
    required this.onPickImage,
    required this.onOpenEditor,
    required this.onToast,
  });

  @override
  State<WorksScreen> createState() => _WorksScreenState();
}

class _WorksScreenState extends State<WorksScreen> {
  bool _starredOnly = false;
  String _query = '';

  Future<void> _renameWork(SavedWorkEntry work) async {
    final textCtrl = TextEditingController(text: work.name);
    final nextName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(widget.ctrl.t('重命名作品')),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          maxLength: 32,
          decoration: InputDecoration(hintText: widget.ctrl.t('输入作品名称')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(widget.ctrl.t('取消'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, textCtrl.text.trim()),
              child: Text(widget.ctrl.t('确定'))),
        ],
      ),
    );
    textCtrl.dispose();
    if (nextName != null && nextName.isNotEmpty) {
      await widget.ctrl.renameWork(work.id, nextName);
      widget.onToast(widget.ctrl.t('已重命名为「{0}」', nextName));
    }
  }

  Future<void> _deleteWork(SavedWorkEntry work) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(widget.ctrl.t('删除作品')),
        content: Text(widget.ctrl.t('确定删除「{0}」吗？此操作无法撤销。', work.name)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(widget.ctrl.t('取消'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(widget.ctrl.t('删除'))),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.ctrl.deleteWork(work.id);
      widget.onToast(widget.ctrl.t('已删除「{0}」', work.name));
    }
  }

  @override
  Widget build(BuildContext context) {
    final allWorks = widget.ctrl.savedWorks;
    final works = allWorks.where((w) {
      if (_starredOnly && !w.starred) return false;
      if (_query.isNotEmpty &&
          !w.name.toLowerCase().contains(_query.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.ctrl.t('我的作品'),
                    style: const TextStyle(
                        fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(
                  allWorks.isEmpty
                      ? widget.ctrl.t('保存的墨水屏创作')
                      : widget.ctrl.t('共 {0} 件已保存作品', allWorks.length),
                  style: const TextStyle(fontSize: 12, color: AppTheme.muted),
                ),
              ],
            ),
            Row(
              children: [
                IconButton(
                  onPressed: () => showTemplatePickerSheet(
                      context, widget.ctrl, widget.onOpenEditor),
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFFF0F2F9),
                  ),
                  icon: const Icon(Icons.dashboard_customize_outlined,
                      color: Color(0xFF586078)),
                ),
                const SizedBox(width: 6),
                IconButton(
                  onPressed: widget.onPickImage,
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFFF0F2F9),
                  ),
                  icon: const Icon(Icons.add, color: Color(0xFF586078)),
                ),
              ],
            ),
          ],
        ),
        if (allWorks.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: InputDecoration(
                    hintText: widget.ctrl.t('搜索作品名称…'),
                    prefixIcon: const Icon(Icons.search, size: 18),
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFFF0F2F9),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: Text(widget.ctrl.t('星标'),
                    style: const TextStyle(fontSize: 12)),
                selected: _starredOnly,
                onSelected: (v) => setState(() => _starredOnly = v),
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        if (works.isEmpty) ...[
          mobileCard(
            child: Column(
              children: [
                const Icon(Icons.collections_outlined,
                    size: 36, color: AppTheme.muted),
                const SizedBox(height: 8),
                Text(
                  widget.ctrl.t(allWorks.isEmpty ? '还没有保存的作品' : '没有匹配的作品'),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.ctrl.t('导入图片或在模板基础上创作后点击「保存到作品」即可管理'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: AppTheme.muted),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final tpl in mobileTemplates)
                      ActionChip(
                        label: Text(widget.ctrl.t(tpl.title),
                            style: const TextStyle(fontSize: 11)),
                        onPressed: () async {
                          await widget.ctrl.loadTemplate(tpl.id);
                          widget.onOpenEditor();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ] else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: works.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.05,
            ),
            itemBuilder: (ctx, i) {
              final work = works[i];
              return mobileCard(
                padding: const EdgeInsets.all(8),
                onTap: () async {
                  try {
                    await widget.ctrl.loadSavedWork(work);
                    widget.onOpenEditor();
                  } catch (e) {
                    widget.onToast(widget.ctrl
                        .t('打开失败: {0}', widget.ctrl.localizeError(e)));
                  }
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: work.previewPng != null
                            ? Image.memory(
                                work.previewPng!,
                                fit: BoxFit.cover,
                                filterQuality: FilterQuality.none,
                              )
                            : _SampleThumb(index: i, height: 100),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            work.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                        GestureDetector(
                          onTap: () => widget.ctrl.toggleWorkStar(work.id),
                          child: Icon(
                            work.starred ? Icons.star : Icons.star_border,
                            size: 16,
                            color: work.starred
                                ? const Color(0xFFF5A623)
                                : AppTheme.muted,
                          ),
                        ),
                        PopupMenuButton<String>(
                          padding: EdgeInsets.zero,
                          iconSize: 16,
                          onSelected: (action) {
                            switch (action) {
                              case 'rename':
                                _renameWork(work);
                              case 'delete':
                                _deleteWork(work);
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                                value: 'rename',
                                child: Text(widget.ctrl.t('重命名'))),
                            PopupMenuItem(
                                value: 'delete',
                                child: Text(widget.ctrl.t('删除'))),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        const SizedBox(height: 14),
        gradientButton(
            label: widget.ctrl.t('＋ 导入新图片'), onTap: widget.onPickImage),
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

  void _showHelpDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctrl.t('使用帮助')),
        content: SingleChildScrollView(
          child: Text(
            ctrl.t('帮助正文'),
            style: const TextStyle(fontSize: 13, height: 1.5),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(ctrl.t('知道了')),
          ),
        ],
      ),
    );
  }

  void _showAboutDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctrl.t('关于 InkFrame Mobile')),
        content: Text(
          ctrl.t('关于正文'),
          style: const TextStyle(fontSize: 13, height: 1.5),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(ctrl.t('关闭')),
          ),
        ],
      ),
    );
  }

  Future<void> _pickLanguage(BuildContext context) async {
    await showMobileLanguagePicker(
      context: context,
      currentPreference: ctrl.languagePreference,
      ui: ctrl.resolvedLanguage,
      onSelected: (value) => ctrl.setLanguage(value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final devName = ctrl.connectedDevice?.name ?? 'InkFrame';
    final languageLabel = mobileLanguagePreferenceLabel(
      MobileLanguagePreference.parse(ctrl.languagePreference),
      ctrl.resolvedLanguage,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Text(ctrl.t('我的'),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 3),
        Text(ctrl.t('InkFrame 创作空间'),
            style: const TextStyle(fontSize: 12, color: AppTheme.muted)),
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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(ctrl.t('InkFrame 用户'),
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(
                      ctrl.t(
                        ctrl.connectedDevice != null
                            ? '已保存 {0} 件作品 · 设备已连接'
                            : '已保存 {0} 件作品 · 未连接设备',
                        ctrl.savedWorks.length,
                      ),
                      style:
                          const TextStyle(fontSize: 11, color: AppTheme.muted),
                    ),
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
                  title: ctrl.t('我的设备'),
                  value: '$devName ›',
                  onTap: () => onNavigateTab(2)),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _InfoLine(
                  title: ctrl.t('我的作品'),
                  value: ctrl.t('{0} 件作品 ›', ctrl.savedWorks.length),
                  onTap: () => onNavigateTab(1)),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _InfoLine(
                  title: ctrl.t('固件升级'),
                  value: ctrl.t('OTA 管理 ›'),
                  onTap: onOpenOta),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _InfoLine(
                  title: ctrl.t('使用帮助'),
                  value: ctrl.t('查看 ›'),
                  onTap: () => _showHelpDialog(context)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        mobileCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            children: [
              _InfoLine(
                title: ctrl.t('深色外观'),
                value: ctrl.darkTheme ? ctrl.t('已开启 ›') : ctrl.t('浅色 ›'),
                onTap: () => ctrl.setDarkTheme(!ctrl.darkTheme),
              ),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _InfoLine(
                key: const ValueKey('language-picker'),
                title: ctrl.t('语言'),
                value: '$languageLabel ›',
                onTap: () => _pickLanguage(context),
              ),
              const Divider(height: 1, color: Color(0xFFF0F1F5)),
              _InfoLine(
                title: ctrl.t('关于 InkFrame'),
                value: 'v1.0.0 ›',
                onTap: () => _showAboutDialog(context),
              ),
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

class _WorkThumbCard extends StatelessWidget {
  final SavedWorkEntry entry;
  final double height;
  const _WorkThumbCard({required this.entry, required this.height});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: height,
            child: entry.previewPng != null
                ? Image.memory(
                    entry.previewPng!,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.none,
                  )
                : _SampleThumb(index: 0, height: height),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          entry.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11, color: AppTheme.muted),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tileColor = isDark ? const Color(0xFF262A3B) : AppTheme.tileBg;
    final fgColor = primary
        ? Colors.white
        : (isDark ? Colors.white : const Color(0xFF30364A));
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Ink(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        decoration: BoxDecoration(
          gradient: primary ? AppTheme.primaryGradient : null,
          color: primary ? null : tileColor,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Icon(icon, size: 22, color: fgColor),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fgColor,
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
  const _InfoLine(
      {super.key, required this.title, required this.value, this.onTap});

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
              child: Text(value,
                  textAlign: TextAlign.right,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppTheme.muted)),
            ),
          ],
        ),
      ),
    );
  }
}
