-- bot-battle-judged B단계: 두 길의 시작 RPC와 판정 입력 두 자리.
--
-- 근거: docs/specs/bot-battle-judged/design.md §1(판정 입력을 어디에 담는가)·§4(API 계약)·§9(B단계),
--       같은 폴더 spec.md T1·T10·T11·T12·T13·T16·T17(오너 확정), 오너 답변 1·2·5.
--
-- 이 단계가 하는 일 한 줄
--   **연습 대결에서 자동 통과를 걷어내고, 판정 입력이 들어오는 자리 두 개를 만든다.**
--     ⓑ 내 판정 = 제출의 다섯 번째 인자(accept_submission)
--     ⓐ AI 판정 = 판정 창이 열릴 때 생기는 재판정 잡(resolve_battle의 새 촉발 조건)
--
-- 핵심 규칙
--   - **새 판정 기계를 만들지 않는다.** 두 길의 결론은 전부 기존 사슬(judging_gate →
--     min_verdict_effect → mutual_speed_outcome → finalize_battle)이 낸다. 그 네 함수는
--     **한 줄도 고치지 않는다.** bot_outcome_score_delta(점수표)도 그대로다.
--   - **판정되지 않은 제출이 존재할 수 없다.** ⓑ의 제출 행이 생기는 경로는 accept_submission
--     하나이고, 그 함수가 bot_judge='self'일 때 p_self_verdict is null을 예외로 막는다. 같은
--     문장에서 meets_criteria를 함께 쓰므로 결론 없는 ⓑ 제출 행이 만들어지지 않는다.
--   - ** open_judging_window의 결론 쓰기를 봇 행으로 좁히는 것이 이 파일의 가장 중요한 한 줄이다. **
--     지금 코드는 meets_criteria is null인 행 **전체**를 true로 만든다 - 좁히지 않으면 자동 통과가
--     그대로 살아남아 T1("연습 대결에는 언제나 판정이 있다")이 깨진다.
--   - **사람 대결은 한 줄도 달라지지 않는다.** 고치는 함수는 전부 분기를 **더하는** 모양이고,
--     새 값('self'·'deferred'·bot_judge)은 사람 대결 경로에서 생길 수 없다(A단계의 제약 둘 +
--     아래 BOT_SELF_VERDICT_FORBIDDEN + submit_judgment의 값 검사).
--   - **ⓑ는 서버 코드에서도 AI를 부를 자리가 없다.** start_bot_battle_self 본문에
--     begin_criteria_call·lookup_criteria_cache·put_criteria_cache·ensure_ai_judgment_job이 하나도
--     없고, 잡을 만드는 유일한 식이 bot_judge='ai'를 함께 요구한다.
--
-- 함수 본문은 전부 **가장 늦은 정의를 그대로 복사한 뒤** 필요한 줄만 끼워 넣었다. 기준이 된 파일:
--   open_judging_window·accept_submission = 20261120120100
--   resolve_battle = 20261029120000
--   submit_judgment = 20260922120000
--   withdraw_ai_consent·get_consent_withdrawal_impact = 20261120120100
--
-- ** accept_submission만 드롭·재생성이다 **(인자가 하나 늘어난다). 드롭하면 GRANT가 함께 사라지므로
-- 같은 파일에서 revoke/grant를 다시 쓴다. 옛 submit-evidence Edge는 이름 있는 네 인자로 부르므로
-- PostgREST가 다섯째에 기본값을 채워 그대로 동작하지만, **ⓑ 제출은 새 Edge가 있어야** 가능하다 -
-- 적용 직후 `supabase functions deploy submit-evidence`를 이어서 한다(오너 답변 5).
--
-- 적용 전 확인(오너): A단계(20261127120000)가 적용되어 있어야 한다.
--   select count(*) from public.battles where is_bot and bot_judge is null;   -- 0이어야 한다

-- ---------------------------------------------------------------------------
-- get_bot_battle_setup: 시작 화면이 한 번에 받는 것 (앱이 부르는 RPC)
-- ---------------------------------------------------------------------------
-- 담는 것 셋: 하루 상한·오늘 남은 횟수·**기본 기준 문장**.
--
-- 기본 기준 문장을 여기서 내주는 이유: 그 문장은 서버 규칙이고(비우고 시작하면 그 문장으로 내가
-- 판정한다) 앱이 같은 문장을 또 들고 있으면 두 자리가 어긋난다. 화면은 받은 값을 입력 칸 아래에
-- 그대로 보여 준다.
--
-- get_my_limits는 **고치지 않는다** - 그 RPC는 동의 여부와 기준 생성 한도를 말하는 자리다.
-- 시작 화면은 두 RPC를 함께 읽는다(design §5.2).
create function public.get_bot_battle_setup()
returns jsonb
language plpgsql
security definer set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_limit integer := public.bot_daily_battle_limit();
  v_used integer;
begin
  if auth.uid() is null then
    raise exception '로그인이 필요합니다.';
  end if;

  v_used := public.bot_daily_battles_used(v_user);

  return jsonb_build_object(
    'daily_limit', v_limit,
    'daily_left', greatest(v_limit - v_used, 0),
    'default_criteria', public.bot_self_criteria_default()
  );
end;
$$;

comment on function public.get_bot_battle_setup is
  '연습 대결 시작 화면이 받는 값: 하루 상한·오늘 남은 횟수·기준을 비웠을 때 쓰는 기본 문장. '
  '** 상한 숫자를 앱이 하드코딩하지 않게 서버가 내준다. ** 두 길이 같은 횟수를 합쳐서 쓰므로 '
  '남은 횟수 자리는 화면에 하나뿐이다.';

revoke execute on function public.get_bot_battle_setup() from public, anon;
grant execute on function public.get_bot_battle_setup() to authenticated;

