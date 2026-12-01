import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/supabase/supabase_init.dart';
import '../data/battle.dart';
import '../data/battle_criteria_repository.dart';
import '../data/battle_participant.dart';
import '../data/battle_repository.dart';
import '../data/criteria_check_result.dart';
import '../data/evidence_camera.dart';
import '../data/player_card.dart';
import '../data/solo_setup.dart';
import '../data/vs_intro_seen_store.dart';
import 'battle_detail.dart';
import 'battle_summary.dart';
import 'solo_detail.dart';
import 'solo_summary.dart';

final battleRepositoryProvider = Provider<BattleRepository>((ref) {
  return BattleRepository(supabase);
});

final battleCriteriaRepositoryProvider = Provider<BattleCriteriaRepository>((ref) {
  return BattleCriteriaRepository(supabase);
});

/// 오늘 남은 기준 생성 횟수와 모집·대결 한도. 대결 만들기 화면의 사전 안내용.
final myLimitsProvider = FutureProvider.autoDispose<MyLimits>((ref) {
  return ref.watch(battleRepositoryProvider).fetchMyLimits();
});

// 대결 목록류 provider는 화면을 떠나면 캐시를 비우는 autoDispose를 쓴다.
// 그래야 상대가 참가/제출하는 등 서버 쪽 변화가 있어도 화면에 다시 들어올 때 최신 상태를 가져온다.
// 남이 올린 모집 목록은 묶음·검색·필터가 붙어 `openRecruitFeedProvider`(open_recruit_feed.dart)로 옮겼다.

/// 상대·모집 생성자의 전적 카드. 서버가 공개 범위를 막으므로 임의 사용자로는 실패한다.
final playerCardProvider = FutureProvider.autoDispose.family<PlayerCard, String>((ref, userId) {
  return ref.watch(battleRepositoryProvider).fetchPlayerCard(userId);
});

final myRecruitsProvider = FutureProvider.autoDispose<List<Battle>>((ref) async {
  return ref.watch(battleRepositoryProvider).fetchMyRecruits();
});

/// 이 대결이 혼자 도전인지(상세 화면이 무엇을 그릴지 가른다). 알림·기록·내 대결 카드가 전부
/// `BattleDetailScreen(battleId)`로 들어오므로 그 화면이 이 값으로 갈라 그린다(design §5.1).
final battleIsSoloProvider = FutureProvider.autoDispose.family<bool, String>((ref, battleId) async {
  final battle = await ref.watch(battleRepositoryProvider).fetchBattle(battleId);
  return battle.isSolo;
});

/// 혼자 도전 사전 값(하루 남은 횟수·연속 지킴·시작 창·유예). 시작에 성공하면 무효화한다.
final soloSetupProvider = FutureProvider.autoDispose<SoloSetup>((ref) {
  return ref.watch(battleRepositoryProvider).fetchSoloSetup();
});

/// 끝날 때가 된 내 혼자 도전을 서버가 지금 정산하게 한다. 끝난 수를 돌려주고, 실패하면 0이다.
///
/// **실패를 `debugPrint`만 남긴다**(CLAUDE.md "에러는 삼키지 않는다"의 예외 —
/// `settle_my_solo_challenges`, design §5.10). 관문이 아니고(cron이 1분마다 같은 일을 한다),
/// 사용자가 할 수 있는 일이 없고, 다음 새로고침에서 저절로 맞는다. 삼키지 않으면 혼자 도전 하나의
/// 예외가 **내 대결 탭 전체**를 오류 화면으로 만든다(목록을 읽기 전에 부른다).
Future<int> wakeSoloSettlement(BattleRepository repo) async {
  try {
    return await repo.settleMySoloChallenges();
  } catch (error) {
    debugPrint('settleMySoloChallenges failed: $error');
    return 0;
  }
}

/// 진행 중인 내 혼자 도전 카드들. 내 대결 탭이 사람 대결 목록과 따로 그린다.
final mySoloSummariesProvider = FutureProvider.autoDispose<List<SoloSummary>>((ref) async {
  final repo = ref.watch(battleRepositoryProvider);
  await wakeSoloSettlement(repo);
  final battles = (await repo.fetchMyBattles()).where((b) => b.isSolo).toList();
  final ids = battles.map((b) => b.id).toList();
  final solos = await repo.fetchSoloChallenges(ids);
  final submissions = await repo.fetchSubmissionsOf(ids);
  final setup = await repo.fetchSoloSetup();
  return [
    for (final battle in battles)
      if (solos.where((s) => s.battleId == battle.id).firstOrNull case final solo?)
        SoloSummary(
          battle: battle,
          solo: solo,
          finish: submissions.where((s) => s.battleId == battle.id).firstOrNull,
          attemptLimit: setup.finishAttemptLimit,
        ),
  ];
});

