import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../app_exception.dart';
import 'ext_icons.dart';
import 'ext_theme_spec.dart';

const String kExtDocsUrl = 'https://litang.sawayaka516.top/docs/';

/// 宿主当前支持的扩展协议版本。
const int kExtHostApiVersion = 10;

/// 当前宿主支持的扩展包结构协议版本。
const int kExtSchemaVersion = 2;

/// `schemaVersion == 2` 要求声明的最低宿主接口版本。
const int kExtMinHostApiForSchema2 = 8;

/// ZIP 多文件归档扩展要求声明的最低宿主接口版本。
const int kExtMinHostApiForArchive = 9;

/// 插件自定义图片图标解码后的最大字节数（64 KB）。
const int kExtMaxIconBytes = 64 * 1024;

/// 插件自定义图片图标 Data URI 最大字符长度（96 KB）。
const int kExtMaxIconDataUriLength = 96 * 1024;

/// 单个纯 JSON `.ltplug` 文件的最大字节数（2 MB）。
const int kExtMaxPackageBytes = 2 * 1024 * 1024;

/// 单个 ZIP 多文件 `.ltplug` 压缩包的最大字节数（64 MB）。
const int kExtMaxArchiveBytes = 64 * 1024 * 1024;

/// ZIP 多文件 `.ltplug` 解压后的总字节上限（128 MB）。
const int kExtMaxArchiveUnpackedBytes = 128 * 1024 * 1024;

/// ZIP 多文件 `.ltplug` 允许包含的最大文件条目数。
const int kExtMaxArchiveFiles = 4000;

/// ZIP 包内单个文本入口文件（`manifest.json` / `worker.html` / `ui.html` / `theme.json`）上限（4 MB）。
const int kExtMaxTextEntryBytes = 4 * 1024 * 1024;

/// `net.fetch` 二进制有界流式读取的最大字节上限（4 MB）。
const int kExtMaxFetchBinaryBytes = 4 * 1024 * 1024;

/// 扩展包载体格式。
enum ExtPackageFormat { json, archive }

/// 包内静态资源条目元数据（供 `assets.list` 及包详情统计使用）。
@immutable
class ExtAssetEntry {
  const ExtAssetEntry({
    required this.path,
    required this.size,
    required this.mimeType,
  });

  final String path;
  final int size;
  final String mimeType;
}

bool _isWindowsReservedSegmentRange(String s, int start, int end) {
  final first = s.codeUnitAt(start) | 0x20;
  // 快速首字符筛查：所有保留设备名均以 a/c/l/n/p 开头，其余 90%+ 路径段零分配直接返回。
  if (first != 0x61 && // a
      first != 0x63 && // c
      first != 0x6C && // l
      first != 0x6E && // n
      first != 0x70) {
    // p
    return false;
  }
  var stemEnd = end;
  for (var j = start + 1; j < end; j++) {
    if (s.codeUnitAt(j) == 0x2E) {
      stemEnd = j;
      break;
    }
    if (j - start >= 4) {
      return false;
    }
  }
  final stemLen = stemEnd - start;
  if (stemLen == 3) {
    final c1 = s.codeUnitAt(start + 1) | 0x20;
    final c2 = s.codeUnitAt(start + 2) | 0x20;
    return (first == 0x63 && c1 == 0x6F && c2 == 0x6E) || // con
        (first == 0x70 && c1 == 0x72 && c2 == 0x6E) || // prn
        (first == 0x61 && c1 == 0x75 && c2 == 0x78) || // aux
        (first == 0x6E && c1 == 0x75 && c2 == 0x6C); // nul
  }
  if (stemLen == 4) {
    final c3 = s.codeUnitAt(start + 3);
    if (c3 < 0x31 || c3 > 0x39) return false; // '1'..'9'
    final c1 = s.codeUnitAt(start + 1) | 0x20;
    final c2 = s.codeUnitAt(start + 2) | 0x20;
    return (first == 0x63 && c1 == 0x6F && c2 == 0x6D) || // com1..com9
        (first == 0x6C && c1 == 0x70 && c2 == 0x74); // lpt1..lpt9
  }
  return false;
}

