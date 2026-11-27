import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'battle.dart';
import 'battle_participant.dart';
import 'battle_submission.dart';
import 'bot_battle_setup.dart';
import 'criteria_check_result.dart';
import 'jpeg_metadata.dart';
import 'open_recruit_page.dart';
import 'player_card.dart';
import 'submission_result.dart';

class BattleRepository {
  BattleRepository(this._client);

  static const _evidenceBucket = 'battle_evidence';
  static const _signedUrlSeconds = 300;
  static const _submitFunctionName = 'submit-evidence';

  final SupabaseClient _client;

  /// 검사를 통과한 기준 증서로만 대결을 만든다. 제목·유형·기준은 서버가 증서에서 복사하므로
  /// 클라이언트가 보낸 텍스트는 쓰이지 않는다.
  Future<String> createBattle({required String checkId, required int durationMinutes}) async {
    final id = await _client.rpc(
      'create_battle',
      params: {'p_check_id': checkId, 'p_duration_minutes': durationMinutes},
    );
    return id as String;
  }

  /// 모집 중(상대 없음)인 내 대결의 기준을 바꾼다. 새 버전 번호를 돌려준다.
  Future<int> updateBattleCriteria({required String battleId, required String checkId}) async {
    final version = await _client.rpc(
      'update_battle_criteria',
      params: {'p_battle_id': battleId, 'p_check_id': checkId},
    );
    return (version as num).toInt();
  }

  Future<MyLimits> fetchMyLimits() async {
    final row = await _client.rpc('get_my_limits');
    return MyLimits.fromMap(Map<String, dynamic>.from(row as Map));
  }

  /// 남이 올린 모집 한 묶음 + 기준 두 목록 + 기준 버전 + 생성자 전적을 한 번에 받는다.
  ///
  /// 검색·유형·기간대·정렬·묶음 끊기는 **전부 서버가** 한다. 받은 묶음을 호출자가 다시 걸러내면
  /// 조건에 맞는 모집이 조용히 빠진다. [cursor]는 서버가 준 값을 그대로 되돌려 보내는 것이다.
  Future<OpenRecruitPage> fetchOpenRecruits({
    int limit = openRecruitPageSize,
    RecruitCursor? cursor,
    String? query,
    String? type,
    String? durationBand,
  }) async {
    final rows = await _client.rpc(
      'list_open_recruits',
      params: {
        'p_limit': limit,
        'p_cursor_created_at': cursor?.createdAt,
        'p_cursor_id': cursor?.id,
        'p_query': query,
        'p_type': type,
        'p_duration_band': durationBand,
      },
    );
    return OpenRecruitPage.fromRows(rows as List, limit);
  }

  /// 모집 중인 대결 한 건. 참가하려는 순간 생성자가 기준을 바꿨을 때 그 대결만 다시 읽는다
  /// (목록을 다시 읽으면 첫 묶음만 보게 되어 뒤쪽 묶음의 모집은 "사라졌다"로 오인된다).
  ///
  /// 매칭·취소되어 더 이상 모집이 아니면 RLS가 내주지 않으므로 null이 돌아온다 — 그 null이
  /// "이 모집은 사라졌다"는 신호다.
  Future<Battle?> fetchOpenRecruitBattle(String battleId) async {
    final row = await _client
        .from('battles')
        .select()
        .eq('id', battleId)
        .eq('status', 'pending')
        .maybeSingle();
    return row == null ? null : Battle.fromMap(row);
  }

  Future<List<Battle>> fetchMyRecruits() async {
    final myId = _client.auth.currentUser!.id;
    final rows = await _client
        .from('battles')
        .select()
        .eq('status', 'pending')
        .eq('creator_id', myId)
        .order('created_at');
    return rows.map(Battle.fromMap).toList();
  }

  Future<Map<String, String>> fetchDisplayNames(Iterable<String> ids) async {
    final uniqueIds = ids.toSet().toList();
    if (uniqueIds.isEmpty) return {};
    final rows = await _client.from('profiles').select().inFilter('id', uniqueIds);
    return {for (final row in rows) row['id'] as String: row['display_name'] as String};
  }

  /// 내가 확인한 기준 버전으로만 참가한다. 그 사이 생성자가 기준을 바꿨으면 서버가 거부한다.
  Future<void> joinBattle(String battleId, int criteriaVersion) {
    return _client.rpc(
      'join_battle',
      params: {'p_battle_id': battleId, 'p_criteria_version': criteriaVersion},
    );
  }

  /// 대결 상대나 모집 생성자의 전적. 그 외 사용자는 서버가 거부한다.
  Future<PlayerCard> fetchPlayerCard(String userId) async {
    final row = await _client.rpc('get_player_card', params: {'p_user_id': userId});
    return PlayerCard.fromMap(Map<String, dynamic>.from(row as Map));
  }

