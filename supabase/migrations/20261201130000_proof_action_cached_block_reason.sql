-- 증명 행동(proof-action): 캐시 적중 차단 증서의 고정 사유를 두 갈래로 바꾼다.
--
-- 근거: docs/specs/proof-action/spec.md(확정판 2026-12-01), design.md 4.3, plan.md 단계 4.
--
-- 무엇이 바뀌었나
--   프롬프트 p2부터 기준 생성 차단이 두 갈래다(design 원칙 2).
--     - 찍을 장면 없음 : provable = false, 두 목록이 비어 있다.
--     - 품질전만 불가  : provable = false, type = 'quality', **min_criteria에 AI가 찾은 장면(1~5개)이 실린다**,
--                        superiority_criteria = null.
--   그래서 20260916130000_ai_criteria.sql의 주석 "차단된 증서는 목록이 비어 있다"는 품질전만 불가에서 더는
--   사실이 아니다(그 파일은 고치지 않는다). **제약은 이미 이 모양을 허용한다** - criteria_checks·criteria_cache의
--   min_shape·superiority_by_type은 모두 `not provable or …`라 차단 행의 목록 모양을 강제하지 않는다.
--   create_battle·update_battle_criteria·start_solo_challenge는 모두 `not v_check.provable`이면 거절하므로
--   품질전만 불가 증서로는 아무것도 만들 수 없다(스모크 quality_only_create).
--
--   옛 고정 문장 `사진 한 장으로는 완료를 확인할 수 없는 주제로 보여요.`는 이 기획 뒤에는 사실이 아니다
--   (바로 안 보이는 일도 장면으로 된다). 적중 증서의 사유를 캐시 행의 모양으로 고른다:
--     - 품질전 + 장면 있음 -> '장면의 차이로는 누가 더 잘했는지 가를 수 없어요.'
--     - 그 밖의 차단        -> '할 일을 했다는 걸 보여 줄 장면을 찾지 못했어요.'
--   두 문장 모두 **제목과 무관하게 참**이고(criteria-cache 오너 결정 1의 성질), "대결·도전"이라는 말이 없다
--   (혼자 도전과 사람 속도전이 같은 캐시를 쓴다). 화면에 보이는 문장이 SQL에 있는 것은 criteria-cache가 만든
--   기존 예외를 잇는 것이고 새 예외가 아니다(design 6.2).
--
-- 바꾸는 것: public.issue_cached_criteria_check **본문 한 곳**(고정 사유 분기). 시그니처·반환 모양·권한·
-- 그 밖의 줄은 20261111120000_criteria_cache.sql과 같다. 테이블·컬럼·제약·인덱스·RLS는 그대로다.
--
-- **옛 캐시(p1)는 이 파일과 무관하게 이미 끊긴다**: Edge의 PROMPT_VERSION이 p2가 되면 조회 키(ai_model)가
-- 달라져 lookup_criteria_cache·parseCacheHit·이 함수의 ai_model 대조 세 겹에서 p1 행이 걸러진다. p1 행은
-- 지우지 않는다(criteria-cache 규칙).
--
-- 적용 순서: 이 파일 -> Edge Function 배포 -> 앱. 거꾸로 해도 깨지지 않는다(옛 본문은 품질전만 불가 적중에
-- 옛 문장을 붙일 뿐이다). 순서를 권하는 이유는 배포 직후의 적중 문구가 처음부터 맞게 하려는 것뿐이다.
-- 롤백 드라이런: supabase/tests/dry_run_proof_action.sh(이 파일 + criteria_cache_smoke.sql을 한 트랜잭션에서
-- 돌리고 스모크 끝의 예외로 되돌린다).
--
-- service_role 전용 예외(CLAUDE.md "SECURITY DEFINER 가드"의 예외, criteria-cache 선례): Edge Function
-- battle-criteria만 부른다. service_role에는 auth.uid()가 없어 그 가드가 항상 실패하므로 두지 않고,
-- authenticated까지 EXECUTE를 회수하며 사용자 id는 Edge가 JWT로 확인해 인자로 넘긴다.