-- ---------------------------------------------------------------------------
-- start_bot_battle_row: 두 start RPC의 공통 몸통 (내부 전용)
-- ---------------------------------------------------------------------------
-- 두 길의 시작은 **판정자 값과 제목·기준의 출처**만 다르고 나머지(하루 2회 검사·대결 행·봇 참가자
-- 행·t_bot·봇 제출 행)는 글자 그대로 같다. 그 같은 부분을 한 곳에 둬야 두 길이 어긋나지 않는다.
--
-- security invoker다 - 부르는 두 RPC가 이미 SECURITY DEFINER이고, 이 함수는 그 안에서만 돈다.
-- 로그인 가드를 두지 않는다(호출자가 이미 확인했고 사용자 id를 인자로 받는다). EXECUTE는 전부 회수한다.
--
-- ** 기간은 10분 고정이다 **(spec T5). 사용자가 고르지 않는다 - t_bot이 기간의 비율이라 기간 선택이
-- 곧 승률 선택이 된다. 빠른 선택도 직접 입력도 만들지 않는다.
create function public.start_bot_battle_row(
  p_user uuid,
  p_title text,
  p_min_criteria jsonb,
  p_judge text
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_battle_id uuid;
  v_started_at timestamptz := now();
  v_deadline_at timestamptz;
  v_bot_at timestamptz;
  v_duration integer := 10;
begin
  -- 같은 사용자의 동시 호출을 직렬화해 하루 2회를 정확히 센다. ** 두 길이 같은 키를 쓴다 ** -
  -- 합쳐서 2회이므로 키가 갈리면 각각 2회가 된다. 기준 생성 한도와는 다른 키다(무관한 두 한도가
  -- 서로를 기다리지 않게).
  perform pg_advisory_xact_lock(hashtext('bot_battle:' || p_user::text));

  if public.bot_daily_battles_used(p_user) >= public.bot_daily_battle_limit() then
    raise exception using message = '오늘 연습 대결 횟수를 다 썼습니다.', hint = 'BOT_DAILY_LIMIT';
  end if;

  -- 제목은 사람 대결과 같은 테두리(1~60자)다. 공백만은 거부한다.
  if p_title is null or length(btrim(p_title)) < 1 or length(btrim(p_title)) > 60 then
    raise exception using message = '제목이 올바르지 않습니다.', hint = 'BOT_TITLE_INVALID';
  end if;

  -- 사람 대결 기준과 **같은 검사**를 쓴다(문자열 1~5개, 줄당 100자). 그래야 화면이 같은 위젯으로
  -- 그리고, ⓑ의 사용자 글과 ⓐ의 AI 원본이 같은 모양으로 battles.min_criteria에 들어간다.
  if not public.is_criteria_list(p_min_criteria) then
    raise exception using message = '기준이 올바르지 않습니다.', hint = 'BOT_CRITERIA_INVALID';
  end if;

  v_deadline_at := v_started_at + make_interval(mins => v_duration);

  -- ** t_bot: 봇의 목표 시각. 모체의 식 그대로다 ** (기간의 50~85% 균등, 초 단위 내림,
  -- least(..., deadline - 1s)로 t_bot < deadline_at 불변식을 코드로 보장). 10분 고정이므로 실제
  -- 구간은 300~510초다. greatest(30, ...)는 짧은 기간의 하한이고 10분에서는 걸리지 않는다.
  --
  -- 이 불변식이 깨지면 마감 시점에 봇이 "제출하지 않은" 것이 되어 draw가 생길 수 있고,
  -- "연습 대결에 draw가 없다"는 증명이 여기에 기대 있다.
  v_bot_at := v_started_at
    + make_interval(secs => greatest(
        30,
        floor(v_duration * 60 * (0.50 + 0.35 * random()))::integer
      )::double precision);
  v_bot_at := least(v_bot_at, v_deadline_at - interval '1 second');

  -- pending을 거치지 않고 active로 시작한다(cancel_battle이 적용될 자리가 없다). criteria_version은
  -- 1로 고정되고 바뀌지 않는다 - update_battle_criteria는 status='pending'을 요구한다.
  -- superiority_criteria는 null이어야 한다(battles_superiority_by_type + 봇전은 speed 전용).
  insert into public.battles (
    type, status, title, creator_id, opponent_id, started_at, deadline_at,
    duration_minutes, min_criteria, superiority_criteria, is_bot, bot_judge
  )
  values (
    'speed', 'active', btrim(p_title), p_user, public.bot_user_id(), v_started_at, v_deadline_at,
    v_duration, p_min_criteria, null, true, p_judge
  )
  returning id into v_battle_id;

  -- battles_create_participants 트리거는 생성자 행 하나만 만든다. 봇 행이 없으면 앱의
  -- battleDetailProvider가 "상대 참가자"를 찾다가 터진다.
  insert into public.battle_participants (battle_id, user_id)
  values (v_battle_id, public.bot_user_id());

  -- ** 봇 제출 행을 지금 넣는다. 제출 시각이 t_bot이다. ** battles에 두지 않는 이유는 그 테이블의
  -- select 정책이 행 전체를 참가자에게 내주기 때문이다(모체 design §1.4). battle_submissions의
  -- 정책은 "판정 창이 열리거나 종결된 뒤에만 상대 행"이라는 시점 분기를 이미 갖고 있다.
  --
  -- object_path·captured_at이 null이다(봇은 사진을 찍지 않는다 - 증거 규칙의 유일한 예외).
  -- meets_criteria·verdict_source는 판정 창이 열릴 때 true/'auto'가 된다.
  insert into public.battle_submissions (battle_id, user_id, object_path, captured_at, submitted_at)
  values (v_battle_id, public.bot_user_id(), null, null, v_bot_at);

  -- 알림을 적재하지 않는다(N1 매칭 없음 - 사용자가 직접 시작하므로 그 화면에 있다).
  return v_battle_id;
end;
$$;

comment on function public.start_bot_battle_row is
  '연습 대결 행을 만드는 공통 몸통(하루 2회 검사 → 제목·기준 검사 → battles/참가자/봇 제출 행). '
  '기간은 10분 고정이고 t_bot은 그 50~85%(300~510초)다. 판정자 값만 인자로 받으므로 두 길이 '
  '어긋날 수 없다. ** start_bot_battle_self·start_bot_battle_ai만 부른다 **(내부 전용, 로그인 '
  '가드 없음 - 호출자가 이미 확인한다).';

revoke execute on function public.start_bot_battle_row(uuid, text, jsonb, text)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- start_bot_battle_self: ⓑ 내 판정으로 시작 (앱이 부르는 RPC)
-- ---------------------------------------------------------------------------
-- ** 이 함수 본문에 AI·캐시·한도 계열 함수 이름이 하나도 없다는 것이 "ⓑ는 Gemini 요청 0회"의
-- 코드상 근거다. ** 동의 검사도 없다(spec T10-b) - 제목·기준·사진이 어디로도 나가지 않는다.
--
-- 기준은 선택 입력이다. 비우거나 공백만 쓰면 bot_self_criteria_default()로 대체하므로 기준은
-- **언제나 1줄 이상**이고 화면에 "기준 없음" 분기가 생기지 않는다(spec P0-4).
create function public.start_bot_battle_self(p_title text, p_min_criteria jsonb default null)
returns uuid
language plpgsql
security definer set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_criteria jsonb;
begin
  if auth.uid() is null then
    raise exception '로그인이 필요합니다.';
  end if;

  -- 기준 정리: null/빈 배열/공백만 있는 줄을 걸러 비면 기본 문장으로 대체한다.
  -- 배열이 아니거나 문자열이 아닌 원소가 섞였으면 **조용히 버리지 않고 거부한다**(앱 실수를 숨기면
  -- 사용자가 쓴 기준이 사라진 채로 대결이 시작된다).
  if p_min_criteria is null or jsonb_typeof(p_min_criteria) = 'null' then
    v_criteria := public.bot_self_criteria_default();
  elsif jsonb_typeof(p_min_criteria) <> 'array' then
    raise exception using message = '기준이 올바르지 않습니다.', hint = 'BOT_CRITERIA_INVALID';
  else
    if exists (
      select 1 from jsonb_array_elements(p_min_criteria) e where jsonb_typeof(e) <> 'string'
    ) then
      raise exception using message = '기준이 올바르지 않습니다.', hint = 'BOT_CRITERIA_INVALID';
    end if;

    -- with ordinality로 순서를 명시한다(사용자가 쓴 줄 순서가 판정할 때 그대로 보여야 한다).
    select coalesce(jsonb_agg(btrim(e.value #>> '{}') order by e.ord), '[]'::jsonb)
      into v_criteria
      from jsonb_array_elements(p_min_criteria) with ordinality as e(value, ord)
     where length(btrim(e.value #>> '{}')) > 0;

    if jsonb_array_length(v_criteria) = 0 then
      v_criteria := public.bot_self_criteria_default();
    end if;
  end if;

  return public.start_bot_battle_row(v_user, p_title, v_criteria, 'self');
end;
$$;

comment on function public.start_bot_battle_self is
  '연습 대결을 **내가 판정**으로 시작한다(제목 필수, 기준은 선택 - 비우면 '
  'bot_self_criteria_default()가 들어간다). ** AI 호출·기준 생성 10회 한도 소비·criteria_cache '
  '접촉·AI 데이터 제공 동의 검사가 하나도 없다 ** (나가는 데이터가 없다). 하루 2회는 AI 판정과 '
  '합쳐서 센다. 포기해도 그날의 횟수는 돌아오지 않는다.';

revoke execute on function public.start_bot_battle_self(text, jsonb) from public, anon;
grant execute on function public.start_bot_battle_self(text, jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- start_bot_battle_ai: ⓐ AI 판정으로 시작 (앱이 부르는 RPC)
-- ---------------------------------------------------------------------------
-- 제목·기준은 **기준 증서**(criteria_checks)에서 온다 - 사용자가 쓴 제목으로 battle-criteria가
-- 기준을 만들고 사용자가 확인·수정해 확정한 그 증서다. 거부 조건은 create_battle과 **같다**
-- (없음/증명 불가/이미 씀/24시간 경과/모집 수정용) + **speed 증서여야 한다**(연습은 speed 전용).
--
-- ** 순서가 중요하다 **: 하루 2회 검사(공통 몸통)가 증서 소비보다 **앞**이다. 한도에 걸리면 증서가
-- 살아 있어 자정 뒤에 쓸 수 있다(증서는 24시간 유효).
--
-- 이 함수는 AI를 부르지 않는다 - 부른 것은 battle-criteria이고 10회 한도도 그쪽에서 이미 소비됐다.
-- 판정 호출은 판정 창이 열릴 때 resolve_battle이 만드는 잡 하나다(1판 1회).
create function public.start_bot_battle_ai(p_check_id uuid)
returns uuid
language plpgsql
security definer set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_check public.criteria_checks%rowtype;
  v_battle_id uuid;
begin
  if auth.uid() is null then
    raise exception '로그인이 필요합니다.';
  end if;

  -- ** ⓐ는 동의 없이 시작할 수 없다 **(spec T10-a). 관문의 자리는 사람 대결과 같다 - 기준 생성 앞에
  -- battle-criteria가 한 번 보고, 그 사이 철회했을 수 있으므로 여기서 한 번 더 본다.
  perform 1 from public.ai_consents where user_id = v_user;
  if not found then
    raise exception using message = 'AI 데이터 제공 동의가 필요합니다.', hint = 'CONSENT_REQUIRED';
  end if;

  select * into v_check
  from public.criteria_checks
  where id = p_check_id and user_id = v_user
  for update;

  if not found
     or not v_check.provable
     or v_check.consumed_at is not null
     or v_check.created_at <= now() - interval '24 hours'
     or v_check.battle_id is not null
     or v_check.type <> 'speed' then
    raise exception using message = '사용할 수 없는 기준입니다.', hint = 'CHECK_INVALID';
  end if;

  v_battle_id := public.start_bot_battle_row(v_user, v_check.title, v_check.min_criteria, 'ai');

  update public.criteria_checks set consumed_at = now() where id = p_check_id;

  return v_battle_id;
end;
$$;

comment on function public.start_bot_battle_ai is
  '연습 대결을 **AI 판정**으로 시작한다(확정된 기준 증서로). 동의가 필요하고 증서 거부 조건은 '
  'create_battle과 같다(+ speed 증서만). ** 하루 2회 검사가 증서 소비보다 앞이다 ** - 한도에 '
  '걸리면 증서가 살아 있어 자정 뒤에 쓸 수 있다. 판정은 판정 창이 열릴 때 1판 1회 돈다.';

revoke execute on function public.start_bot_battle_ai(uuid) from public, anon;
grant execute on function public.start_bot_battle_ai(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 고치는 기존 함수 1/5 — open_judging_window: 자동 통과를 걷어낸다
-- ---------------------------------------------------------------------------
-- 기준: 20261120120100_bot_battle_rpc.sql. 사람 대결 경로(N4' 적재 두 줄)는 그대로다.
--
-- 바뀐 것 셋:
--   (2) 봇의 판정 행이 'approve' → ** 'deferred' **. 봇은 의견을 가진 척하지 않는다. 이 값이
--       ⓐ·ⓑ 양쪽의 입구다 - min_verdict_effect는 approve가 아닌 모든 non-null 값에서
--       meets_criteria를 보므로, 결론이 있으면(ⓑ·ⓐ 판정 후) 그대로 pass/fail이고 없으면 pending이다.
--   (4) 결론 쓰기를 ** 봇의 제출 행으로 좁힌다 **. 좁히지 않으면 지금 코드가 meets_criteria is
--       null인 행 전체를 true로 만들어 **사용자 제출이 자동 통과로 돌아간다**(T1 위반).
--   (4-b) ⓑ 방어선 + 과거 기록(auto) 처리. 아래 주석 참고.
--
-- ** (4-b)가 왜 필요한가. ** ⓑ에서 결론 없는 제출 행은 만들어질 수 없다(accept_submission이 막는다).
-- 그래도 두는 이유는 그 행이 어떤 사고로 생겼을 때 **대결이 judging에 영구히 갇히기** 때문이다 -
-- ⓑ에는 AI도 24시간 기한도 없어 꺼내 줄 장치가 없다. 적는 값은 조항 자신에서 나온다:
-- "판정하지 않은 사진은 유효한 완료가 아니다"(spec "깨뜨리는 것" 2) → false.
--
-- ** bot_judge='auto'(이 변경 전에 시작된 판)는 시작할 때의 규칙으로 끝낸다. ** 그 판들은 화면이
-- "연습 대결에는 판정이 없어요"라고 말하는 동안 시작됐으므로, 진행 중이던 판을 새 규칙으로 미달
-- 처리하면 사용자가 보고 시작한 약속을 깨는 것이 된다. 그래서 true/'auto'로 적는다(옛 동작 그대로).
--
-- ** 2026-11-27 리뷰 실측: 원격에는 연습 대결 행이 0개라 이 갈래에 들어올 과거 기록이 없다 **
-- (reviewer 제안 1). 즉 이 저장소의 원격에서는 지금 도달하지 않는 코드이고, 남겨 두는 이유는 다른
-- 환경(앞으로 쌓일 데이터·다른 프로젝트)에서 적용 순간에 진행 중인 판이 judging에 갇히지 않게
-- 하는 보험이다 — 지우려면 오너 판단으로 지운다.
create or replace function public.open_judging_window(p_battle_id uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_battle public.battles%rowtype;
  v_creator_submitted boolean;
  v_opponent_submitted boolean;
  v_payload jsonb;
begin
  update public.battles
  set status = 'judging',
      judging_opened_at = now(),
      judge_deadline_at = now() + interval '24 hours'
  where id = p_battle_id
  returning * into v_battle;

  if v_battle.id is null or v_battle.opponent_id is null then
    return;
  end if;

  select exists (
    select 1 from public.battle_submissions
    where battle_id = p_battle_id and user_id = v_battle.creator_id
  ) into v_creator_submitted;

  select exists (
    select 1 from public.battle_submissions
    where battle_id = p_battle_id and user_id = v_battle.opponent_id
  ) into v_opponent_submitted;

  -- ** 연습 대결: 기다릴 사람 판정이 없으므로 24시간 기한을 쓰지 않는다. **
  -- creator = 사용자, opponent = 봇으로 고정이다(battles_bot_opponent_check가 보장).
  if v_battle.is_bot then
    -- (1) 사용자가 봇의 제출을 자동 승인한다. **봇의 완료는 판정 대상이 아니다** - 봇은 사진을
    --     내지 않으므로 사용자에게 판정할 증거가 없다(spec "깨뜨리는 것" 4). 이 비대칭은 화면에서
    --     숨기지 않고 말한다("봇은 상대가 아니라 시계예요").
    insert into public.battle_judgments (battle_id, judge_id, min_verdict, superior_id, auto)
    values (p_battle_id, v_battle.creator_id, 'approve', null, true)
    on conflict (battle_id, judge_id) do nothing;

    update public.battle_participants
    set has_judged = true
    where battle_id = p_battle_id and user_id = v_battle.creator_id;

    -- (2) ** 봇은 판정하지 않는다(deferred). ** 사용자 제출의 결론은 다른 자리가 정한다 -
    --     ⓑ는 제출 행에 이미 적혀 있고(accept_submission), ⓐ는 아래 resolve_battle이 만드는
    --     재판정 잡이 적는다. 사용자가 내지 않았으면 판정할 것이 없어 행을 만들지 않는다.
    --
    --     has_judged를 함께 true로 둔다 - "봇의 판정 입력이 끝났다(넘겼다)"가 사실이고, false로
    --     두면 진행 표시가 "상대 판정 기다리는 중"이라는 거짓을 말한다.
    if v_creator_submitted then
      insert into public.battle_judgments (battle_id, judge_id, min_verdict, superior_id, auto)
      values (p_battle_id, v_battle.opponent_id, 'deferred', null, true)
      on conflict (battle_id, judge_id) do nothing;

      update public.battle_participants
      set has_judged = true
      where battle_id = p_battle_id and user_id = v_battle.opponent_id;
    end if;

    -- (3) 봇의 has_submitted는 **지금** 참이 된다(제출 행은 시작부터 있지만 이 컬럼은 상대가 읽는
    --     요약이라, t_bot 전에 true가 되면 "봇이 제출했어요"가 보여 공개 범위가 깨진다).
    --     ** 즉 연습 대결에서 이 컬럼의 뜻은 "제출 행이 있는가"가 아니라 "그 제출이 공개됐는가"다. **
    update public.battle_participants
    set has_submitted = true
    where battle_id = p_battle_id and user_id = v_battle.opponent_id;

    -- (4) ** 봇의 제출 행에만 ** 결론을 쓴다. 사용자 제출은 건드리지 않는다 - 그 결론은 판정에서
    --     나와야 한다(자동 통과 금지, T1). 범위를 좁힌 이 where 절이 이 파일의 핵심이다.
    update public.battle_submissions
    set meets_criteria = true, verdict_source = 'auto'
    where battle_id = p_battle_id
      and user_id = public.bot_user_id()
      and meets_criteria is null;

    -- (4-b) 방어선. ⓑ는 "판정하지 않은 사진은 유효한 완료가 아니다"(false), 과거 기록(auto)은
    --       시작할 때의 규칙(판정 없이 자동 승인, true)으로 끝낸다. ⓐ는 아무것도 적지 않는다 -
    --       결론이 없으면 resolve_battle이 재판정 잡을 만든다.
    --
    --       ** verdict_source를 쓰지 않는다 **(2026-11-27 reviewer 경고 6). 이 블록이 도는 순간은
    --       정의상 "그 행이 어떻게 생겼는지 모르는" 상황이므로 'self'로 적으면 앱이 "내가 기준에
    --       못 미친다고 판정했어요"라는 ** 사용자가 하지 않은 말 ** 을 그린다. null로 두면
    --       min_verdict_effect가 deferred + false에서 fail을 내 결론은 똑같고, 앱의
    --       botVerdictLine(null, false)은 아무 줄도 그리지 않는다.
    if v_battle.bot_judge = 'self' then
      update public.battle_submissions
      set meets_criteria = false
      where battle_id = p_battle_id
        and user_id = v_battle.creator_id
        and meets_criteria is null;
    elsif v_battle.bot_judge = 'auto' then
      update public.battle_submissions
      set meets_criteria = true, verdict_source = 'auto'
      where battle_id = p_battle_id
        and user_id = v_battle.creator_id
        and meets_criteria is null;
    end if;

    -- (5) 결론이 다 있으면 같은 트랜잭션에서 종결한다(ⓑ·auto). ⓐ는 여기서 잡만 생기고 judging에
    --     머문다 - 그것이 연습 대결이 판정 창에 머무는 유일한 경우다.
    perform public.resolve_battle(p_battle_id);

    -- N4'(판정할 차례)를 보내지 않는다. ⓑ는 묻는 자리가 제출 화면이고 ⓐ는 사람이 판정하지 않는다.
    return;
  end if;

  -- 상대의 제출 시각·사진·판정 내용은 담지 않는다. "판정할 것이 있다"와 기한만 담는다.
  v_payload := jsonb_build_object(
    'title', v_battle.title,
    'battle_type', v_battle.type,
    'judge_deadline_at', v_battle.judge_deadline_at
  );

  -- 생성자는 상대가 냈을 때, 상대는 생성자가 냈을 때 판정할 것이 생긴다.
  if v_opponent_submitted then
    perform public.enqueue_notification(
      v_battle.creator_id, 'judge_turn', p_battle_id,
      'judge:' || p_battle_id::text, v_payload
    );
  end if;

  if v_creator_submitted then
    perform public.enqueue_notification(
      v_battle.opponent_id, 'judge_turn', p_battle_id,
      'judge:' || p_battle_id::text, v_payload
    );
  end if;
end;
$$;

comment on function public.open_judging_window is
  '판정 창을 연다(서버 시각 + 24시간 고정). accept_submission·settle_expired_battles·'
  'settle_bot_battle만 부른다. 사람 대결은 판정할 증거가 있는 참가자에게 "판정할 차례" 알림을 '
  '적재한다. ** 연습 대결은 사용자의 자동 승인 1행 + 봇의 deferred 1행을 넣고 봇의 제출 행에만 '
  '결론을 적은 뒤 resolve_battle을 부른다 ** - 사용자 제출의 결론은 판정(ⓑ 제출 인자 / ⓐ 재판정)이 '
  '정하므로 여기서 쓰지 않는다(자동 통과 금지). 내부 전용.';

-- ---------------------------------------------------------------------------
-- 고치는 기존 함수 2/5 — resolve_battle: ⓐ의 촉발 사건 한 줄
-- ---------------------------------------------------------------------------
-- 기준: 20261029120000_ai_rejudgment.sql. 바뀐 것은 a쪽 잡 생성 조건 **한 줄**이다.
--
-- 촉발 사건을 조항 그대로 적는다: *"판정 창이 열렸고, 판정할 상대가 없고, 판정자가 AI다."*
-- 봇 이름으로 'reject'를 적으면 잡이 공짜로 생기지만 spec이 그 모델링을 금지했다(봇은 의견을 가진
-- 척하지 않는다 / "거짓 불복은 이득이 되지 않게"라는 장치의 뜻과 섞인다).
--
-- b쪽(상대) 조건은 고치지 않는다 - 연습에서 b는 언제나 봇이고 봇의 제출은 사용자의 자동 승인으로
-- 결론이 나므로 'deferred'가 b쪽에 올 수 없다(제약이 보장).
--
-- ** 잡을 만드는 지점이 여전히 하나다. ** open_judging_window에서 직접 부르는 안은 기각했다 -
-- 그러면 잡이 어떤 이유로든 사라졌을 때 다시 만들 사람이 없어 ⓐ가 judging에 영구히 갇힌다
-- (close_expired_judging_windows도 resolve_battle만 부른다).
--
-- ** ⓑ에서는 이 식이 거짓이다 **(bot_judge='self'). 즉 ⓑ 경로에 잡이 생길 식이 코드에 없다 -
-- "ⓑ의 Gemini 요청 0회"를 서버 코드 한 줄로 증명하는 자리다.
create or replace function public.resolve_battle(p_battle_id uuid)
returns text
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_battle public.battles%rowtype;
  v_a_sub public.battle_submissions%rowtype;
  v_b_sub public.battle_submissions%rowtype;
  v_creator_judgment public.battle_judgments%rowtype;
  v_opponent_judgment public.battle_judgments%rowtype;
  v_a_effect text;
  v_b_effect text;
  v_a_pick text;
  v_b_pick text;
  v_speed record;
  v_quality record;
begin
  select * into v_battle from public.battles where id = p_battle_id for update;

  if v_battle is null then
    raise exception '대결을 찾을 수 없습니다.';
  end if;

  -- status='active'로 불렸을 때는 판정이 있을 수 없다(창이 아직 안 열렸다). cron이 judging_gate로
  -- 따로 본다. 종결된 대결도 그대로 반환한다(늦게 온 판정이 다시 건드리지 않게).
  if v_battle.status <> 'judging' or v_battle.opponent_id is null then
    return v_battle.status;
  end if;

  select * into v_a_sub from public.battle_submissions
  where battle_id = p_battle_id and user_id = v_battle.creator_id;
  select * into v_b_sub from public.battle_submissions
  where battle_id = p_battle_id and user_id = v_battle.opponent_id;
  -- creator_judgment = creator_id가 낸 판정(= 상대 제출에 대한 판정 + 자기 우열 선택).
  select * into v_creator_judgment from public.battle_judgments
  where battle_id = p_battle_id and judge_id = v_battle.creator_id;
  select * into v_opponent_judgment from public.battle_judgments
  where battle_id = p_battle_id and judge_id = v_battle.opponent_id;

  -- a(creator) 제출의 결론은 상대(opponent)의 판정을 본다. b는 반대.
  v_a_effect := public.min_verdict_effect(
    v_a_sub.id is not null, v_opponent_judgment.min_verdict, v_a_sub.meets_criteria
  );
  v_b_effect := public.min_verdict_effect(
    v_b_sub.id is not null, v_creator_judgment.min_verdict, v_b_sub.meets_criteria
  );

  if v_a_effect = 'pending' or v_b_effect = 'pending' then
    -- 불복당했는데 AI 결과가 없는 제출에만 재판정 잡을 만든다(멱등). 상대가 아직 판정하지 않아
    -- pending인 경우는 사람의 차례이므로 아무것도 하지 않는다.
    --
    -- ** 두 번째 줄이 ⓐ의 입구다 **: 봇이 'deferred'(판정하지 않음)로 넘겼고 판정자가 AI다.
    if v_a_sub.id is not null
       and v_a_sub.meets_criteria is null
       and (v_opponent_judgment.min_verdict = 'reject'
            or (v_opponent_judgment.min_verdict = 'deferred' and v_battle.bot_judge = 'ai')) then
      perform public.ensure_ai_judgment_job(p_battle_id, 'min_criteria', v_battle.creator_id);
    end if;

    if v_b_sub.id is not null
       and v_creator_judgment.min_verdict = 'reject'
       and v_b_sub.meets_criteria is null then
      perform public.ensure_ai_judgment_job(p_battle_id, 'min_criteria', v_battle.opponent_id);
    end if;

    return 'judging';
  end if;

  if v_battle.type = 'speed' then
    select * into v_speed from public.mutual_speed_outcome(
      v_a_effect, v_a_sub.submitted_at, v_a_sub.id,
      v_b_effect, v_b_sub.submitted_at, v_b_sub.id
    );

    perform public.finalize_battle(
      p_battle_id,
      v_speed.status,
      case v_speed.winner
        when 'a' then v_battle.creator_id
        when 'b' then v_battle.opponent_id
        else null
      end,
      v_speed.a_outcome,
      v_speed.b_outcome
    );

    -- 종결됐으면 남은 잡은 할 일이 없다. claim·fail도 종결 상태를 보고 버리지만, **Vault 값이 없어
    -- 발송이 멈춘 동안에는 아무도 그 잡을 집지 않아 고아로 남는다** - 그래서 여기서 지운다.
    delete from public.ai_judgment_jobs where battle_id = p_battle_id;

    return v_speed.status;
  end if;

  -- 품질전 우열 선택. a_pick = creator가 고른 승자, b_pick = opponent가 고른 승자(둘 다 'a'/'b' 슬롯).
  v_a_pick := case
    when v_creator_judgment.superior_id is null then null
    when v_creator_judgment.superior_id = v_battle.creator_id then 'a'
    when v_creator_judgment.superior_id = v_battle.opponent_id then 'b'
    else null
  end;
  v_b_pick := case
    when v_opponent_judgment.superior_id is null then null
    when v_opponent_judgment.superior_id = v_battle.creator_id then 'a'
    when v_opponent_judgment.superior_id = v_battle.opponent_id then 'b'
    else null
  end;

  select * into v_quality
  from public.mutual_quality_outcome(v_a_effect, v_b_effect, v_a_pick, v_b_pick);

  if v_quality.next = 'ai' then
    perform public.ensure_ai_judgment_job(p_battle_id, 'superiority', null);
    return 'judging';
  end if;

  perform public.finalize_battle(
    p_battle_id,
    v_quality.status,
    case v_quality.winner
      when 'a' then v_battle.creator_id
      when 'b' then v_battle.opponent_id
      else null
    end,
    v_quality.a_outcome,
    v_quality.b_outcome
  );

  delete from public.ai_judgment_jobs where battle_id = p_battle_id;

  return v_quality.status;
end;
$$;

comment on function public.resolve_battle is
  '상호 판정 결론으로 종결 여부를 계산해 finalize_battle로 적용한다. 불복당한 제출에 AI 결과가 '
  '없으면, ** 또는 연습 대결에서 봇이 판정을 넘겼고(deferred) 판정자가 AI면 ** 최소 기준 재판정 '
  '잡을 만들고(멱등) judging을 반환한다. 품질전 우열 답이 어긋나면 우열 잡을 만든다. '
  '잡을 만드는 유일한 지점이다. 내부 전용.';

-- ---------------------------------------------------------------------------
-- 고치는 기존 함수 3/5 — submit_judgment: 연습 대결을 거부한다
-- ---------------------------------------------------------------------------
-- 기준: 20260922120000_judging_window.sql. 시그니처 유지(create or replace)이므로 GRANT는 그대로다.
--
-- ** 왜 필요한가. ** 지금 연습 대결에 'reject'가 들어오는 것을 막는 것은 벽 두 겹뿐이다 -
-- JUDGING_NOT_OPEN(창이 열리는 순간 종결되므로 judging 상태가 없다)과 ALREADY_JUDGED(자동 판정 두
-- 행이 이미 있다). ** ⓐ가 judging에 머물기 시작하면 그중 한 겹이 얇아진다 ** - ⓐ 대기 중에는 상태가
-- 정말 judging이고, 봇 행은 있지만 사용자 행이 approve로 이미 있으니 두 번째 겹이 남긴 해도
-- "벽이 우연히 서 있는" 모양이다. 세 줄로 그 자리를 영구히 닫는다.
--
-- 연습 대결에서 사용자가 판정하는 유일한 자리는 **제출 화면(ⓑ)**이고 그 경로는 accept_submission이다.
create or replace function public.submit_judgment(
  p_battle_id uuid,
  p_min_verdict text,
  p_superior_id uuid
)
returns text
language plpgsql
security definer set search_path = public
as $$
declare
  v_battle public.battles%rowtype;
  v_opponent_id uuid;
  v_opponent_submitted boolean;
  v_status text;
begin
  if auth.uid() is null then
    raise exception '로그인이 필요합니다.';
  end if;

  -- 'deferred'는 사람이 넣을 수 없다(서버가 봇 행에만 쓴다).
  if p_min_verdict not in ('approve', 'reject') then
    raise exception '판정 값이 올바르지 않습니다.';
  end if;

  select * into v_battle from public.battles where id = p_battle_id for update;

  if v_battle is null then
    raise exception '대결을 찾을 수 없습니다.';
  end if;

  if auth.uid() is distinct from v_battle.creator_id
     and auth.uid() is distinct from v_battle.opponent_id then
    raise exception '이 대결의 참가자가 아닙니다.';
  end if;

  -- ** 연습 대결에는 이 경로가 없다. ** ⓑ의 판정은 제출의 인자이고, ⓐ의 판정은 AI가 한다.
  -- 화면이 이 함수를 부르지 않으므로 정상 흐름에서 발생하지 않는다(발생하면 로그만 남는다).
  if v_battle.is_bot then
    raise exception using
      message = '연습 대결에는 판정 보내기가 없습니다.', hint = 'BOT_NO_JUDGMENT';
  end if;

  if v_battle.status <> 'judging' then
    raise exception using message = '아직 판정할 수 있는 상태가 아닙니다.', hint = 'JUDGING_NOT_OPEN';
  end if;

  if v_battle.judge_deadline_at is null or v_battle.judge_deadline_at <= now() then
    raise exception using message = '판정 기한이 지나 자동으로 처리됐습니다.', hint = 'JUDGE_WINDOW_CLOSED';
  end if;

  v_opponent_id := case
    when auth.uid() = v_battle.creator_id then v_battle.opponent_id
    else v_battle.creator_id
  end;

  select exists (
    select 1 from public.battle_submissions where battle_id = p_battle_id and user_id = v_opponent_id
  ) into v_opponent_submitted;

  if not v_opponent_submitted then
    raise exception using message = '판정할 증거가 없습니다.', hint = 'NOTHING_TO_JUDGE';
  end if;

  if v_battle.type = 'speed' then
    if p_superior_id is not null then
      raise exception '속도전은 우열을 매기지 않습니다.';
    end if;
  else
    if p_superior_id is null then
      raise exception using message = '누가 더 잘했는지 골라 주세요.', hint = 'SUPERIORITY_REQUIRED';
    end if;
    if p_superior_id is distinct from v_battle.creator_id
       and p_superior_id is distinct from v_battle.opponent_id then
      raise exception '우열 선택이 이 대결의 참가자가 아닙니다.';
    end if;
  end if;

  begin
    insert into public.battle_judgments (battle_id, judge_id, min_verdict, superior_id, auto)
    values (p_battle_id, auth.uid(), p_min_verdict, p_superior_id, false);
  exception when unique_violation then
    raise exception using message = '이미 판정했습니다.', hint = 'ALREADY_JUDGED';
  end;

  update public.battle_participants
  set has_judged = true
  where battle_id = p_battle_id and user_id = auth.uid();

  -- 승인 경로는 결론 계산에 쓰이지 않지만(min_verdict_effect가 approve를 그대로 통과시킨다)
  -- 종결 뒤 화면이 "누가 인정했는지"를 보여주려면 필요하다(verdict_source).
  if p_min_verdict = 'approve' then
    update public.battle_submissions
    set meets_criteria = true, verdict_source = 'opponent'
    where battle_id = p_battle_id and user_id = v_opponent_id;
  end if;

  v_status := public.resolve_battle(p_battle_id);

  return v_status;
end;
$$;

comment on function public.submit_judgment is
  '참가자 상호 판정. 승인/불복과(품질전이면) 우열을 한 번에 받는다. 한 사람당 한 번뿐이다. '
  '** 연습 대결은 거부한다(BOT_NO_JUDGMENT) ** - 그쪽의 판정은 제출의 인자(내가 판정)이거나 '
  'AI 재판정이고, 사람이 보내는 승인/불복이 들어올 자리가 없다.';

-- ---------------------------------------------------------------------------
-- 고치는 기존 함수 4/5·5/5 — 동의 철회는 "나갈 예정이던 것"만 멈춘다
-- ---------------------------------------------------------------------------
-- 기준: 20261120120100_bot_battle_rpc.sql. 두 함수의 진행 중 조회 조건이
-- `and not is_bot` → ** `and (not is_bot or bot_judge = 'ai')` ** 로 바뀐다.
--
-- 규칙이 셋이 아니라 하나다: ** "철회는 Google로 나갈 예정이던 것만 멈춘다." **
-- ⓐ는 종결 시점에 사진을 보낼 예정이므로 남겨 두면 철회 뒤에 사진이 나가고 고지가 거짓이 된다 →
-- 사람 대결과 같은 처리(포기). ⓑ는 보낼 것이 하나도 없으므로 멈출 이유가 없다(동의 없이도 할 수
-- 있는 기능이다). 과거 기록(auto)은 종결된 행이라 조회에 걸리지 않는다.
--
-- pending 조회에는 조건을 더하지 않는다: 제약이 status='pending'인 연습 대결 행을 구조적으로
-- 불가능하게 만든다(모집 행은 opponent_id가 null이다).
--
-- ** active_titles를 함께 돌려준다 ** (최대 3개, 오래된 순). 철회로 포기되는 것이 사람 대결과 ⓐ뿐이라
-- 진행 중인 ⓑ가 있는 사용자는 개수만 보면 "왜 0개지?"로 읽는다 - 대상(제목)을 보여 주면 그 오해가
-- 생기지 않는다(오너 답변 2: 대상 제목 표시는 P0 유지). 화면은 덩어리 4·7에서 이 값을 읽는다.
create or replace function public.get_consent_withdrawal_impact()
returns jsonb
language plpgsql
security definer set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_active integer;
  v_pending integer;
  v_titles jsonb;
begin
  if v_user is null then
    raise exception '로그인이 필요합니다.';
  end if;

  select count(*) into v_active
  from public.battles
  where status in ('active', 'judging')
    and (not is_bot or bot_judge = 'ai')
    and (creator_id = v_user or opponent_id = v_user);

  select coalesce(jsonb_agg(t.title order by t.created_at), '[]'::jsonb) into v_titles
  from (
    select title, created_at
    from public.battles
    where status in ('active', 'judging')
      and (not is_bot or bot_judge = 'ai')
      and (creator_id = v_user or opponent_id = v_user)
    order by created_at
    limit 3
  ) t;

  select count(*) into v_pending
  from public.battles
  where status = 'pending' and creator_id = v_user;

  return jsonb_build_object(
    'active_count', v_active,
    'pending_count', v_pending,
    'active_titles', v_titles
  );
end;
$$;

comment on function public.get_consent_withdrawal_impact is
  '철회하면 어떤 대결이 어떻게 처리되는지 미리 보여 준다. 진행 중 개수·제목(최대 3개)에 '
  '** AI가 판정하는 대결만 ** 센다 - 내가 판정하는 연습 대결은 철회로 포기되지 않는다(나갈 '
  '데이터가 없다). 개수만 보여 주면 진행 중인 연습이 있는 사용자가 0개를 버그로 읽으므로 제목을 '
  '함께 돌려준다.';

create or replace function public.withdraw_ai_consent()
returns jsonb
language plpgsql
security definer set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_version text;
  v_battle public.battles%rowtype;
  v_forfeited integer := 0;
  v_cancelled integer := 0;
begin
  if v_user is null then
    raise exception '로그인이 필요합니다.';
  end if;

  select consent_version into v_version
  from public.ai_consents
  where user_id = v_user
  for update;

  if not found then
    raise exception using message = '동의한 기록이 없습니다.', hint = 'CONSENT_REQUIRED';
  end if;

  -- 모집 중부터 정리한다. 이 사이에 누가 참가해 active가 되면 아래 루프가 포기로 처리한다.
  with cancelled as (
    update public.battles
    set status = 'cancelled', finished_at = now()
    where status = 'pending' and creator_id = v_user
    returning id
  )
  select count(*) into v_cancelled from cancelled;

  -- ** AI가 판정하는 대결만 포기 처리한다. ** 내가 판정하는 연습 대결은 그대로 이어진다.
  for v_battle in
    select * from public.battles
    where status in ('active', 'judging')
      and (not is_bot or bot_judge = 'ai')
      and (creator_id = v_user or opponent_id = v_user)
    order by created_at
    for update
  loop
    -- 포기 규칙(상대 승리, 나 패배, forfeited_by 기록)을 한 곳에서만 쓰기 위해 그대로 부른다.
    -- 점수는 대결 종류가 정한다(사람 -3 / 연습 -1) - finalize_battle이 가른다.
    perform public.forfeit_battle(v_battle.id);
    v_forfeited := v_forfeited + 1;
  end loop;

  delete from public.ai_consents where user_id = v_user;

  insert into public.ai_consent_events (user_id, event, consent_version)
  values (v_user, 'withdrawn', v_version);

  return jsonb_build_object('forfeited', v_forfeited, 'cancelled', v_cancelled);
end;
$$;

comment on function public.withdraw_ai_consent is
  '동의 철회. 진행 중인 사람 대결과 ** AI가 판정하는 연습 대결 ** 은 모두 내 포기로, 모집 중인 '
  '대결은 취소로 끝낸다. ** 내가 판정하는 연습 대결은 건드리지 않는다 ** - 철회는 Google로 나갈 '
  '예정이던 것만 멈춘다.';

-- ---------------------------------------------------------------------------
-- accept_submission: 다섯 번째 인자 p_self_verdict (드롭 + 재생성)
-- ---------------------------------------------------------------------------
-- 기준: 20261120120100_bot_battle_rpc.sql. ** 인자가 하나 늘어나므로 드롭·재생성이고, GRANT가
-- 함께 사라지므로 아래에서 다시 쓴다. **
--
-- ** ⓑ의 판정은 제출의 일부다. ** 제출과 판정이 한 트랜잭션이라 "판정되지 않은 제출"이라는 상태가
-- 데이터에 존재할 수 없다 - T16을 문구가 아니라 구조로 지키는 방법이다(design §1.2). 별도 RPC로
-- 판정을 받는 안은 기각했다(두 호출 사이에 미판정 제출이 실제로 존재한다).
--
-- 더하는 검사 두 줄이 이 계약의 핵심이다:
--   bot_judge='self'인데 p_self_verdict is null        → BOT_SELF_VERDICT_REQUIRED
--   bot_judge가 'self'가 아닌데 p_self_verdict not null → BOT_SELF_VERDICT_FORBIDDEN
-- 두 번째가 **가장 위험한 전파**(사람 대결에 자기 판정이 끼어드는 것)를 닫는다.
--
-- 나머지는 한 글자도 바뀌지 않는다: 연습 대결 동의 건너뛰기, t_bot 기준 교체 잠금, 경로 위조·시작
-- 전 촬영·10분 대조 세 가드, 반환 battle_status 재조회.
--
-- 부수 효과 하나(design §1.2): 10분 대결에서는 촬영–수신 10분 대조(CAPTURE_TIME_MISMATCH)가
-- 사실상 걸리지 않는다(10분을 넘기면 그 전에 마감이 온다). 두 가드는 사람 대결과 공유하므로 그대로
-- 두고, 화면 문구는 마감 쪽을 먼저 말한다.
drop function public.accept_submission(uuid, uuid, text, timestamptz);

create function public.accept_submission(
  p_user_id uuid,
  p_battle_id uuid,
  p_object_path text,
  p_captured_at timestamptz,
  p_self_verdict boolean default null
)
returns jsonb
language plpgsql
security definer set search_path = public
as $$
declare
  v_battle public.battles%rowtype;
  v_now timestamptz := now();
  v_opponent_id uuid;
  v_my_submission public.battle_submissions%rowtype;
  v_opponent_submitted boolean;
  v_submission public.battle_submissions%rowtype;
  v_replaced_path text;
  v_gate text;
  v_judging_opened boolean := false;
  v_final_status text;
  v_verdict_source text;
begin
  if p_user_id is null then
    raise exception '사용자가 필요합니다.';
  end if;

  if p_object_path is null or length(btrim(p_object_path)) = 0 then
    raise exception '사진 경로가 필요합니다.';
  end if;

  if p_captured_at is null then
    raise exception '촬영 시각이 필요합니다.';
  end if;

  select * into v_battle from public.battles where id = p_battle_id for update;

  if v_battle is null then
    raise exception '대결을 찾을 수 없습니다.';
  end if;

  if p_user_id is distinct from v_battle.creator_id
     and p_user_id is distinct from v_battle.opponent_id then
    raise exception '이 대결의 참가자가 아닙니다.';
  end if;

  -- 참가할 때 확인했지만 그 사이 철회했을 수 있다. 동의 없이 사진이 AI로 나가면 안 된다.
  -- 연습 대결은 이 관문을 건너뛴다 - ⓑ는 사진이 아무 데도 나가지 않고, ⓐ는 start_bot_battle_ai가
  -- 시작 때 확인하며 철회하면 그 판이 포기 처리되어 이 자리에 도달하지 않는다.
  if not v_battle.is_bot then
    perform 1 from public.ai_consents where user_id = p_user_id;
    if not found then
      raise exception using message = 'AI 데이터 제공 동의가 필요합니다.', hint = 'CONSENT_REQUIRED';
    end if;
  end if;

  -- ** 판정 입력의 짝 검사. ** 정상 흐름에서는 발생하지 않는다(앱이 두 길을 가려 보낸다).
  -- 발생하면 호출자가 규칙을 모르는 것이므로 조용히 넘기지 않고 거부한다.
  if v_battle.bot_judge = 'self' and p_self_verdict is null then
    raise exception using
      message = '사진이 기준을 통과했는지 함께 보내야 합니다.', hint = 'BOT_SELF_VERDICT_REQUIRED';
  end if;

  if v_battle.bot_judge is distinct from 'self' and p_self_verdict is not null then
    raise exception using
      message = '이 대결에는 자기 판정이 없습니다.', hint = 'BOT_SELF_VERDICT_FORBIDDEN';
  end if;

  -- 판정 창이 열렸거나 종결됐으면 더 낼 수 없다. 마감만 지난 경우는 아래에서 따로 구분해 알린다.
  if v_battle.status <> 'active' then
    raise exception using message = '제출할 수 있는 상태가 아닙니다.', hint = 'SUBMISSION_LOCKED';
  end if;

  if v_battle.deadline_at is null or v_battle.deadline_at <= v_now then
    raise exception using message = '마감이 지났습니다.', hint = 'DEADLINE_PASSED';
  end if;

  -- 경로 위조 차단. Storage 정책과 같은 규칙을 서버에서 한 번 더 본다.
  if p_object_path not like (p_battle_id::text || '/' || p_user_id::text || '/%') then
    raise exception '사진 경로가 올바르지 않습니다.';
  end if;

  -- 대결이 시작되기 전에 찍어 둔 사진은 이 대결의 증거가 아니다.
  if v_battle.started_at is not null and p_captured_at < v_battle.started_at then
    raise exception using message = '대결 시작 전에 찍은 사진입니다.', hint = 'CAPTURED_BEFORE_START';
  end if;

  -- 촬영과 수신이 10분 이상 벌어지면 거부한다. 기기 시계가 앞선 경우도 같으므로 절댓값으로 본다.
  if abs(extract(epoch from (v_now - p_captured_at))) >= 600 then
    raise exception using message = '촬영 시각과 수신 시각이 너무 벌어졌습니다.', hint = 'CAPTURE_TIME_MISMATCH';
  end if;

  v_opponent_id := case
    when p_user_id = v_battle.creator_id then v_battle.opponent_id
    else v_battle.creator_id
  end;

  -- ⓑ면 결론을 이 문장과 **같은 트랜잭션에서** 제출 행에 적는다. 그 밖(사람 대결·ⓐ)은 지금처럼
  -- null로 초기화한다 - 결론은 상대의 판정이나 AI가 나중에 적는다.
  v_verdict_source := case when p_self_verdict is null then null else 'self' end;

  select * into v_my_submission from public.battle_submissions
  where battle_id = p_battle_id and user_id = p_user_id
  for update;

  if v_battle.is_bot then
    -- ** 연습 대결의 "상대가 제출했는가"는 행의 존재가 아니라 그 제출이 일어났는지다. **
    -- 봇 제출 행은 시작부터 있고 submitted_at이 t_bot이므로, 그 시각이 되기 전에는 아직 일어나지
    -- 않은 일이다. 이 한 줄이 "t_bot 전에는 교체할 수 있다"의 전부다.
    select exists (
      select 1 from public.battle_submissions
      where battle_id = p_battle_id and user_id = v_opponent_id and submitted_at <= v_now
    ) into v_opponent_submitted;
  else
    select exists (
      select 1 from public.battle_submissions where battle_id = p_battle_id and user_id = v_opponent_id
    ) into v_opponent_submitted;
  end if;

  if v_my_submission.id is not null then
    -- 이미 냈다. 사람 대결은 status가 여전히 active이므로 상대는 아직 내지 않았다.
    if v_battle.type <> 'speed' then
      raise exception using message = '이미 제출했습니다.', hint = 'SUBMISSION_LOCKED';
    end if;

    -- 연습 대결에는 그 불변식이 없다. t_bot이 지나면 status가 아직 active여도 교체는 닫혀 있다.
    if v_battle.is_bot and v_opponent_submitted then
      raise exception using message = '상대가 제출해 사진을 바꿀 수 없습니다.', hint = 'SUBMISSION_LOCKED';
    end if;

    v_replaced_path := v_my_submission.object_path;

    -- ** 교체하면 제출 시각이 갱신된다 ** (갱신하지 않으면 "아무거나 빨리 내서 시각을 선점하고
    -- 나중에 좋은 사진으로 바꾼다"가 최적 전략이 된다). ⓑ는 **바꿀 때마다 다시 묻는다** -
    -- 그래서 결론도 이 문장에서 새 판정으로 덮인다.
    update public.battle_submissions
    set object_path = p_object_path,
        captured_at = p_captured_at,
        submitted_at = v_now,
        meets_criteria = p_self_verdict,
        verdict_source = v_verdict_source,
        reason = null,
        ai_model = null
    where id = v_my_submission.id
    returning * into v_submission;
  else
    insert into public.battle_submissions (
      battle_id, user_id, object_path, captured_at, submitted_at, meets_criteria, verdict_source
    )
    values (
      p_battle_id, p_user_id, p_object_path, p_captured_at, v_now, p_self_verdict, v_verdict_source
    )
    returning * into v_submission;

    update public.battle_participants
    set has_submitted = true
    where battle_id = p_battle_id and user_id = p_user_id;
  end if;

  v_gate := public.judging_gate(v_battle.type, true, v_opponent_submitted, false);

  if v_gate = 'open' then
    perform public.open_judging_window(p_battle_id);
    v_judging_opened := true;
  else
    -- N3. 상대에게 "냈다"는 사실 하나만. 연습 대결에서는 수신자가 봇뿐이라
    -- enqueue_notification의 가드가 조용히 막는다.
    perform public.enqueue_notification(
      v_opponent_id,
      'submitted',
      p_battle_id,
      'sub:' || p_battle_id::text,
      jsonb_build_object('title', v_battle.title, 'battle_type', v_battle.type)
    );
  end if;

  -- 창을 열었으면 실제 상태를 다시 읽는다. 사람 대결은 'judging'이고, ⓑ는 같은 트랜잭션에서
  -- 이미 'finished'다. ** ⓐ는 'judging'이다 ** - AI 판정을 기다리므로 그 자리에 머문다.
  if v_judging_opened then
    select status into v_final_status from public.battles where id = p_battle_id;
  else
    v_final_status := v_battle.status;
  end if;

  -- self_verdict를 담지 않는다(화면은 상세를 다시 읽어 서버 값을 쓴다).
  return jsonb_build_object(
    'submission_id', v_submission.id,
    'replaced_object_path', v_replaced_path,
    'judging_opened', v_judging_opened,
    'battle_status', v_final_status
  );
end;
$$;

comment on function public.accept_submission is
  '증거 사진 제출(서버 전용). status=active인 동안 내 행이 있으면 교체(속도전만)로 덮어쓰고, '
  '없으면 새로 만든다. 양쪽이 모두 내면 같은 트랜잭션에서 판정 창을 연다. '
  '** p_self_verdict는 연습 대결(내가 판정)의 판정 입력이다 ** - bot_judge=self면 필수이고'
  '(BOT_SELF_VERDICT_REQUIRED) 그 밖에서는 금지다(BOT_SELF_VERDICT_FORBIDDEN). 그 값이 같은 '
  '문장에서 meets_criteria/verdict_source=self로 적히므로 "판정되지 않은 제출"이 존재할 수 없다. '
  '연습 대결은 동의 검사를 건너뛰고 "상대 제출"을 봇의 목표 시각 경과로 판단한다.';

revoke execute on function public.accept_submission(uuid, uuid, text, timestamptz, boolean)
  from public, anon, authenticated;
grant execute on function public.accept_submission(uuid, uuid, text, timestamptz, boolean)
  to service_role;
