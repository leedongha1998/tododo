// deno test supabase/functions/_shared/
// Gemini를 부르지 않는 순수 검증 함수 테스트.

import { assertEquals, assertThrows } from 'https://deno.land/std@0.224.0/assert/mod.ts';
import {
  BLOCK_REASON_NO_SCENE,
  BLOCK_REASON_QUALITY_ONLY,
  ValidationError,
  mapSuperiorityWinnerToParticipant,
  parseCheckResponse,
  parseCriteriaRequest,
  parseGenerationResponse,
  parseJudgeDisputeRequest,
  parseMinCriteriaVerdictResponse,
  parseSubmitEvidenceRequest,
  parseSubmitSoloEvidenceRequest,
  parseSuperiorityVerdictResponse,
  validateCriteriaList,
} from './schemas.ts';

const battleId = '11111111-2222-3333-4444-555555555555';
const userId = '66666666-7777-8888-9999-000000000000';

Deno.test('증거 제출 요청은 본인 폴더 경로만 받는다', () => {
  const request = parseSubmitEvidenceRequest(
    {
      battle_id: battleId,
      object_path: `${battleId}/${userId}/photo.jpg`,
      captured_at: '2026-09-16T01:02:03.000Z',
    },
    userId,
  );
  assertEquals(request.battleId, battleId);
  assertEquals(request.capturedAt, '2026-09-16T01:02:03.000Z');

  // 남의 폴더, 다른 대결 폴더, 폴더만 있고 파일이 없는 경로는 모두 거부한다.
  const otherUser = '99999999-7777-8888-9999-000000000000';
  assertThrows(
    () =>
      parseSubmitEvidenceRequest(
        { battle_id: battleId, object_path: `${battleId}/${otherUser}/p.jpg`, captured_at: '2026-09-16T01:02:03Z' },
        userId,
      ),
    ValidationError,
  );
  assertThrows(
    () =>
      parseSubmitEvidenceRequest(
        { battle_id: battleId, object_path: `${battleId}/${userId}/`, captured_at: '2026-09-16T01:02:03Z' },
        userId,
      ),
    ValidationError,
  );
  assertThrows(
    () =>
      parseSubmitEvidenceRequest(
        { battle_id: 'not-a-uuid', object_path: `not-a-uuid/${userId}/p.jpg`, captured_at: '2026-09-16T01:02:03Z' },
        userId,
      ),
    ValidationError,
  );
  assertThrows(
    () =>
      parseSubmitEvidenceRequest(
        { battle_id: battleId, object_path: `${battleId}/${userId}/p.jpg`, captured_at: '어제' },
        userId,
      ),
    ValidationError,
  );
});

Deno.test('증거 제출 요청은 자기 판정 값을 받지 않는다 (bot-redefine E0)', () => {
  // 연습 대결의 "내가 판정"(ⓑ)은 사라졌다. 옛 앱이 self_verdict를 실어 보내도 읽지 않고,
  // 서버(accept_submission 4인자)로 넘기지도 않는다 — 결과 객체에 그 키가 없다.
  const request = parseSubmitEvidenceRequest(
    {
      battle_id: battleId,
      object_path: `${battleId}/${userId}/photo.jpg`,
      captured_at: '2026-09-16T01:02:03.000Z',
      self_verdict: true,
    },
    userId,
  );
  assertEquals(Object.keys(request).sort(), ['battleId', 'capturedAt', 'objectPath']);
});

