import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/auth/auth_session_coordinator.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';

const _logoutSteps = [
  '教务凭证',
  '课表',
  '成绩',
  '学业',
  '排名',
  '学工',
  '畅课',
  '电费',
  '提醒',
  '超星',
  'ExtHost',
];
const _switchSteps = [
  '成绩',
  '学业',
  '课表',
  '排名',
  '学工',
  '畅课',
  '电费',
  '提醒',
  '超星',
  'ExtHost',
];
const _sameAccountSteps = ['成绩', '学业', 'ExtHost'];

class _Store extends SessionStore {
  int clears = 0;

  @override
  Future<void> clear() async {
    clears++;
  }
}

class _Auth implements JwglAuth {
  _Auth(this.activeAccount);

  @override
  String activeAccount;

  @override
  int generation = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<AuthCleanupReport> _onLoginSucceeded({
  required String previousAccount,
  required String currentAccount,
  JwglAuth? auth,
}) => AuthSessionCoordinator.onLoginSucceeded(
  previousAccount: previousAccount,
  currentAccount: currentAccount,
  auth: auth ?? _Auth(currentAccount),
);

void main() {
  late List<String> calls;

  setUp(() {
    calls = [];
    AuthSessionCoordinator.cleanupOverrides = {
      for (final label in _logoutSteps)
        label: () async {
          calls.add(label);
        },
    };
  });

  tearDown(() {
    AuthSessionCoordinator.cleanupOverrides = null;
  });

  for (final replacement in ['B', 'A', 'logout']) {
    test('A 登录清理在途时被 $replacement 取代后不再清理或通知', () async {
      final auth = _Auth('A');
      final gate = Completer<void>();
      var first = true;
      AuthSessionCoordinator.cleanupOverrides!['成绩'] = () async {
        calls.add('成绩');
        if (first) {
          first = false;
          await gate.future;
        }
      };
      final oldOperation = _onLoginSucceeded(
        previousAccount: 'old',
        currentAccount: 'A',
        auth: auth,
      );
      await Future<void>.value();
      expect(calls, ['成绩']);
      calls.clear();

      if (replacement == 'logout') {
        auth.activeAccount = '';
        auth.generation++;
        await AuthSessionCoordinator.logout(auth: auth, previousAccount: 'A');
        expect(calls, _logoutSteps);
      } else {
        // 同号调用保持 auth.generation，单独验证协调器的跨调用代次。
        if (replacement != 'A') {
          auth.activeAccount = replacement;
          auth.generation++;
        }
        await _onLoginSucceeded(
          previousAccount: 'A',
          currentAccount: replacement,
          auth: auth,
        );
        expect(calls, replacement == 'A' ? _sameAccountSteps : _switchSteps);
      }
      final replacementCalls = List<String>.of(calls);
      gate.complete();
      await oldOperation;
      expect(calls, replacementCalls, reason: '旧 A 不得继续清理或发送 ExtHost 事件');
      expect(calls.where((label) => label == 'ExtHost'), hasLength(1));
    });
  }

  test('退出清理在途时被 B 登录取代，不发送过时退出通知', () async {
    final auth = _Auth('');
    final gate = Completer<void>();
    AuthSessionCoordinator.cleanupOverrides!['教务凭证'] = () async {
      calls.add('教务凭证');
      await gate.future;
    };
    final oldLogout = AuthSessionCoordinator.logout(
      auth: auth,
      previousAccount: 'A',
    );
    await Future<void>.value();
    expect(calls, ['教务凭证']);
    calls.clear();
    auth.activeAccount = 'B';
    auth.generation++;
    await _onLoginSucceeded(
      previousAccount: 'A',
      currentAccount: 'B',
      auth: auth,
    );
    expect(calls, _switchSteps);
    gate.complete();
    await oldLogout;
    expect(calls, _switchSteps);
  });

  for (final account in ['B', '']) {
    test('认证直接切换为 "$account" 时旧登录清理中止', () async {
      final auth = _Auth('A');
      final gate = Completer<void>();
      AuthSessionCoordinator.cleanupOverrides!['成绩'] = () async {
        calls.add('成绩');
        await gate.future;
      };
      final operation = _onLoginSucceeded(
        previousAccount: 'old',
        currentAccount: 'A',
        auth: auth,
      );
      await Future<void>.value();
      auth.activeAccount = account;
      auth.generation++;
      gate.complete();
      await operation;
      expect(calls, ['成绩']);
    });
  }

  test('显式退出按完整顺序清理，并使用传入的 auth', () async {
    final store = _Store();
    final auth = JwglAuth.forTesting(store);
    addTearDown(auth.dispose);
    // 教务凭证保留真实执行，验证协调器使用注入的认证实例。
    AuthSessionCoordinator.cleanupOverrides!.remove('教务凭证');
    auth.addListener(() => calls.add('教务凭证'));

    final report = await AuthSessionCoordinator.logout(
      auth: auth,
      previousAccount: 'A',
    );

    expect(calls, _logoutSteps);
    expect(store.clears, 1);
    expect(report.allSucceeded, isTrue);
    expect(report.failedSteps, isEmpty);
  });

  for (final previousAccount in ['A', '']) {
    test('同号重登或首次登录保留账号缓存（previous=$previousAccount）', () async {
      final report = await _onLoginSucceeded(
        previousAccount: previousAccount,
        currentAccount: 'A',
      );

      expect(calls, _sameAccountSteps);
      expect(report.allSucceeded, isTrue);
    });
  }

  test('换号按顺序清理旧账号的所有子系统', () async {
    final report = await _onLoginSucceeded(
      previousAccount: 'A',
      currentAccount: 'B',
    );

    expect(calls, _switchSteps);
    expect(report.allSucceeded, isTrue);
  });

  for (final mode in ['logout', 'same', 'switch']) {
    test('$mode 单项同步异常被记录，后续步骤继续执行', () async {
      AuthSessionCoordinator.cleanupOverrides!['成绩'] = () {
        calls.add('成绩');
        throw StateError('cleanup failed');
      };

      final report = mode == 'logout'
          ? await AuthSessionCoordinator.logout(previousAccount: 'A')
          : await _onLoginSucceeded(
              previousAccount: 'A',
              currentAccount: mode == 'same' ? 'A' : 'B',
            );

      expect(
        calls,
        mode == 'logout'
            ? _logoutSteps
            : mode == 'same'
            ? _sameAccountSteps
            : _switchSteps,
      );
      expect(report.allSucceeded, isFalse);
      expect(report.failedSteps, ['成绩']);
    });
  }

  test('异步清理逐项等待，多个失败按执行顺序报告', () async {
    final gate = Completer<void>();
    AuthSessionCoordinator.cleanupOverrides!['成绩'] = () async {
      calls.add('成绩');
      await gate.future;
      throw StateError('first cleanup failed');
    };
    AuthSessionCoordinator.cleanupOverrides!['学业'] = () async {
      calls.add('学业');
      throw StateError('second cleanup failed');
    };

    final operation = _onLoginSucceeded(
      previousAccount: 'A',
      currentAccount: 'B',
    );
    await Future<void>.value();
    expect(calls, ['成绩']);
    gate.complete();
    final report = await operation;

    expect(calls, _switchSteps);
    expect(report.allSucceeded, isFalse);
    expect(report.failedSteps, ['成绩', '学业']);
  });
}
