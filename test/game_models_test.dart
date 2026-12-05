import 'package:flutter_test/flutter_test.dart';

import 'package:qingjiaowei/data/models.dart';

void main() {
  test('题目解析完整选项、已答状态，并按服务器剩余时间本地倒数', () {
    final GameQuestion question = GameQuestion.fromJson(<String, dynamic>{
      'index': 2,
      'total': 8,
      'prompt': '谁在旷野四十天受试探？',
      'options': <String>['摩西', '以利亚', '耶稣', '大卫'],
      'timeLimit': 20,
      'remainingMs': 12000,
      'answeredChoice': 1,
    });

    expect(question.index, 2);
    expect(question.total, 8);
    expect(question.options, <String>['摩西', '以利亚', '耶稣', '大卫']);
    expect(question.answeredChoice, 1);
    expect(question.remainingMsAt(Duration.zero), 12000);
    expect(question.remainingSecondsAt(const Duration(milliseconds: 4500)), 8);
    expect(question.remainingMsAt(const Duration(seconds: 30)), 0);
    expect(
      question.progressAt(const Duration(milliseconds: 10000)),
      closeTo(0.1, 0.0001),
    );
  });

  test('公布答案能区分未作答，并保留自己的分数和名次', () {
    final GameReveal reveal = GameReveal.fromJson(<String, dynamic>{
      'index': 0,
      'total': 5,
      'correctIndex': 2,
      'choice': null,
      'correct': false,
      'points': 0,
      'score': 2400,
      'rank': 4,
      'answerCount': 8,
      'playerCount': 10,
    });

    expect(reveal.unanswered, isTrue);
    expect(reveal.correctIndex, 2);
    expect(reveal.score, 2400);
    expect(reveal.rank, 4);
    expect(reveal.answerCount, 8);
  });

  test('最终结果解析自己的成绩和前三名，不依赖完整报告', () {
    final GameFinalResult result = GameFinalResult.fromJson(<String, dynamic>{
      'score': 4860,
      'rank': 2,
      'totalPlayers': 12,
      'correctCount': 5,
      'answeredCount': 6,
      'totalQuestions': 6,
      'podium': <Map<String, dynamic>>[
        <String, dynamic>{'name': '小明', 'score': 5200, 'rank': 1},
        <String, dynamic>{'name': '小红', 'score': 4860, 'rank': 2},
        <String, dynamic>{'name': '小刚', 'score': 4100, 'rank': 3},
      ],
    });

    expect(result.rank, 2);
    expect(result.correctCount, 5);
    expect(result.totalQuestions, 6);
    expect(result.podium.map((GamePodiumEntry item) => item.name), <String>[
      '小明',
      '小红',
      '小刚',
    ]);
    expect(result.podium[1].score, 4860);
  });

  test('没有进行中的游戏时 active 明确为 false', () {
    final GameActiveInfo active = GameActiveInfo.fromJson(<String, dynamic>{
      'active': false,
    });

    expect(active.active, isFalse);
    expect(active.playerCount, 0);
    expect(active.maxPlayers, 25);
  });
}
