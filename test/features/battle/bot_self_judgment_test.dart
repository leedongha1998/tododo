import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:todododo/core/strings.dart';
import 'package:todododo/core/widgets/evidence_photo_frame.dart';
import 'package:todododo/features/battle/data/battle.dart';
import 'package:todododo/features/battle/data/battle_participant.dart';
import 'package:todododo/features/battle/data/battle_repository.dart';
import 'package:todododo/features/battle/data/battle_submission.dart';
import 'package:todododo/features/battle/data/evidence_camera.dart';
import 'package:todododo/features/battle/data/submission_result.dart';
import 'package:todododo/features/battle/data/vs_intro_seen_store.dart';
import 'package:todododo/features/battle/domain/battle_detail.dart';
import 'package:todododo/features/battle/domain/battle_providers.dart';
import 'package:todododo/features/battle/presentation/battle_detail_screen.dart';

import '../../helpers/text_finders.dart';

/// 내가 판정하는 연습 대결의 **제출 자리 판정**(spec T16·T17·T18).
///
/// 여기서 고정하는 것 셋.
///   ① 묻는 것이 통과/미달 두 버튼뿐이고 자유 텍스트가 없다.
///   ② **통과를 눌러도 제출이 일어나지 않는다** — 확인 한 겹을 지나야 한다. 물러나면 아무것도
///      올라가지 않고 판정하지 않은 상태로 돌아간다.
///   ③ 확인 자리에 **기준 문장과 내 사진이 함께** 있다(T18이 걸어 둔 조건).
const _criterion = '싱크대 안에 씻지 않은 그릇이나 컵이 보이지 않는다';

/// 1x1 PNG. 미리보기 틀이 진짜 사진을 그리게 하려고 쓴다.
final _photoBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _FakeCamera implements EvidenceCamera {
  int captureCount = 0;

  @override
  Future<EvidenceShot?> capture() async {
    captureCount++;
    return EvidenceShot(bytes: _photoBytes, capturedAt: DateTime(2026, 11, 27, 12, 3));
  }
}

class _SelfJudgeRepository implements BattleRepository {
  final sentVerdicts = <bool?>[];
  int uploadCount = 0;

  @override
  Future<String> uploadEvidencePhoto({
    required String battleId,
    required Uint8List bytes,
  }) async {
    uploadCount++;
    return '$battleId/me/photo.jpg';
  }

  @override
  Future<SubmissionResult> submitEvidence({
    required String battleId,
    required String objectPath,
    required DateTime capturedAt,
    bool? selfVerdict,
  }) async {
    sentVerdicts.add(selfVerdict);
    return const SubmissionResult(submissionId: 1);
  }

  @override
  Future<int> settleMyBotBattles() async => 0;

  @override
  Future<String> createEvidencePhotoUrl(String path) async => 'https://example.com/$path';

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

BattleDetail _detail({
  String judge = 'self',
  bool myHasSubmitted = false,
  bool? meetsCriteria,
}) {
  final battle = Battle(
    id: 'b1',
    type: 'speed',
    status: 'active',
    title: '설거지하기',
    creatorId: 'me',
    opponentId: 'bot',
    createdAt: _now,
    startedAt: _now,
    // 마감은 넉넉히 둔다 — 교체가 닫히는 시점은 서버만 아는 봇의 목표 시각이다.
    deadlineAt: DateTime.now().add(const Duration(minutes: 9)),
    durationMinutes: 10,
    minCriteria: const [_criterion],
    isBot: true,
    botJudge: judge,
  );
  return BattleDetail(
    battle: battle,
    me: BattleParticipant(battleId: 'b1', userId: 'me', hasSubmitted: myHasSubmitted),
    opponent: const BattleParticipant(battleId: 'b1', userId: 'bot'),
    myName: '나',
    opponentName: '연습 봇',
    submissions: myHasSubmitted
        ? [
            BattleSubmission(
              id: 1,
              battleId: 'b1',
              userId: 'me',
              objectPath: 'b1/me/photo.jpg',
              capturedAt: _now,
              submittedAt: _now,
              meetsCriteria: meetsCriteria,
              verdictSource: meetsCriteria == null ? null : 'self',
            ),
          ]
        : const [],
  );
}

Future<void> _pump(
  WidgetTester tester,
  BattleDetail detail,
  _SelfJudgeRepository repository,
  _FakeCamera camera,
) async {
  // 사진 + 기준 + 질문 + 두 칸이 한 화면에 들어가야 finder가 찾는다(화면 밖 자식은 만들어지지 않는다).
  tester.view.physicalSize = const Size(1080, 3600);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        battleDetailProvider('b1').overrideWith((ref) async => detail),
        battleRepositoryProvider.overrideWithValue(repository),
        evidenceCameraProvider.overrideWithValue(camera),
        vsIntroSeenStoreProvider.overrideWithValue(const _SeenAllStore()),
        evidencePhotoUrlProvider('b1/me/photo.jpg')
            .overrideWith((ref) => Future<String>.error('no storage in tests')),
      ],
      child: const MaterialApp(home: BattleDetailScreen(battleId: 'b1')),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('사진을 찍으면 기준과 함께 판정을 묻는다 — 제출 버튼은 없다', (tester) async {
    final camera = _FakeCamera();
    final repository = _SelfJudgeRepository();
    await _pump(tester, _detail(), repository, camera);

    await _tap(tester, findText(AppStrings.battleEvidenceTakePhoto));
    expect(camera.captureCount, 1);

    // 질문과 기준 전문이 같은 자리에 있다(무엇으로 판정하는지 보여야 판정이다).
    expect(findText(AppStrings.botBattleSelfJudgeQuestion), findsOneWidget);
    expect(findText(_criterion), findsWidgets);
    // 선택지는 정해진 버튼 둘뿐이다 — 사람 대결과 같은 라벨이다.
    expect(findText(AppStrings.battleJudgmentPassed), findsOneWidget);
    expect(findText(AppStrings.battleJudgmentFailed), findsOneWidget);
    // 제출은 선택의 결과로 일어난다 — 별도 제출 버튼이 있으면 "확인/취소" 짝으로 읽힌다.
    expect(findText(AppStrings.battleEvidenceSubmit), findsNothing);
    // 자유 텍스트 사유를 받지 않는다(제목·기준 입력 칸도 이 화면에 없다).
    expect(find.byType(TextField), findsNothing);
    // 판정하기 전에 다시 찍을 수 있다 — 아직 아무것도 올라가지 않았다.
    expect(findText(AppStrings.battleEvidenceRetake), findsOneWidget);
    expect(repository.uploadCount, 0);
  });

