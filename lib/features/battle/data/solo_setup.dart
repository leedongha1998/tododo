/// 혼자 도전 사전 값(`get_solo_setup`). 상한·시작 창·유예 숫자의 **유일한 출처는 서버**다 —
/// 앱은 이 값을 받아 문구에 끼운다(5분·2번을 앱이 들고 있지 않다).
class SoloSetup {
  const SoloSetup({
    required this.dailyLimit,
    required this.dailyLeft,
    required this.streak,
    required this.startWindowSeconds,
    required this.retryGraceSeconds,
    required this.finishAttemptLimit,
  });

  final int dailyLimit;
  final int dailyLeft;

  /// 지금 연속 지킴(본인 것만 내려온다).
  final int streak;
  final int startWindowSeconds;
  final int retryGraceSeconds;
  final int finishAttemptLimit;

  /// 문구에 끼우는 분 단위(초를 분으로 내림, 최소 1).
  int get startWindowMinutes => _minutesOf(startWindowSeconds);
  int get retryGraceMinutes => _minutesOf(retryGraceSeconds);

  static int _minutesOf(int seconds) => seconds < 60 ? 1 : seconds ~/ 60;

  static int _intOf(Object? value, int fallback) =>
      value == null ? fallback : (value as num).toInt();

  factory SoloSetup.fromMap(Map<String, dynamic> map) => SoloSetup(
        dailyLimit: _intOf(map['daily_limit'], 0),
        dailyLeft: _intOf(map['daily_left'], 0),
        streak: _intOf(map['streak'], 0),
        startWindowSeconds: _intOf(map['start_window_seconds'], 300),
        retryGraceSeconds: _intOf(map['retry_grace_seconds'], 300),
        finishAttemptLimit: _intOf(map['finish_attempt_limit'], 2),
      );
}

/// 혼자 도전 사진 접수(`submit-solo-evidence`) 응답. 앱은 이 값으로 결과를 고르지 않고 상세를
/// 다시 읽는다 — [judged]는 대기 문구(판정이 늦어진다)를 고르는 데만 쓴다.
class SoloSubmitResult {
  const SoloSubmitResult({required this.kind, this.battleStatus, this.judged});

  /// `start` | `finish`
  final String kind;
  final String? battleStatus;

  /// finish일 때만: `finished` / `active` / `retry_scheduled` / `voided` / `skipped`.
  final String? judged;

  bool get isJudgingDelayed => judged == 'retry_scheduled' || judged == 'skipped';

  factory SoloSubmitResult.fromMap(Map<String, dynamic> map) => SoloSubmitResult(
        kind: map['kind'] as String? ?? 'finish',
        battleStatus: map['battle_status'] as String?,
        judged: map['judged'] as String?,
      );
}
