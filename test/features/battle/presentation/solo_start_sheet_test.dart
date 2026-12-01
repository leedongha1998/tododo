import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todododo/core/strings.dart';
import 'package:todododo/features/battle/data/solo_setup.dart';
import 'package:todododo/features/battle/domain/battle_providers.dart';
import 'package:todododo/features/battle/presentation/solo_start_sheet.dart';

import '../../../helpers/text_finders.dart';

const _setup = SoloSetup(
  dailyLimit: 2,
  dailyLeft: 1,
  streak: 3,
  startWindowSeconds: 300,
  retryGraceSeconds: 300,
  finishAttemptLimit: 2,
);

Widget _app(SoloStartRequest request, {SoloSetup setup = _setup}) {
  return ProviderScope(
    overrides: [soloSetupProvider.overrideWith((ref) async => setup)],
    child: MaterialApp(home: Scaffold(body: SoloStartSheet(request: request))),
  );
}

void main() {
  testWidgets('시작 확인 시트는 시작 전에 5분 규칙과 점수·연속 지킴을 보여 준다', (tester) async {
    await tester.pumpWidget(_app(const SoloNewStart(
      title: '설거지',
      minCriteria: ['싱크대가 비어 있다'],
      checkId: 'c1',
      durationMinutes: 30,
    )));
    await tester.pumpAndSettle();

    expect(findText(AppStrings.soloStartRuleWindow(5)), findsOneWidget);
    expect(findText(AppStrings.soloStartRuleScore(2)), findsOneWidget);
    expect(findText('지금 연속 지킴 3번 · 못 지키면 0으로 돌아가요'), findsOneWidget);
    expect(findText(AppStrings.soloDailyLeft(1, 2)), findsOneWidget);
    expect(findWidgetWithText(FilledButton, AppStrings.soloStartNow), findsOneWidget);
  });

  testWidgets('다시 걸기 모드에서 제목·기준은 읽기만 하고 마감만 고를 수 있다', (tester) async {
    await tester.pumpWidget(_app(const SoloReplayStart(
      title: '설거지',
      minCriteria: ['싱크대가 비어 있다'],
      sourceBattleId: 'b0',
      previousDurationMinutes: 30,
    )));
    await tester.pumpAndSettle();

    expect(findText('설거지'), findsOneWidget);
    expect(findText('싱크대가 비어 있다'), findsOneWidget);
    expect(findText(AppStrings.soloReplayCriteriaNote), findsOneWidget);
    // 편집 칸이 없다(직접 입력을 켜기 전에는 텍스트 입력이 하나도 없다).
    expect(find.byType(TextField), findsNothing);
    expect(findText(AppStrings.soloStartRuleWindow(5)), findsOneWidget);
  });

  testWidgets('오늘 횟수를 다 쓰면 시작 버튼이 막히고 이유가 보인다', (tester) async {
    await tester.pumpWidget(_app(
      const SoloNewStart(title: '설거지', minCriteria: ['보인다'], checkId: 'c1', durationMinutes: 30),
      setup: const SoloSetup(
        dailyLimit: 2,
        dailyLeft: 0,
        streak: 0,
        startWindowSeconds: 300,
        retryGraceSeconds: 300,
        finishAttemptLimit: 2,
      ),
    ));
    await tester.pumpAndSettle();

    expect(findText(AppStrings.soloDailyNone(2)), findsOneWidget);
    expect(findText(AppStrings.soloStreakFirst), findsOneWidget);
    final button = tester.widget<FilledButton>(findWidgetWithText(FilledButton, AppStrings.soloStartNow));
    expect(button.onPressed, isNull);
  });
}