Deno.test('혼자 도전 사진 요청은 증거 규칙 그대로에 종류(start/finish)만 더 받는다', () => {
  const base = {
    battle_id: battleId,
    object_path: `${battleId}/${userId}/photo.jpg`,
    captured_at: '2026-12-01T03:04:05.000Z',
  };
  assertEquals(parseSubmitSoloEvidenceRequest({ ...base, kind: 'start' }, userId).kind, 'start');
  assertEquals(parseSubmitSoloEvidenceRequest({ ...base, kind: 'finish' }, userId).kind, 'finish');
  assertEquals(parseSubmitSoloEvidenceRequest({ ...base, kind: 'finish' }, userId).objectPath, base.object_path);

  // 종류가 없거나 모르는 값이면 거부한다.
  assertThrows(() => parseSubmitSoloEvidenceRequest(base, userId), ValidationError);
  assertThrows(() => parseSubmitSoloEvidenceRequest({ ...base, kind: 'middle' }, userId), ValidationError);
  assertThrows(() => parseSubmitSoloEvidenceRequest({ ...base, kind: 1 }, userId), ValidationError);

  // 시작 사진에도 증거 규칙의 예외가 없다: 남의 폴더·촬영 시각 없음은 종류와 무관하게 거부한다.
  const otherUser = '99999999-7777-8888-9999-000000000000';
  assertThrows(
    () =>
      parseSubmitSoloEvidenceRequest(
        { ...base, object_path: `${battleId}/${otherUser}/p.jpg`, kind: 'start' },
        userId,
      ),
    ValidationError,
  );
  assertThrows(
    () => parseSubmitSoloEvidenceRequest({ ...base, captured_at: '', kind: 'start' }, userId),
    ValidationError,
  );
  assertThrows(
    () => parseSubmitSoloEvidenceRequest({ ...base, captured_at: null, kind: 'finish' }, userId),
    ValidationError,
  );
});

Deno.test('최소 기준 판정 응답은 합격 여부와 60자 이내 사유를 요구한다', () => {
  assertEquals(parseMinCriteriaVerdictResponse({ passed: true, reason: ' 상판이 모두 보인다 ' }), {
    passed: true,
    reason: '상판이 모두 보인다',
  });

  assertThrows(() => parseMinCriteriaVerdictResponse({ passed: 'yes', reason: '사유' }), ValidationError);
  assertThrows(() => parseMinCriteriaVerdictResponse({ passed: false }), ValidationError);
  assertThrows(() => parseMinCriteriaVerdictResponse({ passed: false, reason: '   ' }), ValidationError);
  assertThrows(
    () => parseMinCriteriaVerdictResponse({ passed: false, reason: '가'.repeat(61) }),
    ValidationError,
  );
});

Deno.test('기준 목록은 1~5개, 각 항목 1~100자여야 한다', () => {
  assertEquals(validateCriteriaList([' 책상이 비어 있다 '], '최소 기준'), ['책상이 비어 있다']);

  assertThrows(() => validateCriteriaList([], '최소 기준'), ValidationError);
  assertThrows(() => validateCriteriaList(['a', 'b', 'c', 'd', 'e', 'f'], '최소 기준'), ValidationError);
  assertThrows(() => validateCriteriaList(['   '], '최소 기준'), ValidationError);
  assertThrows(() => validateCriteriaList(['가'.repeat(101)], '최소 기준'), ValidationError);
  assertThrows(() => validateCriteriaList([1], '최소 기준'), ValidationError);
  assertThrows(() => validateCriteriaList('목록', '최소 기준'), ValidationError);
});

Deno.test('생성 요청은 제목·유형·기간을 검증한다', () => {
  const request = parseCriteriaRequest({
    action: 'generate',
    title: ' 방 청소하기 ',
    type: 'quality',
    duration_minutes: 4320,
  });
  assertEquals(request.title, '방 청소하기');
  assertEquals(request.type, 'quality');
  assertEquals(request.durationMinutes, 4320);

  assertThrows(() => parseCriteriaRequest({ action: 'nope', title: 'a', type: 'speed', duration_minutes: 1440 }));
  assertThrows(() => parseCriteriaRequest({ action: 'generate', title: '', type: 'speed', duration_minutes: 1440 }));
  assertThrows(
    () => parseCriteriaRequest({ action: 'generate', title: '가'.repeat(61), type: 'speed', duration_minutes: 1440 }),
  );
  assertThrows(() => parseCriteriaRequest({ action: 'generate', title: 'a', type: 'both', duration_minutes: 1440 }));

  // 기간은 1~10080분 정수다. 경계값은 통과하고 그 밖은 거부한다.
  assertEquals(
    parseCriteriaRequest({ action: 'generate', title: 'a', type: 'speed', duration_minutes: 1 }).durationMinutes,
    1,
  );
  assertEquals(
    parseCriteriaRequest({ action: 'generate', title: 'a', type: 'speed', duration_minutes: 10080 }).durationMinutes,
    10080,
  );
  assertThrows(() => parseCriteriaRequest({ action: 'generate', title: 'a', type: 'speed', duration_minutes: 0 }));
  assertThrows(() => parseCriteriaRequest({ action: 'generate', title: 'a', type: 'speed', duration_minutes: 10081 }));
  assertThrows(() => parseCriteriaRequest({ action: 'generate', title: 'a', type: 'speed', duration_minutes: 1.5 }));
  assertThrows(() => parseCriteriaRequest({ action: 'generate', title: 'a', type: 'speed', duration_minutes: '60' }));
  assertThrows(() => parseCriteriaRequest({ action: 'generate', title: 'a', type: 'speed' }));
});

