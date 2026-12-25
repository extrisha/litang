part of '../ext_native_ui_models.dart';

/// 顶层原生页面描述。
@immutable
class ExtNativePageSpec {
  const ExtNativePageSpec({
    this.title = '',
    this.headerActions = const <ExtNativeAction>[],
    this.segmented,
    this.searchBar,
    this.filterBar,
    this.refreshable = false,
    this.refreshActionId,
    this.loading = false,
    this.loadingText,
    this.error,
    this.retryActionId,
    this.display = const ExtNativeDisplaySpec(),
    this.blocks = const <ExtNativeBlock>[],
    this.footer,
  });

  final String title;
  final List<ExtNativeAction> headerActions;
  final ExtNativeSegmented? segmented;
  final ExtNativeSearchBar? searchBar;
  final ExtNativeFilterBar? filterBar;
  final bool refreshable;
  final String? refreshActionId;
  final bool loading;
  final String? loadingText;
  final String? error;
  final String? retryActionId;
  final ExtNativeDisplaySpec display;
  final List<ExtNativeBlock> blocks;
  final ExtNativeFooter? footer;

  static ExtNativePageSpec fromJson(Object? raw) {
    if (raw is! Map) {
      throw const ExtException.parse('原生页面描述格式错误');
    }
    final m = _asStringMap(raw);
    return ExtNativePageSpec(
      title: _str(m['title']),
      headerActions: ExtNativeAction.parseList(m['headerActions'], max: 4),
      segmented: ExtNativeSegmented.tryFromJson(m['segmented']),
      searchBar: ExtNativeSearchBar.tryFromJson(m['searchBar']),
      filterBar: ExtNativeFilterBar.tryFromJson(m['filterBar']),
      refreshable: m['refreshable'] == true,
      refreshActionId: _optStr(m['refreshActionId']),
      loading: m['loading'] == true,
      loadingText: _optStr(m['loadingText']),
      error: _optStr(m['error']),
      retryActionId: _optStr(m['retryActionId']),
      display: ExtNativeDisplaySpec.fromJson(m['display']),
      blocks: ExtNativeBlock.parseList(m['blocks']),
      footer: ExtNativeFooter.tryFromJson(m['footer']),
    );
  }
}

/// 原生二级详情页描述（`ui.openDetail`）。
@immutable
class ExtNativeDetailSpec {
  const ExtNativeDetailSpec({
    this.id = '',
    required this.title,
    this.headerActions = const <ExtNativeAction>[],
    this.segmented,
    this.searchBar,
    this.filterBar,
    this.loading = false,
    this.error,
    this.retryActionId,
    this.display = const ExtNativeDisplaySpec(),
    this.blocks = const <ExtNativeBlock>[],
    this.bottomActions = const <ExtNativeAction>[],
  });

  final String id;
  final String title;
  final List<ExtNativeAction> headerActions;
  final ExtNativeSegmented? segmented;
  final ExtNativeSearchBar? searchBar;
  final ExtNativeFilterBar? filterBar;
  final bool loading;
  final String? error;
  final String? retryActionId;
  final ExtNativeDisplaySpec display;
  final List<ExtNativeBlock> blocks;
  final List<ExtNativeAction> bottomActions;

  static ExtNativeDetailSpec fromJson(Object? raw) {
    if (raw is! Map) {
      throw const ExtException.parse('原生详情页描述格式错误');
    }
    final m = _asStringMap(raw);
    final title = _str(m['title']);
    return ExtNativeDetailSpec(
      id: _str(m['id']),
      title: title.isEmpty ? '详情' : title,
      headerActions: ExtNativeAction.parseList(m['headerActions'], max: 4),
      segmented: ExtNativeSegmented.tryFromJson(m['segmented']),
      searchBar: ExtNativeSearchBar.tryFromJson(m['searchBar']),
      filterBar: ExtNativeFilterBar.tryFromJson(m['filterBar']),
      loading: m['loading'] == true,
      error: _optStr(m['error']),
      retryActionId: _optStr(m['retryActionId']),
      display: ExtNativeDisplaySpec.fromJson(m['display']),
      blocks: ExtNativeBlock.parseList(m['blocks']),
      bottomActions: ExtNativeAction.parseList(m['bottomActions'], max: 4),
    );
  }
}

