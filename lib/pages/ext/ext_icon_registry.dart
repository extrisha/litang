import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

/// 扩展系统统一图标映射表（与 `lib/data/ext/ext_icons.dart` 中的 `kExtAllowedIcons` 严格对齐）。
///
/// 全量采用 Phosphor Icons 的 `Regular` + `Fill` 一一对应双态，与官网及客户端核心图标同源。
const Map<String, ({IconData outlined, IconData filled})>
kExtIconRegistry = <String, ({IconData outlined, IconData filled})>{
  // 导航与结构
  'home': (
    outlined: PhosphorIconsRegular.house,
    filled: PhosphorIconsFill.house,
  ),
  'dashboard': (
    outlined: PhosphorIconsRegular.squaresFour,
    filled: PhosphorIconsFill.squaresFour,
  ),
  'apps': (
    outlined: PhosphorIconsRegular.squaresFour,
    filled: PhosphorIconsFill.squaresFour,
  ),
  'widgets': (
    outlined: PhosphorIconsRegular.gridFour,
    filled: PhosphorIconsFill.gridFour,
  ),
  'layers': (
    outlined: PhosphorIconsRegular.stack,
    filled: PhosphorIconsFill.stack,
  ),
  'explore': (
    outlined: PhosphorIconsRegular.compass,
    filled: PhosphorIconsFill.compass,
  ),
  'list': (outlined: PhosphorIconsRegular.list, filled: PhosphorIconsFill.list),
  'grid_view': (
    outlined: PhosphorIconsRegular.gridFour,
    filled: PhosphorIconsFill.gridFour,
  ),
  'menu': (outlined: PhosphorIconsRegular.list, filled: PhosphorIconsFill.list),
  'more_horiz': (
    outlined: PhosphorIconsRegular.dotsThree,
    filled: PhosphorIconsFill.dotsThree,
  ),
  'arrow_forward': (
    outlined: PhosphorIconsRegular.arrowRight,
    filled: PhosphorIconsFill.arrowRight,
  ),
  'open_in_new': (
    outlined: PhosphorIconsRegular.arrowSquareOut,
    filled: PhosphorIconsFill.arrowSquareOut,
  ),
  'extension': (
    outlined: PhosphorIconsRegular.puzzlePiece,
    filled: PhosphorIconsFill.puzzlePiece,
  ),

  // 常见动作
  'add': (outlined: PhosphorIconsRegular.plus, filled: PhosphorIconsFill.plus),
  'edit': (
    outlined: PhosphorIconsRegular.pencilSimple,
    filled: PhosphorIconsFill.pencilSimple,
  ),
  'delete': (
    outlined: PhosphorIconsRegular.trash,
    filled: PhosphorIconsFill.trash,
  ),
  'search': (
    outlined: PhosphorIconsRegular.magnifyingGlass,
    filled: PhosphorIconsFill.magnifyingGlass,
  ),
  'filter': (
    outlined: PhosphorIconsRegular.funnel,
    filled: PhosphorIconsFill.funnel,
  ),
  'sort': (
    outlined: PhosphorIconsRegular.sortAscending,
    filled: PhosphorIconsFill.sortAscending,
  ),
  'refresh': (
    outlined: PhosphorIconsRegular.arrowClockwise,
    filled: PhosphorIconsFill.arrowClockwise,
  ),
  'sync': (
    outlined: PhosphorIconsRegular.arrowsClockwise,
    filled: PhosphorIconsFill.arrowsClockwise,
  ),
  'check': (
    outlined: PhosphorIconsRegular.check,
    filled: PhosphorIconsFill.check,
  ),
  'close': (outlined: PhosphorIconsRegular.x, filled: PhosphorIconsFill.x),
  'copy': (outlined: PhosphorIconsRegular.copy, filled: PhosphorIconsFill.copy),
  'share': (
    outlined: PhosphorIconsRegular.shareNetwork,
    filled: PhosphorIconsFill.shareNetwork,
  ),
  'download': (
    outlined: PhosphorIconsRegular.downloadSimple,
    filled: PhosphorIconsFill.downloadSimple,
  ),
  'upload': (
    outlined: PhosphorIconsRegular.uploadSimple,
    filled: PhosphorIconsFill.uploadSimple,
  ),
  'send': (
    outlined: PhosphorIconsRegular.paperPlaneTilt,
    filled: PhosphorIconsFill.paperPlaneTilt,
  ),
  'play': (outlined: PhosphorIconsRegular.play, filled: PhosphorIconsFill.play),
  'pause': (
    outlined: PhosphorIconsRegular.pauseCircle,
    filled: PhosphorIconsFill.pauseCircle,
  ),
  'restart': (
    outlined: PhosphorIconsRegular.arrowCounterClockwise,
    filled: PhosphorIconsFill.arrowCounterClockwise,
  ),
  'tune': (
    outlined: PhosphorIconsRegular.slidersHorizontal,
    filled: PhosphorIconsFill.slidersHorizontal,
  ),
  'settings': (
    outlined: PhosphorIconsRegular.gear,
    filled: PhosphorIconsFill.gear,
  ),

  // 时间与日程
  'calendar': (
    outlined: PhosphorIconsRegular.calendarBlank,
    filled: PhosphorIconsFill.calendarBlank,
  ),
  'event': (
    outlined: PhosphorIconsRegular.calendar,
    filled: PhosphorIconsFill.calendar,
  ),
  'today': (
    outlined: PhosphorIconsRegular.calendarCheck,
    filled: PhosphorIconsFill.calendarCheck,
  ),
  'schedule': (
    outlined: PhosphorIconsRegular.clock,
    filled: PhosphorIconsFill.clock,
  ),
  'timer': (
    outlined: PhosphorIconsRegular.timer,
    filled: PhosphorIconsFill.timer,
  ),
  'alarm': (
    outlined: PhosphorIconsRegular.alarm,
    filled: PhosphorIconsFill.alarm,
  ),
  'history': (
    outlined: PhosphorIconsRegular.clockCounterClockwise,
    filled: PhosphorIconsFill.clockCounterClockwise,
  ),

  // 校园与学习
  'school': (
    outlined: PhosphorIconsRegular.graduationCap,
    filled: PhosphorIconsFill.graduationCap,
  ),
  'book': (
    outlined: PhosphorIconsRegular.bookOpen,
    filled: PhosphorIconsFill.bookOpen,
  ),
  'article': (
    outlined: PhosphorIconsRegular.article,
    filled: PhosphorIconsFill.article,
  ),
  'local_library': (
    outlined: PhosphorIconsRegular.books,
    filled: PhosphorIconsFill.books,
  ),
  'assignment': (
    outlined: PhosphorIconsRegular.clipboardText,
    filled: PhosphorIconsFill.clipboardText,
  ),
  'calculate': (
    outlined: PhosphorIconsRegular.calculator,
    filled: PhosphorIconsFill.calculator,
  ),
  'science': (
    outlined: PhosphorIconsRegular.flask,
    filled: PhosphorIconsFill.flask,
  ),
  'translate': (
    outlined: PhosphorIconsRegular.translate,
    filled: PhosphorIconsFill.translate,
  ),
  'rate_review': (
    outlined: PhosphorIconsRegular.notePencil,
    filled: PhosphorIconsFill.notePencil,
  ),

  // 生活与设施
  'restaurant': (
    outlined: PhosphorIconsRegular.forkKnife,
    filled: PhosphorIconsFill.forkKnife,
  ),
  'coffee': (
    outlined: PhosphorIconsRegular.coffee,
    filled: PhosphorIconsFill.coffee,
  ),
  'storefront': (
    outlined: PhosphorIconsRegular.storefront,
    filled: PhosphorIconsFill.storefront,
  ),
  'shopping_bag': (
    outlined: PhosphorIconsRegular.shoppingBag,
    filled: PhosphorIconsFill.shoppingBag,
  ),
  'wallet': (
    outlined: PhosphorIconsRegular.wallet,
    filled: PhosphorIconsFill.wallet,
  ),
  'credit_card': (
    outlined: PhosphorIconsRegular.creditCard,
    filled: PhosphorIconsFill.creditCard,
  ),
  'receipt': (
    outlined: PhosphorIconsRegular.receipt,
    filled: PhosphorIconsFill.receipt,
  ),
  'event_seat': (
    outlined: PhosphorIconsRegular.armchair,
    filled: PhosphorIconsFill.armchair,
  ),
  'building': (
    outlined: PhosphorIconsRegular.buildings,
    filled: PhosphorIconsFill.buildings,
  ),
  'wifi': (
    outlined: PhosphorIconsRegular.wifiHigh,
    filled: PhosphorIconsFill.wifiHigh,
  ),
  'bolt': (
    outlined: PhosphorIconsRegular.lightning,
    filled: PhosphorIconsFill.lightning,
  ),

  // 通信与互动
  'forum': (
    outlined: PhosphorIconsRegular.chatsCircle,
    filled: PhosphorIconsFill.chatsCircle,
  ),
  'chat': (
    outlined: PhosphorIconsRegular.chatCircle,
    filled: PhosphorIconsFill.chatCircle,
  ),
  'mail': (
    outlined: PhosphorIconsRegular.envelope,
    filled: PhosphorIconsFill.envelope,
  ),
  'phone': (
    outlined: PhosphorIconsRegular.phone,
    filled: PhosphorIconsFill.phone,
  ),
  'notifications': (
    outlined: PhosphorIconsRegular.bell,
    filled: PhosphorIconsFill.bell,
  ),
  'person': (
    outlined: PhosphorIconsRegular.user,
    filled: PhosphorIconsFill.user,
  ),
  'group': (
    outlined: PhosphorIconsRegular.users,
    filled: PhosphorIconsFill.users,
  ),
  'bookmark': (
    outlined: PhosphorIconsRegular.bookmarkSimple,
    filled: PhosphorIconsFill.bookmarkSimple,
  ),
  'bookmark_outline': (
    outlined: PhosphorIconsRegular.bookmarkSimple,
    filled: PhosphorIconsRegular.bookmarkSimple,
  ),
  'star': (outlined: PhosphorIconsRegular.star, filled: PhosphorIconsFill.star),
  'star_outline': (
    outlined: PhosphorIconsRegular.star,
    filled: PhosphorIconsRegular.star,
  ),
  'favorite': (
    outlined: PhosphorIconsRegular.heart,
    filled: PhosphorIconsFill.heart,
  ),
  'favorite_border': (
    outlined: PhosphorIconsRegular.heart,
    filled: PhosphorIconsRegular.heart,
  ),
  'thumb_up': (
    outlined: PhosphorIconsRegular.thumbsUp,
    filled: PhosphorIconsFill.thumbsUp,
  ),

  // 文档、媒体与工具
  'description': (
    outlined: PhosphorIconsRegular.fileText,
    filled: PhosphorIconsFill.fileText,
  ),
  'folder': (
    outlined: PhosphorIconsRegular.folder,
    filled: PhosphorIconsFill.folder,
  ),
  'link': (outlined: PhosphorIconsRegular.link, filled: PhosphorIconsFill.link),
  'tag': (outlined: PhosphorIconsRegular.hash, filled: PhosphorIconsFill.hash),
  'label': (outlined: PhosphorIconsRegular.tag, filled: PhosphorIconsFill.tag),
  'code': (outlined: PhosphorIconsRegular.code, filled: PhosphorIconsFill.code),
  'terminal': (
    outlined: PhosphorIconsRegular.terminalWindow,
    filled: PhosphorIconsFill.terminalWindow,
  ),
  'palette': (
    outlined: PhosphorIconsRegular.palette,
    filled: PhosphorIconsFill.palette,
  ),
  'brush': (
    outlined: PhosphorIconsRegular.paintBrush,
    filled: PhosphorIconsFill.paintBrush,
  ),
  'sparkles': (
    outlined: PhosphorIconsRegular.sparkle,
    filled: PhosphorIconsFill.sparkle,
  ),
  'qr_code': (
    outlined: PhosphorIconsRegular.qrCode,
    filled: PhosphorIconsFill.qrCode,
  ),
  'photo': (
    outlined: PhosphorIconsRegular.image,
    filled: PhosphorIconsFill.image,
  ),
  'videocam': (
    outlined: PhosphorIconsRegular.videoCamera,
    filled: PhosphorIconsFill.videoCamera,
  ),
  'music_note': (
    outlined: PhosphorIconsRegular.musicNote,
    filled: PhosphorIconsFill.musicNote,
  ),
  'cloud': (
    outlined: PhosphorIconsRegular.cloud,
    filled: PhosphorIconsFill.cloud,
  ),
  'wb_sunny': (
    outlined: PhosphorIconsRegular.sun,
    filled: PhosphorIconsFill.sun,
  ),

  // 位置与出行
  'map': (
    outlined: PhosphorIconsRegular.mapTrifold,
    filled: PhosphorIconsFill.mapTrifold,
  ),
  'location': (
    outlined: PhosphorIconsRegular.mapPin,
    filled: PhosphorIconsFill.mapPin,
  ),
  'pin': (
    outlined: PhosphorIconsRegular.pushPin,
    filled: PhosphorIconsFill.pushPin,
  ),
  'radar': (
    outlined: PhosphorIconsRegular.broadcast,
    filled: PhosphorIconsFill.broadcast,
  ),
  'directions_bus': (
    outlined: PhosphorIconsRegular.bus,
    filled: PhosphorIconsFill.bus,
  ),
  'directions_walk': (
    outlined: PhosphorIconsRegular.personSimpleWalk,
    filled: PhosphorIconsFill.personSimpleWalk,
  ),

  // 状态与安全
  'info': (outlined: PhosphorIconsRegular.info, filled: PhosphorIconsFill.info),
  'warning': (
    outlined: PhosphorIconsRegular.warning,
    filled: PhosphorIconsFill.warning,
  ),
  'help': (
    outlined: PhosphorIconsRegular.question,
    filled: PhosphorIconsFill.question,
  ),
  'feedback': (
    outlined: PhosphorIconsRegular.chatCenteredText,
    filled: PhosphorIconsFill.chatCenteredText,
  ),
  'bug_report': (
    outlined: PhosphorIconsRegular.bug,
    filled: PhosphorIconsFill.bug,
  ),
  'visibility': (
    outlined: PhosphorIconsRegular.eye,
    filled: PhosphorIconsFill.eye,
  ),
  'lock': (outlined: PhosphorIconsRegular.lock, filled: PhosphorIconsFill.lock),
  'key': (outlined: PhosphorIconsRegular.key, filled: PhosphorIconsFill.key),
  'shield': (
    outlined: PhosphorIconsRegular.shield,
    filled: PhosphorIconsFill.shield,
  ),
  'logout': (
    outlined: PhosphorIconsRegular.signOut,
    filled: PhosphorIconsFill.signOut,
  ),
  'trending_up': (
    outlined: PhosphorIconsRegular.trendUp,
    filled: PhosphorIconsFill.trendUp,
  ),
  'analytics': (
    outlined: PhosphorIconsRegular.chartBar,
    filled: PhosphorIconsFill.chartBar,
  ),
};

/// 返回指定图标名的（线框态, 填充态）组合；未知图标回退为扩展图标。
({IconData outlined, IconData filled}) extIconPair(String? name) {
  final key = (name ?? '').trim();
  return kExtIconRegistry[key] ??
      (
        outlined: PhosphorIconsRegular.puzzlePiece,
        filled: PhosphorIconsFill.puzzlePiece,
      );
}

/// 返回指定图标名的线框态图标；未知图标回退为扩展图标。
IconData extIconOutlined(String? name) => extIconPair(name).outlined;
