// 혼자 도전 사진 접수 — 시작 사진과 마무리 사진(bot-redefine, design §1.3·§4.4·§4.7).
//
// 흐름
//   1. JWT로 호출자를 확인한다(클라이언트가 보낸 id는 믿지 않는다).
//   2. 사진이 버킷에 **실제로 있는지** 본다(없으면 BAD_REQUEST). submit-evidence와 같은 이유다 —
//      빈 경로로 먼저 접수해 시각을 잡고 나중에 사진을 올리는 길을 막는다.
//   3. accept_solo_evidence: 생성자·상태·마감(마무리는 재도전 유예 포함)·경로·촬영 시각(시작 전/10분)·
//      시작 창·횟수·판정 중 여부를 보고 받거나 거부한다. 거부되면 행이 남지 않는다 — 올라간 사진은
//      **어떤 제출·시작 사진도 가리키지 않을 때만** service 롤로 지운다.
//   4. kind=finish면 밀려난 옛 마무리 사진을 같은 규칙으로 지우고, **같은 요청에서 판정 잡을 한 번
//      돌린다**(즉시 판정). 판정 코드는 사람 대결 재판정과 같은 `runDisputeJudgment`다 — 질문·프롬프트·
//      응답 검증·기록 함수가 글자 그대로 같다(spec 합격선 "판정 질문이 같다").
//      그 자리에서 실패하면 기존 재시도(2·5·10분, cron ai-judge-tick)가 잇고, 4회 실패면 무효다.
//      cron이 같은 잡을 먼저 집으면 여기서는 `skipped`이고 앱은 상세를 다시 읽어 결과를 받는다.
//
// kind=start는 **AI를 부르지 않는다**(시작 사진은 내용을 판정하지 않고 어디로도 보내지 않는다 — R9).
//
// 응답: { kind, battle_status, judged }. judged는 finish일 때만 값이 있다:
//   finished(결과가 났다) / active(미달 뒤 재도전할 수 있다) / retry_scheduled(이번 판정 실패, 재시도
//   예약) / voided(시도를 다 써 무효) / skipped(다른 실행이 판정 중). 앱은 이 값으로 결과를 고르지 않고
//   상세를 다시 읽는다(서버 값만 표시한다) — 대기 문구를 고르는 데만 쓴다.
//
// 보내지 않는 것: 사용자 id·이름, 점수.

import { getUserId, serviceClient } from '../_shared/auth.ts';
import { codeFromHint, errorResponse, jsonResponse } from '../_shared/errors.ts';
import { ValidationError, parseSubmitSoloEvidenceRequest } from '../_shared/schemas.ts';
import {
  evidenceExists,
  removeIfUnreferenced,
  supabaseEvidenceStore,
} from '../_shared/evidence_storage.ts';
import { runDisputeJudgment } from '../_shared/dispute_judge.ts';

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method !== 'POST') {
    return errorResponse('BAD_REQUEST');
  }

  const userId = await getUserId(req);
  if (!userId) {
    return errorResponse('UNAUTHORIZED');
  }

  let request;
  try {
    request = parseSubmitSoloEvidenceRequest(await req.json().catch(() => null), userId);
  } catch (error) {
    if (error instanceof ValidationError) {
      console.error(`submit-solo-evidence 입력 오류: ${error.message}`);
      return errorResponse('BAD_REQUEST');
    }
    throw error;
  }

  const supabase = serviceClient();
  const store = supabaseEvidenceStore(supabase);

  // 앱은 언제나 올린 뒤에 접수하므로 정상 흐름에서는 걸리지 않는다. 걸리면 API를 직접 부른 것이다.
  if (!(await evidenceExists(store, request.objectPath))) {
    console.error('submit-solo-evidence: 올라가 있지 않은 사진 경로로 접수를 시도했습니다.');
    return errorResponse('BAD_REQUEST');
  }

  const { data: accepted, error: acceptError } = await supabase.rpc('accept_solo_evidence', {
    p_user_id: userId,
    p_battle_id: request.battleId,
    p_object_path: request.objectPath,
    p_captured_at: request.capturedAt,
    p_kind: request.kind,
  });

  if (acceptError) {
    // 거부된 사진은 제출로 치지 않는다. 시작 사진·제출이 가리키는 경로면 지우지 않는다.
    if ((await removeIfUnreferenced(store, request.objectPath)) === 'kept') {
      console.error('submit-solo-evidence: 거부된 경로가 이미 쓰이는 사진이라 지우지 않았습니다.');
    }
    const code = codeFromHint(acceptError.hint);
    if (code) {
      return errorResponse(code);
    }
    console.error(`accept_solo_evidence 실패: ${acceptError.message}`);
    return errorResponse('SERVER_ERROR');
  }

  if (request.kind === 'start') {
    return jsonResponse({ kind: 'start', battle_status: 'active', judged: null });
  }

  // 재도전으로 밀려난 첫 마무리 사진. 경로는 서버가 정한 값이고 더는 어디에서도 참조하지 않는다.
  const replacedObjectPath = accepted.replaced_object_path as string | null;
  if (replacedObjectPath) {
    await removeIfUnreferenced(store, replacedObjectPath);
  }

  const jobId = accepted.job_id as number | null;
  if (jobId === null || jobId === undefined) {
    // 잡이 없으면 판정할 수 없다. 서버 불변식이 깨진 것이므로 로그를 남기고 cron에 맡긴다.
    console.error('submit-solo-evidence: 마무리 제출에 판정 잡이 없습니다.');
    return jsonResponse({ kind: 'finish', battle_status: 'active', judged: 'skipped' });
  }

  const judged = await runDisputeJudgment(supabase, jobId);

  // 판정 뒤 상태는 판정 결과에서 고른다(finished면 끝났고, voided면 무효, 그 밖은 아직 active).
  const battleStatus = judged === 'finished' ? 'finished' : judged === 'voided' ? 'voided' : 'active';

  return jsonResponse({ kind: 'finish', battle_status: battleStatus, judged });
});