/// 校验并规范化扩展包内的相对资源路径；非法时返回 `null`。
///
/// 统一使用 POSIX `/` 分隔符，剥离前导 `./`，拒绝绝对路径、盘符、`.`、`..`、空段、
/// 控制字符、Windows 非法文件名字符/保留设备名/段尾点或空格及宿主内部保留文件（`.litang_*`）。
String? tryNormalizeExtAssetPath(String raw, {bool allowEmpty = false}) {
  if (raw.isEmpty) return allowEmpty ? '' : null;
  final trimmed = raw;

  var start = 0;
  final len = trimmed.length;
  // 拒绝前导 `/` 或 `\` 及 Windows 盘符 `C:`
  final c0 = trimmed.codeUnitAt(0);
  if (c0 == 0x2F || c0 == 0x5C) return null;
  if (len >= 2 &&
      trimmed.codeUnitAt(1) == 0x3A &&
      ((c0 >= 0x41 && c0 <= 0x5A) || (c0 >= 0x61 && c0 <= 0x7A))) {
    return null;
  }

  // 剥离所有前导 `./` 或 `.\`
  while (start + 1 < len &&
      trimmed.codeUnitAt(start) == 0x2E &&
      (trimmed.codeUnitAt(start + 1) == 0x2F ||
          trimmed.codeUnitAt(start + 1) == 0x5C)) {
    start += 2;
  }
  if (start >= len) return allowEmpty ? '' : null;

  // 单遍码元扫描：同时校验非法字符、空段、`.`、`..`、段尾点/空格、保留名、`.litang_*`。
  var hasBackslash = false;
  var segStart = start;
  for (var i = start; i <= len; i++) {
    final isEnd = i == len;
    final cu = isEnd ? 0x2F : trimmed.codeUnitAt(i);
    if (!isEnd) {
      if (cu <= 0x1F || cu == 0x7F) return null;
      if (cu == 0x5C) {
        hasBackslash = true;
      } else if (cu == 0x3C || // <
          cu == 0x3E || // >
          cu == 0x3A || // :
          cu == 0x22 || // "
          cu == 0x7C || // |
          cu == 0x3F || // ?
          cu == 0x2A) {
        // *
        return null;
      }
    }
    if (isEnd || cu == 0x2F || cu == 0x5C) {
      final segLen = i - segStart;
      if (segLen == 0) return null;
      final lastCu = trimmed.codeUnitAt(i - 1);
      // 拒绝段尾点或空格（NTFS 会隐式剥离导致绕过或冲突）
      if (lastCu == 0x2E || lastCu == 0x20) return null;
      if (segLen == 1 && trimmed.codeUnitAt(segStart) == 0x2E) return null;
      if (segLen == 2 &&
          trimmed.codeUnitAt(segStart) == 0x2E &&
          trimmed.codeUnitAt(segStart + 1) == 0x2E) {
        return null;
      }
      if (segLen >= 8 &&
          trimmed.codeUnitAt(segStart) == 0x2E &&
          trimmed.startsWith('.litang_', segStart)) {
        return null;
      }
      if (segLen >= 3 && _isWindowsReservedSegmentRange(trimmed, segStart, i)) {
        return null;
      }
      segStart = i + 1;
    }
  }

  final slice = start == 0 ? trimmed : trimmed.substring(start);
  return hasBackslash ? slice.replaceAll('\\', '/') : slice;
}

/// 校验并规范化扩展包内的相对资源路径；非法时抛出 [ExtException.parse]。
String normalizeExtAssetPath(String raw, {String fieldLabel = '资源路径'}) {
  final normalized = tryNormalizeExtAssetPath(raw);
  if (normalized == null) {
    throw ExtException.parse('非法的扩展$fieldLabel：$raw');
  }
  return normalized;
}

/// 主导航第 4 格（可由扩展接管）的槽位标识。
const String kExtNavSlot3 = 'nav.slot3';

/// 主导航「首页」再次点击快捷动作槽位标识。
const String kExtNavReselectHome = 'nav.reselect.home';

/// 主导航「校园」再次点击快捷动作槽位标识。
const String kExtNavReselectLife = 'nav.reselect.life';

/// 主导航「今日」再次点击快捷动作槽位标识。
const String kExtNavReselectToday = 'nav.reselect.today';

/// 主导航「我的」再次点击快捷动作槽位标识。
const String kExtNavReselectProfile = 'nav.reselect.profile';

/// 允许扩展声明的主导航槽位白名单。
const Set<String> kExtAllowedNavSlots = <String>{
  kExtNavSlot3,
  kExtNavReselectHome,
  kExtNavReselectLife,
  kExtNavReselectToday,
  kExtNavReselectProfile,
};

/// 首页通知列表顶部嵌入式卡片槽位标识。
const String kExtCardSlotHome = 'home.top';

/// 校园服务页顶部嵌入式卡片槽位标识。
const String kExtCardSlotLifeTop = 'life.top';

/// 校园服务页底部嵌入式卡片槽位标识。
const String kExtCardSlotLifeBottom = 'life.bottom';

/// 我的页嵌入式卡片槽位标识。
const String kExtCardSlotProfile = 'profile.cards';

/// 允许扩展声明的嵌入式卡片槽位白名单。
const Set<String> kExtAllowedCardSlots = <String>{
  kExtCardSlotHome,
  kExtCardSlotLifeTop,
  kExtCardSlotLifeBottom,
  kExtCardSlotProfile,
};

/// 扩展界面渲染模式。
enum ExtUiMode {
  webview,
  native,
  theme;

  static ExtUiMode parse(Object? raw) {
    final value = (raw ?? '').toString().trim().toLowerCase();
    if (value.isEmpty || value == 'webview') return ExtUiMode.webview;
    if (value == 'native') return ExtUiMode.native;
    if (value == 'theme') return ExtUiMode.theme;
    throw ExtException.parse('不支持的扩展界面模式：$raw');
  }
}

/// 插件自身图标类型（用于扩展管理页、安装/详情弹窗，不改变主导航槽位线框规范）。
enum ExtPackageIconKind { image, emoji, symbol }