Deno.test('재검사 요청은 품질전에서만 우열 기준을 받는다', () => {
  const quality = parseCriteriaRequest({
    action: 'check',
    title: '방 청소하기',
    type: 'quality',
    duration_minutes: 1440,
    min_criteria: ['바닥이 보인다'],
    superiority_criteria: ['먼지가 없다'],
  });
  assertEquals(quality.minCriteria, ['바닥이 보인다']);
  assertEquals(quality.superiorityCriteria, ['먼지가 없다']);

  const speed = parseCriteriaRequest({
    action: 'check',
    title: '방 청소하기',
    type: 'speed',
    duration_minutes: 1440,
    min_criteria: ['바닥이 보인다'],
  });
  assertEquals(speed.superiorityCriteria, null);

  // 품질전인데 우열 기준이 없으면 거부한다.
  assertThrows(() =>
    parseCriteriaRequest({
      action: 'check',
      title: '방 청소하기',
      type: 'quality',
      duration_minutes: 1440,
      min_criteria: ['바닥이 보인다'],
    })
  );
  // 속도전에는 우열 기준이 없다.
  assertThrows(() =>
    parseCriteriaRequest({
      action: 'check',
      title: '방 청소하기',
      type: 'speed',
      duration_minutes: 1440,
      min_criteria: ['바닥이 보인다'],
      superiority_criteria: ['먼지가 없다'],
    })
  );
});

Deno.test('생성 응답: 품질전은 두 목록, 속도전은 최소 기준만', () => {
  const quality = parseGenerationResponse({
    provable: true,
    min_criteria: ['바닥이 보인다'],
    superiority_criteria: ['먼지가 없다', '물건이 각 잡혀 있다'],
  }, 'quality');
  assertEquals(quality.minCriteria.length, 1);
  assertEquals(quality.superiorityCriteria?.length, 2);
  assertEquals(quality.blockKind, null);

  const speed = parseGenerationResponse({
    provable: true,
    min_criteria: ['바닥이 보인다'],
    superiority_criteria: null,
  }, 'speed');
  assertEquals(speed.superiorityCriteria, null);

  // 유형과 우열 기준 유무가 어긋나면 AI 실패로 본다.
  assertThrows(
    () => parseGenerationResponse({ provable: true, min_criteria: ['a'] }, 'quality'),
    ValidationError,
  );
  assertThrows(
    () => parseGenerationResponse({ provable: true, min_criteria: ['a'], superiority_criteria: ['b'] }, 'speed'),
    ValidationError,
  );
});

Deno.test('찍을 장면이 없는 차단은 사유가 있어야 하고 기준 목록을 비워 둔다', () => {
  // proof-action: "기준 목록을 비워 둔다"는 이제 **찍을 장면 없음** 갈래에서만 참이다
  // (품질전만 불가는 장면을 남긴다 - 아래 테스트).
  const blocked = parseGenerationResponse({
    provable: false,
    block_reason: '하지 않은 일은 찍을 장면이 없어요',
    min_criteria: [],
  }, 'quality');
  assertEquals(blocked.provable, false);
  assertEquals(blocked.minCriteria, []);
  assertEquals(blocked.superiorityCriteria, null);
  assertEquals(blocked.blockKind, 'no_scene');

  // min_criteria가 아예 없어도 같은 갈래다.
  assertEquals(
    parseGenerationResponse({ provable: false, block_reason: '장면이 없어요' }, 'quality').blockKind,
    'no_scene',
  );

  // 사유가 없거나 너무 길면 실패로 본다.
  assertThrows(() => parseGenerationResponse({ provable: false, min_criteria: [] }, 'speed'), ValidationError);
  assertThrows(
    () => parseGenerationResponse({ provable: false, block_reason: '가'.repeat(61), min_criteria: [] }, 'speed'),
    ValidationError,
  );
});

