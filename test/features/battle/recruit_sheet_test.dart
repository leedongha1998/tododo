import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthState, PostgrestException, User;

import 'package:todododo/core/navigation/app_tab.dart';
import 'package:todododo/core/strings.dart';
import 'package:todododo/features/auth/data/auth_repository.dart';
import 'package:todododo/features/auth/domain/auth_providers.dart';
import 'package:todododo/features/battle/data/ai_consent.dart';
import 'package:todododo/features/battle/data/battle.dart';
import 'package:todododo/features/battle/data/battle_participant.dart';
import 'package:todododo/features/battle/data/battle_submission.dart';
import 'package:todododo/features/battle/data/solo_challenge.dart';
import 'package:todododo/features/battle/data/solo_setup.dart';
import 'package:todododo/features/battle/data/submission_result.dart';
import 'package:todododo/features/battle/data/battle_repository.dart';
import 'package:todododo/features/battle/data/criteria_check_result.dart';
import 'package:todododo/features/battle/data/open_recruit.dart';
import 'package:todododo/features/battle/data/open_recruit_page.dart';
import 'package:todododo/features/battle/data/player_card.dart';
import 'package:todododo/features/battle/data/profile.dart';
import 'package:todododo/features/battle/data/vs_intro_seen_store.dart';
import 'package:todododo/features/battle/domain/ai_consent_providers.dart';
import 'package:todododo/features/battle/domain/battle_providers.dart';
import 'package:todododo/features/battle/presentation/battle_chips.dart';
import 'package:todododo/features/battle/presentation/battle_recruits_screen.dart';
import 'package:todododo/features/profile/domain/profile_providers.dart';

import '../../core/push/push_fakes.dart';
import '../../helpers/text_finders.dart';
import '../notification/notification_fakes.dart';

class _FakeBattleRepository implements BattleRepository {
  _FakeBattleRepository({this.joinError});

  Object? joinError;
  int joinCount = 0;
  int? lastVersion;

  @override
  Future<void> joinBattle(String battleId, int criteriaVersion) async {
    joinCount++;
    lastVersion = criteriaVersion;
    final error = joinError;
    if (error != null) throw error;
  }

  @override
  Future<PlayerCard> fetchPlayerCard(String userId) async =>
      const PlayerCard(userId: 'creator1', displayName: '도윤');

  /// 서버가 내주는 모집 묶음. 피드 provider가 이 값을 그대로 받아 그린다.
  List<OpenRecruit> recruits = const [];

  /// 참가 직전에 기준이 바뀐 상황: 그 대결 한 건을 다시 읽으면 이 값이 돌아온다.
  /// null이면 "더 이상 모집이 아니다"(매칭·취소)라는 뜻이다.
  Battle? refreshedBattle;
  int refreshCount = 0;

  @override
  Future<OpenRecruitPage> fetchOpenRecruits({
    int limit = openRecruitPageSize,
    RecruitCursor? cursor,
    String? query,
    String? type,
    String? durationBand,
  }) async => OpenRecruitPage(items: recruits, nextCursor: null, hasMore: false);

  @override
  Future<Battle?> fetchOpenRecruitBattle(String battleId) async {
    refreshCount++;
    return refreshedBattle;
  }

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
  Future<List<Battle>> fetchMyRecruits() async => const [];

  @override
  Future<Map<String, String>> fetchDisplayNames(Iterable<String> ids) async => {};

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

  @override
  Future<String> createEvidencePhotoUrl(String path) async => 'https://example.com/$path';

  @override
  Future<List<BattleSubmission>> fetchSubmissions(String battleId) async => const [];

  @override
  Future<String> uploadEvidencePhoto({
    required String battleId,
    required Uint8List bytes,
  }) async =>
      '$battleId/me/photo.jpg';

  @override
  Future<SubmissionResult> submitEvidence({
    required String battleId,
    required String objectPath,
    required DateTime capturedAt,
  }) async =>
      const SubmissionResult(submissionId: 1);
}

class _SignedInAuthRepository implements AuthRepository {
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();

  @override
  User? get currentUser => const User(
        id: 'me',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-09-16T00:00:00Z',
      );

