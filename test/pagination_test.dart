import 'package:flutter_test/flutter_test.dart';
import 'package:qingjiaowei/data/models.dart';

/// 系列详情现在只返回一页单集，整季条数在 episodeTotal。
/// 这里锁住这个约定：界面上的「共 X 讲」不能用当前这页的条数。
void main() {
  test('系列详情按页解析：总数取 episodeTotal，不是本页条数', () {
    final SeriesDetail detail = SeriesDetail.fromJson(<String, dynamic>{
      'id': 7,
      'title': '登山宝训',
      'episodeTotal': 45,
      'hasMore': true,
      'episodes': <dynamic>[
        <String, dynamic>{'id': 1, 'title': '虚心的人有福了', 'episodeNo': 1},
        <String, dynamic>{'id': 2, 'title': '哀恸的人有福了', 'episodeNo': 2},
      ],
    });

    expect(detail.total, 45);
    expect(detail.series.episodeCount, 45);
    expect(detail.episodes.length, 2);
    expect(detail.hasMore, isTrue);
  });

  test('老接口没有 episodeTotal 时，按这一页的条数显示', () {
    final SeriesDetail detail = SeriesDetail.fromJson(<String, dynamic>{
      'id': 3,
      'title': '诗篇精选',
      'episodes': <dynamic>[
        <String, dynamic>{'id': 8, 'title': '耶和华是我的牧者'},
      ],
    });

    expect(detail.total, 1);
    expect(detail.series.episodeCount, 1);
    expect(detail.hasMore, isFalse);
  });
}
