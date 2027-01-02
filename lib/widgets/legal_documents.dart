import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/legal_consent.dart';
import 'app_alert.dart';
import 'app_overlays.dart';
import 'app_pressable.dart';
import 'app_scroll_list.dart';

/// 开发者公开联系邮箱（意见反馈与版权/侵权删除联系）。
const String kLegalContactEmail = 'litang@victoirex.com';

/// 法律声明文档的一个章节。
class LegalSection {
  const LegalSection({required this.title, required this.paragraphs});

  final String title;
  final List<String> paragraphs;
}

/// 法律声明文档模型。
class LegalDocument {
  const LegalDocument({
    required this.title,
    required this.subtitle,
    required this.sections,
  });

  final String title;
  final String subtitle;
  final List<LegalSection> sections;
}

/// 正式隐私声明。
const LegalDocument kPrivacyPolicyDoc = LegalDocument(
  title: '隐私声明',
  subtitle: '更新日期：2026 年 12 月 · 适用范围：理堂客户端',
  sections: <LegalSection>[
    LegalSection(
      title: '一、项目定位与无业务服务器原则',
      paragraphs: <String>[
        '「理堂」是由个人独立开发与维护的非官方开源校园辅助项目，仅供个人学习、交流与技术研究使用。',
        '本应用不设立、亦不运营任何用于收集、中转、分析或存储用户个人账号凭据、课表、成绩或行为轨迹的开发者业务服务器。',
      ],
    ),
    LegalSection(
      title: '二、账号凭据与会话安全',
      paragraphs: <String>[
        '您输入的统一身份认证（CAS）学号与密码，以及关联教学平台登录状态，仅用于由本机客户端直接向学校官方认证系统及对应平台发起身份校验与数据读取，绝不上传至开发者或任何第三方服务器，亦不写入调试日志。',
        '在登录页关闭「记住登录」时，客户端仅在本地保留当前会话 Cookie，不保存密码；开启「记住登录」后，凭据将通过系统密钥库（Android Keystore + EncryptedSharedPreferences、iOS Keychain 或 Windows 系统凭据存储）加密保存于本机，仅用于会话过期后的自动登录。',
        '当您在「我的」页面点击「退出登录」时，应用将同步清除本机保存的账号凭据、会话 Cookie 以及对应的个人学业缓存数据。',
      ],
    ),
    LegalSection(
      title: '三、本地缓存与网络通信范围',
      paragraphs: <String>[
        '为提升离线可用性与加载速度，应用会在本机存储校历、公开通知索引、课表、成绩及用户主动下载的课程附件等缓存数据；您可随时在「设置 → 存储」中查看并清理临时缓存或已下载文件。',
        '本应用的网络请求仅限于：1）直连学校官方教务、学工、统一身份认证及关联学习/体育平台接口；2）拉取公开的校园通知聚合、校历配置、客户端版本更新清单及校园天气概况。',
      ],
    ),
    LegalSection(
      title: '四、系统权限按需申请说明',
      paragraphs: <String>[
        '本应用遵循最小必要原则按需向系统申请权限：',
        '• 网络权限：用于访问校园及关联平台数据、公开通知与版本更新检查；\n'
            '• 相机权限：仅在您主动使用扫码签到、拍照签到或扫描二维码时申请；\n'
            '• 位置权限：仅在您主动使用校园地图定位或课程位置签到时申请，定位坐标仅在本地完成校准与比对，不向开发者上传；\n'
            '• 通知与精确闹钟权限：仅用于在本机为您发送作业截止与考试日程提醒；\n'
            '• 应用安装权限（Android）：仅在您主动确认应用内版本更新下载后拉起系统安装器。',
      ],
    ),
    LegalSection(
      title: '五、本地扩展（插件）安全边界',
      paragraphs: <String>[
        '您可自行导入无签名的 .ltplug 扩展包或纯 JSON 本地扩展。所有扩展均运行在受控沙箱内，仅可调用清单中声明的受控能力，无法访问您的教务密码或原始会话 Cookie。',
        '五项高敏权限（auth:sso、web:auth、net:fetch、location、data:courseHistory）默认关闭。您可在安装确认弹窗或扩展详情页为每个扩展独立开启所需权限，并可随时逐项撤销。',
      ],
    ),
    LegalSection(
      title: '六、联系方式与权利保障',
      paragraphs: <String>[
        '如您对本隐私声明、本地数据处理方式有任何疑问或建议，请通过邮箱 $kLegalContactEmail 与开发者联系。',
      ],
    ),
  ],
);

