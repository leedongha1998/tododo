import 'package:flutter_test/flutter_test.dart';
import 'package:todododo/core/strings.dart';
import 'package:todododo/features/battle/data/battle.dart';
import 'package:todododo/features/battle/data/battle_participant.dart';
import 'package:todododo/features/battle/data/battle_submission.dart';
import 'package:todododo/features/battle/domain/battle_detail.dart';
import 'package:todododo/features/battle/domain/bot_battle_rules.dart';

final _now = DateTime(2026, 11, 27, 12);

/// 연습 대결 상세. 화면 분기는 서버가 준 `is_bot`·`bot_judge`·제출 행에서만 갈린다 —
/// 봇의 uuid도, 봇의 목표 시각도 앱에 들어오지 않는다.
BattleDetail _botDetail({
  bool isBot = true,
  String? judge = 'self',
  String status = 'active',
  bool myHasSubmitted = false,
  List<BattleSubmission> submissions = const [],
}) {
  final battle = Battle(
    id: 'b1',
    type: 'speed',
    status: status,
    title: '설거지하기',
    creatorId: 'me',
    opponentId: 'bot',
    createdAt: _now,
    startedAt: _now,
    deadlineAt: _now.add(const Duration(minutes: 10)),
    judgingOpenedAt: status == 'active' ? null : _now,
    judgeDeadlineAt: status == 'active' ? null : _now.add(const Duration(hours: 24)),
    durationMinutes: 10,
    minCriteria: const ['싱크대 안에 씻지 않은 그릇이나 컵이 보이지 않는다'],
    isBot: isBot,
    botJudge: isBot ? judge : null,
  );
  return BattleDetail(
    battle: battle,
    me: BattleParticipant(battleId: 'b1', userId: 'me', hasSubmitted: myHasSubmitted),
    opponent: const BattleParticipant(battleId: 'b1', userId: 'bot', hasSubmitted: false),
    myName: '나',
    opponentName: '연습 봇',
    submissions: submissions,
  );
}

BattleSubmission _submission({
  required String userId,
  required DateTime submittedAt,
  String? objectPath,
  DateTime? capturedAt,
  String? verdictSource,
  bool? meetsCriteria,
}) =>
    BattleSubmission(
      id: userId == 'me' ? 1 : 2,
      battleId: 'b1',
      userId: userId,
      objectPath: objectPath,
      capturedAt: capturedAt,
      submittedAt: submittedAt,
      meetsCriteria: meetsCriteria,
      verdictSource: verdictSource,
    );

BattleSubmission _myPhoto({String? verdictSource, bool? meetsCriteria}) => _submission(
      userId: 'me',
      submittedAt: _now.add(const Duration(minutes: 3)),
      objectPath: 'b1/me/1.jpg',
      capturedAt: _now.add(const Duration(minutes: 3)),
      verdictSource: verdictSource,
      meetsCriteria: meetsCriteria,
    );

