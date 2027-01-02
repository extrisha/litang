# 参与理堂开发

欢迎提交问题复现、功能建议、扩展提案、文档改进和代码修复。普通问题请使用 [Issue 表单](https://github.com/extrisha/litang/issues/new/choose)。安全漏洞、版权异议与下架请求请按[安全报告指南](SECURITY.md)私下联系。

## 准备开发环境

- 使用 Flutter stable，确认内置 Dart SDK 满足 `^3.13.5`。
- Android 开发需要 Android SDK 与 JDK 17。Windows 开发需要 Visual Studio 的「使用 C++ 的桌面开发」工作负载。
- 修改 `native/pdf_trim` 时需安装 Rust 工具链。

在项目根目录检查环境并安装依赖，连接设备或启动模拟器后运行应用。

```bash
flutter doctor
flutter pub get
flutter run
```

## 从哪里开始

| 目录 | 职责 |
| --- | --- |
| `lib/data/` | 认证会话、HTTP、解析、模型与缓存。教务、学习通、一网畅学分别位于 `jwc/`、`chaoxing/`、`lms/`。 |
| `lib/pages/`、`lib/widgets/` | 业务页面与跨页面复用组件。 |
| `lib/services/` | 提醒、更新、小组件同步及扩展宿主等跨页面服务。 |
| `lib/data/ext/`、`lib/services/ext/` | 扩展模型、声明式 UI 协议与宿主能力，参见[扩展文档](https://litang.sawayaka516.top/docs/)。 |
| `lib/data/geo/`、`tools/map/` | 地图坐标与几何处理、底图配准。 |
| `native/pdf_trim/` | Dart 通过 FFI 调用的 Rust PDF 裁剪模块。 |
| `test/` | 单元测试与 Widget 测试。 |

## 提交改动

每个 PR 尽量解决一个问题。修复缺陷时，先用虚构数据编写能复现问题的回归测试。涉及界面改动时，请附上脱敏后的前后对比图，并注明验证过的平台。

提交标题遵循 [Conventional Commits](https://www.conventionalcommits.org/zh-hans/v1.0.0/)，格式为 `类型(可选范围): 简短描述`。常用类型包括 `feat`、`fix`、`docs`、`refactor`、`test` 和 `chore`。不兼容变更在冒号前加 `!`，并在正文说明迁移方式。

```text
fix(map): 修正跨瓦片步行路线的显示偏移
test(jwc): 补充空课表的解析用例
docs: 补充 Windows 便携包使用说明
```

## PR 前必须通过的检查

在项目根目录依次执行以下命令。

```bash
dart format lib test
dart analyze lib test
flutter test
```

- [ ] 格式化结果已纳入提交，再次运行格式化不会产生变化。
- [ ] 静态分析输出 `No issues found!`，单元测试和 Widget 测试全部通过。
- [ ] PR 说明包含改动原因、影响范围、验证步骤及结果。有关联 Issue 时请附链接。
- [ ] 已检查代码、测试样本、截图和日志，确认没有敏感信息。

## 隐私与安全红线

- 禁止提交密钥、签名文件、密码、Cookie、令牌或真实账号数据。测试用例使用虚构样本，避免复制包含个人信息的真实响应。
- 仅访问用户本人有权查看的数据。不得记录或向第三方发送凭据，不提供加密破解、登录协议逆向、绕过认证或权限校验、代刷、代签及批量操作逻辑。
- 扩展沙箱保持最小授权，五项高敏权限默认关闭并按扩展单独授权。不得直接暴露教务密码或原始会话 Cookie。
- 若改动涉及尚未公开的安全漏洞，请先邮件联系 [litang@victoirex.com](mailto:litang@victoirex.com)，避免在公开 PR 中披露细节。
