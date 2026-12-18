# InkFrame
画像編集、マルチカラー変換、BLE 印刷、ESP32 ファームウェア管理に対応したクロスプラットフォームの電子ペーパークリエイティブスタジオ。

[English](README.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md) | **日本語** | [한국어](README.ko.md)

InkFrame Studio はローカルの Flutter デスクトップエディターで、PNG・JPG・WebP のインポート、回転、テキスト追加、色調整、3 種類のフィットモード、400 × 300 PNG エクスポートに対応しています。C3 と C4 は Dart 画像エンジンを共有し、Floyd–Steinberg、Atkinson、Bayer 4×4、およびディザリングなしをサポートします。BLE で機器を検索・接続し、署名付きファームウェアを更新できます。現在のファームウェアは画像受信に未対応です。作品は PNG で保存できます。

![InkFrame Studio](docs/studio.png)

## ドキュメント・リソース

- [ドキュメント一覧](docs/README.md) · [利用・開発ガイド](docs/guide.md)
- [ブランドガイドライン・ロゴ](docs/logo/README.md) · [ブランドアセットパック](docs/InkFrame-Brand.zip)
- [アーキテクチャ](docs/architecture.md) · [コントリビューションガイド](docs/CONTRIBUTING.md) · [変更履歴](docs/CHANGELOG.md)

本プロジェクトは [MIT ライセンス](LICENSE) の下で公開されています。
