import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:todododo/core/strings.dart';
import 'package:todododo/features/battle/data/battle.dart';
import 'package:todododo/features/battle/data/battle_participant.dart';
import 'package:todododo/features/battle/data/battle_repository.dart';
import 'package:todododo/features/battle/data/bot_battle_setup.dart';
import 'package:todododo/features/battle/data/vs_intro_seen_store.dart';
import 'package:todododo/features/battle/domain/battle_detail.dart';
import 'package:todododo/features/battle/domain/battle_providers.dart';
import 'package:todododo/features/battle/presentation/bot_battle_start_screen.dart';

import '../../helpers/text_finders.dart';

/// 연습 대결 시작 화면. **제목은 내가 쓰고 판정자를 고른다**(spec T2·T10).
///
/// 보는 것은 "무엇을 묻고 무엇을 미리 말하는가"다 — 기간(10분)·봇의 목표 시각·하루 2회 판단은
/// 전부 서버가 하고 화면은 그 값을 그리기만 한다.
const _defaultLine = '사진에 내가 하기로 한 일을 끝낸 모습이 보인다';

class _StartRepository implements BattleRepository {
  _StartRepository({this.dailyLeft = 2, this.failWith});

  final int dailyLeft;
  final Object? failWith;

  final startedTitles = <String>[];
  final startedCriteria = <List<String>>[];

  @override
  Future<BotBattleSetup> fetchBotBattleSetup() async => BotBattleSetup(
        dailyLimit: 2,
        dailyLeft: dailyLeft,
        defaultCriteria: const [_defaultLine],
      );

  @override
  Future<String> startBotBattleSelf({
    required String title,
    required List<String> minCriteria,
  }) async {
    if (failWith != null) throw failWith!;
    startedTitles.add(title);
    startedCriteria.add(minCriteria);
    return 'b1';
  }

