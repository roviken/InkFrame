# InkFrame · Spectrum Frame

**Create. Preview. Print.**

扇形叠开的彩色画框代表多种电子纸技术，前景的墨黑画框、山峰与太阳标识图像创作。叠层数与面板支持的颜色数量无关。

![浅色、深色和单色图标](preview.png)

- `inkframe.svg` 为透明底主标志。保持原比例，在四周留出至少一个太阳直径的空白。
- `light`、`dark` 和 `mono` 提供 SVG 与 1024 × 1024 PNG。当前客户端使用浅色版应用图标，顶栏使用透明底标志。
- `InkFrame.ico` 包含 16、20、24、32、40、48、64、128、256 px。macOS 项目使用 AppIcon 资源目录，另提供 `InkFrame.icns`。
- 品牌色为墨黑 #20242A、纸白 #FFFFFF、朱红 #FB151E、金黄 #FFB000、青绿 #009994、蓝 #1054FD、紫 #AE14E7。品牌色与实际面板编码独立。

产品系列按 InkFrame B/W、InkFrame C3、InkFrame C4、InkFrame C6、InkFrame C7 和 InkFrame Color 命名。当前软件提供 C3 和 C4 预览，其余名称预留。

## 重新生成

在仓库根目录执行以下命令。矢量路径与配色维护在 build.cjs，生成过程会同步 Flutter、Windows 和 macOS 资源。

```sh
npm ci --prefix tools/brand --ignore-scripts
node tools/brand/build.cjs
```
