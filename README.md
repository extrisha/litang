看到最近很火的小猫鼠标光标，发出来马上就被复刻开源了。有的说明了创意来自原作者，有的甚至没有任何说明。
在 AI 的时代，复刻一个软件成本是很低的，但是我完全不理解这样做的心理。复制一个一模一样的软件，就变成了自己拥有的产物了吗？还是复制一个假装是自己的创意一样？获得名和利让别人高看？但不管怎么说，我认为这只是 AI 时代下另一种剽窃的方式罢了。
我并不觉得抄袭会导致利弊驱逐良币，因为我发现很多抄袭复刻的软件，都有一个通病，可以说几乎是100%都有，就是在细节上要和原作差很多。
因为抄袭的产品一般都不会活太久，只是昙花一现罢了，享受一下当下把别人的创意变成了自己的产品的这种快感，然后就弃坑不再维护了。反而原作会把自己的产品当作是自己的孩子一样，精心打磨每个细节，琢磨给用户更好的体验，让人家花钱购买觉得值，并且会持续维护下去。


转自https://x.com/liujiayi1111/status/2136689178951680180


从 2026/10 起算，理堂还会维护至少六年，这是我个人的承诺。

<div align="center">
  <img src="assets/icon/app_icon.png" width="96" alt="理堂应用图标">
  <h1>理堂 · LiTang</h1>
  <p>面向上海理工大学师生的一站式跨平台校园助手 · Flutter &amp; Rust</p>
  <p>
    <a href="https://github.com/extrisha/litang/releases/latest"><img src="https://img.shields.io/github/v/release/extrisha/litang?label=Release&amp;color=246B55" alt="Release 最新版本"></a>
    <img src="https://img.shields.io/badge/Platform-Android%20%7C%20Windows-246B55" alt="Platform Android | Windows">
    <img src="https://img.shields.io/badge/Flutter-Dart%20%5E3.13.5-1668A5" alt="Flutter / Dart ^3.13.5">
    <img src="https://img.shields.io/badge/Rust-FFI-A34C2C" alt="Rust FFI">
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0-525866" alt="License GPL-3.0"></a>
    <a href="https://litang.sawayaka516.top/docs/"><img src="https://img.shields.io/badge/扩展文档-阅读-1668A5" alt="扩展文档"></a>
  </p>
  <p>
    <a href="#下载安装">下载安装</a> ·
    <a href="#核心特性">核心特性</a> ·
    <a href="#架构与技术亮点">技术亮点</a> ·
    <a href="#隐私与安全">隐私与安全</a> ·
    <a href="#本地开发">本地开发</a> ·
    <a href="#开源协议与免责声明">开源协议与免责声明</a>
  </p>
</div>

<!-- 将四张脱敏截图按以下文件名放入 assets/screenshots/，取消下方整段注释即可启用四列画廊。 -->
<!--
## 界面预览

<table>
  <tr>
    <th width="25%">校园通知</th>
    <th width="25%">今日课表</th>
    <th width="25%">学习待办</th>
    <th width="25%">校园地图</th>
  </tr>
  <tr>
    <td><img src="assets/screenshots/notices.png" width="100%" alt="按院系和类别筛选通知"></td>
    <td><img src="assets/screenshots/timetable.png" width="100%" alt="按周查看课程安排"></td>
    <td><img src="assets/screenshots/tasks.png" width="100%" alt="查看作业与考试截止时间"></td>
    <td><img src="assets/screenshots/map.png" width="100%" alt="从课表定位教室并规划步行路线"></td>
  </tr>
</table>
-->

## 下载安装

