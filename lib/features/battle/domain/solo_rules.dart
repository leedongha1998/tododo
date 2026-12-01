import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/strings.dart';
import '../data/submission_result.dart';

/// 혼자 도전(bot-redefine)의 표시용 규칙. **판단은 전부 서버가 한다** — 여기 있는 함수는 서버가 준
/// 값으로 화면 단계·문구를 고르기만 하고, 결과(지킴/못 지킴)를 계산하지 않는다.

/// 빠른 선택(분). 짧은 값이 앞이다(spec P0-3 — 기본값이 짧아야 대부분이 짧게 건다).
const soloDurationQuickPicks = <int>[10, 30, 60, 180, 1440];

/// 새 도전의 기본 마감(분).
const soloDefaultDurationMinutes = 30;

/// 진행 중 화면의 단계. [soloPhaseOf]가 서버 값에서 고른다.
enum SoloPhase {
  /// 시작 증명 창(5분) 안, 아직 시작 증명이 없다.
  startWindow,

  /// 시작은 증명됐고 마무리 사진을 아직 내지 않았다(마감 전).
  working,

  /// 마무리 사진을 AI가 보고 있다.
  judging,

  /// 첫 마무리가 미달이고, 마감 전이라 한 번 더 낼 수 있다.
  retryAvailable,

  /// 첫 마무리가 미달이고, 마감은 지났지만 재도전 유예 안이다.
  retryGrace,

  /// 화면 시계로는 끝났고 서버 결과를 기다린다.
  settling,
  kept,
  missed,
  voided,
  cancelled,
}

/// 마무리 사진을 받는 마지막 시각 = max(마감, 유예 마감). 서버 `solo_resubmit_until`과 같은 식이다.
DateTime soloResubmitUntil(DateTime deadlineAt, DateTime? retryDeadlineAt) {
  final retry = retryDeadlineAt ?? deadlineAt;
  return retry.isAfter(deadlineAt) ? retry : deadlineAt;
}

/// 서버 값 → 화면 단계. 서버 `solo_outcome`과 **같은 표**를 따른다: 서버가 `wait`인 칸은 진행 단계
/// (startWindow·working·judging·retryAvailable·retryGrace), 결과가 있는 칸은 [SoloPhase.settling]이다
/// (결과는 서버가 쓰고 앱은 재조회로 받는다).
SoloPhase soloPhaseOf({
  required String status,
  required String? result,
  required DateTime now,
  required DateTime startWindowUntil,
  required DateTime? startProvedAt,
  required DateTime deadlineAt,
  required DateTime? retryDeadlineAt,
  required bool hasFinish,
  required bool? finishMeets,
  required int finishCount,
  required int attemptLimit,
}) {
  switch (status) {
    case 'finished':
      return result == 'kept' ? SoloPhase.kept : SoloPhase.missed;
    case 'voided':
      return SoloPhase.voided;
    case 'cancelled':
      return SoloPhase.cancelled;
  }
  if (startProvedAt == null) {
    return now.isBefore(startWindowUntil) ? SoloPhase.startWindow : SoloPhase.settling;
  }
  if (hasFinish) {
    if (finishMeets == null) return SoloPhase.judging;
    if (finishMeets == false) {
      final until = soloResubmitUntil(deadlineAt, retryDeadlineAt);
      if (finishCount < attemptLimit && now.isBefore(until)) {
        return now.isBefore(deadlineAt) ? SoloPhase.retryAvailable : SoloPhase.retryGrace;
      }
      return SoloPhase.settling;
    }
    return SoloPhase.settling;
  }
  return now.isBefore(deadlineAt) ? SoloPhase.working : SoloPhase.settling;
}

/// 결과 배너 제목. status·result는 서버 값 그대로다.
String soloResultTitle({required String status, required String? result}) {
  return switch (status) {
    'voided' => AppStrings.soloResultVoided,
    'cancelled' => AppStrings.soloResultCancelled,
    _ => result == 'kept' ? AppStrings.soloResultKept : AppStrings.soloResultMissed,
  };
}

/// 결과 배너 부제(사유). 알 수 없는 값이면 null(부제를 그리지 않는다).
String? soloResultSubtitle({
  required String status,
  required String? result,
  required int startWindowMinutes,
}) {
  if (status == 'voided') return AppStrings.soloReasonVoided;
  if (status == 'cancelled') return null;
  return switch (result) {
    'kept' => AppStrings.soloReasonKept,
    'not_started' => AppStrings.soloReasonNotStarted(startWindowMinutes),
    'below_criteria' => AppStrings.soloReasonBelowCriteria,
    'deadline_passed' => AppStrings.soloReasonDeadlinePassed,
    'forfeit' => AppStrings.soloReasonForfeit,
    _ => null,
  };
}

/// 기록 목록의 짧은 결과 라벨(지킴/못 지킴/무효). 진행 중·취소면 null.
String? soloResultLabel({required String status, required String? result}) {
  return switch (status) {
    'voided' => AppStrings.soloLabelVoided,
    'finished' => result == 'kept' ? AppStrings.soloLabelKept : AppStrings.soloLabelMissed,
    _ => null,
  };
}

/// 연속 지킴 문장을 놓는 자리(design §5.8).
enum SoloStreakPlace { chip, atRisk, result }

