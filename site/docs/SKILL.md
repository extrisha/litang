---
name: litang-extension
description: 为「理堂（LiTang）」上海理工大学校园助手编写、校验并在本地打包 Host API v10（schemaVersion 2）外置扩展（.ltplug）。当用户要求开发理堂插件、主题皮肤、原生卡片或日程同步扩展时使用。
---

# 理堂（LiTang）外置扩展开发与本地打包技能（Host API v10）

## 执行流程

1. **先确定扩展模式（`uiMode`）**：
   - `native`：原生页面或嵌入式卡片（`home.top` / `life.top` / `life.bottom` / `profile.cards`），必填 `worker.html`，通过 `LitangBridge.call('ui.render', ...)` 输出标准积木。
   - `theme`：纯声明式主题皮肤，必填 `theme.json`，禁止任何脚本、权限、`allowedHosts`、`navSlot` 或 `cardSlots`。
   - `webview`：复杂画布或自定义网页，必填 `ui.html`（可选 `worker.html`），联网仅走 `net.publicGet` / `net.fetch`。

2. **创建扩展目录并编写源码**：
   - 目录内放置 `manifest.json` 与对应入口文件（`worker.html` / `ui.html` / `theme.json` 及可选静态资源）。
   - 严格遵守下方硬约束，不要臆造未列出的权限名、槽位名、图标名或积木类型。

3. **直接在本地打包为 `.ltplug`（不要让用户去网页手工粘贴）**：
   - **优先使用 `pack.mjs`**（若仓库或目录中存在 `pack.mjs`，支持完整校验与自动 JSON/ZIP 切换）：
     ```bash
     node pack.mjs --manifest manifest.json --out dist/<id>.ltplug
     ```
   - **若本地无 `pack.mjs`，单文件 JSON 扩展直接用 Node.js 打包**：
     ```bash
     node -e "
     const fs = require('fs');
     const m = JSON.parse(fs.readFileSync('manifest.json', 'utf8'));
     const payload = {
       schemaVersion: 2,
       minHostApi: m.minHostApi ?? 8,
       ...m,
       ...(m.worker ? { workerHtml: fs.readFileSync(m.worker, 'utf8') } : {}),
       ...(m.ui ? { uiHtml: fs.readFileSync(m.ui, 'utf8') } : {}),
       ...(typeof m.theme === 'string' ? { theme: JSON.parse(fs.readFileSync(m.theme, 'utf8')) } : {}),
     };
     delete payload.worker; delete payload.ui;
     const out = JSON.stringify({ format: 'ltplug', payload: JSON.stringify(payload) });
     if (Buffer.byteLength(out, 'utf8') > 2 * 1024 * 1024) throw new Error('JSON 包超出 2 MB，请改打 ZIP 归档并设 minHostApi >= 9');
     fs.writeFileSync(m.id + '.ltplug', out, 'utf8');
     console.log('Generated:', m.id + '.ltplug');
     "
     ```
   - **多文件静态资源扩展（Host API v9+）**：将 `manifest.json`（显式写入 `"schemaVersion": 2` 且 `"minHostApi": 9` 或 `10`，保留 `"worker"` / `"ui"` 相对路径）及全部资源打成标准 ZIP 并重命名为 `.ltplug`（压缩包 ≤ 64 MB，解压 ≤ 128 MB）。

4. **交付前自检清单**：
   - `id` 匹配 `^[a-z0-9][a-z0-9._-]{2,63}$`；`schemaVersion` 为 `2`；`minHostApi` 在 `8..10`。
   - `worker.html` / `ui.html` 内无 `fetch()`、`XMLHttpRequest`、`WebSocket` 或外链 `<script>`/`<img>`（CSP 为 `connect-src 'none'`）。
   - `allowedHosts` 仅含公网 HTTPS 域名（或三段以上泛域名 `*.a.b.com`），无 `localhost` / IP。
   - 若声明了高敏权限（`auth:sso`、`web:auth`、`net:fetch`、`location`、`data:courseHistory`），在交付说明中明确提醒用户在客户端「扩展中心」手动开启。

---

## 协议速查（Host API v10 / schemaVersion: 2）

- **11 项普通权限**：`net:public`, `storage`, `notify`, `scanner`, `browser:open`, `data:profile`, `data:calendar`, `data:places`, `data:notices`, `data:courses`, `data:schedule`
- **5 项高敏权限（默认关闭）**：`net:fetch`, `auth:sso`, `web:auth`, `location`, `data:courseHistory`
- **卡片槽位（仅 `native`）**：`home.top`, `life.top`, `life.bottom`, `profile.cards`
- **导航槽位**：`nav.slot3`, `nav.reselect.home`, `nav.reselect.life`, `nav.reselect.today`, `nav.reselect.profile`
- **15 种原生积木**：`status_card`, `panel`, `section_header`, `section_group`, `chips_card`, `item_card`, `article_card`, `banner`, `mono_box`, `metric_grid`, `progress_card`, `button_row`, `empty_state`, `text_field`, `image`
- **语义 `tone`**：`neutral`, `accent`, `success`, `warning`, `danger`, `info`
- **常用 `LitangBridge.call` 方法**：`host.info`, `assets.list` (v9+), `data.profile`, `data.calendar` (含 13 节 `periods` v10+), `data.places`, `data.notices`, `data.courses`, `data.schedule` (v10+), `net.publicGet`, `net.fetch`, `auth.exchangeSso`, `web.openAuthFlow`, `storage.get/set/remove/keys`, `notify.show/cancel`, `location.getCurrent`, `scanner.scanQr`, `browser.open`, `bus.post`, `timer.set/clear`, `clipboard.copy`, `toast.show`, `ui.render/openDetail/openSheet/openWebPage`
- **常用事件（`LitangBridge.on`）**：`ui.mount`, `ui.refresh`, `ui.action`, `ui.queryChanged`, `schedule.updated` (v10+), `account`
- **敏感 KV 键自动加密**：键名匹配 `cookie|session|token|auth|secret|credential|jwt|password|ticket` 强制走系统加密存储。
- **完整规范与全部 100+ 图标白名单**：见同站点 `llms-full.txt`。
