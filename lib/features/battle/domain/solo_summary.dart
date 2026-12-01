import '../../../core/strings.dart';
import '../data/battle.dart';
import '../data/battle_submission.dart';
import '../data/solo_challenge.dart';
import 'solo_rules.dart';

/// 내 대결 탭의 혼자 도전 카드 한 장. 단계 한 줄은 [soloPhaseOf]가 서버 값에서 고른다.
class SoloSummary {
  const SoloSummary({
    required this.battle,
    required this.solo,
    required this.attemptLimit,
    this.finish,
  });

  final Battle battle;
  final SoloChallenge solo;
  final BattleSubmission? finish;
  final int attemptLimit;

  SoloPhase phaseAt(DateTime now) => soloPhaseOf(
        status: battle.status,
        result: solo.result,
        now: now,
        startWindowUntil: solo.startWindowUntil,
        startProvedAt: solo.startProvedAt,
        deadlineAt: battle.deadlineAt!,
        retryDeadlineAt: solo.retryDeadlineAt,
        hasFinish: finish != null,
        finishMeets: finish?.meetsCriteria,
        finishCount: solo.finishCount,
        attemptLimit: attemptLimit,
      );

  /// 카드의 단계 한 줄(design §5.10).
  String stageLineAt(DateTime now) {
    return switch (phaseAt(now)) {
      SoloPhase.startWindow =>
        AppStrings.soloStartWindowCountdown(soloCountdownLabel(solo.startWindowUntil.difference(now))),
      SoloPhase.working => soloDeadlineLine(battle.deadlineAt!, now),
      SoloPhase.judging => AppStrings.soloPhaseJudging,
      SoloPhase.retryAvailable => AppStrings.soloPhaseRetry,
      SoloPhase.retryGrace => AppStrings.soloRetryGraceCountdown(
          soloCountdownLabel(soloResubmitUntil(battle.deadlineAt!, solo.retryDeadlineAt).difference(now)),
        ),
      _ => AppStrings.soloSettling,
    };
  }
}