/// 연속 지킴 문장. **"일"·"매일"을 쓰지 않는다**(R10 — 도전하지 않은 날이 기록을 끊지 않는다).
/// [result] 자리에서는 서버 결과로 문장을 고르고 [streak]는 지금 서버 값이다.
String soloStreakLine(
  SoloStreakPlace place,
  int streak, {
  String? status,
  String? result,
}) {
  switch (place) {
    case SoloStreakPlace.chip:
      return AppStrings.soloStreakChip(streak);
    case SoloStreakPlace.atRisk:
      return streak > 0 ? AppStrings.soloStreakAtRisk(streak) : AppStrings.soloStreakFirst;
    case SoloStreakPlace.result:
      if (status == 'voided' || status == 'cancelled') return AppStrings.soloStreakUnchanged;
      return result == 'kept' ? AppStrings.soloStreakAfterKept(streak) : AppStrings.soloStreakReset;
  }
}

/// 다시 걸기 입구를 보일지(표시용). 서버(`start_solo_replay`)가 같은 검사를 다시 한다.
bool canReplaySolo({
  required bool isSolo,
  required String creatorId,
  required String myId,
  required String status,
}) {
  return isSolo && creatorId == myId && (status == 'finished' || status == 'voided');
}

/// 카운트다운 `m:ss`(1시간 이상이면 `h:mm:ss`). 음수는 0으로 본다.
String soloCountdownLabel(Duration left) {
  final total = left.isNegative ? 0 : left.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = (total % 60).toString().padLeft(2, '0');
  if (hours > 0) return '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
  return '$minutes:$seconds';
}

/// 남은 시간 한 덩이("1일 4시간" / "1시간 12분" / "12분" / "1분 미만"). 각 단위는 내림이다.
String soloLeftAmount(Duration left) {
  if (left.isNegative || left.inMinutes < 1) return '1분 미만';
  final days = left.inDays;
  final hours = left.inHours % 24;
  final minutes = left.inMinutes % 60;
  if (days > 0) return hours > 0 ? '$days일 $hours시간' : '$days일';
  if (left.inHours > 0) return minutes > 0 ? '${left.inHours}시간 $minutes분' : '${left.inHours}시간';
  return '$minutes분';
}

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// 마감 줄(design §5.9). 24시간 미만은 "마감까지 1시간 12분", 그 이상은 날짜·시각과 남은 시간.
/// 표시는 기기 시계로 하고 끝났는지는 서버가 정한다.
String soloDeadlineLine(DateTime deadlineAt, DateTime now) {
  final left = deadlineAt.difference(now);
  if (left < const Duration(hours: 24)) return AppStrings.soloDeadlineIn(soloLeftAmount(left));
  final local = deadlineAt.toLocal();
  final ampm = local.hour < 12 ? '오전' : '오후';
  final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final at = '${local.month}월 ${local.day}일 (${_weekdays[local.weekday - 1]}) $ampm $hour12:$minute';
  return AppStrings.soloDeadlineAt(at, soloLeftAmount(left));
}

/// 서버 오류 코드(RPC 힌트 또는 Edge 응답 코드).
String? soloErrorCodeOf(Object error) {
  if (error is SubmissionException) return error.code;
  if (error is PostgrestException) return error.hint;
  return null;
}

/// 시작(새 도전·다시 걸기) 실패 문구.
String soloStartErrorMessage(Object error) {
  return switch (soloErrorCodeOf(error)) {
    'SOLO_DAILY_LIMIT' => AppStrings.soloErrorDailyLimit,
    'CONSENT_REQUIRED' => AppStrings.aiConsentRequired,
    'CHECK_INVALID' => AppStrings.battleErrorCheckInvalid,
    'SOLO_REPLAY_INVALID' => AppStrings.soloErrorReplayInvalid,
    'SOLO_DURATION_INVALID' => AppStrings.battleDurationOutOfRange,
    _ => AppStrings.soloStartFailed,
  };
}

/// 사진 접수 실패 문구. [wasInGrace]는 직전 상세가 유예 중이었는지(마감 경과의 문구를 가른다).
String soloEvidenceErrorMessage(Object error, {bool wasInGrace = false}) {
  return switch (soloErrorCodeOf(error)) {
    'START_WINDOW_CLOSED' => AppStrings.soloErrorStartWindowClosed,
    'SOLO_JUDGING' => AppStrings.soloErrorJudging,
    'SOLO_NO_ATTEMPTS_LEFT' => AppStrings.soloErrorNoAttempts,
    'DEADLINE_PASSED' =>
      wasInGrace ? AppStrings.soloErrorGracePassed : AppStrings.battleErrorDeadlinePassed,
    'CAPTURED_BEFORE_START' => AppStrings.battleErrorCapturedBeforeStart,
    'CAPTURE_TIME_MISMATCH' => AppStrings.battleErrorCaptureTimeMismatch,
    'SUBMISSION_LOCKED' => AppStrings.battleErrorSubmissionLocked,
    'CONSENT_REQUIRED' => AppStrings.aiConsentRequired,
    _ => AppStrings.battleEvidenceSubmitFailed,
  };
}

/// 사진이 거부된 뒤 서버 정산(깨우기)과 재조회가 필요한 코드인지.
bool soloErrorNeedsSettle(Object error) {
  final code = soloErrorCodeOf(error);
  return code == 'START_WINDOW_CLOSED' || code == 'DEADLINE_PASSED';
}

/// 포기가 "이미 결과가 정해져" 거부됐는지.
bool isSoloAlreadySettled(Object error) => soloErrorCodeOf(error) == 'SOLO_ALREADY_SETTLED';
