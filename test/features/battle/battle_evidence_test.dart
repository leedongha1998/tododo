import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:todododo/core/strings.dart';
import 'package:todododo/features/battle/data/battle.dart';
import 'package:todododo/features/battle/data/battle_participant.dart';
import 'package:todododo/features/battle/data/battle_repository.dart';
import 'package:todododo/features/battle/data/battle_submission.dart';
import 'package:todododo/features/battle/data/solo_challenge.dart';
import 'package:todododo/features/battle/data/solo_setup.dart';
import 'package:todododo/features/battle/data/criteria_check_result.dart';
import 'package:todododo/features/battle/data/evidence_camera.dart';
import 'package:todododo/features/battle/data/open_recruit_page.dart';
import 'package:todododo/features/battle/data/player_card.dart';
import 'package:todododo/features/battle/data/submission_result.dart';
import 'package:todododo/features/battle/data/vs_intro_seen_store.dart';
import 'package:todododo/features/battle/domain/battle_detail.dart';
import 'package:todododo/features/battle/domain/battle_providers.dart';
import 'package:todododo/features/battle/presentation/battle_detail_screen.dart';
import '../../helpers/text_finders.dart';

/// 1x1 PNG. 미리보기 틀이 진짜 사진을 그리게 하려고 쓴다.
final _photoBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _FakeCamera implements EvidenceCamera {
  int captureCount = 0;

  @override
  Future<EvidenceShot?> capture() async {
    captureCount++;
    return EvidenceShot(bytes: _photoBytes, capturedAt: DateTime.utc(2026, 9, 16, 3));
  }
}

class _FakeBattleRepository implements BattleRepository {
  // 제출 즉시 판정하지 않으므로(mutual-judge 2단계) 결과는 submissionId뿐이다 — 화면은 이 값으로
  // 분기하지 않고 항상 서버를 다시 읽는다.
  final SubmissionResult result = const SubmissionResult(submissionId: 1);
  String? uploadedBattleId;
  DateTime? sentCapturedAt;
  int submitCount = 0;

  @override
  Future<String> uploadEvidencePhoto({
    required String battleId,
    required Uint8List bytes,
  }) async {
    uploadedBattleId = battleId;
    return '$battleId/me/photo.jpg';
  }

  @override
  Future<SubmissionResult> submitEvidence({
    required String battleId,
    required String objectPath,
    required DateTime capturedAt,
  }) async {
    submitCount++;
    sentCapturedAt = capturedAt;
    return result;
  }

  @override
  Future<List<BattleSubmission>> fetchSubmissions(String battleId) async => const [];

  @override
  Future<String> createEvidencePhotoUrl(String path) async => 'https://example.com/$path';

  @override
  Future<PlayerCard> fetchPlayerCard(String userId) async =>
      const PlayerCard(userId: 'friend', displayName: '친구', score: 3, wins: 1, losses: 0, draws: 0);

  @override
  Future<String> createBattle({required String checkId, required int durationMinutes}) async => 'b';

  @override
  Future<int> updateBattleCriteria({required String battleId, required String checkId}) async => 1;

  @override
  Future<MyLimits> fetchMyLimits() async => const MyLimits(
        consented: true,
        criteriaCallsLeft: 10,
      );

  @override
  Future<OpenRecruitPage> fetchOpenRecruits({int limit = openRecruitPageSize, RecruitCursor? cursor, String? query, String? type, String? durationBand}) async => const OpenRecruitPage.empty();

  @override
  Future<Battle?> fetchOpenRecruitBattle(String battleId) async => null;

  @override
  Future<List<Battle>> fetchMyRecruits() async => const [];

  @override
  Future<Map<String, String>> fetchDisplayNames(Iterable<String> ids) async => {};

  @override
  Future<void> joinBattle(String battleId, int criteriaVersion) async {}

  @override
  Future<void> cancelBattle(String battleId) async {}