前往 [GitHub Releases 最新版](https://github.com/extrisha/litang/releases/latest)，在 **Assets** 中选择适合设备的安装包。每个安装包均提供 SHA-256 校验值，安装前可与下载文件的摘要比对。

| 平台 | 安装方式 |
| --- | --- |
| [Android](https://github.com/extrisha/litang/releases/latest) | 下载 APK，在设备上打开并按系统提示安装。 |
| [Windows](https://github.com/extrisha/litang/releases/latest) | 选择安装器完成安装，或将便携包完整解压后直接运行。 |

[extrisha/litang](https://github.com/extrisha/litang) 托管开源代码和 Release 安装包。[extrisha/Sawayaka516](https://github.com/extrisha/Sawayaka516) 仅托管通知索引 `notices.json`、更新清单 `update.json` 和校历配置等静态数据，通过 CDN 加速分发。

## 核心特性

| 场景 | 可以做什么 |
| --- | --- |
| **校园通知** | 聚合全校 63 个二级单位的 7000+ 条通知，本院优先展示。同步后可离线检索标题、发布部门和分类，快速筛选竞赛、教学或讲座信息。 |
| **课表与教务** | 在 Canvas 绘制的课表上切换周次，查看成绩、绩点、专业排名和培养方案进度，查询空教室与全校课程。 |
| **学习通** | 查看课程、作业、考试与讨论，按课堂要求使用数字口令、扫码、雷达或拍照签到。 |
| **一网畅学** | 在 TronClass 查看课程、待办和考试，阅读课件，参与课堂签到。 |
| **日程提醒** | 联动校历设置作业截止时间（DDL）与考试提醒，通过桌面小组件查看日程。 |
| **校园生活** | 预约研讨空间、查询宿舍电费，在内嵌的上理体育网页查看体测成绩或预订场馆。 |
| **校园导航** | 在学校官方手绘地图上搜索地点，从课表一键定位教室，查看步行路线。 |

## 架构与技术亮点

- **零业务服务器** · 客户端直连学校和相关平台，使用系统密钥库在本机加密保存登录凭据。公开静态数据与个人教务数据分开处理。
- **手绘地图与步行寻路** · 以 OpenStreetMap 建筑轮廓为控制点，将手绘底图配准到真实经纬度。30 块瓦片共边拼接，平均配准误差约 17 m。选定教室后，客户端沿校园步行路网规划路线。
- **沙箱化扩展** · 自研扩展系统由宿主将 `.ltplug` 中的声明式界面渲染为原生 UI。`auth:sso`、`web:auth`、`net:fetch`、`location`、`data:courseHistory` 五项高敏权限默认关闭，用户可为每个扩展单独授权。详见[扩展文档](https://litang.sawayaka516.top/docs/)。
- **端侧 PDF 裁剪** · Dart 通过 FFI 调用 `native/pdf_trim` 中的 Rust 模块，在设备上完成计算密集的 PDF 裁剪，无需上传文档。

## 隐私与安全

理堂不运营收集或存储个人凭据、课表、成绩或定位轨迹的业务服务器。统一身份认证（CAS）账号和密码仅由本机直连学校官方认证系统校验，不发送给开发者或第三方，也不写入日志。

- **记住登录默认开启**。凭据在本机加密保存，Android 使用 Keystore 与 EncryptedSharedPreferences，Windows 使用系统凭据存储，在设备支持时由硬件密钥库保护。关闭后仅保存会话 Cookie。点击「退出登录」会清除凭据、会话和个人缓存。上理体育使用手机号登录，会话留在内嵌 WebView 中。
- **系统权限按需申请**。相机用于扫码或拍照签到，位置用于地图定位或位置签到，不上传定位轨迹。通知与闹钟用于本地提醒，仅在用户确认应用内更新时请求安装权限。
- **扩展权限独立管理**。可自行导入未签名的 `.ltplug` 包或纯 JSON。沙箱不向扩展提供教务密码或原始会话 Cookie。请仅导入可信来源的扩展，并按实际需要授权。

发现安全问题请按[安全报告指南](SECURITY.md)私下联系，切勿在公开 Issue 中披露漏洞或个人信息。

## 本地开发

使用 **Flutter stable**，确保其内置 Dart SDK 满足 `^3.13.5`。Android 构建需要 Android SDK 和 JDK 17，Windows 构建需要 Visual Studio 的「使用 C++ 的桌面开发」工作负载。修改原生 PDF 模块时还需 Rust 工具链。

```bash
flutter pub get
dart analyze lib test
flutter test
dart format lib test
```

连接设备后运行 `flutter run`。构建调试版可使用 `flutter build apk --debug` 或在 Windows 上运行 `flutter build windows --debug`。提交改动前请阅读[贡献指南](CONTRIBUTING.md)。

<details>
<summary>工程目录</summary>

```text
lib/
├── data/       认证、平台接口、解析、模型与缓存
├── pages/      课表、教务、生活与地图等页面
├── services/   提醒、更新、小组件同步与扩展宿主
└── widgets/    跨页面复用的界面组件
native/pdf_trim/  Rust PDF 裁剪模块
test/             单元测试与 Widget 测试
tools/            地图配准与发版脚本
```

</details>

<details>
<summary>Android 本地签名与发版</summary>

正式 APK 由维护者使用本地签名密钥构建。准备好 Node.js 和签名配置，更新 `pubspec.yaml` 的 `version`，确保构建号递增。将下方占位符替换为对应的版本号、构建号和更新说明。

```bash
node tools/release/build_apk.mjs
node tools/release/set-update.mjs --apk dist/app-release.apk --version "<版本号>" --code "<构建号>" --notes "<更新说明>"
node tools/release/check-update.mjs
```

核对 `dist/app-release.apk` 的签名，确认 `dist/app-release.apk.sha256` 与 `update.json` 中的摘要一致，且清单的 `version` 和 `versionCode` 与构建版本匹配。先发布安装包及校验值，再同步静态更新清单。签名密钥与密码始终留在本机。

</details>

## 开源协议与免责声明

理堂是个人独立开发的非官方项目，与上海理工大学、超星学习通、TronClass、智慧体育等机构或平台无隶属、授权或合作关系。项目代码按 [GNU GPL-3.0](LICENSE) 授权，按现状提供，不附带任何明示或默示担保。

通知、校历、课表及成绩等信息来自学校及关联平台的公开网页，或本人合法认证后可访问的既有接口。理堂仅整理展示当前用户有权查看的信息，不做加密破解或登录协议逆向，不提供代刷、代签或批量操作。页面或接口变化可能影响功能，**重要安排请以学校官方渠道为准**。

- 手绘地图底图来自上海理工大学官方公开资料，仅用于校内信息展示与个人学习参考。地图数据 © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright)（[ODbL](https://opendatacommons.org/licenses/odbl/1-0/)）。
- Noto Sans SC 字体遵循 [SIL OFL-1.1](https://openfontlicense.org/open-font-license-official-text/)。所涉第三方平台名称、图标及商标权归原权利人所有。
- 本项目展示的校方及第三方资料仅供个人学习、交流与技术研究，未经相应授权不得商用。请遵守法律法规及各平台用户协议。

最初的灵感 [DanXi](https://github.com/DanXi-Dev/DanXi) 与 [usst-jwgl-client](https://github.com/BigSilverFish/usst-jwgl-client)。

如有侵权、下架请求或其他异议，请联系 [litang@victoirex.com](mailto:litang@victoirex.com)，核实后将尽快配合处理或删除。
