import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:todododo/core/remaining_time.dart';
import 'package:todododo/core/strings.dart';
import 'package:todododo/features/battle/data/battle.dart';
import 'package:todododo/features/battle/data/solo_challenge.dart';
import 'package:todododo/features/battle/data/solo_setup.dart';
import 'package:todododo/features/battle/data/submission_result.dart';
import 'package:todododo/features/battle/domain/duration_rules.dart';
import 'package:todododo/features/battle/domain/solo_rules.dart';
import 'package:todododo/features/profile/data/player_stats.dart';

void main() {
  // 고정 시각. 서버 solo_challenge_rules.sql의 결론 표와 같은 값을 쓴다(시작 12:00, 창 12:05,
  // 마감 12:30, 유예 12:33).
  final t0 = DateTime.utc(2026, 12, 1, 3);
  final w = t0.add(const Duration(minutes: 5));
  final d = t0.add(const Duration(minutes: 30));
  final g = t0.add(const Duration(minutes: 33));
  const sec = Duration(seconds: 1);

  SoloPhase phase({
    String status = 'active',
    String? result,
    required DateTime now,
    DateTime? window,
    DateTime? deadline,
    DateTime? retry,
    bool proved = true,
    bool hasFinish = false,
    bool? meets,
    int count = 0,
  }) =>
      soloPhaseOf(
        status: status,
        result: result,
        now: now,
        startWindowUntil: window ?? w,
        startProvedAt: proved ? t0 : null,
        deadlineAt: deadline ?? d,
        retryDeadlineAt: retry,
        hasFinish: hasFinish,
        finishMeets: meets,
        finishCount: count,
        attemptLimit: 2,
      );

  group('soloPhaseOf — 서버 solo_outcome 표와 같은 칸', () {
    test('시작 미증명: 창 안이면 시작 창, 창 끝(경계 포함)부터는 서버 결과 대기(not_started)', () {
      expect(phase(now: w.subtract(sec), proved: false), SoloPhase.startWindow);
      expect(phase(now: w, proved: false), SoloPhase.settling);
      expect(phase(now: d, proved: false), SoloPhase.settling);
    });

    test('증명 + 마무리 없음: 마감 전 working, 마감(경계 포함)부터 settling(deadline_passed)', () {
      expect(phase(now: d.subtract(sec)), SoloPhase.working);
      expect(phase(now: d), SoloPhase.settling);
    });

    test('판정 중은 마감·유예가 지나도 judging이다(마감은 판정을 대신하지 않는다)', () {
      expect(phase(now: t0, hasFinish: true, count: 1), SoloPhase.judging);
      expect(phase(now: d.add(const Duration(hours: 1)), hasFinish: true, count: 1), SoloPhase.judging);
      expect(
        phase(now: g.add(const Duration(hours: 1)), retry: g, hasFinish: true, count: 2),
        SoloPhase.judging,
      );
    });

    test('통과는 언제나 settling(kept는 서버가 쓴다)', () {
      expect(phase(now: t0, hasFinish: true, meets: true, count: 1), SoloPhase.settling);
      expect(phase(now: d.add(const Duration(hours: 1)), hasFinish: true, meets: true, count: 1),
          SoloPhase.settling);
    });

    test('첫 미달: 마감 전 재도전, 마감부터 settling, 두 번째 미달은 바로 settling', () {
      expect(phase(now: d.subtract(sec), hasFinish: true, meets: false, count: 1),
          SoloPhase.retryAvailable);
      expect(phase(now: d, hasFinish: true, meets: false, count: 1), SoloPhase.settling);
      expect(phase(now: t0, hasFinish: true, meets: false, count: 2), SoloPhase.settling);
    });

    test('유예: 마감 뒤 유예 안이면 retryGrace, 유예 끝(경계 포함)부터 settling', () {
      expect(phase(now: g.subtract(sec), retry: g, hasFinish: true, meets: false, count: 1),
          SoloPhase.retryGrace);
      expect(phase(now: g, retry: g, hasFinish: true, meets: false, count: 1), SoloPhase.settling);
      // 유예가 마감 전에 부여돼도 마감 전에는 retryAvailable이다.
      expect(phase(now: d.subtract(sec), retry: g, hasFinish: true, meets: false, count: 1),
          SoloPhase.retryAvailable);
      // 유예가 마감보다 앞인 값이어도 마감이 쓰인다(유예는 늘리기만 한다).
      expect(
        phase(
          now: d.subtract(sec),
          retry: d.subtract(const Duration(minutes: 10)),
          hasFinish: true,
          meets: false,
          count: 1,
        ),
        SoloPhase.retryAvailable,
      );
      // 유예는 횟수를 늘리지 않는다.
      expect(phase(now: g.subtract(sec), retry: g, hasFinish: true, meets: false, count: 2),
          SoloPhase.settling);
    });

    test('5분 이하 도전: 창과 마감이 같다', () {
      expect(phase(now: d, window: d, proved: false), SoloPhase.settling);
      expect(phase(now: d.subtract(sec), window: d, proved: false), SoloPhase.startWindow);
    });

    test('끝난 상태는 서버 값 그대로', () {
      expect(phase(status: 'finished', result: 'kept', now: t0), SoloPhase.kept);
      expect(phase(status: 'finished', result: 'forfeit', now: t0), SoloPhase.missed);
      expect(phase(status: 'voided', now: t0), SoloPhase.voided);
      expect(phase(status: 'cancelled', now: t0), SoloPhase.cancelled);
    });
  });

  test('soloResubmitUntil은 서버 solo_resubmit_until과 같은 세 경우', () {
    expect(soloResubmitUntil(d, null), d);
    expect(soloResubmitUntil(d, d.subtract(const Duration(minutes: 1))), d);
    expect(soloResubmitUntil(d, g), g);
  });

  test('결과 제목·부제: 사유 다섯 + 무효 + 취소', () {
    expect(soloResultTitle(status: 'finished', result: 'kept'), AppStrings.soloResultKept);
    for (final result in ['not_started', 'below_criteria', 'deadline_passed', 'forfeit']) {
      expect(soloResultTitle(status: 'finished', result: result), AppStrings.soloResultMissed);
    }
    expect(soloResultTitle(status: 'voided', result: null), AppStrings.soloResultVoided);
    expect(soloResultTitle(status: 'cancelled', result: null), AppStrings.soloResultCancelled);

    String? sub(String status, String? result) =>
        soloResultSubtitle(status: status, result: result, startWindowMinutes: 5);
    expect(sub('finished', 'kept'), AppStrings.soloReasonKept);
    expect(sub('finished', 'not_started'), '5분 안에 시작 사진을 내지 않았어요.');
    expect(sub('finished', 'below_criteria'), AppStrings.soloReasonBelowCriteria);
    expect(sub('finished', 'deadline_passed'), AppStrings.soloReasonDeadlinePassed);
    expect(sub('finished', 'forfeit'), AppStrings.soloReasonForfeit);
    expect(sub('voided', null), AppStrings.soloReasonVoided);
    expect(sub('cancelled', null), isNull);

    expect(soloResultLabel(status: 'finished', result: 'kept'), AppStrings.soloLabelKept);
    expect(soloResultLabel(status: 'finished', result: 'forfeit'), AppStrings.soloLabelMissed);
    expect(soloResultLabel(status: 'voided', result: null), AppStrings.soloLabelVoided);
    expect(soloResultLabel(status: 'active', result: null), isNull);
  });

  test('연속 지킴 문장: 네 자리 × 0/1/큰 값, "일"·"매일"을 담지 않는다', () {
    final lines = <String>[];
    for (final n in [0, 1, 42]) {
      lines
        ..add(soloStreakLine(SoloStreakPlace.chip, n))
        ..add(soloStreakLine(SoloStreakPlace.atRisk, n))
        ..add(soloStreakLine(SoloStreakPlace.result, n, status: 'finished', result: 'kept'))
        ..add(soloStreakLine(SoloStreakPlace.result, n, status: 'finished', result: 'below_criteria'))
        ..add(soloStreakLine(SoloStreakPlace.result, n, status: 'voided'));
    }
    for (final line in lines) {
      expect(line.contains('일'), isFalse, reason: line);
      expect(line.contains('매일'), isFalse, reason: line);
    }
    expect(soloStreakLine(SoloStreakPlace.chip, 0), '연속 지킴 0번');
    expect(soloStreakLine(SoloStreakPlace.atRisk, 0), AppStrings.soloStreakFirst);
    expect(soloStreakLine(SoloStreakPlace.atRisk, 3), '지금 연속 지킴 3번 · 못 지키면 0으로 돌아가요');
    expect(soloStreakLine(SoloStreakPlace.result, 4, status: 'finished', result: 'kept'), '연속 지킴 4번이 됐어요');
    expect(soloStreakLine(SoloStreakPlace.result, 0, status: 'finished', result: 'forfeit'),
        AppStrings.soloStreakReset);
    expect(soloStreakLine(SoloStreakPlace.result, 2, status: 'voided'), AppStrings.soloStreakUnchanged);
  });

  test('빠른 선택은 오름차순이고 1~10080 안이며 기본값이 목록에 있다', () {
    final sorted = [...soloDurationQuickPicks]..sort();
    expect(soloDurationQuickPicks, sorted);
    for (final m in soloDurationQuickPicks) {
      expect(validateDurationMinutes(m), isNull);
    }
    expect(soloDurationQuickPicks, contains(soloDefaultDurationMinutes));
  });

  test('다시 걸기 입구는 끝난(finished·voided) 내 혼자 도전에만', () {
    bool can(String status, {bool solo = true, String creator = 'me'}) =>
        canReplaySolo(isSolo: solo, creatorId: creator, myId: 'me', status: status);
    expect(can('finished'), isTrue);
    expect(can('voided'), isTrue);
    expect(can('active'), isFalse);
    expect(can('cancelled'), isFalse);
    expect(can('finished', solo: false), isFalse);
    expect(can('finished', creator: 'other'), isFalse);
  });

  test('오류 매핑: 시작과 사진 접수', () {
    PostgrestException hint(String code) => PostgrestException(message: 'x', hint: code);
    expect(soloStartErrorMessage(hint('SOLO_DAILY_LIMIT')), AppStrings.soloErrorDailyLimit);
    expect(soloStartErrorMessage(hint('CONSENT_REQUIRED')), AppStrings.aiConsentRequired);
    expect(soloStartErrorMessage(hint('CHECK_INVALID')), AppStrings.battleErrorCheckInvalid);
    expect(soloStartErrorMessage(hint('SOLO_REPLAY_INVALID')), AppStrings.soloErrorReplayInvalid);
    expect(soloStartErrorMessage(hint('SOLO_DURATION_INVALID')), AppStrings.battleDurationOutOfRange);
    expect(soloStartErrorMessage(Exception('x')), AppStrings.soloStartFailed);

    const e = SubmissionException.new;
    expect(soloEvidenceErrorMessage(e('START_WINDOW_CLOSED')), AppStrings.soloErrorStartWindowClosed);
    expect(soloEvidenceErrorMessage(e('SOLO_JUDGING')), AppStrings.soloErrorJudging);
    expect(soloEvidenceErrorMessage(e('SOLO_NO_ATTEMPTS_LEFT')), AppStrings.soloErrorNoAttempts);
    expect(soloEvidenceErrorMessage(e('DEADLINE_PASSED')), AppStrings.battleErrorDeadlinePassed);
    expect(soloEvidenceErrorMessage(e('DEADLINE_PASSED'), wasInGrace: true), AppStrings.soloErrorGracePassed);
    expect(soloEvidenceErrorMessage(e('CAPTURE_TIME_MISMATCH')), AppStrings.battleErrorCaptureTimeMismatch);
    expect(soloEvidenceErrorMessage(e('SOLO_START_PHOTO_REUSED')), AppStrings.battleEvidenceSubmitFailed);
    expect(soloEvidenceErrorMessage(e('모르는 코드')), AppStrings.battleEvidenceSubmitFailed);
    expect(soloErrorNeedsSettle(e('START_WINDOW_CLOSED')), isTrue);
    expect(soloErrorNeedsSettle(e('SOLO_JUDGING')), isFalse);
    expect(isSoloAlreadySettled(hint('SOLO_ALREADY_SETTLED')), isTrue);
  });

  test('카운트다운과 남은 시간 표시', () {
    expect(soloCountdownLabel(const Duration(minutes: 4, seconds: 12)), '4:12');
    expect(soloCountdownLabel(const Duration(seconds: -3)), '0:00');
    expect(soloCountdownLabel(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
    expect(soloLeftAmount(const Duration(hours: 1, minutes: 12, seconds: 30)), '1시간 12분');
    expect(soloLeftAmount(const Duration(days: 2, hours: 4, minutes: 5)), '2일 4시간');
    // 대결·투두와 같은 규칙(formatRemaining): 1분 미만은 초, 지났으면 0초.
    expect(soloLeftAmount(const Duration(seconds: 30)), '30초');
    expect(soloLeftAmount(const Duration(seconds: -5)), '0초');
    expect(soloLeftAmount(const Duration(minutes: 90)), formatRemaining(const Duration(minutes: 90)));
    final now = DateTime(2026, 12, 1, 12);
    expect(soloDeadlineLine(now.add(const Duration(minutes: 25, seconds: 30)), now), '마감까지 25분');
    // 24시간 이상은 날짜·시각으로도 읽힌다.
    expect(soloDeadlineLine(DateTime(2026, 12, 3, 15), now), '12월 3일 (목) 오후 3:00까지 · 2일 3시간 남음');
    expect(soloDeadlineLine(DateTime(2026, 12, 6, 0, 5), now), '12월 6일 (일) 오전 12:05까지 · 4일 12시간 남음');
  });

  test('모델 파싱: Battle.isSolo, SoloChallenge, SoloSetup, PlayerStats.soloStreak', () {
    final battle = Battle.fromMap({
      'id': 'b1',
      'type': 'speed',
      'status': 'active',
      'title': '설거지',
      'creator_id': 'me',
      'created_at': '2026-12-01T03:00:00Z',
      'is_solo': true,
    });
    expect(battle.isSolo, isTrue);
    expect(
      Battle.fromMap({
        'id': 'b2',
        'type': 'speed',
        'status': 'active',
        'title': '사람',
        'creator_id': 'me',
        'created_at': '2026-12-01T03:00:00Z',
      }).isSolo,
      isFalse,
    );

    final solo = SoloChallenge.fromMap({
      'battle_id': 'b1',
      'start_window_until': '2026-12-01T03:05:00Z',
      'start_proved_at': null,
      'start_proof': null,
      'finish_count': 1,
      'retry_deadline_at': '2026-12-01T03:33:00Z',
      'result': null,
      'replay_of': 'b0',
    });
    expect(solo.isStartProved, isFalse);
    expect(solo.finishCount, 1);
    expect(solo.retryDeadlineAt, DateTime.utc(2026, 12, 1, 3, 33));
    expect(solo.replayOf, 'b0');

    final setup = SoloSetup.fromMap({
      'daily_limit': 2,
      'daily_left': 1,
      'streak': 3,
      'start_window_seconds': 300,
      'retry_grace_seconds': 300,
      'finish_attempt_limit': 2,
    });
    expect(setup.dailyLeft, 1);
    expect(setup.streak, 3);
    expect(setup.startWindowMinutes, 5);
    expect(setup.retryGraceMinutes, 5);

    expect(PlayerStats.fromMap({'score': 1, 'wins': 0, 'losses': 0, 'draws': 0}).soloStreak, 0);
    expect(PlayerStats.fromMap({'score': 1, 'solo_streak': 4}).soloStreak, 4);

    expect(SoloSubmitResult.fromMap({'kind': 'finish', 'judged': 'retry_scheduled'}).isJudgingDelayed, isTrue);
    expect(SoloSubmitResult.fromMap({'kind': 'finish', 'judged': 'finished'}).isJudgingDelayed, isFalse);
  });
}
