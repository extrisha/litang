# Catppuccin 主题扩展（.ltplug v5+ / Host API v6 图标示例）

纯声明式主题皮肤扩展包（无需 `workerHtml` 或 `uiHtml`），为理堂提供 **Catppuccin Latte（浅色）** 与 **Catppuccin Mocha（深色）** 多强调色视觉体系，并演示 Host API v6 的插件自定义图标字段（`manifest.json` 中 `"icon": { "emoji": "🐱", "role": "grades" }`）。

## 打包命令

```bash
node tools/plugin/pack.mjs \
  --manifest tools/plugin/examples/catppuccin-theme/manifest.json \
  --out scratch/catppuccin_theme/litang-theme-catppuccin.ltplug
```

> 也可通过 `--icon <icon.png|icon.webp>` 将本地 PNG/WebP（≤ 64 KB）自动内联为插件图标。

打包后可在「设置 → 扩展 → 扩展管理」导入 `.ltplug`，随后在「设置 → 外观 → 界面风格」或扩展列表一键切换。
