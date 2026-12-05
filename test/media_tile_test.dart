import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qingjiaowei/data/session.dart';
import 'package:qingjiaowei/widgets/app_widgets.dart';

const List<Color> _colors = <Color>[Color(0xFF8BD450), Color(0xFF2E7D32)];

Widget _tile({String? imageUrl}) {
  return MaterialApp(
    home: Scaffold(
      body: MediaTile(
        title: '登山宝训',
        subtitle: '天国子民的样式',
        mark: '山',
        colors: _colors,
        imageUrl: imageUrl,
      ),
    ),
  );
}

void main() {
  testWidgets('有封面时显示 1:1 缩略封面', (WidgetTester tester) async {
    await tester.pumpWidget(_tile(imageUrl: 'https://example.com/cover.webp'));

    expect(find.byType(Image), findsOneWidget);
    final Image image = tester.widget<Image>(find.byType(Image));
    expect(image.fit, BoxFit.cover);
    expect(tester.getSize(find.byType(CoverArt)), const Size(56, 56));
  });

  testWidgets('没有封面时才显示占位字', (WidgetTester tester) async {
    await tester.pumpWidget(_tile());

    expect(find.byType(Image), findsNothing);
    expect(find.text('山'), findsOneWidget);
  });

  testWidgets('外链封面不带小组通行证', (WidgetTester tester) async {
    AppSession.baseUrl = 'https://groups.example.com';
    AppSession.token = 'secret-device-token';
    addTearDown(() {
      AppSession.baseUrl = AppSession.defaultBaseUrl;
      AppSession.token = null;
    });

    await tester.pumpWidget(
      _tile(imageUrl: 'https://cdn.example.com/cover.webp'),
    );

    final Image image = tester.widget<Image>(find.byType(Image));
    final CachedNetworkImageProvider provider =
        image.image as CachedNetworkImageProvider;
    expect(provider.headers, isEmpty);
  });

  testWidgets('自家封面才带小组通行证', (WidgetTester tester) async {
    AppSession.baseUrl = 'https://groups.example.com';
    AppSession.token = 'secret-device-token';
    addTearDown(() {
      AppSession.baseUrl = AppSession.defaultBaseUrl;
      AppSession.token = null;
    });

    await tester.pumpWidget(
      _tile(imageUrl: 'https://groups.example.com/media/img/cover.webp'),
    );

    final Image image = tester.widget<Image>(find.byType(Image));
    final CachedNetworkImageProvider provider =
        image.image as CachedNetworkImageProvider;
    expect(provider.headers?['authorization'], 'Bearer secret-device-token');
  });
}
