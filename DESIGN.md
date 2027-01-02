---
name: LiTang Web & Extension Docs Design System
version: "1.0.0"
site_root: site/
architecture: static-html-css-js
deploy_targets:
  - Cloudflare Pages
  - GitHub Pages
host_api_target: v10
schema_version: 2

tokens:
  color:
    light:
      bg: "#FFFFFF"
      surface: "#F6F7F9"
      surface_elevated: "#FFFFFF"
      surface_code: "#F4F5F7"
      border: "#E5E7EB"
      border_strong: "#D1D5DB"
      ink_primary: "#111418"
      ink_secondary: "#4B5563"
      ink_muted: "#636C7A"
      accent: "#B81D2B"
      accent_hover: "#9B1622"
      accent_text: "#A61826"
      accent_subtle: "#FDF2F3"
      accent_border: "#F2C6CB"
      success_text: "#136B42"
      success_bg: "#ECF9F2"
      success_border: "#B7E4CC"
      warning_text: "#924C00"
      warning_bg: "#FEF6E6"
      warning_border: "#F3D49B"
      danger_text: "#B42318"
      danger_bg: "#FEF0EE"
      danger_border: "#F5C2BC"
    dark:
      bg: "#0E1116"
      surface: "#151A22"
      surface_elevated: "#1B222C"
      surface_code: "#131820"
      border: "#262E3B"
      border_strong: "#364152"
      ink_primary: "#EDF1F7"
      ink_secondary: "#A0AABB"
      ink_muted: "#8591A4"
      accent: "#C92A3A"
      accent_hover: "#DC3848"
      accent_text: "#F57B87"
      accent_subtle: "#2A181E"
      accent_border: "#592A34"
      success_text: "#5CE0A0"
      success_bg: "#132B21"
      success_border: "#245440"
      warning_text: "#F4C16B"
      warning_bg: "#2D2212"
      warning_border: "#543E1D"
      danger_text: "#FF857A"
      danger_bg: "#31191C"
      danger_border: "#5E2C31"

  typography:
    families:
      sans: "'LXGW WenKai', 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', system-ui, -apple-system, sans-serif"
      mono: "'JetBrains Mono', 'Cascadia Mono', 'SFMono-Regular', ui-monospace, Consolas, monospace"
    scale:
      # 正文区严格控制在 3 档字号（heading / body / sm）；
      # 顶栏字标与页面主 H1 不计入 3 档正文约束。
      hero_display: "clamp(2.25rem, 4.6vw, 3.5rem)"
      doc_title: "clamp(1.75rem, 2.8vw, 2.25rem)"
      brand: "1.0625rem"
      heading: "1.375rem"
      body: "1rem"
      sm: "0.875rem"
    line_height:
      display: 1.12
      heading: 1.35
      body_prose: 1.78
      ui: 1.55
      code: 1.65
    tracking:
      display: "-0.03em"
      heading: "-0.02em"
      body: "0em"
    measure:
      prose_max: "64ch"
      home_max: "1040px"
      docs_max: "1320px"

  spacing:
    unit: 4px
    header_height: 56px
    section_gap_desktop: 80px
    section_gap_mobile: 56px
    page_gutter_desktop: 32px
    page_gutter_mobile: 20px

  radii:
    xs: 4px
    sm: 6px
    md: 8px
    lg: 12px

  motion:
    duration_fast: 150ms
    duration_normal: 200ms
    easing_out: "cubic-bezier(0.22, 1, 0.36, 1)"

  breakpoints:
    mobile: 640px
    tablet: 960px
    desktop: 1200px
---

# 理堂（LiTang）官网与扩展文档站设计规范

本文件定义理堂纯静态站点（存放于 `site/`）的视觉语言、信息架构、组件语法与验证标准。站点将**理堂产品官网**与原 `docs.sawayaka516.top` 的**外置扩展开发文档 + 在线 `.ltplug` 校验/打包器**合二为一，并以本地 Host API v10（`schemaVersion: 2`）作为唯一文档口径。

---

## 1. 视觉方向与气质定位

全站采用统一的 **iA Writer 式极简纸面与墨水（Paper & Ink）** 气质，以安静的编辑排版与克制的上理红点缀贯通官网与文档，不再做生硬的半黑半白割裂：

- **产品首页（`/` · 叙事型交互官网）**：
  - 遵循「先体验、后信任、底部自然下载」的从上至下叙事动线：首屏不塞下载表单或校验串，而是以克制的品牌亮相自然引入三个内嵌真实交互小舞台（今日课表联动地图、真实上理手绘地图实时步行寻路、通知即时筛选与声明式主题试色），最后以一段诚恳的零服务器承诺收束到页面最底部的下载区。
