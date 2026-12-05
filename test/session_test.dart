import 'package:flutter_test/flutter_test.dart';

import 'package:qingjiaowei/data/api_error.dart';
import 'package:qingjiaowei/data/session.dart';

void main() {
  test('App 专用二维码能解析出服务器和邀请码', () {
    final InviteTarget target = InviteTarget.parse(
      'qingjiaowei://join?v=1&server=https%3A%2F%2Fqingjiaoweiapi.gracelink.cc&invite=abcDEF1234567890',
    );

    expect(target.baseUrl, 'https://qingjiaoweiapi.gracelink.cc');
    expect(target.invite, 'abcDEF1234567890');
  });

  test('旧的 https 二维码仍然能用', () {
    final InviteTarget target = InviteTarget.parse(
      'https://qingjiaoweiapi.gracelink.cc/join?invite=abcDEF1234567890',
    );

    expect(target.baseUrl, 'https://qingjiaoweiapi.gracelink.cc');
    expect(target.invite, 'abcDEF1234567890');
  });

  test('普通 http 外网二维码会被拒绝', () {
    expect(
      () =>
          InviteTarget.parse('http://example.com/join?invite=abcDEF1234567890'),
      throwsA(isA<ApiException>()),
    );
  });

  test('不是二维码的文本不会被当成邀请', () {
    expect(() => InviteTarget.parse('随便一段文字'), throwsA(isA<ApiException>()));
  });
}