  Future<void> cancelBattle(String battleId) {
    return _client.rpc('cancel_battle', params: {'p_battle_id': battleId});
  }

  /// 연습 대결 시작 화면의 사전 값: 하루 상한·남은 횟수·기준을 비웠을 때 쓰는 기본 문장.
  /// 상한 숫자와 기본 문장은 **서버가 유일한 출처**다(앱이 같은 값을 들고 있으면 어긋난다).
  Future<BotBattleSetup> fetchBotBattleSetup() async {
    final row = await _client.rpc('get_bot_battle_setup');
    return BotBattleSetup.fromMap(Map<String, dynamic>.from(row as Map));
  }

  /// 연습 대결을 **내가 판정**으로 시작한다. 기간(10분)·봇의 목표 시각·기준을 비웠을 때 들어가는
  /// 문장은 전부 서버가 정한다. 모집을 거치지 않고 바로 `active`가 되므로 반환된 대결은 이미
  /// 진행 중이다.
  ///
  /// [minCriteria]는 비워 보낼 수 있다(선택 입력). 빈 목록이면 서버가 기본 문장 한 줄을 넣는다 —
  /// 그래서 기준은 **언제나 1줄 이상**이고 화면에 "기준 없음" 분기가 없다.
  ///
  /// AI 판정으로 시작하는 경로(`start_bot_battle_ai`)는 기준 생성 화면과 함께 들어온다.
  Future<String> startBotBattleSelf({
    required String title,
    required List<String> minCriteria,
  }) async {
    final id = await _client.rpc(
      'start_bot_battle_self',
      params: {
        'p_title': title,
        'p_min_criteria': minCriteria.isEmpty ? null : minCriteria,
      },
    );
    return id as String;
  }

  /// 내 연습 대결 중 끝날 때가 된 것을 서버가 지금 정산하게 한다. **인자가 없는 멱등한 깨우기**다 —
  /// 어느 대결인지도, 승패도 서버가 정하고(`now()` 기준), 봇의 목표 시각 전에는 아무 일도 하지
  /// 않는다. cron이 1분마다 같은 일을 하므로 이 호출은 결과를 바꾸지 않고 **아는 시점만** 당긴다.
  ///
  /// 돌려주는 값은 이 호출로 종결된 대결 수다(0이면 아직 때가 아니라는 뜻이다).
  Future<int> settleMyBotBattles() async {
    final settled = await _client.rpc('settle_my_bot_battles');
    return (settled as num).toInt();
  }

  // 진행 중인 대결만 돌려준다. 끝난 대결(finished/draw/voided)은 프로필 전적에서 본다 —
  // 여기에 계속 쌓이면 지금 뭘 해야 하는지가 목록에서 묻힌다.
  Future<List<Battle>> fetchMyBattles() async {
    final myId = _client.auth.currentUser!.id;
    final rows = await _client
        .from('battles')
        .select()
        .or('creator_id.eq.$myId,opponent_id.eq.$myId')
        .inFilter('status', ['active', 'judging'])
        .order('created_at', ascending: false);
    return rows.map(Battle.fromMap).toList();
  }

  Future<Battle> fetchBattle(String battleId) async {
    final row = await _client.from('battles').select().eq('id', battleId).single();
    return Battle.fromMap(row);
  }

  Future<List<BattleParticipant>> fetchParticipants(String battleId) async {
    final rows = await _client.from('battle_participants').select().eq('battle_id', battleId);
    return rows.map(BattleParticipant.fromMap).toList();
  }

  /// 여러 대결의 참가자 행을 한 번에 읽는다(목록 카드의 상태 줄용).
  /// 이 행에는 진행 중에도 상대에게 보여도 되는 요약만 있다 — 사진과 사유는 들어 있지 않다.
  Future<List<BattleParticipant>> fetchParticipantsOf(Iterable<String> battleIds) async {
    final uniqueIds = battleIds.toSet().toList();
    if (uniqueIds.isEmpty) return const [];
    final rows =
        await _client.from('battle_participants').select().inFilter('battle_id', uniqueIds);
    return rows.map(BattleParticipant.fromMap).toList();
  }

  // 비공개 버킷이라 매번 짧은 수명의 서명 URL을 받아 화면에 그린다.
  // 서명 URL 발급도 Storage 조회 정책을 거치므로, 서버가 가린 사진은 여기서 실패한다.
  Future<String> createEvidencePhotoUrl(String path) {
    return _client.storage.from(_evidenceBucket).createSignedUrl(path, _signedUrlSeconds);
  }

