part of 'main.dart';

extension Collection on _StudioState {
  Future<void> saveCatalog() async {
    try {
      await library!.store('catalog',
          {for (final item in records.entries) item.key: Map.of(item.value)});
    } catch (_) {
      toast(tr('作品信息保存失败'));
    }
  }

  Future<void> searchHistory() async {
    selectedWorks.clear();
    final id = ++queryId;
    update(() {
      historyOffset = 0;
      indexing = searchBox.text.trim().isNotEmpty;
    });
    if (!indexing) return;
    bool added = false;
    for (final key in history.toList()) {
      if (!mounted || id != queryId) return;
      if (records[key]?['name'] != null) continue;
      try {
        final data = await library!.summary(key);
        if (!mounted || id != queryId) return;
        added = true;
        records.putIfAbsent(key, () => {})['name'] ??= data['name'];
      } catch (_) {
        continue;
      }
    }
    if (mounted && id == queryId) {
      update(() => indexing = false);
      if (added) await saveCatalog();
    }
  }

  Future<void> changeRecord(String key, String name, String action) async {
    final entry = records.putIfAbsent(key, () => {'name': name});
    try {
      if (action == '重命名') {
        final value = await askValue(tr('重命名作品'), name);
        if (value == null || !mounted) return;
        entry['name'] = value;
      } else if (action == '收藏') {
        entry['star'] = entry['star'] != true;
      } else {
        final trash = entry['trash'] == true;
        final confirmed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                    title: Text(trash ? tr('恢复作品？') : tr('移入回收站？')),
                    content: Text(name),
                    actions: [
                      button(tr('取消'), () => Navigator.pop(ctx, false)),
                      button(trash ? tr('恢复') : tr('移入回收站'),
                          () => Navigator.pop(ctx, true),
                          primary: true)
                    ]));
        if (!mounted || confirmed != true) return;

        entry['trash'] = !trash;
      }
      if (mounted) update(() => historyOffset = 0);
      await saveCatalog();
    } catch (_) {
      toast(tr('作品操作失败'));
    }
  }

  Future<void> manageWorks(List<String> targets, String action) async {
    if (changing || library == null || targets.isEmpty) return;
    final purge = action == '清空回收站' || action == '彻底删除';
    final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(tr(action)),
                content: Text(tr('{0} 个作品', targets.length) +
                    (purge ? '\n' + tr('永久删除后无法恢复。') : '')),
                actions: [
                  button(tr('取消'), () => Navigator.pop(ctx, false)),
                  TextButton(
                      style: TextButton.styleFrom(
                          foregroundColor: purge ? Colors.red : null),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(tr('确定')))
                ]));
    if (!mounted || yes != true) return;
    update(() => changing = true);
    try {
      if (purge) {
        final removed = await library!.purge(targets.toSet());
        history.removeWhere(removed.contains);
        records.removeWhere((k, _) => removed.contains(k));
        await saveCatalog();
        if (mounted && removed.length != targets.length) toast(tr('作品操作失败'));
      } else {
        final next = {for (final e in records.entries) e.key: Map.of(e.value)};
        for (final k in targets) {
          next.putIfAbsent(k, () => <String, dynamic>{})['trash'] =
              action == '移入回收站';
        }
        await library!.store('catalog', next);
        for (final k in targets) {
          records[k] = next[k]!;
        }
      }
    } catch (_) {
      if (mounted) toast(tr('作品操作失败'));
    } finally {
      if (mounted)
        update(() {
          changing = false;
          managing = false;
          historyOffset = 0;
          selectedWorks.clear();
        });
    }
  }

  Widget historyPage() {
    final query = searchBox.text.trim().toLowerCase();
    final keys = history.where((key) {
      final entry = records[key];
      if ((entry?['trash'] == true) != trashOnly) return false;
      if (starredOnly && entry?['star'] != true) return false;
      return query.isEmpty ||
          (entry?['name'] as String? ?? '').toLowerCase().contains(query);
    }).toList();
    if (changing) return const LinearProgressIndicator();
    final trashKeys =
        history.where((k) => records[k]?['trash'] == true).toList();
    final selected = keys.where(selectedWorks.contains).toList();
    final offset = historyOffset >= keys.length ? 0 : historyOffset;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      panel(Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
                width: 230,
                child: TextField(
                    controller: searchBox,
                    onChanged: (_) => searchHistory(),
                    decoration: InputDecoration(
                        hintText: tr('搜索作品名称'),
                        isDense: true,
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: query.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () {
                                  searchBox.clear();
                                  searchHistory();
                                })))),
            FilterChip(
                label: label(tr('收藏')),
                selected: starredOnly,
                onSelected: (v) => update(() {
                      selectedWorks.clear();
                      starredOnly = v;
                      historyOffset = 0;
                    })),
            FilterChip(
                label: label(tr('回收站')),
                selected: trashOnly,
                onSelected: (v) => update(() {
                      selectedWorks.clear();
                      managing = false;
                      searchBox.clear();
                      indexing = false;
                      queryId++;
                      trashOnly = v;
                      historyOffset = 0;
                      starredOnly = false;
                    })),
            label(tr('{0} 个作品', keys.length), size: 12, color: muted),
            button(
                tr(managing ? '完成' : '批量管理'),
                managing || keys.isNotEmpty
                    ? () => update(() {
                          managing = !managing;
                          selectedWorks.clear();
                        })
                    : null),
            if (trashOnly)
              button(
                  tr('清空回收站') + ' (' + trashKeys.length.toString() + ')',
                  trashKeys.isEmpty
                      ? null
                      : () => manageWorks(trashKeys, '清空回收站'),
                  icon: Icons.delete_sweep_outlined),
            if (managing) ...[
              button(
                  tr(selected.length == keys.length ? '取消全选' : '全选'),
                  () => update(() {
                        selectedWorks.clear();
                        if (selected.length != keys.length)
                          selectedWorks.addAll(keys);
                      })),
              label(tr('已选择 {0} 项', selected.length)),
              if (trashOnly)
                button(
                    tr('恢复'),
                    selected.isEmpty
                        ? null
                        : () => manageWorks(selected, '恢复')),
              button(
                  tr(trashOnly ? '彻底删除' : '移入回收站'),
                  selected.isEmpty
                      ? null
                      : () =>
                          manageWorks(selected, trashOnly ? '彻底删除' : '移入回收站'))
            ]
          ])),
      gap,
      if (indexing) const LinearProgressIndicator(),
      if (!indexing && keys.isEmpty)
        panel(Center(
            child: label(
                trashOnly && trashKeys.isEmpty
                    ? tr('回收站为空')
                    : history.isEmpty
                        ? tr('点击「保存作品」创建第一个版本')
                        : tr('没有符合条件的作品'),
                color: muted))),
      if (keys.length > 6)
        Row(children: [
          button(
              tr('上一页'),
              offset > 0
                  ? () => update(() => historyOffset = offset - 6)
                  : null),
          gap,
          label('${offset ~/ 6 + 1} / ${(keys.length + 5) ~/ 6}'),
          gap,
          button(
              tr('下一页'),
              offset + 6 < keys.length
                  ? () => update(() => historyOffset = offset + 6)
                  : null)
        ]),
      for (final key in keys.skip(offset).take(6))
        Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [
              if (managing)
                Checkbox(
                    value: selectedWorks.contains(key),
                    onChanged: (v) => update(() {
                          if (v == true) {
                            selectedWorks.add(key);
                          } else {
                            selectedWorks.remove(key);
                          }
                        })),
              Expanded(
                  child: FutureBuilder<Map<String, dynamic>>(
                      key: ValueKey(key),
                      future: library!.summary(key),
                      builder: (ctx, snapshot) {
                        if (snapshot.hasError) return label(tr('作品读取失败'));
                        if (!snapshot.hasData)
                          return const LinearProgressIndicator();
                        final data = snapshot.data!;
                        final name = records[key]?['name'] as String? ??
                            data['name'] as String;
                        final star = records[key]?['star'] == true;
                        final date = DateTime.fromMicrosecondsSinceEpoch(
                            int.tryParse(key.split('.').first) ?? 0);
                        return panel(Row(children: [
                          Image.memory(data['preview'],
                              width: 86,
                              errorBuilder: (_, __, ___) =>
                                  const Icon(Icons.broken_image_outlined)),
                          gap,
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                label(name, bold: true),
                                label(
                                    '${date.toString().substring(0, 16)}   ·   ${data["profile"].toUpperCase()}',
                                    size: 12,
                                    color: muted)
                              ])),
                          if (managing)
                            const SizedBox.shrink()
                          else if (trashOnly) ...[
                            button(
                                tr('恢复'), () => changeRecord(key, name, '恢复')),
                            IconButton(
                                tooltip: tr('彻底删除'),
                                icon: const Icon(Icons.delete_forever_outlined,
                                    color: Colors.red),
                                onPressed: () => manageWorks([key], '彻底删除'))
                          ] else ...[
                            IconButton(
                                tooltip: star ? tr('取消收藏') : tr('收藏'),
                                onPressed: () => changeRecord(key, name, '收藏'),
                                icon: Icon(
                                    star ? Icons.star : Icons.star_border,
                                    color: star ? Colors.orange : muted)),
                            button(tr('继续编辑'), () async {
                              try {
                                final project = await library!.load(key);
                                project.name = name;
                                if (mounted)
                                  await replace(project, fromHistory: true);
                              } catch (_) {
                                toast(tr('无法读取作品'));
                              }
                            }),
                            PopupMenuButton<String>(
                                tooltip: tr('作品管理'),
                                onSelected: (v) => changeRecord(key, name, v),
                                itemBuilder: (_) => [
                                      for (final v in ['重命名', '移入回收站'])
                                        PopupMenuItem(
                                            value: v, child: label(tr(v)))
                                    ])
                          ]
                        ]));
                      }))
            ]))
    ]);
  }
}
