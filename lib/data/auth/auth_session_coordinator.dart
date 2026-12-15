import 'package:flutter/foundation.dart';

import '../../services/dorm_electricity_service.dart';
import '../../services/ext/ext_host.dart';
import '../../services/reminder_service.dart';
import '../chaoxing/chaoxing_auth.dart';
import '../jwc/academic_repository.dart';
import '../jwc/course_repository.dart';
import '../jwc/grade_repository.dart';
import '../jwc/rank_repository.dart';
import '../lms/tronclass_auth.dart';
import 'jwgl_auth.dart';
import 'xuegong_auth.dart';

class AuthCleanupReport {
  AuthCleanupReport({required this.failedSteps});

  final List<String> failedSteps;

  bool get allSucceeded => failedSteps.isEmpty;
}

/// 账号边界上的清理按顺序执行，单个子系统失败不阻断后续步骤。
class AuthSessionCoordinator {
  static int _coordinationGeneration = 0;

  @visibleForTesting
  static Map<String, Future<void> Function()>? cleanupOverrides;

  static Future<void> _clean(
    List<String> failedSteps,
    String label,
    Future<void> Function() clean,
  ) async {
    try {
      await (cleanupOverrides?[label] ?? clean)();
    } catch (e) {
      debugPrint('[AuthCoordinator] $label 清理失败: ${e.runtimeType}');
      failedSteps.add(label);
    }
  }

  static Future<AuthCleanupReport> logout({
    JwglAuth? auth,
    String? previousAccount,
  }) async {
    final coordGen = ++_coordinationGeneration;
    final activeAuth = auth ?? JwglAuth.instance;
    var generation = activeAuth.generation;
    var account = activeAuth.activeAccount;
    final username = previousAccount ?? activeAuth.activeAccount;
    final failedSteps = <String>[];
    if (coordGen != _coordinationGeneration ||
        generation != activeAuth.generation ||
        account != activeAuth.activeAccount) {
      return AuthCleanupReport(failedSteps: failedSteps);
    }
    final logout = _clean(failedSteps, '教务凭证', () {
      // 真实退出的目标始终是空账号，不能把同步监听器提交的新账号当成目标。
      account = '';
      return activeAuth.logout();
    });
    // logout 在首次 await 前提交退出；持久化期间的新登录不能成为清理目标。
    generation = activeAuth.generation;
    await logout;
    final steps = <String, Future<void> Function()>{
      '课表': () => CourseRepository.clear(username: username),
      '成绩': () => GradeRepository.clear(),
      '学业': () => AcademicRepository.clear(),
      '排名': () => RankRepository.clear(),
      '学工': () => XuegongAuth.instance.clear(),
      '畅课': () => TronclassAuth.instance.clear(),
      '电费': () => DormElectricityCache.clear(username: username),
      '提醒': () => ReminderService.instance.clearAll(),
      // 学习通是独立账号，退出教务时必须一起清，否则下一个人会看到上一个人的课程。
      '超星': () => ChaoxingAuth.instance.logout(),
      'ExtHost': () => ExtHost.instance.onAccountChanged(
        loggedIn: false,
        studentId: '',
        clearAccountData: true,
      ),
    };
    for (final step in steps.entries) {
      if (coordGen != _coordinationGeneration ||
          generation != activeAuth.generation ||
          account != activeAuth.activeAccount) {
        break;
      }
      await _clean(failedSteps, step.key, step.value);
    }
    return AuthCleanupReport(failedSteps: failedSteps);
  }

  static Future<AuthCleanupReport> onLoginSucceeded({
    required String previousAccount,
    required String currentAccount,
    JwglAuth? auth,
  }) async {
    final coordGen = ++_coordinationGeneration;
    final activeAuth = auth ?? JwglAuth.instance;
    final generation = activeAuth.generation;
    final failedSteps = <String>[];
    final accountChanged =
        previousAccount.isNotEmpty && previousAccount != currentAccount;
    final steps = <String, Future<void> Function()>{
      '成绩': () => GradeRepository.clear(),
      '学业': () => AcademicRepository.clear(),
      if (accountChanged) ...{
        '课表': () => CourseRepository.clear(username: previousAccount),
        '排名': () => RankRepository.clear(),
        '学工': () => XuegongAuth.instance.clear(),
        '畅课': () => TronclassAuth.instance.clear(),
        '电费': () => DormElectricityCache.clear(username: previousAccount),
        '提醒': () => ReminderService.instance.clearAll(),
        '超星': () => ChaoxingAuth.instance.logout(),
      },
      'ExtHost': () => ExtHost.instance.onAccountChanged(
        loggedIn: true,
        studentId: currentAccount,
        clearAccountData: accountChanged,
      ),
    };
    for (final step in steps.entries) {
      if (coordGen != _coordinationGeneration ||
          generation != activeAuth.generation ||
          activeAuth.activeAccount != currentAccount) {
        break;
      }
      await _clean(failedSteps, step.key, step.value);
    }
    return AuthCleanupReport(failedSteps: failedSteps);
  }
}