// ── proof-action: 차단의 두 갈래(design API 계약 2) ──────────────────────────────────────────

Deno.test('품질전 차단에 장면이 실려 오면 품질전만 불가이고 장면을 남긴다', () => {
  const result = parseGenerationResponse({
    provable: false,
    block_reason: '기상 장면으로는 더 잘 일어났는지 가를 수 없어요',
    min_criteria: ['열려 있는 창문과 바깥 풍경이 보인다', ' 개어 놓은 이불이 보인다 '],
    superiority_criteria: null,
  }, 'quality');

  assertEquals(result.provable, false);
  assertEquals(result.blockKind, 'quality_only');
  // 통과 응답과 같은 다듬기(앞뒤 공백 제거)를 거쳐 그대로 증서·캐시에 실린다.
  assertEquals(result.minCriteria, ['열려 있는 창문과 바깥 풍경이 보인다', '개어 놓은 이불이 보인다']);
  assertEquals(result.superiorityCriteria, null);
  assertEquals(result.blockReason, '기상 장면으로는 더 잘 일어났는지 가를 수 없어요');

  // 우열 기준이 빈 배열이면 "없다"와 같다.
  assertEquals(
    parseGenerationResponse({
      provable: false,
      block_reason: '가를 차이가 없어요',
      min_criteria: ['방석 위에 앉은 무릎이 보인다'],
      superiority_criteria: [],
    }, 'quality').blockKind,
    'quality_only',
  );
});

Deno.test('품질전 차단에 우열 기준이 들어 있으면 자기모순이라 AI 실패다', () => {
  // 장면이 있는 경우와 없는 경우 모두.
  assertThrows(
    () =>
      parseGenerationResponse({
        provable: false,
        block_reason: '가를 차이가 없어요',
        min_criteria: ['창문이 열려 있다'],
        superiority_criteria: ['창문이 더 크게 열려 있다'],
      }, 'quality'),
    ValidationError,
  );
  assertThrows(
    () =>
      parseGenerationResponse({
        provable: false,
        block_reason: '찍을 장면이 없어요',
        min_criteria: [],
        superiority_criteria: ['더 많이 참았다'],
      }, 'quality'),
    ValidationError,
  );
});

Deno.test('품질전만 불가의 장면 목록도 통과 응답과 같은 모양 규칙을 지킨다', () => {
  const base = { provable: false, block_reason: '가를 차이가 없어요', superiority_criteria: null };
  assertThrows(
    () => parseGenerationResponse({ ...base, min_criteria: Array(6).fill('창문이 열려 있다') }, 'quality'),
    ValidationError,
  );
  assertThrows(
    () => parseGenerationResponse({ ...base, min_criteria: ['가'.repeat(101)] }, 'quality'),
    ValidationError,
  );
  assertThrows(
    () => parseGenerationResponse({ ...base, min_criteria: ['창문', '  '] }, 'quality'),
    ValidationError,
  );
  assertThrows(
    () => parseGenerationResponse({ ...base, min_criteria: '창문이 열려 있다' }, 'quality'),
    ValidationError,
  );
});

Deno.test('속도전 차단은 무엇이 실려 와도 목록을 비우고 찍을 장면 없음이다', () => {
  // 혼자 도전도 speed로 요청하므로 "품질전만 불가"가 나올 수 없다.
  const result = parseGenerationResponse({
    provable: false,
    block_reason: '찍을 장면이 없어요',
    min_criteria: ['창문이 열려 있다'],
    superiority_criteria: ['더 크게 열려 있다'],
  }, 'speed');
  assertEquals(result.blockKind, 'no_scene');
  assertEquals(result.minCriteria, []);
  assertEquals(result.superiorityCriteria, null);
});

