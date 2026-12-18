part of 'main.dart';

const blue = Color(0xff0866f5),
    ink = Color(0xff202024),
    muted = Color(0xff73737e),
    line = Color(0xffe5e5ea),
    bg = Color(0xfff5f5f7),
    green = Color(0xff248553);
const names = ['图片创作', '模板中心', '作品历史', '设备连接', '固件 OTA', '设置'];
const icons = [
  Icons.image_outlined,
  Icons.grid_view,
  Icons.history,
  Icons.bluetooth,
  Icons.system_update_alt,
  Icons.settings_outlined
];
const gap = SizedBox(width: 12, height: 12);

Widget label(String s,
        {double size = 13,
        Color color = ink,
        bool bold = false,
        int lines = 1}) =>
    Text(s,
        maxLines: lines,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            color: color,
            fontSize: size,
            fontWeight: bold ? FontWeight.w600 : FontWeight.normal));
Widget panel(Widget child, {double padding = 16, Color color = Colors.white}) =>
    Container(
        padding: EdgeInsets.all(padding),
        decoration: BoxDecoration(
            color: color,
            border: Border.all(color: line),
            borderRadius: BorderRadius.circular(13),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x06000000), blurRadius: 3, offset: Offset(0, 1))
            ]),
        child: Material(type: MaterialType.transparency, child: child));

Widget button(String text, VoidCallback? action,
    {IconData? icon, bool primary = false, bool flat = false}) {
  final color = action == null
      ? muted
      : primary
          ? Colors.white
          : flat
              ? const Color(0xff56565e)
              : ink;
  return TextButton(
      onPressed: action,
      style: TextButton.styleFrom(
          foregroundColor: color,
          backgroundColor: primary && action != null
              ? blue
              : flat
                  ? Colors.transparent
                  : Colors.white,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: flat || primary
                  ? BorderSide.none
                  : const BorderSide(color: line)),
          minimumSize: const Size(0, 36),
          padding: EdgeInsets.symmetric(horizontal: flat ? 8 : 13),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 5)
        ],
        Flexible(
            child: label(text, size: 12, color: color, bold: primary, lines: 2))
      ]));
}

Widget picker(List<String> values, int index, ValueChanged<int> select) =>
    Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: line),
            borderRadius: BorderRadius.circular(7)),
        child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
                value: index,
                isExpanded: true,
                borderRadius: BorderRadius.circular(10),
                icon: const Icon(Icons.expand_more, size: 17),
                items: [
                  for (int i = 0; i < values.length; i++)
                    DropdownMenuItem(
                        value: i, child: label(values[i], size: 12))
                ],
                onChanged: (v) {
                  if (v != null) select(v);
                })));

extension Shell on _StudioState {
  Widget sidebar(bool compact) {
    Widget item(int i) => Tooltip(
        message: compact ? tr(names[i]) : '',
        child: TextButton(
            style: TextButton.styleFrom(
                backgroundColor: page == i ? const Color(0xffe2ebff) : null,
                foregroundColor: page == i ? blue : ink,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9)),
                padding: const EdgeInsets.all(12)),
            onPressed: () => update(() => page = i),
            child: Row(
                mainAxisAlignment: compact
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                children: [
                  Icon(icons[i], size: 18),
                  if (!compact) ...[
                    gap,
                    Flexible(
                        child: label(tr(names[i]),
                            lines: 2,
                            color: page == i ? blue : ink,
                            bold: page == i))
                  ]
                ])));
    Widget group(String s) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 18, 0, 8),
        child: compact
            ? const Divider()
            : label(s, size: 10, bold: true, color: muted));
    return ColoredBox(
        color: const Color(0xfff9f9fb),
        child: ListView(padding: EdgeInsets.all(compact ? 7 : 14), children: [
          group(tr('CREATE')),
          item(0),
          item(1),
          item(2),
          group(tr('HARDWARE')),
          item(3),
          item(4),
          gap,
          if (!compact)
            panel(
                Row(children: [
                  const Icon(Icons.developer_board, color: blue),
                  gap,
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Tooltip(
                            message: connected ? currentName : tr('设备连接'),
                            child: label(connected ? currentName : tr('设备连接'),
                                size: 11, bold: true)),
                        label('● $connectionLabel',
                            color: connected ? green : muted, size: 11)
                      ]))
                ]),
                padding: 12),
          gap,
          const Divider(color: line),
          item(5),
          if (!compact)
            Padding(
                padding: const EdgeInsets.all(12),
                child: label('INKFRAME STUDIO   ·   0.2.0',
                    size: 10, color: muted))
        ]));
  }

  Widget shell(double width) {
    final compact = width < 1200;
    return Scaffold(
        body: Column(children: [
      Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          color: const Color(0xfffafafc),
          child: Row(children: [
            Tooltip(
                message: 'Create. Preview. Print.',
                child: Image.asset('assets/inkframe.png',
                    width: 36,
                    height: 36,
                    filterQuality: FilterQuality.high,
                    excludeFromSemantics: true)),
            gap,
            label('InkFrame', bold: true, size: 16),
            label(' Studio', color: muted, size: 16),
            if (width > 620) ...[
              label('    /    ', color: muted),
              label(page == 0 ? tr('创作工作台') : tr(names[page]),
                  color: muted, size: 12)
            ],
            const Spacer(),
            if (width > 840) ...[
              label(saved ? tr('本地项目 · 已保存') : tr('本地项目 · 未保存'),
                  color: muted, size: 12),
              gap
            ],
            button(saving ? tr('保存中…') : tr('保存作品'),
                ready && !saving ? () => save() : null),
            gap,
            const CircleAvatar(
                radius: 16,
                backgroundColor: Color(0xffe8e5f7),
                child: Text('IF',
                    style: TextStyle(fontSize: 12, color: Color(0xff5543b6))))
          ])),
      const Divider(height: 1, color: line),
      Expanded(
          child: Row(children: [
        SizedBox(width: compact ? 72 : 226, child: sidebar(compact)),
        const VerticalDivider(width: 1, color: line),
        Expanded(
            child: SingleChildScrollView(
                key: ValueKey(page),
                padding: const EdgeInsets.all(18),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      panel(
                          Row(children: [
                            Expanded(
                                child: label(tr(names[page]),
                                    bold: true, size: 15)),
                            if (page == 0) ...[
                              button(
                                  tr('新建画布'),
                                  () => replace(Artwork()
                                    ..template = -1
                                    ..name = tr('未命名')
                                    ..profile = defaultProfile)),
                              gap,
                              button(tr('导入图片'), importImage,
                                  icon: Icons.add, primary: true),
                              gap,
                              button(
                                '发送到墨水屏',
                                ready && !busy ? sendToEpaper : null,
                                icon: Icons.send_to_mobile_outlined,
                                primary: true,
                              )
                            ]
                          ]),
                          padding: 11),
                      gap,
                      switch (page) {
                        0 => editor(),
                        1 => templatePage(),
                        2 => historyPage(),
                        3 => devices(),
                        4 => ota(),
                        _ => settings()
                      }
                    ])))
      ])),
      const Divider(height: 1, color: line),
      Container(
          height: 33,
          color: const Color(0xfffafafc),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(children: [
            label('●  ', color: green),
            label(tr('InkFrame Studio     Local Workspace'),
                color: muted, size: 11),
            const Spacer(),
            Flexible(
                child: label(
                    connected
                        ? '$connectionLabel · $currentName'
                        : connectionLabel,
                    color: muted,
                    size: 11))
          ]))
    ]));
  }
}
