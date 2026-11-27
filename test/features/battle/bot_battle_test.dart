import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:todododo/core/strings.dart';
import 'package:todododo/core/widgets/app_tag.dart';
import 'package:todododo/features/battle/data/battle.dart';
import 'package:todododo/features/battle/data/battle_participant.dart';
import 'package:todododo/features/battle/data/battle_repository.dart';
import 'package:todododo/features/battle/data/battle_submission.dart';
import 'package:todododo/features/battle/data/player_card.dart';
import 'package:todododo/features/battle/data/vs_intro_seen_store.dart';
import 'package:todododo/features/battle/domain/battle_detail.dart';
import 'package:todododo/features/battle/domain/battle_outcome.dart';
import 'package:todododo/features/battle/domain/battle_providers.dart';
import 'package:todododo/features/battle/presentation/battle_detail_screen.dart';
import 'package:todododo/features/profile/domain/battle_record.dart';
import 'package:todododo/features/profile/presentation/battle_records_screen.dart';

import '../../helpers/text_finders.dart';

/// 연습 대결 상세와 결과. **승패·점수·상태는 전부 서버 값**이므로 여기서 보는 것은
/// "무엇을 보여 주고 무엇을 묻지 않는가"뿐이다 — 특히 **상호 판정을 묻지 않는 것**(그 입력이
/// 서버에 들어올 자리가 없다)과 **누가 판정했는지가 보이는 것**이 중요하다.
class _BotRepository implements BattleRepository {
  final playerCardCalls = <String>[];
  int settleCalls = 0;

  @override
  Future<int> settleMyBotBattles() async {
    settleCalls++;
    return 0;
  }

  @override
  Future<PlayerCard> fetchPlayerCard(String userId) async {
    playerCardCalls.add(userId);
    return const PlayerCard(userId: 'bot', displayName: '연습 봇', score: 999, wins: 999);
  }

