# Catppuccin 主题扩展（.ltplug v5 示例）

纯声明式主题皮肤扩展包（无需 `workerHtml` 或 `uiHtml`），为理堂提供 **Catppuccin Latte（浅色）** 与 **Catppuccin Mocha（深色）** 多强调色视觉体系。

## 打包命令

```bash
node tools/plugin/pack.mjs \
  --manifest tools/plugin/examples/catppuccin-theme/manifest.json \
  --key <path/to/private.pem> \
  --pq-key <path/to/pq-private.pem> \
  --out dist/catppuccin-theme.ltplug
```

打包后可在「设置 → 扩展 → 扩展管理」导入 `.ltplug`，随后在「设置 → 外观 → 界面风格」或扩展列表一键切换。
