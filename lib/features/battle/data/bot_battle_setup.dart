/// 연습 대결 시작 화면이 한 번에 받는 것(`get_bot_battle_setup`): 하루 상한·오늘 남은 횟수·
/// 기준을 비웠을 때 쓰는 기본 문장.
///
/// **상한 숫자를 앱이 들고 있지 않는다.** 한도 판단은 전부 서버가 하고(클라이언트 시계로 우회할 수
/// 없다) 화면은 받은 숫자를 그리기만 한다 — 두 자리가 어긋나면 화면이 서버와 다른 숫자를 말한다.
///
/// **남은 횟수는 두 길(AI 판정·내 판정)이 합쳐서 쓴다.** 그래서 이 값이 화면에 한 자리뿐이고,
/// 다 쓰면 두 길이 함께 막힌다.
class BotBattleSetup {
  const BotBattleSetup({
    required this.dailyLimit,
    required this.dailyLeft,
    this.defaultCriteria = const [],
  });

  /// 하루 상한(서버가 정한다).
  final int dailyLimit;

  /// 오늘 남은 횟수. 0이면 KST 자정이 지나야 다시 할 수 있다.
  final int dailyLeft;

  /// 기준을 비우고 시작했을 때 서버가 `battles.min_criteria`에 넣는 문장.
  /// **서버(`bot_self_criteria_default()`)가 유일한 출처다** — 앱은 받아서 보여 주기만 한다.
  final List<String> defaultCriteria;

  bool get hasLeft => dailyLeft > 0;

  /// 입력 칸 아래 안내에 쓰는 한 줄. 서버가 한 줄만 주지만, 비어 온 경우에도 화면이 버텨야 한다.
  String get defaultCriteriaLine => defaultCriteria.isEmpty ? '' : defaultCriteria.first;

  factory BotBattleSetup.fromMap(Map<String, dynamic> map) => BotBattleSetup(
        dailyLimit: (map['daily_limit'] as num).toInt(),
        dailyLeft: (map['daily_left'] as num).toInt(),
        defaultCriteria: ((map['default_criteria'] as List?) ?? const [])
            .map((line) => line as String)
            .toList(),
      );
}