/// 插件自定义图标纯数据规格（与 `navSlot.icon` 独立声明）。
///
/// 支持三种安全形式：
///   * 本地 PNG / WebP Base64 Data URI（≤ 64 KB，校验魔数头，拒绝 SVG/外链）；
///   * Emoji / 短字符 + 可选语义角色色；
///   * 白名单内置图标名 + 可选语义角色色。
@immutable
class ExtPackageIcon {
  const ExtPackageIcon._({
    required this.kind,
    this.imageBytes,
    this.dataUri,
    this.emoji,
    this.symbolName,
    this.role,
  });

  const ExtPackageIcon.image({
    required Uint8List bytes,
    required String dataUri,
    String? role,
  }) : this._(
         kind: ExtPackageIconKind.image,
         imageBytes: bytes,
         dataUri: dataUri,
         role: role,
       );

  const ExtPackageIcon.emoji({required String emoji, String? role})
    : this._(kind: ExtPackageIconKind.emoji, emoji: emoji, role: role);

  const ExtPackageIcon.symbol({required String symbolName, String? role})
    : this._(
        kind: ExtPackageIconKind.symbol,
        symbolName: symbolName,
        role: role,
      );

  static final RegExp _controlChars = RegExp(r'[\x00-\x1F\x7F]');
  static final RegExp _whitespacePattern = RegExp(r'\s+');

  final ExtPackageIconKind kind;
  final Uint8List? imageBytes;
  final String? dataUri;
  final String? emoji;
  final String? symbolName;
  final String? role;

  static bool _isPng(Uint8List b) =>
      b.length >= 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47 &&
      b[4] == 0x0D &&
      b[5] == 0x0A &&
      b[6] == 0x1A &&
      b[7] == 0x0A;

  static bool _isWebP(Uint8List b) =>
      b.length >= 12 &&
      b[0] == 0x52 && // R
      b[1] == 0x49 && // I
      b[2] == 0x46 && // F
      b[3] == 0x46 && // F
      b[8] == 0x57 && // W
      b[9] == 0x45 && // E
      b[10] == 0x42 && // B
      b[11] == 0x50; // P

  static (Uint8List, String) _decodeSafeImageDataUri(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > kExtMaxIconDataUriLength) {
      throw const ExtException.parse('扩展图标 Data URI 为空或超过 96 KB 上限');
    }
    final isPngMime = trimmed.startsWith('data:image/png;base64,');
    final isWebpMime = trimmed.startsWith('data:image/webp;base64,');
    if (!isPngMime && !isWebpMime) {
      throw const ExtException.parse(
        '扩展图标仅支持 PNG 或 WebP 的 Base64 Data URI（不支持外链或 SVG）',
      );
    }
    final comma = trimmed.indexOf(',');
    final b64 = trimmed.substring(comma + 1).replaceAll(_whitespacePattern, '');
    if (b64.isEmpty) {
      throw const ExtException.parse('扩展图标 Base64 内容为空');
    }
    final Uint8List bytes;
    try {
      bytes = base64Decode(b64);
    } catch (_) {
      throw const ExtException.parse('扩展图标 Base64 编码损坏');
    }
    if (bytes.isEmpty || bytes.length > kExtMaxIconBytes) {
      throw const ExtException.parse('扩展图标体积须在 1 B ~ 64 KB 之间');
    }
    if (isPngMime && !_isPng(bytes)) {
      throw const ExtException.parse('扩展图标文件头与 PNG 格式不符');
    }
    if (isWebpMime && !_isWebP(bytes)) {
      throw const ExtException.parse('扩展图标文件头与 WebP 格式不符');
    }
    return (bytes, trimmed);
  }

  static String? _parseRole(Object? raw) {
    if (raw == null) return null;
    final role = raw.toString().trim();
    if (role.isEmpty) return null;
    if (!kExtAllowedThemeRoles.contains(role)) {
      throw ExtException.parse('不支持的扩展图标语义色角色：$role');
    }
    return role;
  }

  /// 从本地 PNG / WebP 原始字节校验并构造图片图标（供 ZIP 多文件扩展使用）。
  static ExtPackageIcon fromBinaryImage(
    Uint8List bytes, {
    required String path,
    String? role,
  }) {
    final lower = path.trim().toLowerCase();
    final isPng = lower.endsWith('.png');
    final isWebp = lower.endsWith('.webp');
    if (!isPng && !isWebp) {
      throw ExtException.parse('扩展图标文件仅支持 .png 或 .webp 格式：$path');
    }
    if (bytes.isEmpty || bytes.length > kExtMaxIconBytes) {
      throw const ExtException.parse('扩展图标体积须在 1 B ~ 64 KB 之间');
    }
    if (isPng && !_isPng(bytes)) {
      throw const ExtException.parse('扩展图标文件头与 PNG 格式不符');
    }
    if (isWebp && !_isWebP(bytes)) {
      throw const ExtException.parse('扩展图标文件头与 WebP 格式不符');
    }
    final parsedRole = _parseRole(role);
    final mime = isPng ? 'image/png' : 'image/webp';
    final uri = 'data:$mime;base64,${base64Encode(bytes)}';
    if (uri.length > kExtMaxIconDataUriLength) {
      throw const ExtException.parse('扩展图标 Data URI 超过 96 KB 上限');
    }
    return ExtPackageIcon.image(bytes: bytes, dataUri: uri, role: parsedRole);
  }

  static ExtPackageIcon fromJson(Object? raw) {
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) {
        throw const ExtException.parse('扩展图标配置不能为空');
      }
      if (trimmed.startsWith('data:image/')) {
        final (bytes, uri) = _decodeSafeImageDataUri(trimmed);
        return ExtPackageIcon.image(bytes: bytes, dataUri: uri);
      }
      if (kExtAllowedIcons.contains(trimmed)) {
        return ExtPackageIcon.symbol(symbolName: trimmed);
      }
      throw ExtException.parse('不支持的扩展图标名称或格式：$trimmed');
    }

    if (raw is Map) {
      final role = _parseRole(raw['role']);
      final rawDataUri = raw['dataUri'] ?? raw['image'];
      final rawEmoji = raw['emoji'];
      final rawName = raw['name'];
      final provided =
          (rawDataUri != null ? 1 : 0) +
          (rawEmoji != null ? 1 : 0) +
          (rawName != null ? 1 : 0);
      if (provided != 1) {
        throw const ExtException.parse(
          '扩展图标对象须在 dataUri/image、emoji、name 中恰好指定一项',
        );
      }
      if (rawDataUri != null) {
        if (rawDataUri is! String) {
          throw const ExtException.parse('扩展图标 dataUri 必须为字符串');
        }
        final (bytes, uri) = _decodeSafeImageDataUri(rawDataUri);
        return ExtPackageIcon.image(bytes: bytes, dataUri: uri, role: role);
      }
      if (rawEmoji != null) {
        final emoji = rawEmoji.toString().trim();
        if (emoji.isEmpty ||
            emoji.runes.length > 8 ||
            _controlChars.hasMatch(emoji)) {
          throw const ExtException.parse('扩展图标 emoji 须为 1~8 个可见字符');
        }
        return ExtPackageIcon.emoji(emoji: emoji, role: role);
      }
      final symbolName = rawName.toString().trim();
      if (!kExtAllowedIcons.contains(symbolName)) {
        throw ExtException.parse('不支持的扩展图标名称：$symbolName');
      }
      return ExtPackageIcon.symbol(symbolName: symbolName, role: role);
    }

    throw const ExtException.parse('扩展图标配置格式错误，须为字符串或对象');
  }
}

