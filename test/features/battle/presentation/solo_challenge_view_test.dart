import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todododo/core/strings.dart';
import 'package:todododo/features/battle/data/battle.dart';
import 'package:todododo/features/battle/data/battle_participant.dart';
import 'package:todododo/features/battle/data/battle_submission.dart';
import 'package:todododo/features/battle/data/solo_challenge.dart';
import 'package:todododo/features/battle/domain/battle_providers.dart';
import 'package:todododo/features/battle/domain/solo_detail.dart';
import 'package:todododo/features/battle/presentation/battle_detail_screen.dart';
import 'package:todododo/features/battle/presentation/solo_challenge_view.dart';

import '../../../helpers/text_finders.dart';

SoloDetail _detail({
  required DateTime deadlineAt,
  required DateTime startWindowUntil,
  DateTime? startProvedAt,
  BattleSubmission? finish,
  int finishCount = 0,
  DateTime? retryDeadlineAt,
  int streak = 2,
}) {
  final now = DateTime.now();
  return SoloDetail(
    battle: Battle(
      id: 's1',
      type: 'speed',
      status: 'active',
      title: '설거지',
      creatorId: 'me',
      createdAt: now,
      startedAt: now.subtract(const Duration(minutes: 1)),
      deadlineAt: deadlineAt,
      durationMinutes: 30,
      minCriteria: const ['싱크대가 비어 있다'],
      isSolo: true,
    ),
    solo: SoloChallenge(
      battleId: 's1',
      startWindowUntil: startWindowUntil,
      startProvedAt: startProvedAt,
      startProof: startProvedAt == null ? null : 'finish',
      finishCount: finishCount,
      retryDeadlineAt: retryDeadlineAt,
    ),
    me: const BattleParticipant(battleId: 's1', userId: 'me'),
    finish: finish,
    streak: streak,
    startWindowMinutes: 5,
    retryGraceMinutes: 5,
    attemptLimit: 2,
  );
}

Widget _app(SoloDetail detail) => ProviderScope(
      overrides: [
        battleIsSoloProvider('s1').overrideWith((ref) async => true),
        soloDetailProvider('s1').overrideWith((ref) async => detail),
      ],
      child: const MaterialApp(home: BattleDetailScreen(battleId: 's1')),
    );

void main() {
  testWidgets('상세 화면은 혼자 도전을 갈라 그리고, 시작 창에서는 시작 사진 찍기가 첫 버튼이다', (tester) async {
    final now = DateTime.now();
    await tester.pumpWidget(_app(_detail(
      deadlineAt: now.add(const Duration(minutes: 30)),
      startWindowUntil: now.add(const Duration(minutes: 4, seconds: 30)),
    )));
    await tester.pump();
    await tester.pump();

    expect(find.byType(SoloChallengeView), findsOneWidget);
    expect(findTextContaining('시작 사진까지 4:'), findsOneWidget);
    expect(findText('지금 연속 지킴 2번 · 못 지키면 0으로 돌아가요'), findsOneWidget);
    // 주 버튼은 시작 사진, 보조 버튼은 바로 마무리. 갤러리 진입점은 없다(앱 카메라만).
    expect(findWidgetWithText(FilledButton, AppStrings.soloShootStart), findsOneWidget);
    expect(findWidgetWithText(OutlinedButton, AppStrings.soloShootFinishNow), findsOneWidget);
    expect(findTextContaining('갤러리'), findsNothing);
    expect(find.byIcon(Icons.photo_library), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('재도전 유예 중에는 유예 카운트다운과 다시 찍기가 보이고 시작 사진 찍기는 없다', (tester) async {
    final now = DateTime.now();
    await tester.pumpWidget(_app(_detail(
      deadlineAt: now.subtract(const Duration(minutes: 1)),
      startWindowUntil: now.subtract(const Duration(minutes: 20)),
      startProvedAt: now.subtract(const Duration(minutes: 25)),
      finishCount: 1,
      retryDeadlineAt: now.add(const Duration(minutes: 3, seconds: 30)),
      finish: BattleSubmission(
        id: 1,
        battleId: 's1',
        userId: 'me',
        objectPath: 's1/me/f1.jpg',
        capturedAt: now.subtract(const Duration(minutes: 3)),
        submittedAt: now.subtract(const Duration(minutes: 3)),
        meetsCriteria: false,
        verdictSource: 'ai',
        reason: '그릇이 남아 있다',
      ),
    )));
    await tester.pump();
    await tester.pump();

    expect(findTextContaining('마지막 사진까지 3:'), findsOneWidget);
    expect(findText(AppStrings.soloRetryGraceBody(5)), findsOneWidget);
    expect(findText('그릇이 남아 있다'), findsOneWidget);
    expect(findWidgetWithText(FilledButton, AppStrings.soloShootAgain), findsOneWidget);
    expect(findText(AppStrings.soloShootStart), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });
}