- **扩展文档与打包器（`/docs/`、`/packer/` · 三栏技术文档与工具台）**：
  - 延续同一套纸面浅色 `#FFFFFF` 与深石板墨色 `#0E1116` 色板，专注中文长文连续阅读、API 检索与纯本地 `.ltplug` 校验打包。
- **克制的上理红点缀**：源自上理校色的学院红（浅色 `#B81D2B` / 文字 `#A61826`，深色 `#C92A3A` / 文字 `#F57B87`）严格限制在主 CTA、当前导航指示、地图终点锚点与正文链接。

---

## 2. 颜色语义与对比度约束

所有文本与背景组合必须满足 WCAG 2.1 AA（正文 `>= 4.5:1`，大字与非文本边界 `>= 3:1`）：

| 语义角色 | 浅色值 | 深色值 | 使用边界 |
|---|---|---|---|
| 页面画布 (`bg`) | `#FFFFFF` | `#0E1116` | 全站主背景 |
| 次级表面 (`surface`) | `#F6F7F9` | `#151A22` | 侧边栏底、表格表头、提示条底、分段控件轨道 |
| 代码表面 (`surface_code`) | `#F4F5F7` | `#131820` | 代码块、行内代码、SHA-256 校验值 |
| 发丝线 (`border`) | `#E5E7EB` | `#262E3B` | 分区线、顶栏滚动底线、表格行分隔、控件描边 |
| 主文字 (`ink_primary`) | `#111418` | `#EDF1F7` | 标题、正文、按钮主文案 |
| 次文字 (`ink_secondary`) | `#4B5563` | `#A0AABB` | 摘要、表格说明、侧栏未激活项 |
| 弱文字 (`ink_muted`) | `#636C7A` | `#8591A4` | 时间戳、版本号、快捷键提示、页脚版权 |
| 品牌强调 (`accent` / `accent_text`) | `#B81D2B` / `#A61826` | `#C92A3A` / `#F57B87` | 实心按钮托白字用 `accent`；文字与链接用 `accent_text` |
| 状态色 (`success` / `warning` / `danger`) | 见 YAML | 见 YAML | **仅用于**权限风险表、在线校验器通过/警告/报错状态 |

---

## 3. 字体与中文长文阅读规范

- **双字体家族约束**：
  - 正文与界面统一使用 `Inter`（拉丁与数字）搭配 `Noto Sans SC`（简体中文，与客户端开源字体口径一致），系统字体作为无延迟回退。
  - 等宽字体 `JetBrains Mono` 仅用于代码块、JSON Manifest、API 方法名、权限标识与 SHA-256 摘要；常规列表数字、版本号、文件大小使用 `font-variant-numeric: tabular-nums`。
- **正文区严格 3 档字号**：
  - `--text-heading`（`1.375rem` / `22px`，`600`，行高 `1.35`）：所有章节 `<h2>`。
  - `--text-body`（`1rem` / `16px`，`400`，行高 `1.78`）：正文段落、有序/无序列表、表格正文、按钮文案；`<h3>` 保持 `1rem` 但用 `font-weight: 600` + `--ink-primary` 拉开层次，不额外发明 `18px`/`20px` 中间档。
  - `--text-sm`（`0.875rem` / `14px`，行高 `1.55`）：侧栏导航、本页目录 TOC、表格表头、代码内容、元数据与页脚。全站首屏不出现小于 `13px`（`0.8125rem`）的微字。
- **中文长文排版细则**：
  - 文档正文列最大宽度锁定 `64ch`（中文每行约 36–40 字），避免宽屏扫视疲劳。
  - 段落间距 `1.15em`，章节 `<h2>` 上边距 `2.75rem` 并配细分隔线，列表项与正文严格同字号、同行高。
  - 标题与正文全句自然书写，不强行用 `<br><em>` 拆行，正文生成文案不使用长破折号堆砌。

---

## 4. 站点信息架构与文件规划（`site/`）

纯静态零构建设计，可直接将 `site/` 作为 Cloudflare Pages 输出目录或 GitHub Pages 发布目录，无需 Ruby/Node 构建即可本地预览与上线：