/// 扩展包加载、解析或运行时异常。
class ExtException extends AppException {
  const ExtException(super.failure, super.message, [super.cause]);

  const ExtException.parse(String message, [Object? cause])
    : super(AppFailure.parse, message, cause);

  const ExtException.auth(String message, [Object? cause])
    : super(AppFailure.auth, message, cause);

  const ExtException.network(String message, [Object? cause])
    : super(AppFailure.network, message, cause);

  const ExtException.unknown(String message, [Object? cause])
    : super(AppFailure.unknown, message, cause);
}

/// 扩展可声明的受控权限。
enum ExtPermission {
  netPublic(
    code: 'net:public',
    label: '公开网络数据',
    description: '仅向声明域名发起只读 HTTPS GET 请求',
  ),
  storage(code: 'storage', label: '本地隔离存储', description: '在扩展专属命名空间内读写配置与状态数据'),
  notify(code: 'notify', label: '本地通知', description: '通过宿主通知通道发送本地提醒'),
  location(code: 'location', label: '设备定位', description: '在授权后读取本机当前位置信息'),
  scanner(code: 'scanner', label: '扫码输入', description: '在扩展界面内调起相机扫描二维码'),
  dataProfile(
    code: 'data:profile',
    label: '基础账号标识',
    description: '读取当前登录状态与账号标识（不含密码或会话）',
  ),
  dataCalendar(
    code: 'data:calendar',
    label: '校历与学期',
    description: '只读读取本机缓存的校历、当前学期与周次信息',
  ),
  dataPlaces(
    code: 'data:places',
    label: '校园地点目录',
    description: '只读读取公开校园建筑与地点坐标索引',
  ),
  dataNotices(
    code: 'data:notices',
    label: '公开通知缓存',
    description: '只读检索本机已缓存的公开校内通知摘要',
  ),
  dataCourses(
    code: 'data:courses',
    label: '课表与课程目录',
    description: '只读读取本机已缓存的当前学期课程信息（不含分数）',
  ),
  dataSchedule(
    code: 'data:schedule',
    label: '当前学期日程',
    description: '只读读取当前学期课表、教务考试与未完成作业 DDL（不含成绩与敏感凭据）',
  ),
  dataCourseHistory(
    code: 'data:courseHistory',
    label: '已修课程目录',
    description: '只读读取本机已修课程名称与学分目录（不含成绩与绩点）',
  ),
  browserOpen(
    code: 'browser:open',
    label: '打开外部网页',
    description: '在内置网页或系统浏览器中打开 HTTPS 链接',
  ),
  netFetch(
    code: 'net:fetch',
    label: '受控网络请求',
    description: '向声明白名单域名发起受控 HTTPS 请求（与宿主会话隔离）',
  ),
  authSso(
    code: 'auth:sso',
    label: '统一认证票据',
    description: '复用本机统一身份认证状态换取声明域名的单点登录回调（不暴露密码或 TGT）',
  ),
  webAuth(
    code: 'web:auth',
    label: '内置网页授权',
    description: '打开隔离的内置网页完成授权并返回回调链接',
  );

