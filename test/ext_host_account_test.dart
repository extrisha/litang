import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ext/ext_store.dart';
import 'package:project_usst/services/ext/ext_host.dart';

void main() {
  late Directory tempDir;
  late Map<String, String> secureStore;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ext_host_account_test_');
    secureStore = <String, String>{};
    ExtStore.directoryOverride = () async => tempDir;
    ExtStore.secureStorageOverride = secureStore;
    await ExtHost.instance.debugReset();
  });

  tearDown(() async {
    await ExtHost.instance.debugReset();
    ExtStore.directoryOverride = null;
    ExtStore.secureStorageOverride = null;
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('shouldClearAccountDataOnTransition 仅在登出或切换账号时清理', () {
    // 校外离线 / 恢复超时导致 loggedIn 暂落为 false，但学号仍在：不得清数据
    expect(
      ExtHost.shouldClearAccountDataOnTransition(
        previousStudentId: '20250001',
        loggedIn: false,
        studentId: '20250001',
      ),
      isFalse,
    );
    // 冷启动同账号 restore 完成（false -> true）：不得清数据
    expect(
      ExtHost.shouldClearAccountDataOnTransition(
        previousStudentId: '20250001',
        loggedIn: true,
        studentId: '20250001',
      ),
      isFalse,
    );
    // 明确登出（studentId 为空且 loggedIn 为 false）：必须清理
    expect(
      ExtHost.shouldClearAccountDataOnTransition(
        previousStudentId: '20250001',
        loggedIn: false,
        studentId: '',
      ),
      isTrue,
    );
    // 切换账号：必须清理
    expect(
      ExtHost.shouldClearAccountDataOnTransition(
        previousStudentId: '20250001',
        loggedIn: true,
        studentId: '20250002',
      ),
      isTrue,
    );
  });

  test('onAccountChanged clearAccountData=false 保留安全存储，true 时彻底清理', () async {
    const pluginId = 'com.litang.ext.sample';
    await ExtStore.instance.writeKv(
      pluginId,
      'auth_token',
      <String, dynamic>{'token': 'keep-me'},
      accountScoped: true,
      secure: true,
    );
    await ExtStore.instance.writeKv(
      pluginId,
      'state_cache',
      <String, dynamic>{'ok': true},
      accountScoped: true,
      secure: false,
    );

    await ExtHost.instance.onAccountChanged(
      loggedIn: true,
      studentId: '20250001',
      clearAccountData: false,
    );
    expect(
      await ExtStore.instance.readKv(
        pluginId,
        'auth_token',
        accountScoped: true,
        secure: true,
      ),
      equals(<String, dynamic>{'token': 'keep-me'}),
    );
    expect(
      await ExtStore.instance.readKv(
        pluginId,
        'state_cache',
        accountScoped: true,
        secure: false,
      ),
      equals(<String, dynamic>{'ok': true}),
    );

    await ExtHost.instance.onAccountChanged(
      loggedIn: false,
      studentId: '',
      clearAccountData: true,
    );
    expect(
      await ExtStore.instance.readKv(
        pluginId,
        'auth_token',
        accountScoped: true,
        secure: true,
      ),
      isNull,
    );
    expect(
      await ExtStore.instance.readKv(
        pluginId,
        'state_cache',
        accountScoped: true,
        secure: false,
      ),
      isNull,
    );
  });
}
