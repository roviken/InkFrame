// Source text (zh-Hans) -> en, ja. Keep placeholders in each translation.
const mobileMessages = <String, List<String>>{
  '跟随系统': ['Follow system', 'システムに合わせる'],
  '选择语言': ['Choose language', '言語を選択'],
  '简体中文': ['Simplified Chinese', '簡体字中国語'],
  '首页': ['Home', 'ホーム'],
  '作品': ['Works', '作品'],
  '设备': ['Device', 'デバイス'],
  '我的': ['Mine', 'マイページ'],
  '让灵感，停留在纸上。': ['Let inspiration stay on paper.', 'ひらめきを、紙の上に。'],
  '已连接': ['Connected', '接続済み'],
  '未连接': ['Offline', '未接続'],
  '选择图片': ['Choose image', '画像を選ぶ'],
  '新建画布': ['New canvas', '新規キャンバス'],
  '模板': ['Templates', 'テンプレート'],
  '四色预览': ['Four-color preview', '4色プレビュー'],
  '最近作品': ['Recent works', '最近の作品'],
  '精选模板': ['Featured templates', 'おすすめテンプレート'],
  '查看全部 ›': ['See all ›', 'すべて見る ›'],
  '打开作品失败: {0}': ['Could not open work: {0}', '作品を開けません: {0}'],
  '快速信息': ['Quick info', 'クイック情報'],
  '当前屏幕': ['Current display', '現在の画面'],
  '{0}色 {1}': ['{0}-color {1}', '{0}色 {1}'],
  '连接方式': ['Connection', '接続方法'],
  '已连接 {0}': ['Connected {0}', '{0} に接続済み'],
  '选择创作模板': ['Choose a template', 'テンプレートを選択'],
  '林间小屋': ['Forest cabin', '森の小屋'],
  '风景插画 · 四色氛围': [
    'Landscape illustration · four-color mood',
    '風景イラスト · 4色の雰囲気'
  ],
  '数字时钟': ['Digital clock', 'デジタル時計'],
  '极简桌面时间看板': ['Minimal desktop clock', 'シンプルな卓上時計'],
  '每日一句': ['Daily quote', '今日の言葉'],
  '高对比度励志排版': ['High-contrast motivational layout', '高コントラストのメッセージ'],
  '天气卡片': ['Weather card', '天気カード'],
  '温度与天气状态卡': ['Temperature and weather card', '気温と天気のカード'],
  '重命名作品': ['Rename work', '作品名を変更'],
  '输入作品名称': ['Enter a work name', '作品名を入力'],
  '取消': ['Cancel', 'キャンセル'],
  '确定': ['OK', '決定'],
  '已重命名为「{0}」': ['Renamed to “{0}”', '「{0}」に変更しました'],
  '删除作品': ['Delete work', '作品を削除'],
  '确定删除「{0}」吗？此操作无法撤销。': [
    'Delete “{0}”? This cannot be undone.',
    '「{0}」を削除しますか？この操作は取り消せません。'
  ],
  '删除': ['Delete', '削除'],
  '已删除「{0}」': ['Deleted “{0}”', '「{0}」を削除しました'],
  '我的作品': ['My works', 'マイ作品'],
  '保存的墨水屏创作': ['Saved e-paper creations', '保存した電子ペーパー作品'],
  '共 {0} 件已保存作品': ['{0} saved works', '保存済み {0} 件'],
  '搜索作品名称…': ['Search works…', '作品名を検索…'],
  '星标': ['Starred', 'スター'],
  '还没有保存的作品': ['No saved works yet', '保存した作品はまだありません'],
  '没有匹配的作品': ['No matching works', '一致する作品がありません'],
  '导入图片或在模板基础上创作后点击「保存到作品」即可管理': [
    'Import an image or start from a template, then tap Save to works.',
    '画像を読み込むかテンプレートから作成し、「作品に保存」で管理できます。'
  ],
  '打开失败: {0}': ['Could not open: {0}', '開けません: {0}'],
  '重命名': ['Rename', '名前を変更'],
  '＋ 导入新图片': ['＋ Import a new image', '＋ 新しい画像を読み込む'],
  '使用帮助': ['Help', '使い方'],
  '帮助正文': [
    '1. Create and color: import PNG/JPG/WebP or start from a built-in template. Crop, rotate, flip, adjust brightness/contrast/saturation, boost detail, and choose a dither.\n\n'
        '2. Text layers: add text from the Text panel, drag it on the canvas, and double-tap to change size, color, and alignment.\n\n'
        '3. Save and print: save to the local library or export PNG. After connecting an InkFrame device, tap Print to refresh over BLE.\n\n'
        '4. Firmware: open Device → Firmware update, then choose a signed .ifw package and a .pem public key for dual-partition OTA.',
    '1. 作成と色調整：PNG/JPG/WebP を読み込むか内蔵テンプレートを選び、切り抜き、回転、反転、明るさ/コントラスト/彩度、ディテール強調、ディザを使えます。\n\n'
        '2. テキストレイヤー：編集画面の「テキスト」から追加し、キャンバス上でドラッグできます。ダブルタップでサイズ、色、配置を変更できます。\n\n'
        '3. 保存と印刷：作品を端末内ライブラリに保存するか PNG を書き出せます。InkFrame に接続して「印刷」を押すと BLE で転送します。\n\n'
        '4. ファームウェア更新：「デバイス → ファームウェア更新」で署名済み .ifw と公開鍵 .pem を選び、デュアルパーティション OTA を行います。'
  ],
  '知道了': ['Got it', '了解'],
  '关于 InkFrame Mobile': ['About InkFrame Mobile', 'InkFrame Mobile について'],
  '关于正文': [
    'InkFrame Studio Mobile v1.0.0\n'
        'Cross-platform e-paper studio, BLE image transfer, and secure OTA client.\n\n'
        'Supports 400×300 four-color (JD79668) and three-color preview. MIT licensed.',
    'InkFrame Studio Mobile v1.0.0\n'
        'クロスプラットフォームの電子ペーパー制作、BLE 画像転送、安全な OTA クライアント。\n\n'
        '400×300 4色（JD79668）および3色プレビューに対応。MIT ライセンス。'
  ],
  '关闭': ['Close', '閉じる'],
  'InkFrame 创作空间': ['InkFrame studio', 'InkFrame 制作スペース'],
  'InkFrame 用户': ['InkFrame user', 'InkFrame ユーザー'],
  '已保存 {0} 件作品 · 设备已连接': [
    '{0} saved works · device connected',
    '保存済み {0} 件 · デバイス接続中'
  ],
  '已保存 {0} 件作品 · 未连接设备': [
    '{0} saved works · no device connected',
    '保存済み {0} 件 · デバイス未接続'
  ],
  '我的设备': ['My device', 'マイデバイス'],
  '{0} 件作品 ›': ['{0} works ›', '{0} 件 ›'],
  '固件升级': ['Firmware update', 'ファームウェア更新'],
  'OTA 管理 ›': ['OTA manager ›', 'OTA 管理 ›'],
  '查看 ›': ['View ›', '表示 ›'],
  '深色外观': ['Dark appearance', 'ダークモード'],
  '已开启 ›': ['On ›', 'オン ›'],
  '浅色 ›': ['Light ›', 'ライト ›'],
  '语言': ['Language', '言語'],
  '关于 InkFrame': ['About InkFrame', 'InkFrame について'],
  '清除设备配对记录': ['Clear pairing record', 'ペアリング記録を消去'],
  '将断开当前连接并清除自动连接记录。如需硬件重置，请长按设备物理按键。': [
    'This disconnects the current device and clears auto-connect. For a hardware reset, hold the physical button.',
    '現在の接続を切り、自動接続記録を消去します。本体リセットは物理ボタンを長押ししてください。'
  ],
  '确认': ['Confirm', '確認'],
  '已清除本地设备配对记录': ['Cleared the local pairing record', '端末のペアリング記録を消去しました'],
  '未上报': ['Not reported', '未取得'],
  '等待连接': ['Waiting for connection', '接続待ち'],
  '管理你的墨水屏设备': ['Manage your e-paper devices', '電子ペーパー機器を管理'],
  '正在连接…': ['Connecting…', '接続中…'],
  '未连接（点击右上角扫描）': ['Offline (tap scan in the top right)', '未接続（右上のスキャンをタップ）'],
  '等待 BLE 连接': ['Waiting for BLE', 'BLE 接続待ち'],
  '发现 {0} 台 BLE 设备': ['Found {0} BLE devices', 'BLE 機器が {0} 台見つかりました'],
  '断开': ['Disconnect', '切断'],
  '连接': ['Connect', '接続'],
  '设备型号': ['Model', '機種'],
  '分辨率': ['Resolution', '解像度'],
  '驱动 IC': ['Driver IC', 'ドライバ IC'],
  '固件版本': ['Firmware', 'ファームウェア'],
  '设备 ID': ['Device ID', 'デバイス ID'],
  '蓝牙自动连接': ['Bluetooth auto-connect', 'Bluetooth 自動接続'],
  '重新配对': ['Pair again', '再ペアリング'],
  '扫描中…': ['Scanning…', '検索中…'],
  '开始 ›': ['Start ›', '開始 ›'],
  '清除配对记录': ['Clear pairing', 'ペアリングを消去'],
  '固件更新 · BLE OTA': ['Firmware update · BLE OTA', 'ファームウェア更新 · BLE OTA'],
  '通过蓝牙安全推送 .ifw 固件包至 ESP32-C3 双 OTA 分区，支持失败自动回滚。': [
    'Securely push a signed .ifw package over Bluetooth to the ESP32-C3 dual OTA slots, with rollback on failure.',
    '署名済み .ifw を Bluetooth で ESP32-C3 のデュアル OTA 領域へ送り、失敗時は自動で戻します。'
  ],
  '检查并升级': ['Check and update', '確認して更新'],
  '当前版本 {0}': ['Current version {0}', '現在のバージョン {0}'],
  '未连接设备': ['No device connected', 'デバイス未接続'],
  'OTA 升级': ['OTA update', 'OTA 更新'],
  '安全更新你的 InkFrame': ['Update your InkFrame securely', 'InkFrame を安全に更新'],
  '升级包 (.ifw)': ['Package (.ifw)', '更新パッケージ (.ifw)'],
  '点击选择 ›': ['Tap to choose ›', 'タップして選択 ›'],
  '{0} ({1} KB)': ['{0} ({1} KB)', '{0} ({1} KB)'],
  '验签公钥 (.pem)': ['Public key (.pem)', '検証用公開鍵 (.pem)'],
  '已加载 ›': ['Loaded ›', '読み込み済み ›'],
  '升级方式': ['Method', '更新方法'],
  '目标型号': ['Target model', '対象機種'],
  '升级前请确认': ['Before you update', '更新前の確認'],
  '保持设备电量充足，并在升级期间让手机靠近设备。不要关闭应用或断开设备电源。': [
    'Keep the device charged and the phone nearby. Do not close the app or power off the device.',
    '電池残量を確保し、更新中は端末を近づけてください。アプリを閉じたり電源を切ったりしないでください。'
  ],
  '中止升级': ['Abort update', '更新を中止'],
  '正在升级…': ['Updating…', '更新中…'],
  '开始 OTA 升级': ['Start OTA update', 'OTA 更新を開始'],
  'OTA 升级成功': ['OTA update succeeded', 'OTA 更新に成功しました'],
  'OTA 失败: {0}': ['OTA failed: {0}', 'OTA 失敗: {0}'],
  '墨水屏刷新完成': ['E-paper refresh complete', '電子ペーパーの更新が完了しました'],
  '发送失败: {0}': ['Send failed: {0}', '送信失敗: {0}'],
  '已保存作品「{0}」': ['Saved work “{0}”', '作品「{0}」を保存しました'],
  '保存失败: {0}': ['Save failed: {0}', '保存失敗: {0}'],
  '已导出 PNG 到 {0}': ['Exported PNG to {0}', 'PNG を {0} に書き出しました'],
  '导出失败: {0}': ['Export failed: {0}', '書き出し失敗: {0}'],
  '选择内置模板': ['Choose a built-in template', '内蔵テンプレートを選択'],
  '已载入模板「{0}」': ['Loaded template “{0}”', 'テンプレート「{0}」を読み込みました'],
  '添加文字图层': ['Add text layer', 'テキストレイヤーを追加'],
  '编辑文字图层': ['Edit text layer', 'テキストレイヤーを編集'],
  '输入要在墨水屏显示的文字…': ['Enter text to show on e-paper…', '電子ペーパーに表示する文字を入力…'],
  '字号': ['Size', 'サイズ'],
  '墨水颜色': ['Ink color', 'インク色'],
  '粗体': ['Bold', '太字'],
  '正在生成墨水屏预览…': ['Generating e-paper preview…', '電子ペーパーのプレビューを生成中…'],
  '原图合成': ['Composed original', '合成した原画像'],
  '墨水屏效果': ['E-paper preview', '電子ペーパー表示'],
  '亮度': ['Brightness', '明るさ'],
  '对比度': ['Contrast', 'コントラスト'],
  '饱和度': ['Saturation', '彩度'],
  '细节增强': ['Detail boost', 'ディテール強調'],
  '锐化边缘纹理，提升抖动后清晰度': [
    'Sharpen edges so dithered output stays crisp',
    '輪郭を強調し、ディザ後もくっきり見せます'
  ],
  '重置调色': ['Reset color', '色調整をリセット'],
  '适配方式': ['Fit mode', '配置方法'],
  '保持比例': ['Fit', '比率を維持'],
  '铺满裁切': ['Fill and crop', '全面に配置して切り抜き'],
  '拉伸填满': ['Stretch', '引き伸ばす'],
  '缩放': ['Zoom', 'ズーム'],
  '微调旋转': ['Fine rotate', '微回転'],
  '左转90°': ['Rotate left 90°', '左に90°回転'],
  '右转90°': ['Rotate right 90°', '右に90°回転'],
  '水平翻转': ['Flip horizontal', '左右反転'],
  '垂直翻转': ['Flip vertical', '上下反転'],
  '重置构图': ['Reset crop', '構図をリセット'],
  '四色抖动': ['Four-color dither', '4色ディザ'],
  '当前算法: {0}': ['Current algorithm: {0}', '現在の方式: {0}'],
  '已关闭抖动，使用最近色直出': ['Dither off; nearest color output', 'ディザオフ。最近傍色で出力します'],
  '无抖动': ['No dither', 'ディザなし'],
  '屏幕配置（预览）': ['Display profile (preview)', '画面設定（プレビュー）'],
  '文字图层 ({0})': ['Text layers ({0})', 'テキストレイヤー ({0})'],
  '添加文字': ['Add text', 'テキストを追加'],
  '暂无文字图层，点击上方「添加文字」可在画布中自由拖动排版': [
    'No text layers yet. Tap Add text, then drag on the canvas.',
    'テキストレイヤーはまだありません。上の「テキストを追加」から配置できます。'
  ],
  '图片编辑': ['Image editor', '画像編集'],
  '未保存': ['Unsaved', '未保存'],
  '{0} · 未保存': ['{0} · Unsaved', '{0} · 未保存'],
  '撤销': ['Undo', '元に戻す'],
  '重做': ['Redo', 'やり直す'],
  '保存作品': ['Save work', '作品を保存'],
  '打印': ['Print', '印刷'],
  '墨水屏': ['E-paper', '電子ペーパー'],
  '原图': ['Original', '原画像'],
  '对比': ['Compare', '比較'],
  '导入': ['Import', '読み込む'],
  '调色': ['Adjust', '調整'],
  '构图': ['Crop', '構図'],
  '抖动': ['Dither', 'ディザ'],
  '文字': ['Text', 'テキスト'],
  '四色墨水屏预览': ['Four-color e-paper preview', '4色電子ペーパープレビュー'],
  '三色墨水屏预览': ['Three-color e-paper preview', '3色電子ペーパープレビュー'],
  '黑色': ['Black', '黒'],
  '白色': ['White', '白'],
  '红色': ['Red', '赤'],
  '黄色': ['Yellow', '黄'],
  '黑': ['Black', '黒'],
  '白': ['White', '白'],
  '红': ['Red', '赤'],
  '黄': ['Yellow', '黄'],
  '取消发送': ['Cancel send', '送信をキャンセル'],
  '保存到作品': ['Save to works', '作品に保存'],
  '导出 PNG': ['Export PNG', 'PNG を書き出す'],
  '正在发送…': ['Sending…', '送信中…'],
  '发送到 InkFrame →': ['Send to InkFrame →', 'InkFrame へ送信 →'],
  '未命名作品': ['Untitled work', '無題の作品'],
  '照片创作': ['Photo artwork', '写真作品'],
  '作品文件不存在或已损坏': ['The work file is missing or damaged', '作品ファイルがないか壊れています'],
  '尚未生成可导出的预览画面': ['No preview is ready to export yet', '書き出せるプレビューがまだありません'],
  'PNG 编码失败': ['PNG encoding failed', 'PNG のエンコードに失敗しました'],
  '请先在设备页连接 InkFrame BLE 设备': [
    'Connect an InkFrame BLE device on the Device page first',
    '先にデバイスページで InkFrame BLE 機器を接続してください'
  ],
  '当前预览配置 ({0}) 暂不支持硬件打印，请切换回四色 C4 后再试': [
    'Preview profile ({0}) cannot print yet. Switch back to four-color C4.',
    'プレビュー設定 ({0}) では印刷できません。4色 C4 に戻してください。'
  ],
  '正在生成并编码四色图像…': [
    'Generating and encoding the four-color image…',
    '4色画像を生成してエンコードしています…'
  ],
  '无法生成预览像素数据': ['Could not generate preview pixels', 'プレビュー画素を生成できません'],
  '已发送 {0} / {1} Bytes': ['Sent {0} / {1} bytes', '{0} / {1} バイト送信済み'],
  '传输完成，正在刷新墨水屏…': [
    'Transfer complete, refreshing e-paper…',
    '転送完了。電子ペーパーを更新しています…'
  ],
  '请先连接 InkFrame BLE 设备': [
    'Connect an InkFrame BLE device first',
    '先に InkFrame BLE 機器を接続してください'
  ],
  '请先选择 .ifw 升级包和验签公钥 (.pem)': [
    'Choose an .ifw package and a .pem public key first',
    '先に .ifw パッケージと .pem 公開鍵を選んでください'
  ],
  '请先选择 .ifw 升级包': [
    'Choose an .ifw package first',
    '先に .ifw パッケージを選んでください'
  ],
  '可选（默认免选） ›': [
    'Optional ›',
    '任意 ›'
  ],
  '校验 .ifw 完整性与兼容性…': [
    'Checking .ifw integrity and compatibility…',
    '.ifw の整合性と互換性を確認しています…'
  ],
  '校验 .ifw 签名与兼容性…': [
    'Verifying .ifw signature and compatibility…',
    '.ifw の署名と互換性を確認しています…'
  ],
  'BLE OTA 传输中 ({0} / {1} B)': [
    'BLE OTA transfer ({0} / {1} B)',
    'BLE OTA 転送中 ({0} / {1} B)'
  ],
  '设备端校验并切换启动分区…': [
    'Device is verifying and switching boot slots…',
    '機器側で検証し、起動パーティションを切り替えています…'
  ],
  '升级至 v{0} 成功，设备即将重启': [
    'Updated to v{0}. The device will restart.',
    'v{0} への更新に成功しました。機器はまもなく再起動します。'
  ],
  'Images': ['Images', '画像'],
};