  static const Set<ExtPermission> highRiskPermissions = <ExtPermission>{
    authSso,
    webAuth,
    netFetch,
    location,
    dataCourseHistory,
  };

  bool get isHighRisk => highRiskPermissions.contains(this);

  const ExtPermission({
    required this.code,
    required this.label,
    required this.description,
  });

  final String code;
  final String label;
  final String description;

  static ExtPermission? fromCode(String code) {
    for (final permission in values) {
      if (permission.code == code) return permission;
    }
    return null;
  }
}

/// 扩展接管宿主主导航槽位的声明（仅限 `uiHtml` 扩展）。
@immutable
class ExtNavSlot {
  const ExtNavSlot({
    required this.slot,
    required this.label,
    required this.icon,
  });

  final String slot;
  final String label;
  final String icon;

  static ExtNavSlot fromJson(Map<Object?, Object?> map) {
    final slot = '${map['slot'] ?? ''}'.trim();
    if (!kExtAllowedNavSlots.contains(slot)) {
      throw ExtException.parse('不支持的导航槽位：$slot');
    }
    final label = '${map['label'] ?? ''}'.trim();
    if (label.isEmpty || label.runes.length > 8) {
      throw const ExtException.parse('导航槽位名称须为 1~8 个字符');
    }
    final icon = '${map['icon'] ?? 'extension'}'.trim();
    if (!kExtAllowedIcons.contains(icon)) {
      throw ExtException.parse('不支持的导航槽位图标：$icon');
    }
    return ExtNavSlot(slot: slot, label: label, icon: icon);
  }
}

/// 已解析的 `.ltplug` 扩展包。
@immutable
class ExtPackage {
  const ExtPackage({
    required this.schemaVersion,
    required this.id,
    required this.name,
    required this.version,
    required this.minHostApi,
    this.keyId = 'local',
    required this.description,
    required this.permissions,
    this.allowedHosts = const <String>{},
    this.navSlot,
    this.icon,
    this.uiMode = ExtUiMode.webview,
    this.cardSlots = const <String>{},
    this.themeSpec,
    required this.workerHtml,
    required this.uiHtml,
    required this.rawEnvelopeJson,
    required this.sha256Fingerprint,
    this.format = ExtPackageFormat.json,
    this.workerEntryPath,
    this.uiEntryPath,
    this.unpackedRootPath,
    this.packageByteLength = 0,
    this.assetEntries = const <ExtAssetEntry>[],
  });

