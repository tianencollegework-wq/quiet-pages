import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qingjiaowei/data/app_update.dart';

Map<String, dynamic> payload({
  Object? versionCode = 2,
  Object? versionName = '1.0.1',
  Object? notes = '修好了几个问题。',
  Object? mandatory = false,
  Object? size = 88774505,
  Object? downloadUrl =
      'https://qingjiaowei-release.gracelink.cc/download/app.apk?v=2',
}) {
  return <String, dynamic>{
    'versionCode': versionCode,
    'versionName': versionName,
    'notes': notes,
    'mandatory': mandatory,
    'size': size,
    'downloadUrl': downloadUrl,
  };
}

void main() {
  // 回退文案按中文断言，固定成中文，不受测试机语言影响
  final TestWidgetsFlutterBinding binding =
      TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => binding.platformDispatcher.localeTestValue = const Locale('zh'));
  tearDownAll(binding.platformDispatcher.clearLocaleTestValue);

  group('shouldOfferUpdate', () {
    test('新版本号更大才提示', () {
      expect(
        shouldOfferUpdate(
          currentCode: 1,
          remoteCode: 2,
          mandatory: false,
          skippedCode: 0,
        ),
        isTrue,
      );
      expect(
        shouldOfferUpdate(
          currentCode: 2,
          remoteCode: 2,
          mandatory: false,
          skippedCode: 0,
        ),
        isFalse,
      );
      expect(
        shouldOfferUpdate(
          currentCode: 3,
          remoteCode: 2,
          mandatory: false,
          skippedCode: 0,
        ),
        isFalse,
      );
    });

    test('普通更新点过稍后就不再打扰同一个版本', () {
      expect(
        shouldOfferUpdate(
          currentCode: 1,
          remoteCode: 2,
          mandatory: false,
          skippedCode: 2,
        ),
        isFalse,
      );
      expect(
        shouldOfferUpdate(
          currentCode: 1,
          remoteCode: 3,
          mandatory: false,
          skippedCode: 2,
        ),
        isTrue,
      );
    });

    test('强制更新忽略稍后记录', () {
      expect(
        shouldOfferUpdate(
          currentCode: 1,
          remoteCode: 2,
          mandatory: true,
          skippedCode: 2,
        ),
        isTrue,
      );
    });
  });

  group('AppUpdateInfo.fromPayload', () {
    test('正常解析', () {
      final AppUpdateInfo? update = AppUpdateInfo.fromPayload(
        payload(),
        currentVersionName: '1.0.0',
      );
      expect(update, isNotNull);
      expect(update!.versionName, '1.0.1');
      expect(update.versionCode, 2);
      expect(update.currentVersionName, '1.0.0');
      expect(update.notes, '修好了几个问题。');
      expect(update.mandatory, isFalse);
      expect(update.sizeLabel, '84.7 MB');
      expect(update.downloadUrl, contains('/download/app.apk'));
    });

    test('强制更新标记', () {
      final AppUpdateInfo? update = AppUpdateInfo.fromPayload(
        payload(mandatory: true),
        currentVersionName: '1.0.0',
      );
      expect(update!.mandatory, isTrue);
    });

    test('没有版本号不更新', () {
      expect(
        AppUpdateInfo.fromPayload(
          payload(versionCode: null),
          currentVersionName: '1.0.0',
        ),
        isNull,
      );
      expect(
        AppUpdateInfo.fromPayload(
          payload(versionCode: 0),
          currentVersionName: '1.0.0',
        ),
        isNull,
      );
    });

    test('下载地址必须是 http 或 https', () {
      expect(
        AppUpdateInfo.fromPayload(
          payload(downloadUrl: 'javascript:alert(1)'),
          currentVersionName: '1.0.0',
        ),
        isNull,
      );
      expect(
        AppUpdateInfo.fromPayload(
          payload(downloadUrl: ''),
          currentVersionName: '1.0.0',
        ),
        isNull,
      );
    });

    test('缺少版本名和说明也能显示', () {
      final AppUpdateInfo? update = AppUpdateInfo.fromPayload(
        payload(versionName: '  ', notes: null, size: 2048),
        currentVersionName: '1.0.0',
      );
      expect(update!.versionName, '新版本');
      expect(update.notes, '');
      expect(update.sizeLabel, '2 KB');
    });
  });
}