  @override
  Future<String> createEvidencePhotoUrl(String path) async =>
      throw Exception('서명 URL은 이 테스트의 사정권이 아니다');

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _SeenAllStore implements VsIntroSeenStore {
  const _SeenAllStore();

  @override
  Future<bool> hasSeen(String userId, String battleId) async => true;

  @override
  Future<void> markSeen(String userId, String battleId) async {}
}

final _now = DateTime(2026, 11, 27, 12);

BattleSubmission _mySubmission({String? verdictSource, bool? meetsCriteria = true}) =>
    BattleSubmission(
      id: 1,
      battleId: 'b1',
      userId: 'me',
      objectPath: 'b1/me/photo.jpg',
      capturedAt: _now.add(const Duration(minutes: 3)),
      submittedAt: _now.add(const Duration(minutes: 3)),
      meetsCriteria: meetsCriteria,
      verdictSource: verdictSource,
    );

/// 봇의 제출 행. **사진도 촬영 시각도 없다**(서버가 null로 둔다). 판정 대상이 아니므로
/// 판정 창이 열릴 때 자동으로 유효한 완료가 된다.
BattleSubmission _botSubmission() => BattleSubmission(
      id: 2,
      battleId: 'b1',
      userId: 'bot',
      submittedAt: _now.add(const Duration(minutes: 6)),
      meetsCriteria: true,
      verdictSource: 'auto',
    );

BattleDetail _botDetail({
  String judge = 'self',
  String status = 'active',
  String? myOutcome,
  int? scoreDelta,
  String? winnerId,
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
    winnerId: winnerId,
    createdAt: _now,
    startedAt: _now,
    deadlineAt: _now.add(const Duration(minutes: 10)),
    judgingOpenedAt: status == 'active' ? null : _now.add(const Duration(minutes: 6)),
    judgeDeadlineAt: status == 'active' ? null : _now.add(const Duration(hours: 24)),
    durationMinutes: 10,
    minCriteria: const ['싱크대 안에 씻지 않은 그릇이나 컵이 보이지 않는다'],
    isBot: true,
    botJudge: judge,
  );
  return BattleDetail(
    battle: battle,
    me: BattleParticipant(
      battleId: 'b1',
      userId: 'me',
      hasSubmitted: myHasSubmitted,
      outcome: myOutcome,
      scoreDeltaApplied: scoreDelta,
    ),
    opponent: const BattleParticipant(battleId: 'b1', userId: 'bot'),
    myName: '나',
    opponentName: '연습 봇',
    submissions: submissions,
  );
}

Widget _detailScreen(BattleDetail detail, _BotRepository repository) {
  return ProviderScope(
    overrides: [
      battleDetailProvider(detail.battle.id).overrideWith((ref) async => detail),
      battleRepositoryProvider.overrideWithValue(repository),
      vsIntroSeenStoreProvider.overrideWithValue(const _SeenAllStore()),
      // 봇 칸에는 사진이 없고, 내 사진의 서명 URL은 이 테스트의 사정권이 아니다.
      evidencePhotoUrlProvider('b1/me/photo.jpg')
          .overrideWith((ref) => Future<String>.error('no storage in tests')),
    ],
    child: MaterialApp(home: BattleDetailScreen(battleId: detail.battle.id)),
  );
}

Finder _tag(String label) => find.byWidgetPredicate(
      (widget) => widget is AppTag && widget.label == label,
    );

void main() {
  group('진행 중', () {
    testWidgets('연습 배지와 판정자 태그가 함께 보이고 전적을 조회하지 않는다', (tester) async {
      final repository = _BotRepository();
      await tester.pumpWidget(_detailScreen(_botDetail(), repository));
      await tester.pumpAndSettle();

      expect(_tag(AppStrings.botBattleBadge), findsOneWidget);
      // **누가 판정하는지가 보인다** — 판정자가 승부의 근거이므로 뭉개지 않는다.
      expect(_tag(AppStrings.botBattleJudgeTagSelf), findsOneWidget);
      expect(findText('연습 봇'), findsOneWidget);
      expect(findText(AppStrings.botBattleOpponentLabel), findsOneWidget);
      // 봇 칸은 빈 칸도 가짜 이미지도 아니다 — 사실과 "기간 안 어느 시각에 완료한다"를 적고,
      // 누가 내 사진을 판정하는지도 그 자리에서 말한다.
      expect(findText(AppStrings.botBattleNoEvidence), findsOneWidget);
      expect(findText(AppStrings.botBattleOpponentWaiting), findsOneWidget);
      expect(findText(AppStrings.botBattleJudgeNoticeSelf), findsOneWidget);
      // 점수·승패 숫자가 한 자도 없다(조회 자체를 하지 않는다).
      expect(repository.playerCardCalls, isEmpty);
      // 상호 판정을 묻지 않는다.
      expect(findText(AppStrings.battleJudgmentMinQuestion), findsNothing);
      expect(findText(AppStrings.battleJudgmentFailed), findsNothing);
      // 사진 마감은 보이고 **판정 기한 줄은 없다**(그 기한이 걸리는 경로가 없다).
      expect(findTextContaining(AppStrings.battleSubmitDeadlineLabel), findsOneWidget);
      expect(findTextContaining(AppStrings.battleJudgeDeadlineLabel), findsNothing);
      // 빠져나가는 유일한 길은 그대로 있다.
      expect(findText(AppStrings.battleForfeit), findsWidgets);
    });

    testWidgets('AI가 판정하는 길에서는 그 사실을 상대 칸이 말한다', (tester) async {
      await tester.pumpWidget(_detailScreen(_botDetail(judge: 'ai'), _BotRepository()));
      await tester.pumpAndSettle();

      expect(_tag(AppStrings.botBattleJudgeTagAi), findsOneWidget);
      expect(findText(AppStrings.botBattleJudgeNoticeAi), findsOneWidget);
    });

    testWidgets('이 변경 전 기록에는 판정자 태그를 붙이지 않는다', (tester) async {
      await tester.pumpWidget(_detailScreen(_botDetail(judge: 'auto'), _BotRepository()));
      await tester.pumpAndSettle();

      expect(_tag(AppStrings.botBattleBadge), findsOneWidget);
      expect(_tag(AppStrings.botBattleJudgeTagAi), findsNothing);
      expect(_tag(AppStrings.botBattleJudgeTagSelf), findsNothing);
      // 폐기된 "봇은 판정하지 않아 그대로 인정됐어요"를 되살리지 않는다.
      expect(findText(AppStrings.botBattleJudgeNoticeSelf), findsNothing);
      expect(findText(AppStrings.botBattleJudgeNoticeAi), findsNothing);
    });
  });

  group('판정 창', () {
    testWidgets('AI 판정을 기다리는 동안 그 사실만 말하고 묻지 않는다', (tester) async {
      await tester.pumpWidget(
        _detailScreen(
          _botDetail(judge: 'ai', status: 'judging', myHasSubmitted: true),
          _BotRepository(),
        ),
      );
      await tester.pumpAndSettle();

      expect(findText(AppStrings.botBattleJudgingAi), findsOneWidget);
      expect(findText(AppStrings.battleJudgmentMinQuestion), findsNothing);
      expect(findText(AppStrings.battleJudgmentPassed), findsNothing);
      expect(findText(AppStrings.battleJudgmentFailed), findsNothing);
      // 판정 기한 줄을 그리지 않는다(10분 연습에서 "23시간 59분 남음"은 거짓에 가깝다).
      expect(findTextContaining(AppStrings.battleJudgeDeadlineLabel), findsNothing);
    });

    testWidgets('내가 판정하는 길의 창이 사고로 남으면 끝났다고만 말한다', (tester) async {
      await tester.pumpWidget(
        _detailScreen(
          _botDetail(status: 'judging', myHasSubmitted: true),
          _BotRepository(),
        ),
      );
      await tester.pumpAndSettle();

      expect(findText(AppStrings.botBattleJudgingDone), findsOneWidget);
      expect(findText(AppStrings.battleJudgmentMinQuestion), findsNothing);
    });
  });

  group('결과', () {
    testWidgets('이기면 봇보다 먼저 완료했다고 말하고 내 판정이 남는다', (tester) async {
      final detail = _botDetail(
        status: 'finished',
        winnerId: 'me',
        myOutcome: 'win',
        scoreDelta: 1,
        myHasSubmitted: true,
        submissions: [_mySubmission(verdictSource: 'self'), _botSubmission()],
      );
      await tester.pumpWidget(_detailScreen(detail, _BotRepository()));
      await tester.pumpAndSettle();

      expect(findText(AppStrings.battleYouWon), findsOneWidget);
      expect(findText(AppStrings.botBattleWon), findsOneWidget);
      expect(findText(AppStrings.battleScoreDelta(1)), findsOneWidget);
      // **결과를 "앱이 인정함"이 아니라 "내가 인정함"으로 말한다**(T18과 함께 두는 두 번째 장치).
      expect(findText(AppStrings.botBattleVerdictSelfPass), findsOneWidget);
    });

    testWidgets('기준을 통과하지 못해 졌으면 미제출과 다른 문장을 쓴다', (tester) async {
      final detail = _botDetail(
        status: 'finished',
        winnerId: 'bot',
        myOutcome: 'loss',
        scoreDelta: -1,
        myHasSubmitted: true,
        submissions: [
          _mySubmission(verdictSource: 'self', meetsCriteria: false),
          _botSubmission(),
        ],
      );
      await tester.pumpWidget(_detailScreen(detail, _BotRepository()));
      await tester.pumpAndSettle();

      expect(findText(AppStrings.battleYouLost), findsOneWidget);
      // 점수는 미제출과 같은 -1이지만 **사용자에게 하는 말이 다르다.**
      expect(findText(AppStrings.botBattleFailedCriteria), findsOneWidget);
      expect(findText(AppStrings.botBattleLossNoSubmission), findsNothing);
      expect(findText(AppStrings.botBattleVerdictSelfFail), findsOneWidget);
    });

    testWidgets('사진을 내지 않고 마감까지 두면 그 사실을 부제가 말한다', (tester) async {
      final detail = _botDetail(
        status: 'finished',
        winnerId: 'bot',
        myOutcome: 'loss',
        scoreDelta: -1,
        submissions: [_botSubmission()],
      );
      await tester.pumpWidget(_detailScreen(detail, _BotRepository()));
      await tester.pumpAndSettle();

      expect(findText(AppStrings.botBattleLossNoSubmission), findsOneWidget);
      expect(findText(AppStrings.botBattleFailedCriteria), findsNothing);
      expect(findText(AppStrings.battleEvidenceNoSubmission), findsOneWidget);
    });

    testWidgets('기준은 통과했지만 봇이 먼저 완료한 경우 (두 길에서 참이 됐다)', (tester) async {
      final detail = _botDetail(
        status: 'finished',
        winnerId: 'bot',
        myOutcome: 'completed_loss',
        scoreDelta: -1,
        myHasSubmitted: true,
        submissions: [_mySubmission(verdictSource: 'self'), _botSubmission()],
      );
      await tester.pumpWidget(_detailScreen(detail, _BotRepository()));
      await tester.pumpAndSettle();

      expect(findText(AppStrings.botBattleCompletedLoss), findsOneWidget);
      // 사람 대결의 "감점이 줄었다" 설명은 쓰지 않는다(연습은 -1 하나뿐이다).
      expect(findText(AppStrings.battleCompletedLoss), findsNothing);
      // 봇 칸: 사진 자리를 비우지 않고 완료 시각과 사실을 둔다.
      expect(findTextContaining(AppStrings.botBattleDoneAtLabel), findsOneWidget);
      expect(findText(AppStrings.botBattleNoEvidence), findsOneWidget);
    });

    testWidgets('AI가 판정한 결과는 AI가 봤다고 말한다', (tester) async {
      final detail = _botDetail(
        judge: 'ai',
        status: 'finished',
        winnerId: 'me',
        myOutcome: 'win',
        scoreDelta: 1,
        myHasSubmitted: true,
        submissions: [_mySubmission(verdictSource: 'ai'), _botSubmission()],
      );
      await tester.pumpWidget(_detailScreen(detail, _BotRepository()));
      await tester.pumpAndSettle();

      expect(findText(AppStrings.botBattleVerdictAi), findsOneWidget);
      expect(findText(AppStrings.botBattleVerdictSelfPass), findsNothing);
    });

    testWidgets('무효로 끝나면 그날의 횟수가 돌아왔다고 말한다', (tester) async {
      final detail = _botDetail(
        judge: 'ai',
        status: 'voided',
        myHasSubmitted: true,
        submissions: [_mySubmission(meetsCriteria: null), _botSubmission()],
      );
      await tester.pumpWidget(_detailScreen(detail, _BotRepository()));
      await tester.pumpAndSettle();

      expect(findText(AppStrings.battleVoidedMessage), findsOneWidget);
      expect(findText(AppStrings.botBattleVoidedRefund), findsOneWidget);
    });
  });

  testWidgets('기록 카드에 연습 배지와 판정자 태그가 붙는다', (tester) async {
    final battle = Battle(
      id: 'b1',
      type: 'speed',
      status: 'finished',
      title: '설거지하기',
      creatorId: 'me',
      opponentId: 'bot',
      winnerId: 'me',
      createdAt: _now,
      isBot: true,
      botJudge: 'self',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BattleRecordTile(
            record: BattleRecord(
              battle: battle,
              otherPartyName: '연습 봇',
              result: BattleResult.win,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(_tag(AppStrings.botBattleBadge), findsOneWidget);
    expect(_tag(AppStrings.botBattleJudgeTagSelf), findsOneWidget);
    expect(findText('vs 연습 봇'), findsOneWidget);
  });
}