/// 原生半屏浮层描述（`ui.openSheet`）。
@immutable
class ExtNativeSheetSpec {
  const ExtNativeSheetSpec({
    this.id = '',
    required this.title,
    this.searchBar,
    this.segmented,
    this.notice,
    this.loading = false,
    this.loadingText,
    this.display = const ExtNativeDisplaySpec(),
    this.blocks = const <ExtNativeBlock>[],
    this.footerActions = const <ExtNativeAction>[],
  });

  final String id;
  final String title;
  final ExtNativeSearchBar? searchBar;
  final ExtNativeSegmented? segmented;
  final ExtNativeBannerBlock? notice;
  final bool loading;
  final String? loadingText;
  final ExtNativeDisplaySpec display;
  final List<ExtNativeBlock> blocks;
  final List<ExtNativeAction> footerActions;

  static ExtNativeSheetSpec fromJson(Object? raw) {
    if (raw is! Map) {
      throw const ExtException.parse('原生浮层描述格式错误');
    }
    final m = _asStringMap(raw);
    final title = _str(m['title']);
    ExtNativeBannerBlock? notice;
    final rawNotice = m['notice'];
    if (rawNotice is Map) {
      final noticeMap = _asStringMap(rawNotice);
      final msg = _str(noticeMap['message']);
      if (msg.isNotEmpty) {
        notice = ExtNativeBannerBlock(
          title: _optStr(noticeMap['title']),
          message: msg,
          tone: ExtNativeTone.parse(
            noticeMap['tone'],
            fallback: ExtNativeTone.info,
          ),
          action: ExtNativeAction.tryFromJson(noticeMap['action']),
        );
      }
    }
    return ExtNativeSheetSpec(
      id: _str(m['id']),
      title: title.isEmpty ? '操作' : title,
      searchBar: ExtNativeSearchBar.tryFromJson(m['searchBar']),
      segmented: ExtNativeSegmented.tryFromJson(m['segmented']),
      notice: notice,
      loading: m['loading'] == true,
      loadingText: _optStr(m['loadingText']),
      display: ExtNativeDisplaySpec.fromJson(m['display']),
      blocks: ExtNativeBlock.parseList(m['blocks']),
      footerActions: ExtNativeAction.parseList(m['footerActions'], max: 4),
    );
  }
}

/// 单个扩展的原生声明式界面运行时状态。
@immutable
class ExtNativeUiState {
  const ExtNativeUiState({
    this.slots = const <String, ExtNativePageSpec>{},
    this.detail,
    this.sheet,
    this.webPageTitle,
  });

  final Map<String, ExtNativePageSpec> slots;
  final ExtNativeDetailSpec? detail;
  final ExtNativeSheetSpec? sheet;
  final String? webPageTitle;

  ExtNativePageSpec? pageForSlot(String slot) => slots[slot];

  static const Object _sentinel = Object();

  ExtNativeUiState copyWith({
    Map<String, ExtNativePageSpec>? slots,
    Object? detail = _sentinel,
    Object? sheet = _sentinel,
    Object? webPageTitle = _sentinel,
  }) {
    return ExtNativeUiState(
      slots: slots ?? this.slots,
      detail: identical(detail, _sentinel)
          ? this.detail
          : detail as ExtNativeDetailSpec?,
      sheet: identical(sheet, _sentinel)
          ? this.sheet
          : sheet as ExtNativeSheetSpec?,
      webPageTitle: identical(webPageTitle, _sentinel)
          ? this.webPageTitle
          : webPageTitle as String?,
    );
  }
}