create or replace function public.issue_cached_criteria_check(
  p_user_id uuid,
  p_title text,
  p_type text,
  p_cache_id uuid,
  p_ai_model text,
  p_embedding_model text
)
returns jsonb
language plpgsql
security definer set search_path = public, extensions
as $$
declare
  v_cache public.criteria_cache%rowtype;
  v_check_id uuid;
  v_block_reason text;
  v_today date := (now() at time zone 'Asia/Seoul')::date;
begin
  -- 조회와 증서 발급 사이에 동의를 철회했을 수도 있다. 증서는 동의 없이 생기지 않는다.
  perform public.assert_criteria_consent(p_user_id);

  -- 키를 다시 대조한다. 조회가 이미 걸렀지만, 증서를 만드는 자리에서 유형·버전을 한 번 더 본다
  -- (유형이 어긋난 기준으로 증서가 만들어지면 그 뒤의 모든 제약이 무의미해진다).
  select * into v_cache
  from public.criteria_cache
  where id = p_cache_id
    and type = p_type
    and ai_model = p_ai_model
    and embedding_model = p_embedding_model;

  if not found then
    raise exception using message = '사용할 수 없는 기준입니다.', hint = 'CHECK_INVALID';
  end if;

  if not v_cache.provable then
    -- 제목과 무관하게 참인 한 줄. 원래 제목의 사유(캐시의 block_reason)를 복사하지 않는다.
    -- 갈래는 캐시 행의 모양으로 고른다: 품질전인데 장면이 실려 있으면 "품질전만 불가"다(design 원칙 2).
    -- 앱도 같은 모양(차단 + 품질전 + min_criteria 있음)에서 갈래를 읽고 그 위에 제목 문구를 붙인다.
    -- jsonb_typeof를 먼저 보는 이유: 차단 행은 제약이 목록 모양을 강제하지 않는다(배열이 아닌 값이면
    -- jsonb_array_length가 예외를 내고, 그 예외는 Edge에서 "적중 발급 실패 -> 한도 1회로 생성"이 된다).
    if v_cache.type = 'quality'
       and (case when jsonb_typeof(v_cache.min_criteria) = 'array'
                 then jsonb_array_length(v_cache.min_criteria) else 0 end) > 0 then
      v_block_reason := '장면의 차이로는 누가 더 잘했는지 가를 수 없어요.';
    else
      v_block_reason := '할 일을 했다는 걸 보여 줄 장면을 찾지 못했어요.';
    end if;
  end if;

  insert into public.criteria_checks (
    user_id, action, battle_id, title, type,
    min_criteria, superiority_criteria, provable, block_reason, ai_model
  )
  values (
    p_user_id,
    'generate',
    null,
    btrim(p_title),
    v_cache.type,
    v_cache.min_criteria,
    v_cache.superiority_criteria,
    v_cache.provable,
    v_block_reason,
    v_cache.ai_model || '/cache'
  )
  returning id into v_check_id;

  -- calls_left는 finish_criteria_call과 **같은 식**이다. 적중은 원장을 건드리지 않았으므로 이 값이
  -- 요청 전과 같고, 화면의 `오늘 남은 기준 생성 N/10회`가 줄지 않는다(criteria-cache spec P0 한도 절).
  return jsonb_build_object(
    'check_id', v_check_id,
    'provable', v_cache.provable,
    'min_criteria', v_cache.min_criteria,
    'superiority_criteria', v_cache.superiority_criteria,
    'block_reason', v_block_reason,
    'calls_left', greatest(10 - public.criteria_calls_used(p_user_id, v_today), 0)
  );
end;
$$;

comment on function public.issue_cached_criteria_check(uuid, text, text, uuid, text, text) is
  '캐시 적중을 기준 증서 1행으로 만든다. 제목은 호출자가 쓴 것을 쓰고, 차단이면 제목과 무관한 '
  '고정 사유를 갈래별로 쓴다(찍을 장면 없음 / 품질전만 불가). 하루 10회 원장에는 아무것도 쓰지 않는다. '
  'Edge Function 전용.';

-- create or replace는 권한을 보존하지만, 이 파일만 읽어도 권한이 보이게 다시 적는다.
revoke execute on function public.issue_cached_criteria_check(uuid, text, text, uuid, text, text)
  from public, anon, authenticated;
grant execute on function public.issue_cached_criteria_check(uuid, text, text, uuid, text, text)
  to service_role;