```text
site/
├─ index.html              # 产品官网首页（无顶栏、右侧滚动滑条、iA 开场、课表地图、PC 通知与服务、扩展与下载）
├─ llms.txt                # 标准 AI 索引入口
├─ llms-full.txt           # Host API v10 单文件纯文本全量开发规范与可运行示例
├─ docs/
│  ├─ index.html           # 极简 AI 优先扩展开发页（复制全量给 AI / 下载 SKILL.md / pack.mjs / 示例包）
│  ├─ SKILL.md             # 开箱即用的 Agent Skill（Claude Code / Codex / Cursor / Antigravity 本地直出 .ltplug）
│  └─ pack.mjs             # 零依赖 Node.js 本地校验与 JSON / ZIP 打包脚本
└─ assets/
   ├─ img/
   │  ├─ app-icon.png      # 复用理堂应用图标
   │  └─ campus-map.webp   # 30 块手绘瓦片拼接校园底图
   ├─ downloads/
   │  └─ com.litang.theme.catppuccin.ltplug
   ├─ css/
   │  ├─ tokens.css        # 与本 DESIGN.md YAML 一一对应的 CSS 变量与深浅色表
   │  ├─ base.css          # 排版重置、4 档字号体系与公共控件
   │  ├─ home.css          # 官网首页布局与实机窗口样式
   │  └─ docs.css          # 极简 AI 优先扩展开发页样式
   └─ js/
      ├─ phosphor-icons.js # 官方 MIT Phosphor Icons 矢量路径（regular + fill）
      ├─ theme.js          # 无闪烁深浅色初始化与切换
      ├─ release-data.js   # 发布版本与直链数据（对齐根仓库 update.json v1.1.0）
      ├─ campus-map-data.js# 15 个上理地标与真实 walk_graph.json 步行路网投影
      └─ home.js           # 首页滑条、课表联动缩放地图、PC 通知/校园服务与主题试色
```

**兼容路由约定**：
- 访问 `docs/index.html#packer` 时提供平滑跳转或直达 `packer/index.html`，确保原 `docs.sawayaka516.top` 的习惯入口不断链。
- 站点内全部使用相对路径（如 `./docs/`、`../assets/...`），无论是挂在根域名（`sawayaka516.top`）还是子路径（`github.io/litang/`）都能正常工作。

---

## 5. 两类页面的首屏与布局策略

### 5.1 全局单行顶栏（56px）
- 桌面端始终保持单行紧凑布局：
  - 左侧：应用图标（`24×24`）+ 粗体字标 **理堂**（视觉权重明显高于菜单链接）。
  - 中部/右侧：精简 4 个主导航链接（`概览`、`扩展文档`、`打包器`、`GitHub`）+ 1 个深浅色切换按钮（文档页额外保留 `Ctrl K` 触发的紧凑搜索框）。
- 首页顶部无边框，滚动超过 `12px` 后出现 `1px` 底线与半透明纸面底色，保证文字滚动穿过时边界清晰；文档页顶栏常驻 `1px` 底线以锚定三栏工作区。

### 5.2 产品首页（`site/index.html` · 无顶栏 + 右侧滚动滑条 + 霞鹜文楷 + iA 开场）
- **去顶栏与右上角极简工具**：首页不放顶部导航栏与版本号，只在右上角固定「GitHub + 深浅色切换」两枚 Phosphor 图标按钮。
- **隐藏右侧默认滚动条，由右侧自定义纵向滑条接管**：对首页隐藏浏览器原生滚动条（`scrollbar-width: none` / `::-webkit-scrollbar { display: none }`），右侧悬浮细滑轨成为全页唯一滚动控制与章节指示器（`理堂 / 课表与地图 / 校园通知 / 校园服务 / 外置扩展 / 下载`）。
- **六段递进结构**：
  - **开场首屏（`#intro` · `88dvh`）**：iA Writer 式大留白居中开场（图标 + 霞鹜文楷「理堂」+ 两行平衡短句 + 轻提示「往下看看」）。
  - **课表与地图（`#showcase`）**：`420px` 真机样式 13 节手机课表 + 全宽手绘上理地图缩放寻路。
  - **校园通知（`#notices`）**与 **校园服务（`#services`）**：理堂 Windows PC 端原生实机界面。
  - **外置扩展（`#extensions`）**：声明式主题试色 + 直达 `./docs/` 与 `./docs/SKILL.md`。
  - **下载（`#download` · `58dvh` 放大收口）**：居中舒展的 Windows / Android 双栏下载卡片（自动高亮当前平台主按钮，零 SHA-256 哈希干扰），紧接紧凑单行页脚。

### 5.3 扩展开发页（`site/docs/index.html` · AI 原生极简页）
- 彻底摒弃前端 JS 藏内容的多章 SPA 和多余的网页在线打包器。
- 页面仅保留「一键复制全量规范给 AI」「下载 `SKILL.md`」「查看 `llms-full.txt`」「下载 `pack.mjs`」「下载 Catppuccin 主题包」与一行本地打包命令；全部协议与可运行示例沉淀在纯文本 `/llms-full.txt`，供 AI Agent 直接抓取与本地打包。