/// 혼자 도전 상세. 진행 중이면 먼저 깨워 끝날 때가 된 판을 그 자리에서 정산한다.
final soloDetailProvider = FutureProvider.autoDispose.family<SoloDetail, String>((ref, battleId) async {
  final repo = ref.watch(battleRepositoryProvider);
  final myId = supabase.auth.currentUser!.id;
  var battle = await repo.fetchBattle(battleId);
  if (battle.status == 'active') {
    if (await wakeSoloSettlement(repo) > 0) battle = await repo.fetchBattle(battleId);
  }
  final solos = await repo.fetchSoloChallenges([battleId]);
  final participants = await repo.fetchParticipants(battleId);
  final submissions = await repo.fetchSubmissions(battleId);
  final setup = await repo.fetchSoloSetup();
  return SoloDetail(
    battle: battle,
    solo: solos.single,
    me: participants.firstWhere((p) => p.userId == myId),
    finish: submissions.where((s) => s.userId == myId).firstOrNull,
    streak: setup.streak,
    startWindowMinutes: setup.startWindowMinutes,
    retryGraceMinutes: setup.retryGraceMinutes,
    attemptLimit: setup.finishAttemptLimit,
  );
});

final myBattlesProvider = FutureProvider.autoDispose<List<BattleSummary>>((ref) async {
  final repo = ref.watch(battleRepositoryProvider);
  final myId = supabase.auth.currentUser!.id;
  // 혼자 도전은 상대가 없어 이 목록(상대 이름·참가자 요약)에 들지 않는다 — mySoloSummariesProvider가 그린다.
  final battles = (await repo.fetchMyBattles()).where((b) => !b.isSolo).toList();
  final otherIds = battles.map((b) => b.creatorId == myId ? b.opponentId! : b.creatorId);
  final names = await repo.fetchDisplayNames(otherIds);
  // 카드의 상태 줄이 "상대가 제출했다 / 내가 판정할 차례다"를 말하려면 양쪽 요약 행이 필요하다.
  // 한 번에 받은 행에서 내 것과 상대 것을 골라 쓴다 — 추가 조회는 없다.
  final participants = await repo.fetchParticipantsOf(battles.map((b) => b.id));

  BattleParticipant? participantOf(String battleId, String userId) {
    for (final participant in participants) {
      if (participant.battleId == battleId && participant.userId == userId) return participant;
    }
    return null;
  }

  return battles.map((b) {
    final otherId = b.creatorId == myId ? b.opponentId! : b.creatorId;
    return BattleSummary(
      battle: b,
      otherPartyName: names[otherId] ?? '알 수 없음',
      me: participantOf(b.id, myId),
      opponent: participantOf(b.id, otherId),
    );
  }).toList();
});

final battleDetailProvider = FutureProvider.autoDispose.family<BattleDetail, String>((ref, battleId) async {
  final repo = ref.watch(battleRepositoryProvider);
  final myId = supabase.auth.currentUser!.id;
  final battle = await repo.fetchBattle(battleId);
  final participants = await repo.fetchParticipants(battleId);
  final me = participants.firstWhere((p) => p.userId == myId);
  final opponent = participants.firstWhere((p) => p.userId != myId);
  final names = await repo.fetchDisplayNames([me.userId, opponent.userId]);
  // 진행 중에는 내 제출만 돌아온다. 상대 것을 가리는 일은 서버(RLS)가 한다.
  final submissions = await repo.fetchSubmissions(battleId);
  return BattleDetail(
    battle: battle,
    me: me,
    opponent: opponent,
    myName: names[me.userId] ?? '나',
    opponentName: names[opponent.userId] ?? '알 수 없음',
    submissions: submissions,
  );
});

/// 증거 사진 촬영(카메라 전용). 위젯 테스트에서 가짜로 바꿀 수 있게 provider로 둔다.
final evidenceCameraProvider = Provider<EvidenceCamera>((ref) => const EvidenceCamera());

/// 증거 사진의 짧은 수명 서명 URL. 발급도 Storage 조회 정책을 거치므로,
/// 진행 중 상대 사진은 여기서 실패한다(서버가 가린다).
final evidencePhotoUrlProvider = FutureProvider.autoDispose.family<String, String>((ref, path) {
  return ref.watch(battleRepositoryProvider).createEvidencePhotoUrl(path);
});

/// VS 인트로 "봤음" 기록. 위젯 테스트에서 가짜로 바꿀 수 있게 provider로 둔다.
final vsIntroSeenStoreProvider = Provider<VsIntroSeenStore>((ref) => const VsIntroSeenStore());
