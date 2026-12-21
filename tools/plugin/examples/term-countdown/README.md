# 学期进度示例插件（`term-countdown`）

演示如何通过 Host API v8 (`schemaVersion: 2`) 构建一个零联网、纯本地只读的原生声明式扩展：

- 权限：`data:calendar`
- 卡片槽：`life.top`
- 原生积木：`progress_card`、`metric_grid`、`empty_state`

打包命令：

```bash
node tools/plugin/pack.mjs \
  --manifest tools/plugin/examples/term-countdown/manifest.json \
  --out dist/term-countdown.ltplug
```
