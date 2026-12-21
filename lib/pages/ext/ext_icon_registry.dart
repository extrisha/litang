import 'package:flutter/material.dart';

/// 扩展系统统一图标映射表（与 `lib/data/ext/ext_icons.dart` 中的 `kExtAllowedIcons` 严格对齐）。
const Map<String, ({IconData outlined, IconData filled})>
kExtIconRegistry = <String, ({IconData outlined, IconData filled})>{
  // 导航与结构
  'home': (outlined: Icons.home_outlined, filled: Icons.home_rounded),
  'dashboard': (
    outlined: Icons.dashboard_outlined,
    filled: Icons.dashboard_rounded,
  ),
  'apps': (outlined: Icons.apps_outlined, filled: Icons.apps_rounded),
  'widgets': (outlined: Icons.widgets_outlined, filled: Icons.widgets_rounded),
  'layers': (outlined: Icons.layers_outlined, filled: Icons.layers_rounded),
  'explore': (outlined: Icons.explore_outlined, filled: Icons.explore_rounded),
  'list': (outlined: Icons.list_rounded, filled: Icons.list_rounded),
  'grid_view': (
    outlined: Icons.grid_view_outlined,
    filled: Icons.grid_view_rounded,
  ),
  'menu': (outlined: Icons.menu_rounded, filled: Icons.menu_rounded),
  'more_horiz': (
    outlined: Icons.more_horiz_rounded,
    filled: Icons.more_horiz_rounded,
  ),
  'arrow_forward': (
    outlined: Icons.arrow_forward_rounded,
    filled: Icons.arrow_forward_rounded,
  ),
  'open_in_new': (
    outlined: Icons.open_in_new_rounded,
    filled: Icons.open_in_new_rounded,
  ),
  'extension': (
    outlined: Icons.extension_outlined,
    filled: Icons.extension_rounded,
  ),

  // 常见动作
  'add': (outlined: Icons.add_rounded, filled: Icons.add_rounded),
  'edit': (outlined: Icons.edit_outlined, filled: Icons.edit_rounded),
  'delete': (outlined: Icons.delete_outline, filled: Icons.delete_rounded),
  'search': (outlined: Icons.search_rounded, filled: Icons.search_rounded),
  'filter': (
    outlined: Icons.filter_list_rounded,
    filled: Icons.filter_list_rounded,
  ),
  'sort': (outlined: Icons.sort_rounded, filled: Icons.sort_rounded),
  'refresh': (outlined: Icons.refresh_rounded, filled: Icons.refresh_rounded),
  'sync': (outlined: Icons.sync_rounded, filled: Icons.sync_rounded),
  'check': (outlined: Icons.check_rounded, filled: Icons.check_rounded),
  'close': (outlined: Icons.close_rounded, filled: Icons.close_rounded),
  'copy': (outlined: Icons.copy_outlined, filled: Icons.copy_rounded),
  'share': (outlined: Icons.share_outlined, filled: Icons.share_rounded),
  'download': (
    outlined: Icons.download_outlined,
    filled: Icons.download_rounded,
  ),
  'upload': (outlined: Icons.upload_outlined, filled: Icons.upload_rounded),
  'send': (outlined: Icons.send_outlined, filled: Icons.send_rounded),
  'play': (
    outlined: Icons.play_arrow_outlined,
    filled: Icons.play_arrow_rounded,
  ),
  'pause': (
    outlined: Icons.pause_circle_outline_rounded,
    filled: Icons.pause_circle_rounded,
  ),
  'restart': (
    outlined: Icons.restart_alt_rounded,
    filled: Icons.restart_alt_rounded,
  ),
  'tune': (outlined: Icons.tune_rounded, filled: Icons.tune_rounded),
  'settings': (
    outlined: Icons.settings_outlined,
    filled: Icons.settings_rounded,
  ),

  // 时间与日程
  'calendar': (
    outlined: Icons.calendar_today_outlined,
    filled: Icons.calendar_today_rounded,
  ),
  'event': (outlined: Icons.event_outlined, filled: Icons.event_rounded),
  'today': (outlined: Icons.today_outlined, filled: Icons.today_rounded),
  'schedule': (
    outlined: Icons.schedule_outlined,
    filled: Icons.schedule_rounded,
  ),
  'timer': (outlined: Icons.timer_outlined, filled: Icons.timer_rounded),
  'alarm': (outlined: Icons.alarm_outlined, filled: Icons.alarm_rounded),
  'history': (outlined: Icons.history_rounded, filled: Icons.history_rounded),

  // 校园与学习
  'school': (outlined: Icons.school_outlined, filled: Icons.school_rounded),
  'book': (outlined: Icons.menu_book_outlined, filled: Icons.menu_book_rounded),
  'article': (outlined: Icons.article_outlined, filled: Icons.article_rounded),
  'local_library': (
    outlined: Icons.local_library_outlined,
    filled: Icons.local_library_rounded,
  ),
  'assignment': (
    outlined: Icons.assignment_outlined,
    filled: Icons.assignment_rounded,
  ),
  'calculate': (
    outlined: Icons.calculate_outlined,
    filled: Icons.calculate_rounded,
  ),
  'science': (outlined: Icons.science_outlined, filled: Icons.science_rounded),
  'translate': (
    outlined: Icons.translate_rounded,
    filled: Icons.translate_rounded,
  ),
  'rate_review': (
    outlined: Icons.rate_review_outlined,
    filled: Icons.rate_review_rounded,
  ),

  // 生活与设施
  'restaurant': (
    outlined: Icons.restaurant_outlined,
    filled: Icons.restaurant_rounded,
  ),
  'coffee': (outlined: Icons.coffee_outlined, filled: Icons.coffee_rounded),
  'storefront': (
    outlined: Icons.storefront_outlined,
    filled: Icons.storefront_rounded,
  ),
  'shopping_bag': (
    outlined: Icons.shopping_bag_outlined,
    filled: Icons.shopping_bag_rounded,
  ),
  'wallet': (
    outlined: Icons.account_balance_wallet_outlined,
    filled: Icons.account_balance_wallet_rounded,
  ),
  'credit_card': (
    outlined: Icons.credit_card_outlined,
    filled: Icons.credit_card_rounded,
  ),
  'receipt': (
    outlined: Icons.receipt_long_outlined,
    filled: Icons.receipt_long_rounded,
  ),
  'event_seat': (
    outlined: Icons.event_seat_outlined,
    filled: Icons.event_seat_rounded,
  ),
  'building': (
    outlined: Icons.apartment_outlined,
    filled: Icons.apartment_rounded,
  ),
  'wifi': (outlined: Icons.wifi_rounded, filled: Icons.wifi_rounded),
  'bolt': (outlined: Icons.bolt_outlined, filled: Icons.bolt_rounded),

  // 通信与互动
  'forum': (outlined: Icons.forum_outlined, filled: Icons.forum_rounded),
  'chat': (
    outlined: Icons.chat_bubble_outline_rounded,
    filled: Icons.chat_bubble_rounded,
  ),
  'mail': (outlined: Icons.mail_outline_rounded, filled: Icons.mail_rounded),
  'phone': (outlined: Icons.phone_outlined, filled: Icons.phone_rounded),
  'notifications': (
    outlined: Icons.notifications_outlined,
    filled: Icons.notifications_rounded,
  ),
  'person': (
    outlined: Icons.person_outline_rounded,
    filled: Icons.person_rounded,
  ),
  'group': (outlined: Icons.group_outlined, filled: Icons.group_rounded),
  'bookmark': (
    outlined: Icons.bookmark_outline_rounded,
    filled: Icons.bookmark_rounded,
  ),
  'bookmark_outline': (
    outlined: Icons.bookmark_border_rounded,
    filled: Icons.bookmark_border_rounded,
  ),
  'star': (outlined: Icons.star_outline_rounded, filled: Icons.star_rounded),
  'star_outline': (
    outlined: Icons.star_outline_rounded,
    filled: Icons.star_outline_rounded,
  ),
  'favorite': (
    outlined: Icons.favorite_border_rounded,
    filled: Icons.favorite_rounded,
  ),
  'favorite_border': (
    outlined: Icons.favorite_border_rounded,
    filled: Icons.favorite_border_rounded,
  ),
  'thumb_up': (
    outlined: Icons.thumb_up_outlined,
    filled: Icons.thumb_up_rounded,
  ),

  // 文档、媒体与工具
  'description': (
    outlined: Icons.description_outlined,
    filled: Icons.description_rounded,
  ),
  'folder': (outlined: Icons.folder_outlined, filled: Icons.folder_rounded),
  'link': (outlined: Icons.link_rounded, filled: Icons.link_rounded),
  'tag': (outlined: Icons.tag_rounded, filled: Icons.tag_rounded),
  'label': (outlined: Icons.label_outline_rounded, filled: Icons.label_rounded),
  'code': (outlined: Icons.code_rounded, filled: Icons.code_rounded),
  'terminal': (
    outlined: Icons.terminal_rounded,
    filled: Icons.terminal_rounded,
  ),
  'palette': (outlined: Icons.palette_outlined, filled: Icons.palette_rounded),
  'brush': (outlined: Icons.brush_outlined, filled: Icons.brush_rounded),
  'sparkles': (
    outlined: Icons.auto_awesome_outlined,
    filled: Icons.auto_awesome_rounded,
  ),
  'qr_code': (
    outlined: Icons.qr_code_2_outlined,
    filled: Icons.qr_code_2_rounded,
  ),
  'photo': (outlined: Icons.photo_outlined, filled: Icons.photo_rounded),
  'videocam': (
    outlined: Icons.videocam_outlined,
    filled: Icons.videocam_rounded,
  ),
  'music_note': (
    outlined: Icons.music_note_outlined,
    filled: Icons.music_note_rounded,
  ),
  'cloud': (outlined: Icons.cloud_outlined, filled: Icons.cloud_rounded),
  'wb_sunny': (
    outlined: Icons.wb_sunny_outlined,
    filled: Icons.wb_sunny_rounded,
  ),

  // 位置与出行
  'map': (outlined: Icons.map_outlined, filled: Icons.map_rounded),
  'location': (
    outlined: Icons.location_on_outlined,
    filled: Icons.location_on_rounded,
  ),
  'pin': (outlined: Icons.pin_outlined, filled: Icons.pin_rounded),
  'radar': (outlined: Icons.radar_rounded, filled: Icons.radar_rounded),
  'directions_bus': (
    outlined: Icons.directions_bus_outlined,
    filled: Icons.directions_bus_rounded,
  ),
  'directions_walk': (
    outlined: Icons.directions_walk_rounded,
    filled: Icons.directions_walk_rounded,
  ),

  // 状态与安全
  'info': (outlined: Icons.info_outline_rounded, filled: Icons.info_rounded),
  'warning': (
    outlined: Icons.warning_amber_rounded,
    filled: Icons.warning_rounded,
  ),
  'help': (outlined: Icons.help_outline_rounded, filled: Icons.help_rounded),
  'feedback': (
    outlined: Icons.feedback_outlined,
    filled: Icons.feedback_rounded,
  ),
  'bug_report': (
    outlined: Icons.bug_report_outlined,
    filled: Icons.bug_report_rounded,
  ),
  'visibility': (
    outlined: Icons.visibility_outlined,
    filled: Icons.visibility_rounded,
  ),
  'lock': (outlined: Icons.lock_outline_rounded, filled: Icons.lock_rounded),
  'key': (outlined: Icons.key_outlined, filled: Icons.key_rounded),
  'shield': (outlined: Icons.shield_outlined, filled: Icons.shield_rounded),
  'logout': (outlined: Icons.logout_rounded, filled: Icons.logout_rounded),
  'trending_up': (
    outlined: Icons.trending_up_rounded,
    filled: Icons.trending_up_rounded,
  ),
  'analytics': (
    outlined: Icons.analytics_outlined,
    filled: Icons.analytics_rounded,
  ),
};

/// 返回指定图标名的（线框态, 填充态）组合；未知图标回退为扩展图标。
({IconData outlined, IconData filled}) extIconPair(String? name) {
  final key = (name ?? '').trim();
  return kExtIconRegistry[key] ??
      (outlined: Icons.extension_outlined, filled: Icons.extension_rounded);
}

/// 返回指定图标名的线框态图标；未知图标回退为扩展图标。
IconData extIconOutlined(String? name) => extIconPair(name).outlined;
