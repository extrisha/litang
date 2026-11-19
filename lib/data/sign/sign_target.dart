import '../chaoxing/chaoxing_client.dart';
import '../lms/rollcall_model.dart';

/// 签到的**类型**。
///
/// 一网畅学原来靠在 `Rollcall` 上写了四个判定（`isNumberRollcall` /
/// `isRadarRollcall` / `isQrRollcall` / `isSelfRollcall`），学习通又在页面里
/// 分了「拍照 / 扫码」两个通道，按钮文案还各自写了一遍。现在这些判断和文案
/// 只在这个枚举里存在一次：卡片显示什么、按钮能不能点、点了走哪条路，都看它。
enum SignKind {
  number('输入口令'),
  qr('扫码签到'),
  radar('雷达签到'),
  selfRegistration('自主签到'),

  /// 学习通签到：类型由服务端活动决定，点进去还要选「拍照 / 扫码」通道。
  photo('去签到'),

  /// 服务端没给类型：弹一层让用户自己选口令 / 扫码 / 网页。
  unknown('去签到');

  const SignKind(this.actionLabel);

  /// 按钮上的文案（已签到 / 已结束另算，见 [SignTarget.actionLabel]）
  final String actionLabel;
}

/// 签到来自哪个系统。两套的请求、cookie、返回值都不一样，所以必须分开。
enum SignSource {
  lms('一网畅学'),
  chaoxing('学习通');

  const SignSource(this.label);

  /// 卡片左上角徽标上的文字
  final String label;
}

/// 一条待签到的统一描述。
///
/// 卡片只认这个类型，不再分别认识 `Rollcall` 和 `ChaoxingActivity`——两套模型
/// 的字段名不一样（`typeLabel` / `timeText` / `name`），以前卡片里要写两条
/// 几乎一样的构建函数。
sealed class SignTarget {
  const SignTarget({
    required this.source,
    required this.kind,
    required this.courseName,
    required this.detail,
    required this.signed,
    required this.expired,
  });

  final SignSource source;
  final SignKind kind;
  final String courseName;

  /// 卡片第二行：类型 + 时间 / 活动名，由各自工厂拼好
  final String detail;

  final bool signed;
  final bool expired;

  /// 能不能点：已签到 / 已结束一律不给按钮，避免点了没反应或重复提交
  bool get canSign => !signed && !expired;

  String get actionLabel {
    if (signed) return '已签到';
    if (expired) return '已结束';
    return kind.actionLabel;
  }

  String get sourceLabel => source.label;

  /// 一网畅学签到
  static SignTarget fromRollcall(Rollcall rollcall) => LmsSignTarget(rollcall);

  /// 学习通签到
  static SignTarget fromActivity(ChaoxingActivity activity) =>
      ChaoxingSignTarget(activity);
}

final class LmsSignTarget extends SignTarget {
  LmsSignTarget(this.rollcall)
    : super(
        source: SignSource.lms,
        kind: _kindOf(rollcall),
        courseName: rollcall.courseName,
        detail:
            '${rollcall.typeLabel}'
            '${rollcall.timeText.isEmpty ? '' : ' · ${rollcall.timeText}'}',
        signed: rollcall.isSigned,
        expired: rollcall.isExpired,
      );

  final Rollcall rollcall;

  /// 顺序有讲究：先认「自主签到」，再认口令 / 雷达 / 二维码。
  /// 原来这段散在页面的 `_signAction` 里，现在归属类型本身。
  static SignKind _kindOf(Rollcall rollcall) {
    if (rollcall.isSelfRollcall) return SignKind.selfRegistration;
    if (rollcall.isNumberRollcall) return SignKind.number;
    if (rollcall.isRadarRollcall) return SignKind.radar;
    if (rollcall.isQrRollcall) return SignKind.qr;
    return SignKind.unknown;
  }
}

final class ChaoxingSignTarget extends SignTarget {
  ChaoxingSignTarget(this.activity)
    : super(
        source: SignSource.chaoxing,
        kind: _kindOf(activity),
        courseName: activity.courseName,
        detail: '${activity.typeLabel} · ${activity.name}',
        signed: false,
        expired: false,
      );

  final ChaoxingActivity activity;

  /// `otherId == '2'` 直接走扫码；`'5'` 走口令输入；其它已识别类型按详情分流；
  /// 缺 `otherId`（如旧缓存）保留 `unknown` 兜底弹窗。
  static SignKind _kindOf(ChaoxingActivity activity) {
    if (activity.isQrSign) return SignKind.qr;
    if (activity.otherId == '5') return SignKind.number;
    if (activity.otherId.isNotEmpty) return SignKind.photo;
    return SignKind.unknown;
  }
}

/// 类型判定给测试用（卡片和页面都只走 [SignTarget]）
SignKind signKindOfRollcall(Rollcall rollcall) =>
    LmsSignTarget._kindOf(rollcall);