void main() {
  test('판정자는 서버 값에서 읽고 사람 대결에는 없다', () {
    expect(_botDetail(judge: 'self').botJudge, BotJudge.self);
    expect(_botDetail(judge: 'ai').botJudge, BotJudge.ai);
    // 이 변경 전 기록.
    expect(_botDetail(judge: 'auto').botJudge, BotJudge.auto);
    expect(_botDetail(isBot: false).botJudge, isNull);
  });

  test('내가 판정하는 길에서만 제출 자리에 판정 단계가 생긴다', () {
    expect(_botDetail(judge: 'self').isSelfJudged, isTrue);
    expect(_botDetail(judge: 'ai').isSelfJudged, isFalse);
    expect(_botDetail(judge: 'auto').isSelfJudged, isFalse);
    // ** 사람 대결에는 어떤 경우에도 자기 판정이 생기지 않는다 ** — 가장 위험한 전파다.
    expect(_botDetail(isBot: false).isSelfJudged, isFalse);
  });

  test('연습 대결에서는 두 길 모두 상호 판정 섹션을 그리지 않는다', () {
    // 봇은 사진을 내지 않아 판정할 증거가 없고, 내 사진의 판정은 제출 자리(내가 판정)나 AI가 한다.
    for (final judge in const ['self', 'ai', 'auto']) {
      final judging = _botDetail(judge: judge, status: 'judging');
      expect(judging.isJudging, isTrue, reason: judge);
      expect(judging.showsJudgmentQuestions, isFalse, reason: judge);
    }
    // 사람 대결은 그대로 묻는다.
    expect(_botDetail(isBot: false, status: 'judging').showsJudgmentQuestions, isTrue);
  });

  test('판정 기한 줄을 연습 대결에서 그리지 않는다', () {
    // 서버가 같은 컬럼을 채우지만 그 기한이 걸리는 경로가 없다 — 10분 연습에서 "23시간 59분 남음"은
    // 거짓에 가까운 사실이다.
    expect(_botDetail(status: 'judging').judgeDeadlineAt, isNull);
    expect(_botDetail(isBot: false, status: 'judging').judgeDeadlineAt, isNotNull);
  });

  test('연습 대결이면 상대 전적을 조회하지 않는다', () {
    expect(_botDetail().showsOpponentStats, isFalse);
    expect(_botDetail(isBot: false).showsOpponentStats, isTrue);
  });

  test('봇의 완료 시각은 서버가 그 제출 행을 내준 뒤에만 있다', () {
    // 진행 중에는 RLS가 상대 행을 주지 않으므로 알 길이 없다(미리 보여 주지 않는다).
    expect(_botDetail().botDoneAt, isNull);

    final doneAt = _now.add(const Duration(minutes: 6));
    final finished = _botDetail(
      status: 'finished',
      submissions: [_submission(userId: 'bot', submittedAt: doneAt, verdictSource: 'auto')],
    );
    expect(finished.botDoneAt, doneAt);
  });

  group('판정 출처 줄은 서버가 기록한 값만 읽는다', () {
    test('내가 통과·미달로 판정한 사진', () {
      final passed = _botDetail(
        status: 'finished',
        myHasSubmitted: true,
        submissions: [_myPhoto(verdictSource: 'self', meetsCriteria: true)],
      );
      expect(passed.myVerdictLine, AppStrings.botBattleVerdictSelfPass);
      expect(passed.myMeetsCriteria, isTrue);

      final failed = _botDetail(
        status: 'finished',
        myHasSubmitted: true,
        submissions: [_myPhoto(verdictSource: 'self', meetsCriteria: false)],
      );
      expect(failed.myVerdictLine, AppStrings.botBattleVerdictSelfFail);
      expect(failed.myMeetsCriteria, isFalse);
    });

    test('과거 기록(auto)에는 아무 줄도 그리지 않는다', () {
      // 폐기된 "봇은 판정하지 않아 그대로 인정됐어요"를 되살리지 않는다.
      final legacy = _botDetail(
        judge: 'auto',
        status: 'finished',
        myHasSubmitted: true,
        submissions: [_myPhoto(verdictSource: 'auto', meetsCriteria: true)],
      );
      expect(legacy.myVerdictLine, isNull);
    });

    test('사람 대결에는 이 줄이 없다', () {
      final human = _botDetail(
        isBot: false,
        status: 'finished',
        myHasSubmitted: true,
        submissions: [_myPhoto(verdictSource: 'opponent', meetsCriteria: true)],
      );
      expect(human.myVerdictLine, isNull);
    });
  });

  group('주기 재조회', () {
    test('내 사진을 이미 낸 진행 중 연습 대결에서 돈다', () {
      expect(_botDetail(myHasSubmitted: true).needsBotSettlePolling, isTrue);
      // 아직 내지 않았으면 할 일이 "사진 찍기"이고, 봇이 완료해도 내 첫 제출로 끝난다.
      expect(_botDetail().needsBotSettlePolling, isFalse);
      // 사람 대결에는 이 비용을 들이지 않는다.
      expect(_botDetail(isBot: false, myHasSubmitted: true).needsBotSettlePolling, isFalse);
    });

    test('AI 판정 대기(judging)에서도 돈다 — 결과를 cron이 쓴다', () {
      expect(
        _botDetail(judge: 'ai', status: 'judging', myHasSubmitted: true).needsBotSettlePolling,
        isTrue,
      );
      // 내가 판정하는 길은 그 트랜잭션에서 종결되므로 기다릴 것이 없다.
      expect(
        _botDetail(judge: 'self', status: 'judging', myHasSubmitted: true).needsBotSettlePolling,
        isFalse,
      );
      // 끝난 대결은 더 바뀔 것이 없다.
      expect(
        _botDetail(status: 'finished', myHasSubmitted: true).needsBotSettlePolling,
        isFalse,
      );
    });
  });

  test('연습 대결도 사진 교체는 사람 대결과 같은 규칙이다', () {
    // 잠기는 시점은 서버만 안다(봇의 목표 시각). 그래서 화면은 막지 않고, 서버가
    // SUBMISSION_LOCKED로 거부하면 그 문구를 연습 대결용으로 바꿔 말한다.
    final detail = _botDetail(myHasSubmitted: true);
    expect(detail.canSubmitEvidenceAt(_now), isTrue);
    expect(detail.isReplacingEvidenceAt(_now), isTrue);
    // 마감이 지나면 양쪽 다 닫힌다.
    final past = _now.add(const Duration(minutes: 11));
    expect(detail.canSubmitEvidenceAt(past), isFalse);
    expect(detail.isReplacingEvidenceAt(past), isFalse);
  });
}