  // 혼자 도전은 이 테스트의 사정권이 아니다. 내 대결 탭·상세가 부르더라도 빈 값으로 지나간다.
  @override
  Future<SoloSetup> fetchSoloSetup() async => const SoloSetup(
        dailyLimit: 2,
        dailyLeft: 2,
        streak: 0,
        startWindowSeconds: 300,
        retryGraceSeconds: 300,
        finishAttemptLimit: 2,
      );

  @override
  Future<String> startSoloChallenge({required String checkId, required int durationMinutes}) async =>
      'solo';

  @override
  Future<String> startSoloReplay({
    required String sourceBattleId,
    required int durationMinutes,
  }) async =>
      'solo';

  @override
  Future<int> settleMySoloChallenges() async => 0;

  @override
  Future<List<SoloChallenge>> fetchSoloChallenges(Iterable<String> battleIds) async => const [];

  @override
  Future<List<BattleSubmission>> fetchSubmissionsOf(Iterable<String> battleIds) async => const [];

  @override
  Future<SoloSubmitResult> submitSoloEvidence({
    required String battleId,
    required String objectPath,
    required DateTime capturedAt,
    required String kind,
  }) async =>
      SoloSubmitResult(kind: kind);

  @override
  Future<void> forfeitBattle(String battleId) async {}

  @override
  Future<String> submitJudgment({
    required String battleId,
    required bool passed,
    String? superiorId,
  }) async =>
      'judging';

  @override
  Future<List<Battle>> fetchMyBattles() async => const [];

  @override
  Future<Battle> fetchBattle(String battleId) => throw UnimplementedError();

  @override
  Future<List<BattleParticipant>> fetchParticipants(String battleId) async => const [];

  @override
  Future<List<BattleParticipant>> fetchParticipantsOf(Iterable<String> battleIds) async =>
      const [];
}

class _SeenAllStore implements VsIntroSeenStore {
  const _SeenAllStore();

  @override
  Future<bool> hasSeen(String userId, String battleId) async => true;

  @override
  Future<void> markSeen(String userId, String battleId) async {}
}

BattleDetail _detail({
  String type = 'speed',
  String status = 'active',
  bool myHasSubmitted = false,
  bool opponentHasSubmitted = false,
  List<BattleSubmission> submissions = const [],
}) {
  final battle = Battle(
    id: 'b1',
    type: type,
    status: status,
    title: '책상 정리하기',
    creatorId: 'me',
    opponentId: 'friend',
    createdAt: DateTime(2026, 9, 15),
    startedAt: DateTime(2026, 9, 15),
    deadlineAt: DateTime.now().add(const Duration(days: 1)),
    judgingOpenedAt: status == 'judging' ? DateTime.now() : null,
    minCriteria: const ['상판이 보인다'],
    superiorityCriteria: type == 'quality' ? const ['먼지가 없다'] : null,
  );
  return BattleDetail(
    battle: battle,
    me: BattleParticipant(battleId: 'b1', userId: 'me', hasSubmitted: myHasSubmitted),
    opponent: BattleParticipant(
      battleId: 'b1',
      userId: 'friend',
      hasSubmitted: opponentHasSubmitted,
    ),
    myName: '나',
    opponentName: '친구',
    submissions: submissions,
  );
}

Widget _screen(BattleDetail detail, _FakeBattleRepository repository, _FakeCamera camera) {
  return ProviderScope(
    overrides: [
      battleDetailProvider(detail.battle.id).overrideWith((ref) async => detail),
      battleRepositoryProvider.overrideWithValue(repository),
      evidenceCameraProvider.overrideWithValue(camera),
      vsIntroSeenStoreProvider.overrideWithValue(const _SeenAllStore()),
    ],
    child: MaterialApp(home: BattleDetailScreen(battleId: detail.battle.id)),
  );
}

