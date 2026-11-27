import 'package:flutter_test/flutter_test.dart';
import 'package:todododo/features/battle/data/bot_battle_setup.dart';

void main() {
  test('시작 화면의 사전 값은 서버가 준 숫자와 문장을 그대로 담는다', () {
    final setup = BotBattleSetup.fromMap(const {
      'daily_limit': 2,
      'daily_left': 1,
      'default_criteria': ['사진에 내가 하기로 한 일을 끝낸 모습이 보인다'],
    });

    // ** 상한을 앱이 하드코딩하지 않는다. ** 2라는 숫자의 출처는 서버 함수 하나다.
    expect(setup.dailyLimit, 2);
    expect(setup.dailyLeft, 1);
    expect(setup.hasLeft, isTrue);
    expect(setup.defaultCriteriaLine, '사진에 내가 하기로 한 일을 끝낸 모습이 보인다');
  });

  test('남은 횟수가 0이면 두 길이 함께 막힌다', () {
    final setup = BotBattleSetup.fromMap(const {
      'daily_limit': 2,
      'daily_left': 0,
      'default_criteria': ['한 줄'],
    });
    expect(setup.hasLeft, isFalse);
  });

  test('기본 문장이 비어 와도 화면이 버틴다', () {
    // 서버가 한 줄을 주는 것이 규칙이지만, 비어 와도 빈 안내가 될 뿐 터지지 않아야 한다.
    final setup = BotBattleSetup.fromMap(const {
      'daily_limit': 2,
      'daily_left': 2,
      'default_criteria': <String>[],
    });
    expect(setup.defaultCriteriaLine, '');
  });
}