  testWidgets('통과를 누르면 확인 한 겹을 지나고, 그 자리에 기준과 사진이 함께 있다', (tester) async {
    final repository = _SelfJudgeRepository();
    await _pump(tester, _detail(), repository, _FakeCamera());

    await _tap(tester, findText(AppStrings.battleEvidenceTakePhoto));
    await _tap(tester, findText(AppStrings.battleJudgmentPassed));

    // ** 아직 제출되지 않았다. **
    expect(repository.uploadCount, 0);
    expect(repository.sentVerdicts, isEmpty);

    // T18이 걸어 둔 조건: 무엇을 통과라고 말하는지(사진 + 기준)와 내 판정으로 기록된다는 사실.
    expect(findText(AppStrings.botBattleSelfConfirmTitle), findsOneWidget);
    expect(findText(AppStrings.botBattleSelfConfirmBody), findsOneWidget);
    expect(findText(_criterion), findsWidgets);
    expect(find.byType(EvidencePhotoFrame), findsWidgets);
    // 물러나는 길이 분명하고, 물러나면 어떻게 되는지도 적혀 있다.
    expect(findText(AppStrings.botBattleSelfConfirmNo), findsOneWidget);
    expect(findText(AppStrings.botBattleSelfConfirmBack), findsOneWidget);
    // "정말요?" 류의 내용 없는 되묻기가 아니다.
    expect(findTextContaining('정말'), findsNothing);
  });

  testWidgets('확인에서 물러나면 아무것도 올라가지 않고 판정 자리로 돌아간다', (tester) async {
    final repository = _SelfJudgeRepository();
    await _pump(tester, _detail(), repository, _FakeCamera());

    await _tap(tester, findText(AppStrings.battleEvidenceTakePhoto));
    await _tap(tester, findText(AppStrings.battleJudgmentPassed));
    await _tap(tester, findText(AppStrings.botBattleSelfConfirmNo));

    // 서버에도 Storage에도 흔적이 없다.
    expect(repository.uploadCount, 0);
    expect(repository.sentVerdicts, isEmpty);
    // 다시 묻는 자리로 돌아왔다.
    expect(findText(AppStrings.botBattleSelfJudgeQuestion), findsOneWidget);
    expect(findText(AppStrings.botBattleSelfConfirmTitle), findsNothing);
  });

  testWidgets('확인하면 통과가 제출과 함께 간다', (tester) async {
    final repository = _SelfJudgeRepository();
    await _pump(tester, _detail(), repository, _FakeCamera());

    await _tap(tester, findText(AppStrings.battleEvidenceTakePhoto));
    await _tap(tester, findText(AppStrings.battleJudgmentPassed));
    await _tap(tester, findText(AppStrings.botBattleSelfConfirmYes));

    // 판정은 제출의 인자다 — 한 번의 호출로 둘이 함께 간다.
    expect(repository.uploadCount, 1);
    expect(repository.sentVerdicts, [true]);
  });

  testWidgets('미달은 확인 없이 바로 제출된다', (tester) async {
    final repository = _SelfJudgeRepository();
    await _pump(tester, _detail(), repository, _FakeCamera());

    await _tap(tester, findText(AppStrings.battleEvidenceTakePhoto));
    await _tap(tester, findText(AppStrings.battleJudgmentFailed));

    // 확인이 막으려는 것은 후하게 통과를 누르는 것이고 미달은 반대 방향이다.
    expect(findText(AppStrings.botBattleSelfConfirmTitle), findsNothing);
    expect(repository.sentVerdicts, [false]);
  });

  testWidgets('미달로 판정하고 끝나면 다시 찍어 판정할 수 있다고 말한다', (tester) async {
    await _pump(
      tester,
      _detail(myHasSubmitted: true, meetsCriteria: false),
      _SelfJudgeRepository(),
      _FakeCamera(),
    );

    expect(findText(AppStrings.botBattleSelfFailedNotice), findsOneWidget);
    expect(findText(AppStrings.battleEvidenceReplace), findsOneWidget);
  });

  testWidgets('AI가 판정하는 길에는 이 단계가 생기지 않는다', (tester) async {
    final repository = _SelfJudgeRepository();
    await _pump(tester, _detail(judge: 'ai'), repository, _FakeCamera());

    await _tap(tester, findText(AppStrings.battleEvidenceTakePhoto));

    // 그 길의 판정은 봇의 완료 시각에 AI가 한 번 한다 — 제출 자리에서 묻지 않는다.
    expect(findText(AppStrings.botBattleSelfJudgeQuestion), findsNothing);
    expect(findText(AppStrings.battleEvidenceSubmit), findsOneWidget);

    await _tap(tester, findText(AppStrings.battleEvidenceSubmit));
    // 자기 판정을 보내지 않는다(서버도 BOT_SELF_VERDICT_FORBIDDEN으로 거부한다).
    expect(repository.sentVerdicts, [null]);
  });
}