---

## 6. 组件语法与反 AI 味硬约束（De-Slop Rules）

以下条目整合了历次迭代的用户审美纠正与 `de-slop` 审校结论，后续改版必须遵守：

1. **直接亮界面，拒绝说明书式废话**：首页不写营销副标题、说明段落和独立隐私声明板块（原因：工具类开源项目直接展示真实可交互界面最有说服力，多余文字会把官网拖成说明书；隐私与邮箱收进单行页脚即可）。
2. **下载放最底部且零哈希校验噪音**：首页下载区放在页面末尾，只给 Android / Windows 直链与 GitHub Releases，不展示 SHA-256 哈希框（原因：访客先体验后下载更自然，普通用户不会核对 64 位哈希串）。
3. **严格 4 档字号，最小 `12px`**：全页仅允许 `12px` / `14px` / `16px` / `22px` 四档字号（原因：消除碎片半像素字号和 `< 12px` 难读微字，层级靠字重、颜色与间距拉开）。
4. **零渐变、零毛玻璃、零彩色发光**：顶栏、地图浮层与课块一律实色底配 `1px` 细描边，不做 `backdrop-filter`、`linear-gradient` 或彩色 `box-shadow` 光晕（原因：毛玻璃与发光装饰会制造廉价 AI 模板感）。
5. **卡片放平一层，无状态不加左彩条**：PC 校园服务窗口内的列表项用发丝线分隔，不做「白卡套灰卡」三层嵌套；课程列表左侧不加无状态语义的竖条（原因：左竖条只用于表达明确分类/状态，如通知类别条）。
6. **嵌套圆角公式**：`内圆角 = 外圆角 − 内边距`（例如外框 `16px` + 内边距 `10px` → 内卡 `6px`；分段外轨 `8px` + `3px` → 内键 `5px`），避免内外圆角曲率打架。
7. **单一指示器与干脆反馈**：左侧纵向滑条仅保留细轨道 + 移动红滑条 + 纯文字高亮（不叠圆点与边框胶囊）；日常高频点击的卡片和按钮不做悬停上跳或缩放动画，点击即时响应。
8. **同一件事只说一遍，按钮写动作**：删掉顶栏重复版本号、PC 窗口内重复的「校园服务」标题及不可点的假窗口三键；按钮使用动作文案（如 `看全景`、`去签到`、`阅读扩展文档`、`打开打包器`）。
9. **全站与客户端统一采用 Phosphor Icons**：Web 端通过 `site/assets/js/phosphor-icons.js` 内联 `@phosphor-icons/core` 官方 MIT 矢量路径，Flutter 端统一采用同源 `phosphor_icons`（`PhosphorIconsRegular` + `PhosphorIconsFill` 双态，原因：Phosphor 全量图标 100% 一一对应线框与实心双态，完美适配 `kExtIconRegistry` 与导航栏未选中/选中双态切换，且避免手写零散 SVG）。
10. **脚本绘制文字必须跑几何测量**：每次修改地图或图表后执行 `node tools/site/measure_text.mjs --url http://127.0.0.1:4173/ --self-test`，确认 SVG 标签 0 越界、0 重叠、全页字号 `<= 4` 档且无 `< 12px`。

---

## 7. 第 2 步实施后的验证标准

完成 `site/` 编写后，通过本地静态 HTTP 服务启动预览，并逐项实测：
1. **桌面端（`1440×900`）**：首页首屏与滚屏各段、文档页三栏联动与 `Ctrl+K` 搜索、打包器校验/模板加载/导出全流程，浅色与暗色各核验一次。
2. **移动端（`390×844`）**：单行顶栏不换行不溢出、文档侧栏抽屉开关正常、代码块与宽表格横向滚动不撑破页面、零水平溢出（`scrollWidth <= clientWidth`）。
3. **校验器一致性测试**：将仓库内 `tools/plugin/examples/` 下的示例清单及内置 `.ltplug` 拖入打包器验证，确认校验结果与 `tools/plugin/pack.mjs` 一致。

---

## 8. Flutter 客户端设计规范与 De-Slop 铁律（`lib/`）

本节定义理堂 Flutter 客户端（Android / Windows 等）的顶层视觉真值，配合 `test/style_guard_test.dart`、`test/spacing_token_guard_test.dart` 与图标守门测试落地，防止后续迭代视觉漂移。

