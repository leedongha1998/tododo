import '../data/battle.dart';
import '../data/battle_participant.dart';
import '../data/battle_submission.dart';
import '../data/solo_challenge.dart';
import 'solo_rules.dart';

/// 혼자 도전 상세 화면이 쓰는 값 묶음. 서버가 기록한 값을 화면 분기용 이름으로 옮길 뿐이다 —
/// 결과·점수·연속 지킴은 서버가 정한다.
class SoloDetail {
  const SoloDetail({
    required this.battle,
    required this.solo,
    required this.me,
    required this.streak,
    required this.startWindowMinutes,
    required this.retryGraceMinutes,
    required this.attemptLimit,
    this.finish,
  });

  final Battle battle;
  final SoloChallenge solo;
  final BattleParticipant me;

  /// 내 마무리 제출(참가자당 한 행, 재도전은 덮어쓰기). 아직 없으면 null.
  final BattleSubmission? finish;

  /// 지금 연속 지킴(서버 값).
  final int streak;
  final int startWindowMinutes;
  final int retryGraceMinutes;
  final int attemptLimit;

  String get status => battle.status;
  bool get isActive => battle.status == 'active';
  DateTime get deadlineAt => battle.deadlineAt!;

  SoloPhase phaseAt(DateTime now) => soloPhaseOf(
        status: battle.status,
        result: solo.result,
        now: now,
        startWindowUntil: solo.startWindowUntil,
        startProvedAt: solo.startProvedAt,
        deadlineAt: deadlineAt,
        retryDeadlineAt: solo.retryDeadlineAt,
        hasFinish: finish != null,
        finishMeets: finish?.meetsCriteria,
        finishCount: solo.finishCount,
        attemptLimit: attemptLimit,
      );

  /// 마무리 사진을 받는 마지막 시각(유예가 있으면 그 시각).
  DateTime get resubmitUntil => soloResubmitUntil(deadlineAt, solo.retryDeadlineAt);

  /// 시작 창이 마감과 같다(5분 이하 도전) — 두 카운트다운을 한 줄로 합친다.
  bool get startWindowIsDeadline => !solo.startWindowUntil.isBefore(deadlineAt);

  /// 서버가 실제로 반영한 점수 변화. 무효·취소면 null.
  int? get scoreDelta => me.scoreDeltaApplied;
}