void main() {
  testWidgets('속도전 진행 중(미제출)이면 사진 찍기 버튼이 보인다', (tester) async {
    await tester.pumpWidget(_screen(_detail(), _FakeBattleRepository(), _FakeCamera()));
    await tester.pumpAndSettle();

    expect(findText(AppStrings.battleEvidenceTakePhoto), findsOneWidget);
    // 갤러리에서 고르는 길은 어디에도 없다.
    expect(findTextContaining('갤러리'), findsNothing);
    // 속도전도 찍기 전에는 10분 제약을 말하지 않는다(아직 뜻이 없다). 미리보기에만 붙는 줄이다.
    expect(findText(AppStrings.battleEvidenceCaptureWindow), findsNothing);
  });

  testWidgets('사진을 찍으면 미리보기와 제출·다시 찍기가 나온다', (tester) async {
    final camera = _FakeCamera();
    await tester.pumpWidget(_screen(_detail(), _FakeBattleRepository(), camera));
    await tester.pumpAndSettle();

    await tester.tap(findText(AppStrings.battleEvidenceTakePhoto));
    await tester.pumpAndSettle();

    expect(camera.captureCount, 1);
    expect(findText(AppStrings.battleEvidenceSubmit), findsOneWidget);
    expect(findText(AppStrings.battleEvidenceRetake), findsOneWidget);
    // mobile-ux M5: 10분 제약을 업로드를 다 마친 뒤가 아니라 여기서 먼저 말한다.
    expect(findText(AppStrings.battleEvidenceCaptureWindow), findsOneWidget);
  });

  testWidgets('제출하면 서버를 다시 읽고 업로드·전송 정보가 맞는다', (tester) async {
    final repository = _FakeBattleRepository();
    await tester.pumpWidget(_screen(_detail(), repository, _FakeCamera()));
    await tester.pumpAndSettle();

    await tester.tap(findText(AppStrings.battleEvidenceTakePhoto));
    await tester.pumpAndSettle();
    final submitButton = findText(AppStrings.battleEvidenceSubmit);
    // 미리보기가 길어 제출 버튼이 기본 테스트 화면(800x600) 아래로 밀린다.
    await tester.ensureVisible(submitButton);
    await tester.pumpAndSettle();
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(repository.submitCount, 1);
    // 촬영 시각은 UTC로 서버에 간다(서버가 수신 시각과 대조한다).
    expect(repository.sentCapturedAt!.isUtc, isTrue);
  });

  testWidgets('속도전: 이미 냈고 상대가 아직이면 사진 바꾸기 버튼이 보인다', (tester) async {
    final detail = _detail(myHasSubmitted: true);
    await tester.pumpWidget(_screen(detail, _FakeBattleRepository(), _FakeCamera()));
    await tester.pumpAndSettle();

    expect(findText(AppStrings.battleEvidenceReplace), findsOneWidget);
    // "상대가 제출하기 전까지 바꿀 수 있어요"는 한 번만 — 교체 시각 갱신을 함께 말하는 힌트로(후속 결정 7).
    expect(findText(AppStrings.battleEvidenceReplaceHint), findsOneWidget);
    expect(findText(AppStrings.battleEvidenceSubmittedWaitingOpponent), findsNothing);
    expect(findTextContaining('상대가 제출하기 전까지'), findsOneWidget);
    expect(findText(AppStrings.battleEvidenceTakePhoto), findsNothing);
  });

  // 상대가 내지 않은 채 판정 창이 열린 경우(속도전 한쪽 제출). 제출 자리는 닫히고,
  // 내가 판정할 증거가 없다는 사실만 보인다.
  testWidgets('상호 판정 창(judging)이면 두 유형 모두 제출 자리가 없다', (tester) async {
    for (final type in ['speed', 'quality']) {
      await tester.pumpWidget(
        _screen(
          _detail(type: type, status: 'judging', myHasSubmitted: true),
          _FakeBattleRepository(),
          _FakeCamera(),
        ),
      );
      await tester.pumpAndSettle();

      expect(findText(AppStrings.battleJudgmentNothingTitle), findsOneWidget, reason: type);
      expect(findText(AppStrings.battleEvidenceTakePhoto), findsNothing, reason: type);

      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('상대 영역은 제출 사실만 보여 준다(시각·사진·판정 없음)', (tester) async {
    final detail = _detail(opponentHasSubmitted: true);

    await tester.pumpWidget(_screen(detail, _FakeBattleRepository(), _FakeCamera()));
    await tester.pumpAndSettle();

    expect(findText(AppStrings.battleEvidenceOpponentSubmitted), findsOneWidget);
  });

  testWidgets('상대가 아직 내지 않았으면 그 사실만 보인다', (tester) async {
    await tester.pumpWidget(_screen(_detail(), _FakeBattleRepository(), _FakeCamera()));
    await tester.pumpAndSettle();

    expect(findText(AppStrings.battleEvidenceOpponentWaiting), findsOneWidget);
  });

  testWidgets('품질전은 확인 다이얼로그를 거쳐야 제출된다', (tester) async {
    final repository = _FakeBattleRepository();
    await tester.pumpWidget(_screen(_detail(type: 'quality'), repository, _FakeCamera()));
    await tester.pumpAndSettle();

    expect(findText(AppStrings.battleEvidenceQualityOnce), findsOneWidget);
    // 찍기 전에는 10분 제약을 말하지 않는다(아직 뜻이 없다).
    expect(findText(AppStrings.battleEvidenceCaptureWindow), findsNothing);

    await tester.tap(findText(AppStrings.battleEvidenceTakePhoto));
    await tester.pumpAndSettle();

    // mobile-ux M5: 품질전 미리보기도 같은 줄을 받는다. 한 번만 낼 수 있어 거부당하면 더 아프다.
    expect(findText(AppStrings.battleEvidenceCaptureWindow), findsOneWidget);

    final submitButton = findText(AppStrings.battleEvidenceQualitySubmit);
    // 미리보기가 길어 제출 버튼이 기본 테스트 화면(800x600) 아래로 밀린다.
    await tester.ensureVisible(submitButton);
    await tester.pumpAndSettle();
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    // 확인하기 전에는 제출하지 않는다(재제출 수단이 없으므로).
    expect(findText(AppStrings.battleEvidenceQualityConfirm), findsOneWidget);
    expect(repository.submitCount, 0);

    await tester.tap(findText(AppStrings.battleEvidenceSubmit));
    await tester.pumpAndSettle();

    expect(repository.submitCount, 1);
  });

  testWidgets('품질전: 이미 냈으면 상대를 기다리고 다시 찍을 수 없다', (tester) async {
    await tester.pumpWidget(
      _screen(
        _detail(type: 'quality', myHasSubmitted: true),
        _FakeBattleRepository(),
        _FakeCamera(),
      ),
    );
    await tester.pumpAndSettle();

    expect(findText(AppStrings.battleEvidenceQualityWaiting), findsOneWidget);
    expect(findText(AppStrings.battleEvidenceTakePhoto), findsNothing);
  });

  // spec 수용 기준: "종결 후에는 양쪽이 서로의 증거와 판정 사유를 볼 수 있다".
  // 진행 중에 가리는 일은 서버(RLS)가 하므로, 화면은 받은 행을 그대로 보여 주기만 한다.
  testWidgets('종결된 뒤에는 양쪽 제출이 사유와 함께 열린다', (tester) async {
    final when = DateTime.now().subtract(const Duration(hours: 2));
    BattleSubmission submission(int id, String userId, String? reason) => BattleSubmission(
          id: id,
          battleId: 'b1',
          userId: userId,
          objectPath: null,
          capturedAt: when,
          submittedAt: when,
          reason: reason,
        );

    await tester.pumpWidget(
      _screen(
        _detail(
          status: 'finished',
          submissions: [
            submission(1, 'me', null),
            submission(2, 'friend', '물건이 그대로 남아 있다'),
          ],
        ),
        _FakeBattleRepository(),
        _FakeCamera(),
      ),
    );
    await tester.pumpAndSettle();

    expect(findText('물건이 그대로 남아 있다'), findsOneWidget);
    // 끝난 대결에는 제출 자리가 없다.
    expect(findText(AppStrings.battleEvidenceTakePhoto), findsNothing);
  });
}