### 8.1 图标体系（全端统一 Phosphor Icons）
- **唯一图标库**：客户端与官网同源，统一使用 `phosphor_icons`（官方 Phosphor Icons，兼容 Flutter 3.43+ `final class IconData`），通过 `lib/app_icons.dart` 与 `lib/pages/ext/ext_icon_registry.dart` 收口，禁止在 `lib/` 业务代码中新增裸 Material `Icons.*`（原因：此前 Material `_outlined` / `_rounded` / 默认实心三派 1:1:1 混用，且缺失完整线框/实心双态）。
- **双态规范**：常规控件、列表行、卡片标题、未选中导航统一用 `PhosphorIconsRegular.*`；导航选中态、收藏/高亮/实心状态标记统一用对应的 `PhosphorIconsFill.*`。
- **标准尺寸阶梯**：行内微标 `14`、辅助/按钮图标 `16`、行尾箭头与控件图标 `18`、列表行前图标 `20`、导航栏图标 `24`；方形底块统一走 `AppIconBadge`（默认 `36`，内图标 `18`），不再各页面手写图标容器。
- **自绘例外**：仅保留底部导航「今日」动态日期图标 `UsstTodayNavIcon`（因需动态显示当日公历数字），描边粗细与圆角对齐 Phosphor Regular 视觉重量。

### 8.2 卡片与层级（一层放平、禁止卡套卡）
- **单层卡片原则**：页面级内容分组只用一层 `AppCard` 或 `AppListGroup`（`AppRadius.card` = `14`），严禁在白卡内再给子行或子面板套圆角灰底小卡（`surfaceSubtle` / `surfaceFaint` + `borderRadius`）。卡片内部多条记录统一用扁平行 + 留白或 `AppInsetDivider` 细线分隔（以 `academic_page.dart` 的一级卡片 + 内缩细线为标杆）。
- **白底弹层去套框**：`showAppSheet` 自身已是 `p.card` 白底表面，内部列表组与开关行直接扁平排布并用 `AppInsetDivider` 分隔，不再嵌套带边框的 `AppListGroup(bordered: true)` / `AppCard(bordered: true)`。
- **无状态不加左彩条**：卡片或列表行左侧竖向彩条仅允许用于表达逐行分类/状态差异（如首页 `NoticeRow` 的通知分类色条）；整卡已由顶栏切换来源的场景（如 `LifeCourseCard` 课程行）禁止再给每行加左侧装饰竖条。
- **嵌套圆角公式**：确需嵌套的控件（如 `AppSegmentedControl` 外轨与内滑块）严格遵守 `内圆角 = 外圆角 − 内边距`（`10 - 2 = 8`）。

### 8.3 色彩、边框与字号边界
- **保留方案 A 多色域**：客户端维持冷灰纸底（`AppColors.bg`）+ 冰瓷卡片（`AppColors.card`）+ 功能域强调色（`AppSkin.standardLight/Dark`），并支持 `.ltplug` 主题皮肤扩展。
- **入口卡去彩色边框**：快捷工具与功能入口卡片（`QuickToolsRow`、`ProfileEntryCard` 等）统一使用中性细描边 `p.border`，不再给整张卡套彩色 `borderColor`（原因：彩色图标块配彩色外框视觉过重，颜色收敛在图标块、主按钮与状态标签内即可）。
- **分组图标同色统一**：设置页与关于页同一分组内的行前图标统一使用同一功能域角色色（如外观组统一紫系、小组件组统一青蓝系、存储组统一暖橙系、声明与协议组统一青绿系），不逐行跳色。
- **去重复功能入口**：工具栏已有明确入口的功能（如扩展页右上角 `?` 说明按钮）不在页面底部或空态重复摆放同类按钮。
- **字号保持中文密度阶梯**：客户端沿用 `AppType` 既有中文阶梯，不做激进砍档。

### 8.4 文案与删除测试
- 同一信息只表达一次：去掉状态正文与右侧状态标签的重复措辞（如教室卡「可自习」不重复说两遍），删除卡片底部的说明性废话（如「点开查看凭证与操作」）。
- 按钮写动作：操作按钮优先动词短语（如「出示凭证」「立即签退」「去签到」）。

### 8.5 跨端一致的按压反馈
- **移动端与桌面端统一手感**：`AppPressable` 与 `PressScaleContent` 在桌面端同样保留跟手径向柔光与 `0.97` 内容内收按压反馈（桌面端额外保留悬停高亮与键盘焦点框，原因：用户明确偏好这套统一按压触感，桌面鼠标点击同样需要清晰灵动的响应；系统开启「移除动画」`AppMotion.reduce` 时仍自动归零）。