Deno.test('예시표의 품질전 두 제목: 금연은 찍을 장면 없음, 기상은 품질전만 불가', () => {
  // 금연 하루(품질전): 하지 않는 것이 미션이라 장면이 없다 -> 목록이 빈 차단. 화면에 다른 유형 안내가 없다.
  const quit = parseGenerationResponse({
    provable: false,
    block_reason: '하지 않은 일은 사진에 담을 수 없어요',
    min_criteria: [],
    superiority_criteria: null,
  }, 'quality');
  assertEquals(quit.blockKind, 'no_scene');
  assertEquals(quit.minCriteria, []);

  // 7시 40분 기상(품질전): 장면은 있고 우열 요소가 없다 -> 장면이 남는 차단. 화면에 다른 유형 안내가 붙는다.
  const wake = parseGenerationResponse({
    provable: false,
    block_reason: '창문 장면으로는 더 잘 일어났는지 가를 수 없어요',
    min_criteria: ['열려 있는 창문과 바깥 풍경이 보인다', '개어 놓은 이불이 보인다'],
    superiority_criteria: null,
  }, 'quality');
  assertEquals(wake.blockKind, 'quality_only');
  assertEquals(wake.minCriteria.length, 2);
  assertEquals(wake.superiorityCriteria, null);

  // 같은 두 제목의 속도전(혼자 도전 포함)은 통과 응답이면 그대로 통과다(품질전 차단이 번지지 않는다).
  const wakeSpeed = parseGenerationResponse({
    provable: true,
    min_criteria: ['열려 있는 창문과 바깥 풍경이 보인다'],
    superiority_criteria: null,
  }, 'speed');
  assertEquals(wakeSpeed.blockKind, null);
});

Deno.test('생성 차단 사유에 대결·도전·속도전·품질전이 들어 있으면 갈래의 공통 문장으로 바꾼다', () => {
  const noScene = parseGenerationResponse({
    provable: false,
    block_reason: '금연은 대결로 증명할 장면이 없어요',
    min_criteria: [],
  }, 'speed');
  assertEquals(noScene.blockReason, BLOCK_REASON_NO_SCENE);

  const qualityOnly = parseGenerationResponse({
    provable: false,
    block_reason: '기상은 품질전으로 우열을 가를 수 없어요',
    min_criteria: ['열려 있는 창문이 보인다'],
    superiority_criteria: null,
  }, 'quality');
  assertEquals(qualityOnly.blockReason, BLOCK_REASON_QUALITY_ONLY);

  // 금지어가 없으면 AI의 한 줄을 그대로 쓴다.
  assertEquals(
    parseGenerationResponse({ provable: false, block_reason: '하지 않은 일은 찍을 장면이 없어요', min_criteria: [] }, 'speed')
      .blockReason,
    '하지 않은 일은 찍을 장면이 없어요',
  );
  // 혼자 도전 화면에 "대결"이 뜨지 않는다 - 공통 문장 둘에도 금지어가 없다.
  for (const sentence of [BLOCK_REASON_NO_SCENE, BLOCK_REASON_QUALITY_ONLY]) {
    assertEquals(/대결|도전|속도전|품질전/.test(sentence), false);
  }
});

Deno.test('검사 응답은 provable과 사유만 본다', () => {
  assertEquals(parseCheckResponse({ provable: true, block_reason: null }), {
    provable: true,
    blockReason: null,
  });
  assertEquals(parseCheckResponse({ provable: false, block_reason: '시간 경과는 사진으로 못 봐요' }), {
    provable: false,
    blockReason: '시간 경과는 사진으로 못 봐요',
  });

  assertThrows(() => parseCheckResponse({ provable: false }), ValidationError);
  assertThrows(() => parseCheckResponse({}), ValidationError);
  assertThrows(() => parseCheckResponse(null), ValidationError);
});

Deno.test('우열 재판정 응답은 승자와 60자 이내 근거를 요구한다', () => {
  assertEquals(
    parseSuperiorityVerdictResponse({ winner: 'a', winner_reason: ' 얼룩이 남지 않아 더 깨끗하다 ' }),
    { winner: 'a', winnerReason: '얼룩이 남지 않아 더 깨끗하다' },
  );
  assertEquals(parseSuperiorityVerdictResponse({ winner: 'b', winner_reason: '케이블이 정리돼 있다' }), {
    winner: 'b',
    winnerReason: '케이블이 정리돼 있다',
  });

  assertThrows(() => parseSuperiorityVerdictResponse(null), ValidationError);
  // 사유는 비거나 60자를 넘으면 실패로 본다(잘라 쓰지 않는다).
  assertThrows(
    () => parseSuperiorityVerdictResponse({ winner: 'a', winner_reason: '   ' }),
    ValidationError,
  );
  assertThrows(
    () => parseSuperiorityVerdictResponse({ winner: 'a', winner_reason: '가'.repeat(61) }),
    ValidationError,
  );
});