/// 正式免责声明与使用须知。
const LegalDocument kDisclaimerDoc = LegalDocument(
  title: '免责声明与使用须知',
  subtitle: '更新日期：2026 年 12 月 · 非官方个人学习项目',
  sections: <LegalSection>[
    LegalSection(
      title: '一、非官方与学习用途声明',
      paragraphs: <String>[
        '「理堂」为个人独立开发与维护的非官方开源项目，与上海理工大学及其下属各学院、职能部门，以及超星学习通、一网畅学（TronClass）、智慧体育等官方或第三方服务平台均无任何隶属、授权、合作或背书关系。',
        '本软件的全部功能与代码仅供个人学习、交流与技术研究使用，严禁用于任何商业盈利、恶意抓取、代刷代签或其他违反法律法规及平台规则的用途。',
      ],
    ),
    LegalSection(
      title: '二、数据来源与准确性说明',
      paragraphs: <String>[
        '应用内展示的校园通知、校历、课表、成绩、排名、空教室、研讨空间及教学待办等信息，均源自学校及关联平台公开发布的网页内容或用户本人合法认证后的既有接口。',
        '本应用仅提供客户端侧的聚合展示与本地整理功能，不对上述数据的实时性、完整性或绝对准确性作任何担保；选课、考试、成绩认定等重要校内事务，请务必以学校官方教务及通知系统为准。',
      ],
    ),
    LegalSection(
      title: '三、按“现状”提供与责任限制',
      paragraphs: <String>[
        '本软件遵循 GNU General Public License v3.0（GPL-3.0）开源协议，按“现状（AS IS）”提供，不附带任何明示或默示的适销性、特定用途适用性及不侵权担保。',
        '因学校或第三方平台页面改版、接口调整、网络环境波动、设备兼容性或用户自身操作不当导致的功能失效、数据延迟或任何直接/间接损失，开发者不承担法律或经济责任。',
        '用户在使用本应用访问各平台时，应严格遵守国家法律法规、学校规章制度及对应平台的用户协议，因违规使用产生的一切后果由用户自行承担。',
      ],
    ),
    LegalSection(
      title: '四、知识产权与侵权删除',
      paragraphs: <String>[
        '校园地图底图来源于上海理工大学官方公开资料，经纬度配准参考 OpenStreetMap（© OpenStreetMap contributors，ODbL）。学校名称、标识、通知公告、课程资料及所涉第三方网页内容的知识产权均归原权利人所有。',
        '本应用所涉超星学习通、一网畅学等第三方平台的名称与图标的商标权归原权利人所有。桌面端内嵌的 Noto Sans SC 字体遵循 SIL OFL-1.1 开源许可。',
        '若任何权利人或相关方认为本软件中的内容或功能涉及侵权或不当展示，请发送邮件至 $kLegalContactEmail 说明情况，开发者核实后将第一时间配合修改或删除。',
      ],
    ),
    LegalSection(
      title: '五、第三方与自定义扩展免责',
      paragraphs: <String>[
        '理堂不内置开发者签名背书机制。任何第三方或用户自制扩展的来源、内容、网络交互及合规性均由扩展作者与使用者自行承担全部责任。理堂开发者不对这些扩展作审查、担保或背书。',
      ],
    ),
  ],
);

