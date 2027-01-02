# Google 日历同步（`.ltplug` 示例扩展）

基于 **Host API v10** 的 `data.schedule` 与 `schedule.updated` 事件，将当前学期课程表、教务考试安排与未完成作业 DDL 幂等静默同步至 Google Calendar。

## 打包

```bash
node tools/plugin/pack.mjs \
  --manifest tools/plugin/examples/calendar-sync/manifest.json \
  --out dist/calendar-sync.ltplug
```

## 使用前配置

1. 在 [Google Cloud Console](https://console.cloud.google.com/) 启用 **Google Calendar API**。
2. 创建 OAuth 2.0 客户端 ID，并将重定向 URI 添加为：
   `https://www.googleapis.com/litang-oauth-callback`
3. 在理堂「我的 → 扩展中心」安装 `dist/calendar-sync.ltplug`，开启高敏权限 `web:auth` 与 `net:fetch`。
4. 打开扩展主界面，填入 Client ID（若为 Web 类型客户端同时填入 Client Secret），点击「登录授权 Google」。
5. 授权后可在扩展页手动同步或开启「静默自动同步」，同时「今日」页右上角导出日程弹窗也会自动展示直达该扩展的入口。

## 幂等与安全说明

- 支持将 **课表与考试**（`academic`）和 **作业 DDL**（`deadline`）分别绑定不同或相同的目标 Google 日历，并独立控制静默自动同步。
- 所有写入的 Google 日历事件均带 `extendedProperties.private.litangSource = "litang"`、`litangGroup` 与稳定 `litangUid`；重复同步或作业提交归零后会自动按分组增/改/删对应事件，不会影响另一分类或用户的其它日历事件。
- 仅在新建事件时写入提醒（支持跟随日历默认提醒）；增量 `PATCH` 更新绝不覆盖你在 Google 日历或 Gemini 中修改过的提醒，且静默同步尊重你在外部手动删除的事件。
- 扩展中保存的 `gcal_oauth_token` 与 `gcal_client_secret` 键名命中宿主敏感键规则，强制走系统加密存储。