  static final RegExp idPattern = RegExp(r'^[a-z0-9][a-z0-9._-]{2,63}$');
  static final RegExp _hostPattern = RegExp(
    r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)+$',
  );
  static final RegExp _ipv4Pattern = RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$');
  static final RegExp _validTldPattern = RegExp(r'\.[a-z]{2,}$');

  /// 校验 `manifest.allowedHosts` 单项是否合法。
  ///
  /// 支持精确域名或安全子域通配符（`*.a.b.c`，后缀至少包含 3 段标签，拒绝 `*.edu.cn`、`*.com.cn` 等过宽域），
  /// 并拒绝 `localhost`、标准 IPv4 及 `127.1`/`0x7f.1` 等数字/十六进制简写 IP。
  static bool isValidAllowedHostEntry(String raw) {
    final host = raw.trim().toLowerCase();
    if (host.isEmpty ||
        host == 'localhost' ||
        _ipv4Pattern.hasMatch(host) ||
        !_validTldPattern.hasMatch(host)) {
      return false;
    }
    if (host.startsWith('*.')) {
      final suffix = host.substring(2);
      if (suffix.isEmpty ||
          suffix.contains('*') ||
          suffix == 'localhost' ||
          _ipv4Pattern.hasMatch(suffix) ||
          !_validTldPattern.hasMatch(suffix) ||
          !_hostPattern.hasMatch(suffix)) {
        return false;
      }
      return suffix.split('.').length >= 3;
    }
    return _hostPattern.hasMatch(host);
  }

  /// 判断目标主机名是否命中 `allowedHosts`（支持精确匹配与纯子域 `*.suffix` 匹配）。
  static bool isHostAllowed(String host, Set<String> allowedHosts) {
    final lower = host.trim().toLowerCase();
    if (lower.isEmpty ||
        lower == 'localhost' ||
        _ipv4Pattern.hasMatch(lower) ||
        !_validTldPattern.hasMatch(lower)) {
      return false;
    }
    if (allowedHosts.contains(lower)) return true;
    for (final entry in allowedHosts) {
      final pattern = entry.trim().toLowerCase();
      if (!pattern.startsWith('*.')) continue;
      final suffix = pattern.substring(2);
      if (suffix.isEmpty || suffix.split('.').length < 3) continue;
      if (lower.endsWith('.$suffix') && lower.length > suffix.length + 1) {
        return true;
      }
    }
    return false;
  }

  final int schemaVersion;
  final String id;
  final String name;
  final String version;
  final int minHostApi;
  final String keyId;
  final String description;
  final Set<ExtPermission> permissions;
  final Set<String> allowedHosts;
  final ExtNavSlot? navSlot;
  final ExtPackageIcon? icon;
  final ExtUiMode uiMode;
  final Set<String> cardSlots;
  final ExtThemeSpec? themeSpec;
  final String? workerHtml;
  final String? uiHtml;
  final String rawEnvelopeJson;
  final String sha256Fingerprint;
  final ExtPackageFormat format;
  final String? workerEntryPath;
  final String? uiEntryPath;
  final String? unpackedRootPath;
  final int packageByteLength;
  final List<ExtAssetEntry> assetEntries;

  bool get isArchive => format == ExtPackageFormat.archive;
  bool get hasWorker => workerHtml != null && workerHtml!.trim().isNotEmpty;
  bool get isNativeUi => uiMode == ExtUiMode.native;
  bool get isTheme => uiMode == ExtUiMode.theme && themeSpec != null;
  bool get hasWebUi => uiHtml != null && uiHtml!.trim().isNotEmpty;
  bool get hasUi => isTheme ? false : (isNativeUi ? hasWorker : hasWebUi);

  /// 使用有序二分在 O(log N) 内判定相对路径是否存在于已知静态资源清单中。
  bool containsAssetPath(String normalizedPath) {
    var lo = 0;
    var hi = assetEntries.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >>> 1;
      final cmp = assetEntries[mid].path.compareTo(normalizedPath);
      if (cmp == 0) return true;
      if (cmp < 0) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return false;
  }

  ExtPackage copyWithUnpacked({
    String? unpackedRootPath,
    List<ExtAssetEntry>? assetEntries,
    int? packageByteLength,
  }) {
    return ExtPackage(
      schemaVersion: schemaVersion,
      id: id,
      name: name,
      version: version,
      minHostApi: minHostApi,
      keyId: keyId,
      description: description,
      permissions: permissions,
      allowedHosts: allowedHosts,
      navSlot: navSlot,
      icon: icon,
      uiMode: uiMode,
      cardSlots: cardSlots,
      themeSpec: themeSpec,
      workerHtml: workerHtml,
      uiHtml: uiHtml,
      rawEnvelopeJson: rawEnvelopeJson,
      sha256Fingerprint: sha256Fingerprint,
      format: format,
      workerEntryPath: workerEntryPath,
      uiEntryPath: uiEntryPath,
      unpackedRootPath: unpackedRootPath ?? this.unpackedRootPath,
      packageByteLength: packageByteLength ?? this.packageByteLength,
      assetEntries: assetEntries != null
          ? List<ExtAssetEntry>.unmodifiable(assetEntries)
          : this.assetEntries,
    );
  }

  Set<ExtPermission> get highRiskPermissions =>
      permissions.where((p) => p.isHighRisk).toSet();

  bool hasPermission(ExtPermission permission) =>
      permissions.contains(permission);

  static ExtPackage fromPayloadMap(
    Map<String, dynamic> map, {
    required String keyId,
    required String rawEnvelopeJson,
    required String sha256Fingerprint,
    ExtPackageFormat format = ExtPackageFormat.json,
    String? workerEntryPath,
    String? uiEntryPath,
    String? unpackedRootPath,
    int packageByteLength = 0,
    List<ExtAssetEntry> assetEntries = const <ExtAssetEntry>[],
    ExtPackageIcon? iconOverride,
  }) {
    final rawSchema = map['schemaVersion'];
    if (rawSchema is! int) {
      throw ExtException.parse('不支持的扩展包格式版本：$rawSchema');
    }
    if (rawSchema != kExtSchemaVersion) {
      if (rawSchema < kExtSchemaVersion) {
        throw const ExtException.parse(
          '扩展包协议版本已过旧（当前需要 schemaVersion $kExtSchemaVersion），请更新扩展包后重新导入',
        );
      }
      throw ExtException.parse('不支持的扩展包格式版本：$rawSchema');
    }
    final schemaVersion = rawSchema;

    final rawMinHostApi = map['minHostApi'];
    if (rawMinHostApi is! int) {
      throw ExtException.parse('扩展包缺少合法的 minHostApi 整数声明：$rawMinHostApi');
    }
    final requiredMinHostApi = format == ExtPackageFormat.archive
        ? kExtMinHostApiForArchive
        : kExtMinHostApiForSchema2;
    if (rawMinHostApi < requiredMinHostApi) {
      final scopeLabel = format == ExtPackageFormat.archive
          ? '多文件归档扩展'
          : 'schemaVersion $kExtSchemaVersion';
      throw ExtException.parse(
        '扩展包声明的 minHostApi 过低（$scopeLabel 要求至少 v$requiredMinHostApi，当前声明 v$rawMinHostApi）',
      );
    }
    if (rawMinHostApi > kExtHostApiVersion) {
      throw ExtException.parse(
        '该扩展需要更高版本的宿主接口（需要 v$rawMinHostApi，当前 v$kExtHostApiVersion）',
      );
    }
    final minHostApi = rawMinHostApi;

    final id = (map['id'] ?? '').toString().trim();
    if (!idPattern.hasMatch(id)) {
      throw const ExtException.parse('扩展包 ID 格式不合法');
    }

    final name = (map['name'] ?? '').toString().trim();
    if (name.isEmpty) {
      throw const ExtException.parse('扩展包缺少名称');
    }

    final version = (map['version'] ?? '').toString().trim();
    if (version.isEmpty) {
      throw const ExtException.parse('扩展包缺少版本号');
    }

    final description = (map['description'] ?? '').toString().trim();

    final permissions = <ExtPermission>{};
    final rawPermissions = map['permissions'];
    if (rawPermissions != null) {
      if (rawPermissions is! List) {
        throw const ExtException.parse('扩展权限列表格式错误');
      }
      for (final item in rawPermissions) {
        final code = item.toString().trim();
        final parsed = ExtPermission.fromCode(code);
        if (parsed == null) {
          throw ExtException.parse('扩展声明了未知权限：$code');
        }
        permissions.add(parsed);
      }
    }

    final allowedHosts = <String>{};
    final rawHosts = map['allowedHosts'];
    if (rawHosts != null) {
      if (rawHosts is! List) {
        throw const ExtException.parse('扩展允许域名列表格式错误');
      }
      for (final item in rawHosts) {
        final host = item.toString().trim().toLowerCase();
        if (!isValidAllowedHostEntry(host)) {
          throw ExtException.parse('扩展允许域名不合法：$host');
        }
        allowedHosts.add(host);
      }
    }

    ExtNavSlot? navSlot;
    final rawNavSlot = map['navSlot'];
    if (rawNavSlot != null) {
      if (rawNavSlot is! Map) {
        throw const ExtException.parse('扩展导航槽位配置格式错误');
      }
      navSlot = ExtNavSlot.fromJson(rawNavSlot);
    }

    ExtPackageIcon? icon = iconOverride;
    if (icon == null) {
      final rawIcon = map['icon'];
      if (rawIcon != null) {
        icon = ExtPackageIcon.fromJson(rawIcon);
      }
    }

    final uiMode = ExtUiMode.parse(map['uiMode']);

    final cardSlots = <String>{};
    final rawCardSlots = map['cardSlots'];
    if (rawCardSlots != null) {
      if (rawCardSlots is! List) {
        throw const ExtException.parse('扩展卡片槽位列表格式错误');
      }
      for (final item in rawCardSlots) {
        final slot = item.toString().trim();
        if (!kExtAllowedCardSlots.contains(slot)) {
          throw ExtException.parse('不支持的卡片槽位：$slot');
        }
        cardSlots.add(slot);
      }
    }

    final workerRaw = map['workerHtml']?.toString();
    final uiRaw = map['uiHtml']?.toString();
    final workerHtml = (workerRaw != null && workerRaw.trim().isNotEmpty)
        ? workerRaw
        : null;
    final uiHtml = (uiRaw != null && uiRaw.trim().isNotEmpty) ? uiRaw : null;
    final rawTheme = map['theme'];
    final ExtThemeSpec? themeSpec = rawTheme != null
        ? ExtThemeSpec.fromJson(rawTheme)
        : null;

    if (uiMode == ExtUiMode.theme) {
      if (themeSpec == null) {
        throw const ExtException.parse('主题模式扩展必须包含 theme 配置');
      }
      if (workerHtml != null || uiHtml != null) {
        throw const ExtException.parse('主题模式扩展不得包含 workerHtml 或 uiHtml');
      }
      if (permissions.isNotEmpty) {
        throw const ExtException.parse('主题模式扩展不支持声明权限');
      }
      if (allowedHosts.isNotEmpty) {
        throw const ExtException.parse('主题模式扩展不支持声明网络域名');
      }
      if (navSlot != null || cardSlots.isNotEmpty) {
        throw const ExtException.parse('主题模式扩展不支持接管导航槽位或卡片槽位');
      }
    } else {
      if (themeSpec != null) {
        throw const ExtException.parse('声明 theme 配置的扩展必须启用 theme 模式');
      }
      if (uiMode == ExtUiMode.native && workerHtml == null) {
        throw const ExtException.parse('原生界面模式扩展必须包含 workerHtml');
      }
      if (cardSlots.isNotEmpty && uiMode != ExtUiMode.native) {
        throw const ExtException.parse('声明嵌入式卡片槽的扩展必须启用 native 界面模式');
      }
      if (workerHtml == null && uiHtml == null) {
        throw const ExtException.parse('扩展包至少需要包含 workerHtml 或 uiHtml');
      }
      if (navSlot != null &&
          !(uiMode == ExtUiMode.native ? workerHtml != null : uiHtml != null)) {
        throw const ExtException.parse('声明导航槽位的扩展必须包含 uiHtml 或启用 native 模式');
      }
    }

    return ExtPackage(
      schemaVersion: schemaVersion,
      id: id,
      name: name,
      version: version,
      minHostApi: minHostApi,
      keyId: keyId,
      description: description,
      permissions: Set<ExtPermission>.unmodifiable(permissions),
      allowedHosts: Set<String>.unmodifiable(allowedHosts),
      navSlot: navSlot,
      icon: icon,
      uiMode: uiMode,
      cardSlots: Set<String>.unmodifiable(cardSlots),
      themeSpec: themeSpec,
      workerHtml: workerHtml,
      uiHtml: uiHtml,
      rawEnvelopeJson: rawEnvelopeJson,
      sha256Fingerprint: sha256Fingerprint,
      format: format,
      workerEntryPath: workerEntryPath,
      uiEntryPath: uiEntryPath,
      unpackedRootPath: unpackedRootPath,
      packageByteLength: packageByteLength,
      assetEntries: List<ExtAssetEntry>.unmodifiable(assetEntries),
    );
  }
}