/// 使用全站统一的 [showAppSheet] 展示完整法律声明文档。
Future<void> showLegalDocumentSheet(
  BuildContext context,
  LegalDocument document,
) {
  return showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final p = sheetContext.palette;
      final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.82;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.lg,
                AppSpace.xs,
                AppSpace.sm,
                AppSpace.md,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          document.title,
                          style: TextStyle(
                            fontSize: AppType.title3,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppSpace.xxs),
                        Text(
                          document.subtitle,
                          style: TextStyle(
                            fontSize: AppType.caption1,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    icon: const Icon(PhosphorIconsRegular.x, size: 20),
                    onPressed: () => Navigator.of(sheetContext).pop(),
                  ),
                ],
              ),
            ),
            Divider(height: 0.5, thickness: 0.5, color: p.border),
            Expanded(
              child: AppScrollList.children(
                padding: EdgeInsets.fromLTRB(
                  AppSpace.lg,
                  AppSpace.md,
                  AppSpace.lg,
                  MediaQuery.paddingOf(sheetContext).bottom + AppSpace.xl,
                ),
                children: <Widget>[
                  for (
                    var i = 0;
                    i < document.sections.length;
                    i++
                  ) ...<Widget>[
                    if (i > 0) const SizedBox(height: AppSpace.lg),
                    Text(
                      document.sections[i].title,
                      style: TextStyle(
                        fontSize: AppType.callout,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                        height: AppType.lineSnug,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xs),
                    for (
                      var j = 0;
                      j < document.sections[i].paragraphs.length;
                      j++
                    ) ...<Widget>[
                      if (j > 0) const SizedBox(height: AppSpace.sm),
                      Text(
                        document.sections[i].paragraphs[j],
                        style: TextStyle(
                          fontSize: AppType.subhead,
                          color: p.textSecondary,
                          height: AppType.lineReading,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// 带可点击《隐私声明》与《免责声明与使用须知》高亮链接的声明文本。
class LegalAgreementLinksText extends StatelessWidget {
  const LegalAgreementLinksText({
    super.key,
    this.prefix = '我已阅读并同意',
    this.suffix = '',
    this.fontSize = AppType.footnote,
  });

  final String prefix;
  final String suffix;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textStyle = TextStyle(
      fontSize: fontSize,
      color: p.textSecondary,
      height: AppType.lineNormal,
    );
    final linkStyle = TextStyle(
      fontSize: fontSize,
      color: p.usstRedText,
      fontWeight: FontWeight.w600,
      height: AppType.lineNormal,
    );

    Widget linkButton(String label, LegalDocument doc) {
      return AppPressable(
        borderRadius: BorderRadius.circular(AppRadius.xs),
        onTap: () => showLegalDocumentSheet(context, doc),
        child: Text(label, style: linkStyle),
      );
    }

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        if (prefix.isNotEmpty) Text(prefix, style: textStyle),
        linkButton('《隐私声明》', kPrivacyPolicyDoc),
        Text('与', style: textStyle),
        linkButton('《免责声明与使用须知》', kDisclaimerDoc),
        if (suffix.isNotEmpty) Text(suffix, style: textStyle),
      ],
    );
  }
}

/// 首次启动「使用须知与隐私声明」弹窗（同意后才继续使用）。
Future<bool> showFirstLaunchConsentDialog(
  BuildContext context, {
  VoidCallback? onDecline,
}) async {
  final agreed = await showAppDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      final p = dialogContext.palette;
      final bodyMaxHeight = MediaQuery.sizeOf(dialogContext).height * 0.46;
      return PopScope(
        canPop: false,
        child: AppAlertDialog<bool>(
          title: '使用须知与隐私声明',
          width: 312,
          body: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: bodyMaxHeight),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '欢迎使用「理堂」。在开始使用前，请您认真阅读以下声明与须知：',
                    style: TextStyle(
                      fontSize: AppType.subhead,
                      color: p.textPrimary,
                      height: AppType.lineNormal,
                    ),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Text(
                    '• 非官方个人项目：本项目为个人独立开发的开源学习项目，与上海理工大学及各关联平台官方无任何隶属关系，仅供个人学习使用。\n'
                    '• 本地凭据与隐私：账号密码仅用于直连学校官方系统验证，不上传至开发者服务器；选择记住登录后将在本机系统密钥库加密保存。\n'
                    '• 数据与免责说明：校内数据、通知及地图底图均源自学校官方公开资料或本人认证接口，如涉及版权或侵权请联系 $kLegalContactEmail 删除。',
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: p.textSecondary,
                      height: AppType.lineLoose,
                    ),
                  ),
                  const SizedBox(height: AppSpace.md),
                  const LegalAgreementLinksText(
                    prefix: '点击「同意并继续」即表示您已阅读并同意',
                    suffix: '。',
                    fontSize: AppType.footnote,
                  ),
                ],
              ),
            ),
          ),
          actions: <AppAlertAction<bool>>[
            AppAlertAction<bool>(
              label: '不同意并退出',
              isCancel: true,
              dismiss: false,
              onPressed: onDecline ?? LegalConsent.instance.exitApp,
            ),
            const AppAlertAction<bool>(label: '同意并继续', result: true),
          ],
        ),
      );
    },
  );
  return agreed == true;
}

/// 校园地图底图来源与版权说明弹窗。
Future<void> showMapAttributionDialog(BuildContext context) {
  return showAppDialog<void>(
    context: context,
    builder: (dialogContext) {
      final p = dialogContext.palette;
      return AppAlertDialog<void>(
        title: '地图数据与版权说明',
        width: 300,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              '• 地图底图来源于上海理工大学官方公开资料，仅用于校内信息展示与个人学习参考。\n'
              '• 经纬度配准参考 OpenStreetMap（© OpenStreetMap contributors，ODbL），定位与测距结果仅供参考。\n'
              '• 本应用为非官方个人学习项目，与上海理工大学无隶属关系；如涉及版权或侵权问题，请联系 $kLegalContactEmail，核实后将第一时间配合删除。',
              style: TextStyle(
                fontSize: AppType.footnote,
                color: p.textSecondary,
                height: AppType.lineLoose,
              ),
            ),
          ],
        ),
        actions: const <AppAlertAction<void>>[
          AppAlertAction<void>(label: '知道了', isCancel: true),
        ],
      );
    },
  );
}