  /// 진행 중에는 내 제출만 돌아온다. 상대 제출(사진 경로·판정 사유)은 종결된 뒤에야 서버가 내준다.
  Future<List<BattleSubmission>> fetchSubmissions(String battleId) async {
    final rows = await _client
        .from('battle_submissions')
        .select()
        .eq('battle_id', battleId)
        .order('submitted_at');
    return rows.map(BattleSubmission.fromMap).toList();
  }

  /// 촬영한 사진을 내 폴더에 올리고 경로를 돌려준다.
  ///
  /// 제출마다 새 이름으로 올린다(덮어쓰기 없음) — 속도전 시도 이력의 사진을 보존해야 하고,
  /// Storage 정책에도 update가 없다.
  Future<String> uploadEvidencePhoto({
    required String battleId,
    required Uint8List bytes,
  }) async {
    final userId = _client.auth.currentUser!.id;
    final path = '$battleId/$userId/${_randomObjectName()}.jpg';
    // 사진은 모르는 상대에게 그대로 내려가므로 GPS 등 메타데이터를 걷어 낸 뒤 올린다.
    await _client.storage.from(_evidenceBucket).uploadBinary(
          path,
          stripJpegMetadata(bytes),
          fileOptions: const FileOptions(contentType: 'image/jpeg'),
        );
    return path;
  }

  /// 올린 사진을 제출로 접수시킨다.
  /// 촬영 시각은 서버가 수신 시각과 대조하는 데만 쓰고, 승부 시각은 서버가 찍는다.
  ///
  /// [selfVerdict]는 **연습 대결(내가 판정)의 판정 입력**이다 — 그 길에서만 넘긴다. 제출과 판정이
  /// 한 트랜잭션이라 "판정되지 않은 제출"이 생기지 않는다(T16). 사람 대결과 AI 판정 연습에
  /// 넘기면 서버가 거부한다(`BOT_SELF_VERDICT_FORBIDDEN`) — 그 거부가 사람 대결에 자기 판정이
  /// 끼어드는 길을 닫는다. 승패는 이 값으로 서버가 정하고 앱이 계산하지 않는다.
  Future<SubmissionResult> submitEvidence({
    required String battleId,
    required String objectPath,
    required DateTime capturedAt,
    bool? selfVerdict,
  }) async {
    try {
      final response = await _client.functions.invoke(
        _submitFunctionName,
        body: {
          'battle_id': battleId,
          'object_path': objectPath,
          'captured_at': capturedAt.toUtc().toIso8601String(),
          // 자기 판정이 없는 길에서는 키 자체를 보내지 않는다(서버는 없으면 null로 읽는다).
          'self_verdict': ?selfVerdict,
        },
      );
      return SubmissionResult.fromMap(Map<String, dynamic>.from(response.data as Map));
    } on FunctionException catch (error) {
      // 함수가 4xx/5xx면 본문의 {error: CODE}로 분기한다(거부 사유도 코드로 온다).
      final details = error.details;
      if (details is Map) {
        final code = details['error'];
        if (code is String) {
          return Future.error(SubmissionException(code));
        }
      }
      return Future.error(const SubmissionException('SERVER_ERROR'));
    }
  }

  // uuid 패키지를 새로 넣지 않으려고 난수 16바이트를 16진수로 쓴다(파일명 충돌 방지 용도라 충분하다).
  String _randomObjectName() {
    final random = Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < 16; i++) {
      buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// 상대 증거에 대한 내 판정. 한 사람당 한 번뿐이고 되돌릴 수 없다(서버 PK가 강제한다).
  ///
  /// [passed]는 최소 기준 통과 여부(불복하면 서버가 AI 재판정을 돌린다), [superiorId]는 품질전에서
  /// 더 잘했다고 고른 사람이다. 품질전은 항상 필요하고(없으면 `SUPERIORITY_REQUIRED`) 속도전은
  /// 넘기면 거부된다. 승패·종결 여부는 서버가 정하고, 반환값은 호출 뒤의 대결 상태다 —
  /// 화면은 이 값으로 분기하지 않고 상세를 다시 읽는다.
  Future<String> submitJudgment({
    required String battleId,
    required bool passed,
    String? superiorId,
  }) async {
    final status = await _client.rpc(
      'submit_judgment',
      params: {
        'p_battle_id': battleId,
        'p_min_verdict': passed ? 'approve' : 'reject',
        'p_superior_id': superiorId,
      },
    );
    return status as String;
  }

  // 포기(기권). 유형과 상관없이 포기한 쪽이 지고 상대가 이긴다. 결과와 점수는 서버가 정한다.
  Future<void> forfeitBattle(String battleId) {
    return _client.rpc('forfeit_battle', params: {'p_battle_id': battleId});
  }
}
