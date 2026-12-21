# 校园速查示例插件（`campus-directory`）

演示如何通过 Host API v8 (`schemaVersion: 2`) 使用本地公开只读数据接口与原生详情页：

- 权限：`data:places`、`data:notices`
- 原生积木：`item_card`、`article_card`、`metric_grid`、`empty_state`
- 交互：`segmented`、`searchBar`、`ui.openDetail`

打包命令：

```bash
node tools/plugin/pack.mjs \
  --manifest tools/plugin/examples/campus-directory/manifest.json \
  --out dist/campus-directory.ltplug
```