/// 已安装扩展的运行时记录（包本体 + 启停状态）。
@immutable
class ExtRecord {
  const ExtRecord({
    required this.package,
    required this.enabled,
    required this.installedAt,
    this.grantedHighRiskPermissions = const <ExtPermission>{},
  });

  final ExtPackage package;
  final bool enabled;
  final DateTime installedAt;

  final Set<ExtPermission> grantedHighRiskPermissions;

  String get id => package.id;

  bool isPermissionGranted(ExtPermission permission) =>
      package.hasPermission(permission) &&
      (!permission.isHighRisk ||
          grantedHighRiskPermissions.contains(permission));

  ExtRecord copyWith({
    ExtPackage? package,
    bool? enabled,
    DateTime? installedAt,
    Set<ExtPermission>? grantedHighRiskPermissions,
  }) {
    return ExtRecord(
      package: package ?? this.package,
      enabled: enabled ?? this.enabled,
      installedAt: installedAt ?? this.installedAt,
      grantedHighRiskPermissions:
          grantedHighRiskPermissions ?? this.grantedHighRiskPermissions,
    );
  }
}

/// 扩展包安装结果类型。
enum ExtInstallOutcome {
  installed,
  upgraded,
  downgraded,
  reinstalled,
  unchanged,
}

/// 扩展包安装/覆盖校验结果。
@immutable
class ExtInstallResult {
  const ExtInstallResult({
    required this.record,
    required this.outcome,
    this.previousVersion,
  });