  @override
  Future<void> signInWithGoogle() async {}

  @override
  Future<void> signOut() async {}

  @override
  Future<void> deleteAccount() async {}
}

class _SeenAllStore extends VsIntroSeenStore {
  const _SeenAllStore();

  @override
  Future<bool> hasSeen(String userId, String battleId) async => true;

  @override
  Future<void> markSeen(String userId, String battleId) async {}
}

Battle _qualityBattle({int criteriaVersion = 1, List<String>? minCriteria}) {
  return Battle(
    id: 'b1',
    type: 'quality',
    status: 'pending',
    title: '책상 정리하기',
    creatorId: 'creator1',
    createdAt: DateTime(2026, 9, 16),
    durationMinutes: 4320,
    minCriteria: minCriteria ?? const ['상판이 보인다'],
    superiorityCriteria: const ['먼지가 없다'],
    criteriaVersion: criteriaVersion,
  );
}

OpenRecruit _recruitOf(Battle battle) => OpenRecruit(
      battle: battle,
      creator: const PlayerCard(
        userId: 'creator1',
        displayName: '도윤',
        score: 9,
        wins: 3,
        losses: 0,
        draws: 0,
      ),
    );

Future<ProviderContainer> _pumpSheet(
  WidgetTester tester, {
  required _FakeBattleRepository repository,
  Battle? battle,
  Battle? refreshed,
}) async {
  final target = battle ?? _qualityBattle();
  // 목록은 provider override가 아니라 가짜 repository가 내준다(피드가 실제 notifier를 거친다).
  repository.recruits = [_recruitOf(target)];
  repository.refreshedBattle = refreshed;
  final container = ProviderContainer(
    overrides: [
      ...notificationOverrides,
      battleRepositoryProvider.overrideWithValue(repository),
      authRepositoryProvider.overrideWithValue(_SignedInAuthRepository()),
      vsIntroSeenStoreProvider.overrideWithValue(const _SeenAllStore()),
      ...pushOverrides(),
      myAiConsentProvider.overrideWith(
        (ref) async => AiConsent(version: '2026-09-14', consentedAt: DateTime(2026, 9, 16)),
      ),
      myProfileProvider.overrideWith((ref) async => const Profile(id: 'me', displayName: '민지')),
      mySoloSummariesProvider.overrideWith((ref) async => const []),
      myBattlesProvider.overrideWith((ref) async => const []),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: BattleRecruitsScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _openSheet(WidgetTester tester) async {
  await tester.tap(findText('책상 정리하기'));
  await tester.pumpAndSettle();
}

Future<void> _tapJoin(WidgetTester tester) async {
  // 시트가 800x600 테스트 화면보다 길 수 있어 참가 버튼까지 먼저 스크롤한다.
  await tester.ensureVisible(findText(AppStrings.battleRecruitJoinWithCriteria));
  await tester.pumpAndSettle();
  await tester.tap(findText(AppStrings.battleRecruitJoinWithCriteria));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('모집 상세 시트에 두 기준 목록·유형 설명·기간·생성자 전적이 보인다', (tester) async {
    await _pumpSheet(tester, repository: _FakeBattleRepository());
    await _openSheet(tester);

    expect(findText(AppStrings.battleCriteriaMinTitle), findsOneWidget);
    // 첫 기준과 생성자 카드는 뒤에 남아 있는 목록 카드에도 있어 두 번 잡힌다.
    expect(findText('상판이 보인다'), findsWidgets);
    // 품질전은 우열 기준도 참가 전에 공개된다(결정 67). 카드에는 없고 시트에만 있다.
    expect(findText(AppStrings.battleCriteriaSuperiorityTitle), findsOneWidget);
    expect(findText('먼지가 없다'), findsOneWidget);
    expect(findText(AppStrings.battleTypeQualityTagline), findsOneWidget);
    expect(findText(battleDurationLabel(4320)), findsWidgets);
    expect(findText(AppStrings.playerScoreLabel(9)), findsWidgets);
    expect(findText(AppStrings.playerRecordLabel(3, 0, 0)), findsWidgets);
    expect(findText(AppStrings.battleRecruitJoinWithCriteria), findsOneWidget);
  });

  testWidgets('속도전 시트에는 우열 기준 블록이 없다', (tester) async {
    final speed = Battle(
      id: 'b1',
      type: 'speed',
      status: 'pending',
      title: '책상 정리하기',
      creatorId: 'creator1',
      createdAt: DateTime(2026, 9, 16),
      durationMinutes: 1440,
      minCriteria: const ['상판이 보인다'],
    );
    await _pumpSheet(tester, repository: _FakeBattleRepository(), battle: speed);
    await _openSheet(tester);

    expect(findText(AppStrings.battleCriteriaSuperiorityTitle), findsNothing);
    expect(findText(AppStrings.battleTypeSpeedTagline), findsOneWidget);
  });

  testWidgets('참가에 성공하면 시트가 닫히고 토스트 뒤 내 대결 탭으로 간다', (tester) async {
    final repository = _FakeBattleRepository();
    final container = await _pumpSheet(tester, repository: repository);
    await _openSheet(tester);
    await _tapJoin(tester);

    // 내가 확인한 기준 버전이 그대로 서버로 간다.
    expect(repository.joinCount, 1);
    expect(repository.lastVersion, 1);
    expect(findText(AppStrings.battleRecruitJoinWithCriteria), findsNothing);
    expect(findText(AppStrings.battleJoined), findsOneWidget);
    expect(container.read(selectedTabProvider), AppTab.myBattles);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('그 사이 기준이 바뀌었으면 참가가 성립하지 않고 바뀐 기준을 다시 보여 준다', (tester) async {
    final repository = _FakeBattleRepository(
      joinError: PostgrestException(message: '기준이 바뀌었습니다.', hint: 'CRITERIA_CHANGED'),
    );
    await _pumpSheet(
      tester,
      repository: repository,
      refreshed: _qualityBattle(
        criteriaVersion: 2,
        minCriteria: const ['상판이 완전히 비어 있다'],
      ),
    );
    await _openSheet(tester);
    await _tapJoin(tester);

    expect(findText(AppStrings.battleCriteriaChanged), findsOneWidget);
    // 목록(묶음)을 다시 읽지 않고 이 대결 한 건만 다시 읽는다. 그래서 새 기준은 시트에 보인다.
    expect(repository.refreshCount, 1);
    expect(findText('상판이 완전히 비어 있다'), findsWidgets);
    // 시트는 열린 채로 남아 바뀐 기준을 확인한 뒤 다시 참가할 수 있다.
    expect(findText(AppStrings.battleRecruitJoinWithCriteria), findsOneWidget);
    expect(findText(AppStrings.battleJoined), findsNothing);

    // 새 버전으로 다시 참가한다.
    repository.joinError = null;
    await _tapJoin(tester);
    expect(repository.lastVersion, 2);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  // 기준이 바뀐 줄 알고 다시 읽었는데 그 사이 매칭·취소된 경우. 서버가 내주지 않는 것이 그 신호다.
  testWidgets('기준을 다시 읽는 사이 모집이 사라졌으면 시트를 닫는다', (tester) async {
    final repository = _FakeBattleRepository(
      joinError: PostgrestException(message: '기준이 바뀌었습니다.', hint: 'CRITERIA_CHANGED'),
    );
    await _pumpSheet(tester, repository: repository);
    await _openSheet(tester);
    await _tapJoin(tester);

    expect(repository.refreshCount, 1);
    expect(findText(AppStrings.battleRecruitJoinWithCriteria), findsNothing);
    expect(findText(AppStrings.battleCriteriaChanged), findsNothing);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('이미 다른 사람이 참가했으면 시트를 닫고 알린다', (tester) async {
    final repository = _FakeBattleRepository(
      joinError: PostgrestException(message: '이미 매칭', hint: 'ALREADY_MATCHED'),
    );
    await _pumpSheet(tester, repository: repository);
    await _openSheet(tester);
    await _tapJoin(tester);

    expect(findText(AppStrings.battleErrorAlreadyMatched), findsOneWidget);
    expect(findText(AppStrings.battleRecruitJoinWithCriteria), findsNothing);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
