/// 혼자 도전 한 판의 보조 행(`solo_challenges`, `battles`와 1:1).
///
/// 서버 값을 그대로 옮긴다. 결과(지킴/못 지킴과 사유)·시작 증명·재도전 유예는 전부 서버가 정하고
/// 앱은 문구를 고르기만 한다(bot-redefine design §1.5~§1.7).
class SoloChallenge {
  const SoloChallenge({
    required this.battleId,
    required this.startWindowUntil,
    this.startProvedAt,
    this.startProof,
    this.startPhotoPath,
    this.finishCount = 0,
    this.retryDeadlineAt,
    this.result,
    this.replayOf,
  });

  final String battleId;

  /// 시작 증명 창의 끝(서버 시각) = least(시작 + 5분, 마감).
  final DateTime startWindowUntil;

  /// 시작 증명의 서버 수신 시각. null이면 아직 시작을 증명하지 않았다.
  final DateTime? startProvedAt;

  /// `photo`(시작 사진) / `finish`(창 안 마무리 제출). null이면 아직 없다.
  final String? startProof;

  /// 시작 사진 경로(`photo`일 때만). 내용은 판정하지 않는다.
  final String? startPhotoPath;

  /// 받아들인 마무리 제출 수(= 마무리 판정 요청 수, 최대 2).
  final int finishCount;

  /// 재도전 유예 마감(서버 시각). 판정이 늦어 첫 미달이 마감 직전·뒤에 도착했을 때만 있다.
  final DateTime? retryDeadlineAt;

  /// `kept` / `not_started` / `below_criteria` / `deadline_passed` / `forfeit`. 진행 중·무효·취소면 null.
  final String? result;

  /// 다시 걸기의 출처 대결 id.
  final String? replayOf;

  bool get isStartProved => startProvedAt != null;

  static DateTime? _timeOf(Object? value) => value == null ? null : DateTime.parse(value as String);

  factory SoloChallenge.fromMap(Map<String, dynamic> map) => SoloChallenge(
        battleId: map['battle_id'] as String,
        startWindowUntil: DateTime.parse(map['start_window_until'] as String),
        startProvedAt: _timeOf(map['start_proved_at']),
        startProof: map['start_proof'] as String?,
        startPhotoPath: map['start_photo_path'] as String?,
        finishCount: (map['finish_count'] as num?)?.toInt() ?? 0,
        retryDeadlineAt: _timeOf(map['retry_deadline_at']),
        result: map['result'] as String?,
        replayOf: map['replay_of'] as String?,
      );
}