  final ExtRecord record;
  final ExtInstallOutcome outcome;
  final String? previousVersion;

  bool get changed => outcome != ExtInstallOutcome.unchanged;
}

/// 比较两个扩展版本号（支持可选 `v` 前缀、多段数字及 `-prerelease` 后缀）。
///
/// 返回正数表示 `a > b`，负数表示 `a < b`，`0` 表示语义版本相等。
int compareExtVersions(String a, String b) {
  final pa = _ParsedExtVersion.parse(a);
  final pb = _ParsedExtVersion.parse(b);
  final maxCore = pa.core.length > pb.core.length
      ? pa.core.length
      : pb.core.length;
  for (var i = 0; i < maxCore; i++) {
    final va = i < pa.core.length ? pa.core[i] : 0;
    final vb = i < pb.core.length ? pb.core[i] : 0;
    if (va != vb) return va.compareTo(vb);
  }
  if (pa.pre.isEmpty && pb.pre.isEmpty) return 0;
  if (pa.pre.isEmpty) return 1;
  if (pb.pre.isEmpty) return -1;

  final maxPre = pa.pre.length > pb.pre.length ? pa.pre.length : pb.pre.length;
  for (var i = 0; i < maxPre; i++) {
    if (i >= pa.pre.length) return -1;
    if (i >= pb.pre.length) return 1;
    final sa = pa.pre[i];
    final sb = pb.pre[i];
    final na = int.tryParse(sa);
    final nb = int.tryParse(sb);
    if (na != null && nb != null) {
      if (na != nb) return na.compareTo(nb);
    } else if (na != null) {
      return -1;
    } else if (nb != null) {
      return 1;
    } else {
      final cmp = sa.compareTo(sb);
      if (cmp != 0) return cmp;
    }
  }
  return 0;
}

class _ParsedExtVersion {
  const _ParsedExtVersion(this.core, this.pre);

  final List<int> core;
  final List<String> pre;

  static _ParsedExtVersion parse(String raw) {
    var s = raw.trim();
    if (s.startsWith('v') || s.startsWith('V')) {
      s = s.substring(1).trim();
    }
    final plusIdx = s.indexOf('+');
    if (plusIdx >= 0) {
      s = s.substring(0, plusIdx);
    }
    final dashIdx = s.indexOf('-');
    final coreStr = dashIdx >= 0 ? s.substring(0, dashIdx) : s;
    final preStr = dashIdx >= 0 ? s.substring(dashIdx + 1) : '';
    final core = coreStr
        .split('.')
        .where((p) => p.isNotEmpty)
        .map((p) => int.tryParse(p) ?? 0)
        .toList(growable: false);
    final pre = preStr.isEmpty
        ? const <String>[]
        : preStr.split('.').where((p) => p.isNotEmpty).toList(growable: false);
    return _ParsedExtVersion(core, pre);
  }
}