Deno.test('승자가 없거나 a/b가 아니면 실패로 처리한다', () => {
  // 동점이 없다는 규칙은 서버가 강제한다. 실패로 보면 자동 재시도가 걸리고, 4회를 다 쓰면 voided다.
  assertThrows(
    () => parseSuperiorityVerdictResponse({ winner: null, winner_reason: '비겼다' }),
    ValidationError,
  );
  assertThrows(
    () => parseSuperiorityVerdictResponse({ winner: 'c', winner_reason: '둘 다 좋다' }),
    ValidationError,
  );
  assertThrows(() => parseSuperiorityVerdictResponse({ winner_reason: '사유만 있다' }), ValidationError);
  // 최소 기준 결과를 함께 보내와도 우열 응답에서는 보지 않는다(그 질문은 하지 않았다).
  assertEquals(
    parseSuperiorityVerdictResponse({
      a: { meets_criteria: false, reason: '물건이 그대로 있다' },
      winner: 'b',
      winner_reason: '먼지가 없다',
    }).winner,
    'b',
  );
});

Deno.test('A/B 순서를 섞어 보내도 승자를 참가자로 되돌린다', () => {
  // 섞지 않은 시도: A = 생성자.
  assertEquals(mapSuperiorityWinnerToParticipant('a', false), 'creator');
  assertEquals(mapSuperiorityWinnerToParticipant('b', false), 'opponent');
  // 섞은 시도: A = 참가자. 되돌리기가 틀리면 승패가 통째로 뒤집힌다.
  assertEquals(mapSuperiorityWinnerToParticipant('a', true), 'opponent');
  assertEquals(mapSuperiorityWinnerToParticipant('b', true), 'creator');
});

Deno.test('재판정 요청은 잡 id만 받는다', () => {
  assertEquals(parseJudgeDisputeRequest({ job_id: 42 }).jobId, 42);

  assertThrows(() => parseJudgeDisputeRequest({ job_id: '42' }), ValidationError);
  assertThrows(() => parseJudgeDisputeRequest({ job_id: 0 }), ValidationError);
  assertThrows(() => parseJudgeDisputeRequest({ job_id: 1.5 }), ValidationError);
  assertThrows(() => parseJudgeDisputeRequest({ battle_id: battleId }), ValidationError);
  assertThrows(() => parseJudgeDisputeRequest({}), ValidationError);
  assertThrows(() => parseJudgeDisputeRequest(null), ValidationError);
});

Deno.test('skip_cache는 생성에서만 쓰고 기본값은 false다', () => {
  // 옛 앱은 이 키를 보내지 않는다. 그때는 캐시를 쓰는 쪽(false)이 기본값이다.
  assertEquals(
    parseCriteriaRequest({
      action: 'generate',
      title: '방 청소하기',
      type: 'speed',
      duration_minutes: 1440,
    }).skipCache,
    false,
  );
  // 불리언이 아닌 값은 false로 본다(문자열 'true'로 캐시를 건너뛸 수 없다).
  assertEquals(
    parseCriteriaRequest({
      action: 'generate',
      title: '방 청소하기',
      type: 'speed',
      duration_minutes: 1440,
      skip_cache: 'true',
    }).skipCache,
    false,
  );
  // `기준 다시 만들기`는 true로 온다(캐시를 건너뛰고 한도 1회를 쓴다).
  assertEquals(
    parseCriteriaRequest({
      action: 'generate',
      title: '방 청소하기',
      type: 'speed',
      duration_minutes: 1440,
      skip_cache: true,
    }).skipCache,
    true,
  );
  // 재검사에는 캐시가 없다. 조용히 무시하지 않고 막는다.
  assertThrows(
    () =>
      parseCriteriaRequest({
        action: 'check',
        title: '방 청소하기',
        type: 'speed',
        duration_minutes: 1440,
        min_criteria: ['바닥이 보인다'],
        skip_cache: true,
      }),
    ValidationError,
  );
  assertEquals(
    parseCriteriaRequest({
      action: 'check',
      title: '방 청소하기',
      type: 'speed',
      duration_minutes: 1440,
      min_criteria: ['바닥이 보인다'],
    }).skipCache,
    false,
  );
});