  @override
  Future<int> settleMyBotBattles() async => 0;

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

/// 시작에 성공하면 상세로 갈아 끼운다. 그 화면이 서버를 다시 읽지 않게 둔다.
BattleDetail _startedDetail() {
  final now = DateTime(2026, 11, 27, 12);
  return BattleDetail(
    battle: Battle(
      id: 'b1',
      type: 'speed',
      status: 'active',
      title: '설거지하기',
      creatorId: 'me',
      opponentId: 'bot',
      createdAt: now,
      startedAt: now,
      deadlineAt: now.add(const Duration(minutes: 10)),
      durationMinutes: 10,
      minCriteria: const [_defaultLine],
      isBot: true,
      botJudge: 'self',
    ),
    me: const BattleParticipant(battleId: 'b1', userId: 'me'),
    opponent: const BattleParticipant(battleId: 'b1', userId: 'bot'),
    myName: '나',
    opponentName: '연습 봇',
  );
}

Widget _screen(_StartRepository repository) {
  return ProviderScope(
    overrides: [
      battleRepositoryProvider.overrideWithValue(repository),
      battleDetailProvider('b1').overrideWith((ref) async => _startedDetail()),
      vsIntroSeenStoreProvider.overrideWithValue(const _SeenAllStore()),
    ],
    child: const MaterialApp(home: BotBattleStartScreen()),
  );
}

/// 한 화면에 제목·판정자·기준·시작 버튼이 모두 있어 기본 테스트 창(600dp)에는 들어가지 않는다.
/// 세로를 넉넉히 주고 띄운다 — `ListView`는 화면 밖 자식을 아예 만들지 않아 finder가 못 찾는다.
Future<void> _pump(WidgetTester tester, _StartRepository repository) async {
  tester.view.physicalSize = const Size(1080, 3600);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(_screen(repository));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _enterTitle(WidgetTester tester, String title) async {
  await tester.enterText(find.byType(TextField).first, title);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('제목을 쓰기 전에는 시작할 수 없다', (tester) async {
    await _pump(tester, _StartRepository());

    expect(findText(AppStrings.botBattleTitleHint), findsOneWidget);
    final button = findWidgetWithText(FilledButton, AppStrings.botBattleStartSelf);
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    await _enterTitle(tester, '설거지하기');
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
  });

  testWidgets('판정자 두 칸이 대등하게 보이고, 고르면 그 길의 사실이 보인다', (tester) async {
    await _pump(tester, _StartRepository());

    // 두 선택지가 **둘 다** 보인다(어느 쪽도 숨기지 않는다).
    expect(findText(AppStrings.botBattleJudgeSectionTitle), findsOneWidget);
    expect(findText(AppStrings.botBattleJudgeAi), findsOneWidget);
    expect(findText(AppStrings.botBattleJudgeSelf), findsOneWidget);

    // 기본은 내가 판정이다(지금 단계의 임시값 — plan.md "임시로 둔 것").
    expect(findText(AppStrings.botBattleJudgeFactsSelf), findsOneWidget);
    expect(findText(AppStrings.botBattleJudgeFactsAi), findsNothing);
    expect(findText(AppStrings.botBattleSelfCriteriaHint), findsOneWidget);

    await _tap(tester, findText(AppStrings.botBattleJudgeAi));

    // 고른 길의 사실 블록이 바뀐다. AI 판정은 동의와 기준 생성 횟수를 말한다.
    expect(findText(AppStrings.botBattleJudgeFactsAi), findsOneWidget);
    expect(findText(AppStrings.botBattleJudgeFactsSelf), findsNothing);
    // 그 길은 아직 시작할 수 없다 — **버튼을 주고 아무 일도 일어나지 않는 쪽이 더 나쁘다.**
    expect(findText(AppStrings.botBattleJudgeAiNotReady), findsOneWidget);
    expect(findWidgetWithText(FilledButton, AppStrings.botBattleStartSelf), findsNothing);
    // 기준 입력도 그 길에서는 없다(기준은 AI가 만든다).
    expect(findText(AppStrings.botBattleSelfCriteriaHint), findsNothing);
  });

  testWidgets('오늘 횟수를 다 쓰면 두 길이 함께 막힌다', (tester) async {
    await _pump(tester, _StartRepository(dailyLeft: 0));

    expect(findText(AppStrings.botBattleDailyLeft(0, 2)), findsOneWidget);
    expect(findText(AppStrings.botBattleDailyNone), findsOneWidget);

    await _enterTitle(tester, '설거지하기');
    final button = findWidgetWithText(FilledButton, AppStrings.botBattleStartSelf);
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
  });

  testWidgets('기준을 비워 두고도 시작할 수 있고, 비운 기준은 빈 목록으로 보낸다', (tester) async {
    final repository = _StartRepository();
    await _pump(tester, repository);

    // 비워 두면 무엇으로 판정하게 되는지가 보인다(문장은 **서버가 준 값**이다).
    expect(findText(AppStrings.botBattleSelfCriteriaDefaultHint(_defaultLine)), findsOneWidget);

    await _enterTitle(tester, ' 설거지하기 ');
    await _tap(tester, findWidgetWithText(FilledButton, AppStrings.botBattleStartSelf));
    await _tap(tester, findWidgetWithText(FilledButton, AppStrings.botBattleStartNow));

    // 제목은 다듬어 보내고, 기준은 빈 목록이다 — 서버가 기본 문장 한 줄을 넣는다.
    expect(repository.startedTitles, ['설거지하기']);
    expect(repository.startedCriteria, [<String>[]]);
  });

  testWidgets('쓴 기준은 공백을 다듬어 보내고 확인 시트에서 전문이 보인다', (tester) async {
    final repository = _StartRepository();
    await _pump(tester, repository);

    await _enterTitle(tester, '설거지하기');
    await tester.enterText(find.byType(TextField).at(1), '  싱크대가 비어 있다  ');
    await tester.pumpAndSettle();

    await _tap(tester, findWidgetWithText(FilledButton, AppStrings.botBattleStartSelf));

    // 앞 화면이 입력 칸이었으므로 **확정된 기준 전문을 확인 시트에서 보여 준다.**
    expect(findText('싱크대가 비어 있다'), findsWidgets);
    // 시작 전에 말해야 하는 사실들.
    expect(findText(AppStrings.botBattleStartNoticeBot), findsOneWidget);
    expect(findText(AppStrings.botBattleStartNoticeFail), findsOneWidget);
    expect(findText(AppStrings.botBattleStartNoticeDuration), findsOneWidget);
    expect(findText(AppStrings.botBattleStartNoticeJudgeSelf), findsOneWidget);
    expect(findText(AppStrings.botBattleStartNoticeScore), findsOneWidget);
    // 봇의 목표 시각은 비율도 숫자도 적지 않는다.
    expect(findTextContaining('50'), findsNothing);
    expect(findTextContaining('85'), findsNothing);

    await _tap(tester, findWidgetWithText(FilledButton, AppStrings.botBattleStartNow));
    expect(repository.startedCriteria, [
      ['싱크대가 비어 있다'],
    ]);
  });

  testWidgets('시작이 거부되면 서버 메시지가 아니라 그 코드의 문구로 알린다', (tester) async {
    final repository = _StartRepository(
      failWith: PostgrestException(message: '오늘 연습 대결 횟수를 다 썼습니다.', hint: 'BOT_DAILY_LIMIT'),
    );
    await _pump(tester, repository);

    await _enterTitle(tester, '설거지하기');
    await _tap(tester, findWidgetWithText(FilledButton, AppStrings.botBattleStartSelf));
    await _tap(tester, findWidgetWithText(FilledButton, AppStrings.botBattleStartNow));

    expect(findText(AppStrings.botBattleErrorDailyLimit), findsOneWidget);
    expect(repository.startedTitles, isEmpty);
  });
}
