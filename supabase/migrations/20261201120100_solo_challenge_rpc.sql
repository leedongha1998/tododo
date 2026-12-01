-- bot-redefine M2: 혼자 도전 RPC + 봇 함수 걷어내기 + 공용 함수의 봇 분기를 봇 이전 정의로 되돌림.
--
-- 근거: docs/specs/bot-redefine/design.md §3·§4·§9.3 M2, spec.md(2026-12-01 확정판).
--
-- ** 되돌릴 수 없다(함수 교체). ** 적용 전에 M1(20261201120000)이 들어가 있어야 한다.
-- ** 이 파일보다 먼저 Edge submit-evidence(E0 판)를 배포한다 ** - 옛 판(2차 B 시대)은 p_self_verdict를
-- 언제나 보내므로, 아래에서 5인자 accept_submission이 사라지는 순간 사람 대결 제출이 끊긴다.
-- ** 커밋 전에 supabase/tests/dry_run_solo_migrations.sh로 한 트랜잭션 드라이런을 먼저 돌린다 ** (plan.md).
-- ** 이 파일 바로 뒤에 Edge submit-solo-evidence를 배포한다 ** - 그 전에는 혼자 도전을 시작할 수는
-- 있어도 사진을 낼 수 없다(design §9.3 "M1 -> M2 -> E1은 한 작업 세션에서").
--
-- ## 어느 상태에서 시작해도 같은 끝에 닿는다 (design §9.2)
-- 2차(bot-battle-judged) 마이그레이션 20261127120000/100/200의 원격 적용 여부를 아직 모른다
-- (2026-12-01 기준 결정 1 미정). 이 파일은 "없음 / A / A+B / A+B+C" 넷 모두에서 같은 결과를 낸다:
--   - 봇 함수는 전부 `drop function if exists`(시그니처별). 1차에만 있는 것과 2차에만 있는 것을 다 적었다.
--   - accept_submission은 4인자·5인자를 둘 다 if exists로 지우고 4인자 하나를 만든다.
--   - 되돌리는 공용 함수는 ** 봇 이전 마지막 정의 ** (design §4.6 표의 기준 파일)를 그대로 옮기고
--     혼자 도전 분기만 더했다. 봇 마이그레이션의 정의는 기준으로 쓰지 않는다.
--   - 봇 컬럼(is_bot, bot_judge, bot_topic_id)·봇 제약·봇 테이블·봇 profiles 행·bot_user_id()는 여기서
--     지우지 않는다(M3 몫 - 되돌릴 수 없는 데이터 삭제를 별도 단계로 끊는다). 이 파일의 어떤 함수도 봇
--     컬럼과 bot_user_id()를 읽지 않는다(M3가 지운 뒤에도 깨지지 않게).
--
-- ## 사람 대결은 한 줄도 달라지지 않는다 (design 원칙 5)
-- 되돌리는 함수의 사람 대결 경로는 봇 이전 정의와 글자 그대로 같다. 혼자 도전 갈래는 전부 is_solo로
-- 갈리고 사람 대결 행에서 is_solo는 언제나 false다. 예외 하나: accept_submission의 반환 battle_status를
-- 창을 연 뒤 다시 읽는다(사람 대결에서 값이 같다 - design §4.6).
--
-- ## AI를 부르는 자리 (design 원칙 7)
-- 이 파일의 새 함수 본문에는 criteria_checks 생성·begin_criteria_call·lookup/put_criteria_cache·임베딩이
-- 없다. 새 도전은 앞 단계 battle-criteria가 만든 증서를 소비할 뿐이고, 다시 걸기는 지난 battles 행의
-- 제목·기준을 복사한다. AI가 도는 곳은 마무리 제출 때 만드는 최소 기준 잡(도전당 최대 2건)뿐이다.

-- ---------------------------------------------------------------------------
-- ① 진행 중인 봇전을 닫는다 (design §2.7)
-- ---------------------------------------------------------------------------
-- 정산 cron(settle-bot-battles)과 봇 정산 함수를 아래에서 지우므로, 그 전에 닫지 않으면 영원히 active로
-- 남는다. cancelled = 점수 0·알림 없음(cancelled 알림 문구는 "상대가 탈퇴해서"라 사실과 다르다).
-- 과거 봇전 행 자체는 M3가 지운다(2026-12-01 오너 결정 A).
do $$
declare
  v_cancelled integer;
  v_jobs integer;
begin
  with cancelled as (
    update public.battles
    set status = 'cancelled', finished_at = now()
    where is_bot and status in ('pending', 'active', 'judging')
    returning id
  )
  select count(*) into v_cancelled from cancelled;

  delete from public.ai_judgment_jobs j
  using public.battles b
  where b.id = j.battle_id and b.is_bot;
  get diagnostics v_jobs = row_count;

  raise notice 'bot-redefine M2: 진행 중 봇전 % 판을 cancelled로 닫았다(남은 AI 잡 % 건 삭제).',
    v_cancelled, v_jobs;
end $$;

-- ---------------------------------------------------------------------------
-- ② 봇 함수와 정산 cron을 걷어낸다
-- ---------------------------------------------------------------------------
select cron.unschedule(jobid) from cron.job where jobname = 'settle-bot-battles';

-- 1차(20261120120100)
drop function if exists public.list_bot_battle_topics();
drop function if exists public.start_bot_battle(uuid);
drop function if exists public.settle_bot_battle(uuid);
drop function if exists public.settle_due_bot_battles();
drop function if exists public.settle_my_bot_battles();
drop function if exists public.bot_daily_battles_used(uuid);
-- 2차(20261127120000/100) - 적용되지 않았으면 없다
drop function if exists public.get_bot_battle_setup();
drop function if exists public.start_bot_battle_row(uuid, text, jsonb, text);
drop function if exists public.start_bot_battle_self(text, jsonb);
drop function if exists public.start_bot_battle_ai(uuid);
drop function if exists public.bot_daily_battle_limit();
drop function if exists public.bot_self_criteria_default();
-- bot_outcome_score_delta는 아래에서 finalize_battle을 되돌린 뒤 이 파일 끝에서 지운다.
-- bot_user_id()는 봇 CHECK 제약 식에 들어 있어 M3가 제약과 함께 지운다.

-- ---------------------------------------------------------------------------
-- 되돌림 1 — enqueue_notification (봇 수신자 가드 제거)
-- ---------------------------------------------------------------------------
-- 기준: 20260920120000_push_tokens_and_outbox.sql. 봇이 사라지므로 봇 가드만 뺀다. 혼자 도전의 상대 자리는
-- null이라 첫 가드(p_recipient_id is null)가 그대로 지나간다.
create or replace function public.enqueue_notification(
  p_recipient_id uuid,
  p_kind text,
  p_battle_id uuid,
  p_dedup_key text,
  p_payload jsonb
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  -- 받을 사람이나 대결이 없으면 알릴 것이 없다(예: 상대가 없는 pending 모집). 조용히 지나간다.
  if p_recipient_id is null or p_battle_id is null then
    return;
  end if;

  begin
    insert into public.notification_outbox (recipient_id, kind, battle_id, dedup_key, payload)
    values (p_recipient_id, p_kind, p_battle_id, p_dedup_key, coalesce(p_payload, '{}'::jsonb))
    on conflict (recipient_id, dedup_key) do nothing;
  exception when others then
    -- 판정을 되돌리지 않는다. 운영자가 보는 로그만 남긴다.
    raise warning '알림 적재 실패 (kind=%, battle=%): %', p_kind, p_battle_id, sqlerrm;
  end;
end;
$$;

comment on function public.enqueue_notification is
  '알림 원장에 한 행을 넣는다(중복은 무시). 내부 전용. 실패해도 예외를 올리지 않고 warning만 남긴다 - 알림이 판정 트랜잭션을 되돌리지 못하게 하는 장치다.';

-- ---------------------------------------------------------------------------
-- 되돌림 2 — open_judging_window (봇 자동 승인 분기 제거)
-- ---------------------------------------------------------------------------
-- 기준: 20261103120000_notification_events.sql. 혼자 도전은 judging에 들어가지 않으므로 분기가 없다
-- (accept_submission은 혼자 도전을 SOLO_WRONG_PATH로 거부하고 settle_expired_battles는 opponent_id가
-- null인 행을 보지 않는다).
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
  '판정 창을 연다(서버 시각 + 24시간 고정). accept_submission·settle_expired_battles만 부른다. '
  '판정할 증거가 있는 참가자에게 "판정할 차례" 알림을 적재한다. 내부 전용.';

-- ---------------------------------------------------------------------------
-- 되돌림 3 — finalize_battle (봇 점수표·봇 참가자 분기 제거)
-- ---------------------------------------------------------------------------
-- 기준: 20261103120000_notification_events.sql. 혼자 도전은 이 함수를 부르지 않는다(결과·점수·연속 지킴은
-- finalize_solo_challenge가 적용한다). 사람 대결 점수표 outcome_score_delta는 그대로다.
create or replace function public.finalize_battle(
  p_battle_id uuid,
  p_status text,
  p_winner_id uuid,
  p_creator_outcome text,
  p_opponent_outcome text
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_battle public.battles%rowtype;
  v_participant record;
  v_delta integer;
  v_old_score integer;
  v_new_score integer;
begin
  select * into v_battle from public.battles where id = p_battle_id for update;

  if v_battle is null then
    raise exception '대결을 찾을 수 없습니다.';
  end if;

  if v_battle.status not in ('active', 'judging') then
    raise exception '진행 중인 대결만 종결할 수 있습니다. (현재: %)', v_battle.status;
  end if;

  if v_battle.opponent_id is null then
    raise exception '상대가 없는 대결은 종결할 수 없습니다.';
  end if;

  -- 호출부 실수로 규칙과 어긋난 결과가 기록되지 않게 모양을 검사한다.
  -- outcome이 null이면 점수 계산이 null -> greatest(null, 0) = 0이 되어 점수가 날아가므로 먼저 막는다.
  if p_creator_outcome is null or p_opponent_outcome is null then
    raise exception '종결 결과 값이 비어 있습니다.';
  end if;

  if p_status = 'finished' then
    if p_winner_id is null
       or (p_winner_id is distinct from v_battle.creator_id
           and p_winner_id is distinct from v_battle.opponent_id) then
      raise exception '승자가 이 대결의 참가자가 아닙니다.';
    end if;
    if (p_winner_id = v_battle.creator_id and (p_creator_outcome <> 'win'
          or p_opponent_outcome not in ('completed_loss', 'loss', 'forfeit')))
       or (p_winner_id = v_battle.opponent_id and (p_opponent_outcome <> 'win'
          or p_creator_outcome not in ('completed_loss', 'loss', 'forfeit'))) then
      raise exception '승자와 결과 값이 맞지 않습니다.';
    end if;
  elsif p_status = 'draw' then
    if p_winner_id is not null or p_creator_outcome <> 'draw' or p_opponent_outcome <> 'draw' then
      raise exception '무승부에는 승자가 없고 양쪽 결과가 draw여야 합니다.';
    end if;
  else
    raise exception '종결 상태가 올바르지 않습니다: %', p_status;
  end if;

  update public.battles
  set status = p_status,
      winner_id = p_winner_id,
      finished_at = now()
  where id = p_battle_id;

  for v_participant in
    select v_battle.creator_id as user_id, p_creator_outcome as outcome
    union all
    select v_battle.opponent_id, p_opponent_outcome
  loop
    v_delta := public.outcome_score_delta(v_participant.outcome);

    -- 가입 트리거·백필로 행이 있어야 하지만, 없으면 0점에서 시작한다.
    insert into public.player_stats (user_id)
    values (v_participant.user_id)
    on conflict (user_id) do nothing;

    select score into v_old_score
    from public.player_stats
    where user_id = v_participant.user_id
    for update;

    v_new_score := greatest(v_old_score + v_delta, 0);

    update public.player_stats
    set score = v_new_score,
        wins = wins + case when v_participant.outcome = 'win' then 1 else 0 end,
        losses = losses + case when v_participant.outcome in ('completed_loss', 'loss', 'forfeit') then 1 else 0 end,
        draws = draws + case when v_participant.outcome = 'draw' then 1 else 0 end
    where user_id = v_participant.user_id;

    update public.battle_participants
    set outcome = v_participant.outcome,
        score_delta_applied = v_new_score - v_old_score
    where battle_id = p_battle_id and user_id = v_participant.user_id;

    -- N2. 포기한 본인에게는 보내지 않는다 - 내 행동의 결과라 알릴 것이 없다.
    -- forfeited_by는 forfeit_battle이 이 함수를 부르기 전에 기록하므로 위 select가 이미 본다.
    -- 점수는 '이번 변화'(하한 0에 걸리면 0)만 담는다. 누적 점수·승패 카운터는 담지 않는다(spec).
    if v_battle.forfeited_by is distinct from v_participant.user_id then
      perform public.enqueue_notification(
        v_participant.user_id,
        'finished',
        p_battle_id,
        'finished:' || p_battle_id::text,
        jsonb_build_object(
          'title', v_battle.title,
          'battle_type', v_battle.type,
          'outcome', v_participant.outcome,
          'score_delta', v_new_score - v_old_score
        )
      );
    end if;
  end loop;
end;
$$;

comment on function public.finalize_battle is
  '승패가 있는 종결의 유일한 적용 지점(상태·승자·outcome·점수 하한 0·카운터). 양쪽에 종결 알림을 '
  '적재한다(포기한 본인 제외). 내부 전용.';

-- ---------------------------------------------------------------------------
-- 되돌림 4 — resolve_battle (2차 B의 봇 판정자 조건 제거)
-- ---------------------------------------------------------------------------
-- 기준: 20261029120000_ai_rejudgment.sql. 혼자 도전은 judging이 아니라 첫 검사에서 돌아간다.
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

  -- status='active'로 불렸을 때는 판정이 있을 수 없다(창이 아직 안 열렸다). cron이
  -- judging_gate로 따로 본다. 종결된 대결도 그대로 반환한다(늦게 온 판정이 다시 건드리지 않게).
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
    if v_a_sub.id is not null
       and v_opponent_judgment.min_verdict = 'reject'
       and v_a_sub.meets_criteria is null then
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

    -- 종결됐으면 남은 잡은 할 일이 없다. claim·fail도 종결 상태를 보고 버리지만, Vault 값이 없어
    -- 발송이 멈춘 동안에는 아무도 그 잡을 집지 않아 고아로 남는다 - 그래서 여기서 지운다.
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
    -- 둘 다 최소 기준을 통과했는데 아무도 승복하지 않았다. 우열 기준으로 AI가 가른다.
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
  '없으면 최소 기준 재판정 잡을, 품질전 우열 답이 어긋나면 우열 재판정 잡을 만들고 judging을 '
  '반환한다(잡을 만드는 유일한 지점이다). 내부 전용.';

-- ---------------------------------------------------------------------------
-- 되돌림 5 — submit_judgment (2차 B의 BOT_NO_JUDGMENT 벽 제거)
-- ---------------------------------------------------------------------------
-- 기준: 20260922120000_judging_window.sql. 혼자 도전은 judging이 될 수 없어 JUDGING_NOT_OPEN에서 막힌다
-- (battles_solo_status_check) - 사용자가 자기 마무리 사진을 판정하는 경로가 없다.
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
    -- 두 질문을 한 번에 받는다(왕복을 늘리지 않는다). 품질전은 항상 우열 답이 필요하다.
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
  '참가자 상호 판정. 승인/불복과(품질전이면) 우열을 한 번에 받는다. 한 사람당 한 번뿐이다.';

-- ---------------------------------------------------------------------------
-- 되돌림 6 — get_player_card (BOT_NO_STATS 제거)
-- ---------------------------------------------------------------------------
-- 기준: 20260917120000_join_and_player_cards.sql. 연속 지킴(player_stats.solo_streak)은 키를 골라 담는
-- 이 함수에 들어가지 않는다 - "나만 본다"(R10)가 이 구조로 지켜진다.
create or replace function public.get_player_card(p_user_id uuid)
returns jsonb
language plpgsql
security definer set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_profile public.profiles%rowtype;
  v_stats public.player_stats%rowtype;
begin
  if v_user is null then
    raise exception '로그인이 필요합니다.';
  end if;

  if p_user_id is null then
    raise exception '사용자가 필요합니다.';
  end if;

  if p_user_id <> v_user
     and not exists (
       select 1 from public.battles b
       where (b.creator_id = v_user and b.opponent_id = p_user_id)
          or (b.opponent_id = v_user and b.creator_id = p_user_id)
     )
     and not exists (
       select 1 from public.battles b
       where b.creator_id = p_user_id and b.status = 'pending'
     ) then
    raise exception '이 사용자의 전적을 볼 수 없습니다.';
  end if;

  select * into v_profile from public.profiles where id = p_user_id;
  if not found then
    raise exception '사용자를 찾을 수 없습니다.';
  end if;

  -- 탈퇴한 사용자는 player_stats 행이 없다. 점수 자리는 null로 나간다.
  select * into v_stats from public.player_stats where user_id = p_user_id;

  return jsonb_build_object(
    'user_id', v_profile.id,
    'display_name', v_profile.display_name,
    'deleted', v_profile.deleted_at is not null,
    'score', v_stats.score,
    'wins', v_stats.wins,
    'losses', v_stats.losses,
    'draws', v_stats.draws
  );
end;
$$;

comment on function public.get_player_card is
  '상대·생성자 전적 카드. 공개 범위는 본인 + 나와 같은 대결의 상대 + 모집 중 대결의 생성자뿐이다. '
  '혼자 도전의 연속 지킴(solo_streak)은 담지 않는다(본인만 본다).';

-- ---------------------------------------------------------------------------
-- 되돌림 7 — accept_submission (4인자로 드롭·재생성 + 혼자 도전 거부)
-- ---------------------------------------------------------------------------
-- 기준: 20261103120000_notification_events.sql(봇 이전 4인자). 2차 B가 적용됐으면 5인자 판이 있고, 아니면
-- 1차 봇전의 4인자 판이 있다 - ** 둘 다 if exists로 지우고 4인자 하나를 만든다 ** (design §9.2: 어느 적용
-- 상태에서 시작해도 끝이 같다). 드롭하면 GRANT가 사라지므로 아래에서 다시 쓴다.
--
-- 봇 이전 정의와 다른 것은 두 가지다: (1) 참가자 검사 뒤 혼자 도전 거부(SOLO_WRONG_PATH) (2) 반환
-- battle_status를 창을 연 뒤 다시 읽는다(사람 대결에서 값이 같다).
drop function if exists public.accept_submission(uuid, uuid, text, timestamptz, boolean);
drop function if exists public.accept_submission(uuid, uuid, text, timestamptz);

create function public.accept_submission(
  p_user_id uuid,
  p_battle_id uuid,
  p_object_path text,
  p_captured_at timestamptz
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

  -- 혼자 도전은 이 경로로 낼 수 없다(시작 창·재도전 횟수·유예·즉시 판정 규칙을 우회하지 못하게).
  -- 혼자 도전의 사진은 accept_solo_evidence(Edge submit-solo-evidence)만 받는다.
  if v_battle.is_solo then
    raise exception using message = '혼자 도전은 이 경로로 제출할 수 없습니다.', hint = 'SOLO_WRONG_PATH';
  end if;

  -- 참가할 때 확인했지만 그 사이 철회했을 수 있다. 동의 없이 사진이 AI로 나가면 안 된다.
  perform 1 from public.ai_consents where user_id = p_user_id;
  if not found then
    raise exception using message = 'AI 데이터 제공 동의가 필요합니다.', hint = 'CONSENT_REQUIRED';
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

  select * into v_my_submission from public.battle_submissions
  where battle_id = p_battle_id and user_id = p_user_id
  for update;

  select exists (
    select 1 from public.battle_submissions where battle_id = p_battle_id and user_id = v_opponent_id
  ) into v_opponent_submitted;

  if v_my_submission.id is not null then
    -- 이미 냈다. status가 여전히 active이므로 상대는 아직 내지 않았다(위 불변식).
    if v_battle.type <> 'speed' then
      raise exception using message = '이미 제출했습니다.', hint = 'SUBMISSION_LOCKED';
    end if;

    v_replaced_path := v_my_submission.object_path;

    update public.battle_submissions
    set object_path = p_object_path,
        captured_at = p_captured_at,
        submitted_at = v_now,
        meets_criteria = null,
        verdict_source = null,
        reason = null,
        ai_model = null
    where id = v_my_submission.id
    returning * into v_submission;
  else
    insert into public.battle_submissions (battle_id, user_id, object_path, captured_at, submitted_at)
    values (p_battle_id, p_user_id, p_object_path, p_captured_at, v_now)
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
    -- N3. 상대에게 "냈다"는 사실 하나만. 사진 경로도, 제출 시각도, 몇 번 교체했는지도 담지 않는다
    -- (마감 전에 상대에게 보이는 것은 제출 사실뿐이라는 도메인 규칙 그대로다).
    perform public.enqueue_notification(
      v_opponent_id,
      'submitted',
      p_battle_id,
      'sub:' || p_battle_id::text,
      jsonb_build_object('title', v_battle.title, 'battle_type', v_battle.type)
    );
  end if;

  -- 창을 열었으면 실제 상태를 다시 읽는다(사람 대결에서는 언제나 'judging'이라 값이 같다 —
  -- 1차 봇전 정의가 넣은 재조회를 남긴다. design §4.6 "재조회가 더 정직하다").
  if v_judging_opened then
    select status into v_final_status from public.battles where id = p_battle_id;
  else
    v_final_status := v_battle.status;
  end if;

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
  '없으면 새로 만든다. 양쪽이 모두 내면 같은 트랜잭션에서 판정 창을 연다. 창이 열리지 않는 제출은 '
  '상대에게 제출 알림을 적재한다. 혼자 도전은 SOLO_WRONG_PATH로 거부한다. 4인자(봇 이전 시그니처) - '
  'submit-evidence(bot-redefine E0 판)가 이 시그니처로 부른다.';

revoke execute on function public.accept_submission(uuid, uuid, text, timestamptz)
  from public, anon, authenticated;
grant execute on function public.accept_submission(uuid, uuid, text, timestamptz) to service_role;

-- ---------------------------------------------------------------------------
-- AI 판정 잡 셋 — 혼자 도전도 active에서 돈다
-- ---------------------------------------------------------------------------
-- 기준: 20261029120000_ai_rejudgment.sql(세 함수 모두 그 뒤로 재정의된 적이 없다). 상태 검사에
-- "또는 혼자 도전이고 active" 한 갈래를 더하고, record_min_criteria_verdict 끝에 혼자 도전 분기(유예 부여
-- -> settle_solo_challenge)를 더한다. 질문·프롬프트·응답 검증·재시도(2·5·10분)·4회 실패 무효는 사람
-- 대결 재판정과 글자 그대로 같다(design 원칙 3).
create or replace function public.claim_ai_judgment(p_job_id bigint)
returns jsonb
language plpgsql
security definer set search_path = public
as $$
declare
  v_job public.ai_judgment_jobs%rowtype;
  v_battle public.battles%rowtype;
  v_token uuid := gen_random_uuid();
  v_target_path text;
  v_a_path text;
  v_b_path text;
begin
  select * into v_job from public.ai_judgment_jobs
  where id = p_job_id
    and next_attempt_at <= now()
    and attempts < 4
    and (lease_until is null or lease_until <= now())
  for update skip locked;

  if not found then
    return null;
  end if;

  select * into v_battle from public.battles where id = v_job.battle_id for update;

  -- 잡이 남아 있어도 대결이 이미 끝났으면(포기·탈퇴·무효) 판정하지 않는다.
  -- 혼자 도전은 판정 내내 active에 머문다(design §1.2) - 그 갈래만 더한다. 사람 대결은 is_solo가
  -- false라 이 갈래에 걸릴 수 없다.
  if v_battle is null
     or not (v_battle.status = 'judging' or (v_battle.is_solo and v_battle.status = 'active')) then
    delete from public.ai_judgment_jobs where battle_id = v_job.battle_id;
    return null;
  end if;

  -- 시도를 먼저 올리고 임대를 건다. 여기서 되돌아가는 경로는 모두 실패 처리를 거치므로
  -- 사진이 없는 잡이 영원히 남지 않는다.
  update public.ai_judgment_jobs
  set attempts = attempts + 1,
      lease_token = v_token,
      lease_until = now() + interval '3 minutes'
  where id = p_job_id;

  if v_job.kind = 'min_criteria' then
    select object_path into v_target_path
    from public.battle_submissions
    where battle_id = v_job.battle_id and user_id = v_job.target_id;

    if v_target_path is null then
      -- 탈퇴로 경로가 끊겼거나 제출 행이 사라진 경우. 시도를 쓴 실패로 처리한다.
      perform public.fail_ai_judgment(p_job_id, '증거 사진 경로가 없습니다.');
      return null;
    end if;

    return jsonb_build_object(
      'job_id', v_job.id,
      'kind', v_job.kind,
      'token', v_token,
      'attempt', v_job.attempts + 1,
      'title', v_battle.title,
      'min_criteria', v_battle.min_criteria,
      'target_path', v_target_path
    );
  end if;

  -- 우열 재판정. a = 생성자, b = 참가자. 이 순서는 DB 안에서만 쓰고, AI에 보내는 순서는 Edge가 매번 섞는다.
  select object_path into v_a_path
  from public.battle_submissions
  where battle_id = v_job.battle_id and user_id = v_battle.creator_id;

  select object_path into v_b_path
  from public.battle_submissions
  where battle_id = v_job.battle_id and user_id = v_battle.opponent_id;

  if v_a_path is null or v_b_path is null then
    perform public.fail_ai_judgment(p_job_id, '증거 사진 경로가 없습니다.');
    return null;
  end if;

  return jsonb_build_object(
    'job_id', v_job.id,
    'kind', v_job.kind,
    'token', v_token,
    'attempt', v_job.attempts + 1,
    'title', v_battle.title,
    'superiority_criteria', v_battle.superiority_criteria,
    -- 승자를 사용자 id로 적어 돌려줘야 하므로 두 참가자를 함께 알려 준다(AI로는 보내지 않는다).
    'creator_id', v_battle.creator_id,
    'opponent_id', v_battle.opponent_id,
    'a_path', v_a_path,
    'b_path', v_b_path
  );
end;
$$;

comment on function public.claim_ai_judgment is
  'AI 재판정 한 번을 임대한다(서버 전용). kind에 필요한 값만 돌려준다(최소 기준에는 우열 기준을, '
  '우열에는 최소 기준을 주지 않는다). 임대에 실패하거나 대결이 끝났으면 null. '
  '혼자 도전은 active인 동안 판정한다. Edge 전용이라 로그인 가드를 두지 않는다(service 롤에는 auth.uid()가 없다).';
create or replace function public.fail_ai_judgment(p_job_id bigint, p_error text)
returns text
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_job public.ai_judgment_jobs%rowtype;
  v_status text;
  v_is_solo boolean;
begin
  select * into v_job from public.ai_judgment_jobs
  where id = p_job_id
  for update;

  if not found then
    return 'skipped';
  end if;

  select status, is_solo into v_status, v_is_solo
  from public.battles where id = v_job.battle_id for update;

  -- 포기·탈퇴·취소로 이미 끝난 대결이면 잡만 정리한다(결과를 다시 건드리지 않는다).
  -- 혼자 도전은 active가 "판정 중"이다(design §1.2). 4회 실패면 void_battle이 active에서 voided로 끝낸다.
  if v_status is distinct from 'judging'
     and not (coalesce(v_is_solo, false) and v_status = 'active') then
    delete from public.ai_judgment_jobs where battle_id = v_job.battle_id;
    return 'skipped';
  end if;

  if v_job.attempts >= 4 then
    -- 이 대결은 더 이상 가를 수 없다. 남은 다른 잡도 함께 지운다(D5).
    delete from public.ai_judgment_jobs where battle_id = v_job.battle_id;
    -- 무효: 점수·전적에 반영하지 않고, 매칭된 날이 오늘(KST)인 슬롯만 돌려준다.
    perform public.void_battle(v_job.battle_id);
    return 'voided';
  end if;

  update public.ai_judgment_jobs
  set next_attempt_at = now() + public.ai_judgment_backoff(attempts),
      lease_token = null,
      lease_until = null,
      -- 실패 원인은 운영자가 보는 기록이다. 길게 남기지 않는다.
      last_error = left(coalesce(p_error, ''), 300)
  where id = p_job_id;

  return 'retry_scheduled';
end;
$$;

comment on function public.fail_ai_judgment is
  'AI 재판정 실패 1회 처리. 시도가 남으면 다음 시각을 잡고, 4회를 다 썼으면 그 대결의 잡을 모두 '
  '지우고 void_battle로 무효 종결. 내부 전용.';
create or replace function public.record_min_criteria_verdict(
  p_job_id bigint,
  p_token uuid,
  p_meets boolean,
  p_reason text,
  p_model text
)
returns jsonb
language plpgsql
security definer set search_path = public
as $$
declare
  v_job public.ai_judgment_jobs%rowtype;
  v_battle public.battles%rowtype;
  v_updated integer;
begin
  select * into v_job from public.ai_judgment_jobs where id = p_job_id for update;

  -- 잡이 없거나 임대가 내 것이 아니면 늦게 도착한 판정이다. 조용히 버린다.
  if not found or v_job.lease_token is null or v_job.lease_token is distinct from p_token then
    return jsonb_build_object('result', 'skipped');
  end if;

  if v_job.kind <> 'min_criteria' then
    return jsonb_build_object(
      'result', public.fail_ai_judgment(p_job_id, '잡 종류와 판정 종류가 다릅니다.')
    );
  end if;

  select * into v_battle from public.battles where id = v_job.battle_id for update;

  if v_battle is null
     or not (v_battle.status = 'judging' or (v_battle.is_solo and v_battle.status = 'active')) then
    delete from public.ai_judgment_jobs where battle_id = v_job.battle_id;
    return jsonb_build_object('result', 'skipped');
  end if;

  if p_meets is null then
    return jsonb_build_object(
      'result', public.fail_ai_judgment(p_job_id, 'AI 응답에 통과 여부가 없습니다.')
    );
  end if;

  update public.battle_submissions
  set meets_criteria = p_meets,
      reason = nullif(btrim(p_reason), ''),
      verdict_source = 'ai',
      ai_model = p_model
  where battle_id = v_job.battle_id and user_id = v_job.target_id;

  get diagnostics v_updated = row_count;

  if v_updated = 0 then
    -- 판정 대상 제출 행이 사라졌다. 성공으로 치지 않는다.
    return jsonb_build_object(
      'result', public.fail_ai_judgment(p_job_id, '판정 대상 제출을 찾을 수 없습니다.')
    );
  end if;

  delete from public.ai_judgment_jobs where id = p_job_id;

  -- 혼자 도전(design §1.7·§4.5): 첫 판정이 미달이고 기록 시각에 마감까지 유예 길이만큼 남지 않았으면
  -- (이미 지났어도) 지금부터 유예 길이 동안 마지막 사진을 받는다. 같은 트랜잭션에서 정산하므로 "미달
  -- 기록 -> 정산이 마감 경과를 보고 below로 끝냄"이 유예 부여보다 먼저 일어날 수 없다.
  -- retry_deadline_at is null 조건으로 한 번만 부여된다. 두 번째 판정에는 유예가 없다(finish_count = 1).
  if v_battle.is_solo then
    update public.solo_challenges
    set retry_deadline_at = now() + public.solo_retry_grace()
    where battle_id = v_job.battle_id
      and p_meets is false
      and finish_count = 1
      and retry_deadline_at is null
      and v_battle.deadline_at - now() < public.solo_retry_grace();

    return jsonb_build_object('result', public.settle_solo_challenge(v_job.battle_id));
  end if;

  return jsonb_build_object('result', public.resolve_battle(v_job.battle_id));
end;
$$;

comment on function public.record_min_criteria_verdict is
  '불복당한 제출의 최소 기준 재판정 기록과 결론 재계산(서버 전용). AI가 통과라고 하면 사람의 '
  '불복이 뒤집힌다. 혼자 도전이면 재도전 유예를 부여한 뒤 settle_solo_challenge로 정산하고 그 상태'
  '(finished | active)를 돌려준다. 임대 토큰이 맞을 때만 센다. Edge 전용이라 로그인 가드를 두지 않는다.';

-- ---------------------------------------------------------------------------
-- 되돌림 8 — forfeit_battle (봇 분기 제거 + 혼자 도전 분기)
-- ---------------------------------------------------------------------------
-- 기준: 20261029120000_ai_rejudgment.sql. 사람 대결 경로는 그대로다.
create or replace function public.forfeit_battle(p_battle_id uuid)
returns void
language plpgsql
security definer set search_path = public
as $$
declare
  v_battle public.battles%rowtype;
  v_opponent uuid;
begin
  if auth.uid() is null then
    raise exception '로그인이 필요합니다.';
  end if;

  select * into v_battle from public.battles where id = p_battle_id for update;

  if v_battle is null then
    raise exception '대결을 찾을 수 없습니다.';
  end if;

  -- null에 안전한 형태. opponent_id가 null이어도 그대로 쓸 수 있다.
  if auth.uid() is distinct from v_battle.creator_id
     and auth.uid() is distinct from v_battle.opponent_id then
    raise exception '이 대결의 참가자가 아닙니다.';
  end if;

  -- 혼자 도전(design §4.5): 먼저 정산해 본다. 이미 결과가 정해졌으면(시작 창·마감·유예가 지났거나 AI가
  -- 통과를 적었으면) 확정된 결과를 포기로 덮지 않는다. 아직 결과가 없을 때만(판정 중·유예 중 포함)
  -- 못 지킴(포기)으로 끝낸다. 거부 예외는 이 정산까지 되돌리지만 결과는 cron·깨우기가 같은 값으로 쓴다
  -- (solo_outcome은 서버가 과거에 찍은 시각과 AI 결론만 읽는다). 위 참가자 검사가 생성자만 통과시킨다
  -- (opponent_id가 null이다).
  if v_battle.is_solo then
    if public.settle_solo_challenge(p_battle_id) <> 'active' then
      raise exception using message = '이미 결과가 정해진 혼자 도전입니다.', hint = 'SOLO_ALREADY_SETTLED';
    end if;

    -- 남은 판정 잡 삭제·forfeited_by 기록·점수 -1·연속 지킴 0이 이 안에서 한 번에 일어난다.
    perform public.finalize_solo_challenge(p_battle_id, 'forfeit');
    return;
  end if;

  if v_battle.status not in ('active', 'judging') then
    raise exception '포기할 수 있는 상태가 아닙니다.';
  end if;

  v_opponent := case
    when auth.uid() = v_battle.creator_id then v_battle.opponent_id
    else v_battle.creator_id
  end;

  -- 상대가 없는 모집은 포기가 아니라 취소다.
  if v_opponent is null then
    raise exception '아직 상대가 없는 대결입니다.';
  end if;

  update public.battles
  set forfeited_by = auth.uid()
  where id = p_battle_id;

  -- 진행 중이던 AI 재판정은 여기서 끝난다. 늦게 도착한 판정은 claim/record가 종결 상태를 보고 버린다.
  delete from public.ai_judgment_jobs where battle_id = p_battle_id;

  perform public.finalize_battle(
    p_battle_id,
    'finished',
    v_opponent,
    case when auth.uid() = v_battle.creator_id then 'forfeit' else 'win' end,
    case when auth.uid() = v_battle.creator_id then 'win' else 'forfeit' end
  );
end;
$$;

comment on function public.forfeit_battle is
  '매칭된 대결에서 빠져나가는 유일한 길. 사람 대결은 포기한 쪽 패배(상대 승리, finished). 혼자 도전은 '
  '먼저 정산해 보고 결과가 아직 없을 때만 못 지킴(포기, -1, 연속 지킴 0) - 이미 정해졌으면 '
  'SOLO_ALREADY_SETTLED.';

-- ---------------------------------------------------------------------------
-- 되돌림 9·10 — 동의 철회와 그 영향 (봇 분기 제거 + 혼자 도전)
-- ---------------------------------------------------------------------------
-- 기준: 20260916120000_ai_consent.sql. 사람 대결 갈래는 봇 이전 그대로이고 혼자 도전을 갈라 따로 센다.
-- 영향 반환은 키를 넓힌다(키 기준 파싱이라 기존 앱도 깨지지 않는다). 2차 B의 active_titles는 targets로
-- 바뀐다(design §4.5).
create or replace function public.get_consent_withdrawal_impact()
returns jsonb
language plpgsql
security definer set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_active integer;
  v_pending integer;
  v_solo integer;
  v_streak integer;
  v_targets jsonb;
begin
  if v_user is null then
    raise exception '로그인이 필요합니다.';
  end if;

  select count(*) into v_active
  from public.battles
  where status in ('active', 'judging')
    and not is_solo
    and (creator_id = v_user or opponent_id = v_user);

  select count(*) into v_solo
  from public.battles
  where is_solo and status = 'active' and creator_id = v_user;

  select coalesce(solo_streak, 0) into v_streak from public.player_stats where user_id = v_user;

  -- 확인 화면이 "끝나는 것: 「설거지」, 「책상 정리」 …"를 그린다(오래된 순 최대 5).
  select coalesce(jsonb_agg(jsonb_build_object('title', t.title, 'kind', t.kind)
                            order by t.created_at), '[]'::jsonb)
  into v_targets
  from (
    select title, created_at, case when is_solo then 'solo' else 'battle' end as kind
    from public.battles
    where (
        (not is_solo and status in ('active', 'judging')
         and (creator_id = v_user or opponent_id = v_user))
        or (is_solo and status = 'active' and creator_id = v_user)
      )
    order by created_at
    limit 5
  ) t;

  select count(*) into v_pending
  from public.battles
  where status = 'pending' and creator_id = v_user;

  return jsonb_build_object(
    'active_count', v_active,
    'pending_count', v_pending,
    'solo_count', v_solo,
    'solo_streak', coalesce(v_streak, 0),
    'targets', v_targets
  );
end;
$$;

comment on function public.get_consent_withdrawal_impact is
  '철회하면 무엇이 어떻게 끝나는지 미리 보여 준다: 진행 중 사람 대결(포기, -3) 수, 모집 중(취소) 수, '
  '진행 중 혼자 도전(못 지킴, 각 -1) 수, 지금 연속 지킴, 끝나는 것의 제목·종류(오래된 순 최대 5).';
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
  v_solo_forfeited integer := 0;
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

  for v_battle in
    select * from public.battles
    where status in ('active', 'judging')
      and not is_solo
      and (creator_id = v_user or opponent_id = v_user)
    order by created_at
    for update
  loop
    -- 포기 규칙(상대 승리 +3, 나 -3, forfeited_by 기록)을 한 곳에서만 쓰기 위해 그대로 부른다.
    perform public.forfeit_battle(v_battle.id);
    v_forfeited := v_forfeited + 1;
  end loop;

  -- 진행 중인 혼자 도전도 모두 못 지킴(포기)으로 끝낸다(spec P0-5, 각 -1, 연속 지킴 0). 마무리 사진이
  -- Google로 나갈 예정이던 판이다. ** forfeit_battle을 부르지 않는다 ** - 그 사이 결과가 정해진 판이
  -- 하나라도 있으면 SOLO_ALREADY_SETTLED로 철회 전체가 실패한다. 먼저 정산하고 아직 결과가 없을 때만 포기다.
  for v_battle in
    select * from public.battles
    where is_solo and status = 'active' and creator_id = v_user
    order by created_at
    for update
  loop
    if public.settle_solo_challenge(v_battle.id) = 'active' then
      perform public.finalize_solo_challenge(v_battle.id, 'forfeit');
      v_solo_forfeited := v_solo_forfeited + 1;
    end if;
  end loop;

  delete from public.ai_consents where user_id = v_user;

  insert into public.ai_consent_events (user_id, event, consent_version)
  values (v_user, 'withdrawn', v_version);

  return jsonb_build_object(
    'forfeited', v_forfeited,
    'cancelled', v_cancelled,
    'solo_forfeited', v_solo_forfeited
  );
end;
$$;

comment on function public.withdraw_ai_consent is
  '동의 철회. 진행 중인 사람 대결은 내 포기로, 모집 중인 대결은 취소로, 진행 중인 혼자 도전은 먼저 정산해 '
  '결과가 없으면 못 지킴(포기)으로 끝낸다. 끝난 기록은 그대로 둔다.';

-- ---------------------------------------------------------------------------
-- 되돌림 11 — enqueue_deadline_reminders (봇 조건 제거 + 혼자 도전 조건)
-- ---------------------------------------------------------------------------
-- 기준: 20261124120000_deadline_reminders.sql(유일한 정의). 봇 수신자 제외 한 줄을 빼고 혼자 도전 갈래를
-- 더한다. 문턱 min(6시간, 기간의 절반)·dedup deadline:<id>·kind deadline_soon·payload는 그대로 - 문구가
-- 혼자 도전에도 참이라 서버·앱 두 자리 모두 고치지 않는다. 진행 중 봇전은 위 ①에서 닫혔다.
create or replace function public.enqueue_deadline_reminders()
returns integer
language plpgsql
security definer set search_path = public
as $$
declare
  v_count integer := 0;
begin
  begin
    insert into public.notification_outbox (recipient_id, kind, battle_id, dedup_key, payload)
    select
      p.user_id,
      'deadline_soon',
      b.id,
      'deadline:' || b.id::text,
      jsonb_build_object(
        'title', b.title,
        'battle_type', b.type,
        'deadline_at', b.deadline_at
      )
    from public.battles b
    join public.battle_participants p on p.battle_id = b.id
    where b.status = 'active'
      and b.deadline_at is not null
      and b.deadline_at > now()
      -- 문턱: min(6시간, 기간의 절반). duration_minutes * 30초 = 기간의 절반.
      and now() >= b.deadline_at - least(interval '6 hours', b.duration_minutes * interval '30 seconds')
      and (
        -- 사람 대결: 아직 제출하지 않은 사람만. "이 사람의 행이 있는가"만 본다(시각·판정은 읽지 않는다).
        (not b.is_solo
         and not exists (
           select 1
           from public.battle_submissions s
           where s.battle_id = b.id
             and s.user_id = p.user_id
         ))
        -- 혼자 도전(spec P0-6, design §4.9): 시작은 증명했고(시작 창 5분에는 보내지 않는다), 판정 중이거나
        -- 통과한 마무리가 없다(첫 미달 뒤 재도전할 수 있는 상태 포함). 유예 중(마감 뒤)에는 바깥 조건
        -- deadline_at > now()가 막는다.
        or (b.is_solo
            and exists (
              select 1
              from public.solo_challenges sc
              where sc.battle_id = b.id
                and sc.start_proved_at is not null
            )
            and not exists (
              select 1
              from public.battle_submissions s
              where s.battle_id = b.id
                and s.user_id = p.user_id
                and s.meets_criteria is distinct from false
            ))
      )
    on conflict (recipient_id, dedup_key) do nothing;

    get diagnostics v_count = row_count;
  exception when others then
    raise warning '마감 임박 알림 적재 실패: %', sqlerrm;
    return 0;
  end;

  return v_count;
end;
$$;

comment on function public.enqueue_deadline_reminders is
  '마감까지 min(6시간, 기간의 절반) 이하가 남은 진행 중 대결에서 아직 제출하지 않은 사람 참가자에게 '
  '마감 임박 알림(deadline_soon)을 한 번씩 쌓고, 새로 쌓은 수를 돌려준다. 혼자 도전은 시작을 증명했고 '
  '판정 중이거나 통과한 마무리가 없을 때 대상이다. 실패해도 예외를 올리지 않는다(같은 cron 명령의 '
  '발송을 막지 않는다). cron 전용이라 로그인 가드를 두지 않는다(cron에는 auth.uid()가 없다).';

-- ---------------------------------------------------------------------------
-- delete_account — 시작 사진 경로를 끊는 한 줄
-- ---------------------------------------------------------------------------
-- 기준: 20261124140000_nickname.sql(가장 늦은 정의 - 열세 번 재정의된 함수라 옛 정의를 베끼면 다른 정리가
-- 조용히 사라진다). 1번 단계가 creator 기준으로 진행 중 혼자 도전을 이미 cancelled로 끝내고(점수 0,
-- 알릴 상대가 없다), 4번 단계의 player_stats 삭제가 연속 지킴을 함께 지운다.
create or replace function public.delete_account()
returns void
language plpgsql
security definer set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_cancelled_ids uuid[];
  v_cancelled record;
begin
  if v_user_id is null then
    raise exception '로그인이 필요합니다.';
  end if;

  -- 1. 끝나지 않은 대결은 승자·점수 변화 없이 취소한다. 속도전에서 이미 통과했어도 취소다(결정 42).
  with cancelled as (
    update public.battles
    set status = 'cancelled', finished_at = now()
    where status in ('pending', 'active', 'judging')
      and (creator_id = v_user_id or opponent_id = v_user_id)
    returning id
  )
  select coalesce(array_agg(id), '{}') into v_cancelled_ids from cancelled;

  -- N5. 남은 상대에게만. 상대가 없는 pending 모집은 알릴 사람이 없다(other_id가 null).
  -- 탈퇴한 사람의 이름은 담지 않는다. 한도가 없어졌으므로 "한도가 돌아왔다"는 말도 하지 않는다.
  for v_cancelled in
    select b.id,
           b.title,
           case when b.creator_id = v_user_id then b.opponent_id else b.creator_id end as other_id
    from public.battles b
    where b.id = any (v_cancelled_ids)
  loop
    perform public.enqueue_notification(
      v_cancelled.other_id,
      'cancelled',
      v_cancelled.id,
      'cancelled:' || v_cancelled.id::text,
      jsonb_build_object('title', v_cancelled.title)
    );
  end loop;

  -- 판정 대기 중이던 AI 재판정 잡. 대결이 취소됐으므로 판정할 것이 없다.
  delete from public.ai_judgment_jobs where battle_id = any (v_cancelled_ids);

  -- 2. 개인 투두.
  delete from public.todos where user_id = v_user_id;

  -- 3. 증거 사진 경로는 개인 데이터라 끊는다. 사진 파일은 앱이 이 RPC 직전에 Storage API로 지운다.
  --    제출 행 자체와 사유·시각은 남은 상대의 전적을 설명하는 판정 기록이라 남긴다.
  update public.battle_submissions
  set object_path = null
  where user_id = v_user_id;
  --    혼자 도전의 시작 사진 경로도 같다(파일은 delete-account Edge가 대결 폴더째 지운다).
  update public.solo_challenges
  set start_photo_path = null
  where user_id = v_user_id;

  -- 4. 점수. 묘비 사용자의 점수는 공개 대상이 아니다.
  delete from public.player_stats where user_id = v_user_id;

  -- 5. 기준 증서와 호출 원장. 대결이 성립하기 전의 초안이라 보존할 이유가 없다.
  delete from public.criteria_checks where user_id = v_user_id;
  delete from public.ai_criteria_calls where user_id = v_user_id;

  -- 6. 동의·철회 기록. 탈퇴 후에는 남기지 않는다(decisions 68).
  delete from public.ai_consent_events where user_id = v_user_id;
  delete from public.ai_consents where user_id = v_user_id;

  -- 7. 알림 토큰과 내가 받을 알림. 개인정보처리방침의 "탈퇴 시 삭제"와 맞춘다.
  --    내가 수신자인 행만 지운다 - 상대가 받을 알림(방금 적재한 N5 포함)은 상대의 기록이다.
  delete from public.device_push_tokens where user_id = v_user_id;
  delete from public.notification_outbox where recipient_id = v_user_id;
  --    알림함 읽음 시각도 함께. FK가 profiles라 묘비가 남는 탈퇴에서는 cascade가 돌지 않는다.
  delete from public.notification_reads where user_id = v_user_id;
  --    치운 기록도 함께(치움은 계정의 값이다).
  delete from public.notification_dismissals where user_id = v_user_id;
  --    별명 관문 상태도 함께(nickname 2026-11-24). FK가 profiles라 cascade가 돌지 않는다.
  delete from public.nickname_states where user_id = v_user_id;

  -- 8. 묘비화.
  update public.profiles
  set display_name = '탈퇴한 사용자', deleted_at = now()
  where id = v_user_id;

  -- 9. 실제 계정 삭제. 0행이면 "데이터만 지워지고 계정은 살아있는" 상태를 막기 위해 전체를 되돌린다.
  delete from auth.users where id = v_user_id;

  if not found then
    raise exception '계정을 삭제하지 못했습니다.';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Storage 업로드 정책 — 혼자 도전의 재도전 유예 동안에도 마지막 사진을 올릴 수 있다
-- ---------------------------------------------------------------------------
-- 기준: 20260922120000_judging_window.sql(그 뒤로 이 정책을 바꾼 마이그레이션이 없다). 바뀐 것은
-- `b.deadline_at > now()` 한 줄이 "또는 이 혼자 도전의 재제출 기한이 남았다" 갈래를 갖게 된 것뿐이다
-- (design §1.7 - 업로드 정책을 넓히지 않으면 사진이 버킷에 올라가지 못해 유예가 이름뿐이 된다).
-- 사람 대결 행은 b.is_solo가 false라 앞 갈래만 남는다 - 마감 뒤 업로드 거부가 변경 전과 같다.
-- 재제출 기한 식은 accept_solo_evidence·solo_outcome과 같은 solo_resubmit_until 하나다.
drop policy "participants can upload evidence to own folder" on storage.objects;

create policy "participants can upload evidence to own folder"
  on storage.objects for insert
  to authenticated
  with check (
    bucket_id = 'battle_evidence'
    and (storage.foldername(name))[2] = auth.uid()::text
    and exists (
      select 1 from public.battles b
      where b.id::text = (storage.foldername(name))[1]
        and (auth.uid() = b.creator_id or auth.uid() = b.opponent_id)
        and b.status = 'active'
        and (
          b.deadline_at > now()
          or (b.is_solo and exists (
            select 1 from public.solo_challenges s
            where s.battle_id = b.id
              and public.solo_resubmit_until(b.deadline_at, s.retry_deadline_at) > now()
          ))
        )
        and b.judging_opened_at is null
    )
  );

-- ===========================================================================
-- 새 함수 (design §4.2)
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- finalize_solo_challenge: 혼자 도전 결과·점수·연속 지킴의 유일한 적용 지점 (내부 전용)
-- ---------------------------------------------------------------------------
-- 한 트랜잭션에서(design §3.3): 상태 finished, 결과 사유, player_stats 잠금 -> 점수 ±1(하한 0)·
-- 연속 지킴(kept면 +1, 그 밖은 0), 실제 반영값 score_delta_applied, 남은 판정 잡 삭제, 결과 알림.
--
-- ** 같은 사용자의 결과는 player_stats 행 잠금(for update)으로 직렬화되어 확정된 서버 시각 순서로
-- 반영된다 ** (R10 "순서"). 동시 진행 도전이 여럿이어도 연속 지킴이 뒤섞이지 않는다.
-- 승/패/무 카운터(wins·losses·draws)와 battle_participants.outcome은 건드리지 않는다 - 점수는 섞고
-- 전적은 섞지 않는다(R5). 동의 철회로 인한 포기도 예외 없이 연속 지킴을 끊는다(R10).
--
-- security invoker - 부르는 쪽(settle_solo_challenge·forfeit_battle·withdraw_ai_consent)이 이미 서버
-- 함수다. 로그인 가드를 두지 않는다(사용자 id를 battles 행에서 읽는다). EXECUTE는 전부 회수한다.
create function public.finalize_solo_challenge(p_battle_id uuid, p_result text)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_battle public.battles%rowtype;
  v_delta integer;
  v_old_score integer;
  v_new_score integer;
begin
  if p_result is null
     or p_result not in ('kept', 'not_started', 'below_criteria', 'deadline_passed', 'forfeit') then
    raise exception '혼자 도전 결과 값이 올바르지 않습니다. (%)', p_result;
  end if;

  select * into v_battle from public.battles where id = p_battle_id for update;

  -- 호출자 실수 방어: 진행 중인 혼자 도전만 끝낼 수 있다.
  if v_battle is null or not v_battle.is_solo or v_battle.status <> 'active' then
    raise exception '진행 중인 혼자 도전만 끝낼 수 있습니다.';
  end if;

  update public.battles
  set status = 'finished',
      finished_at = now(),
      forfeited_by = case when p_result = 'forfeit' then v_battle.creator_id else forfeited_by end
  where id = p_battle_id;

  update public.solo_challenges
  set result = p_result,
      result_at = now()
  where battle_id = p_battle_id;

  v_delta := case when p_result = 'kept' then 1 else -1 end;

  -- 가입 트리거로 행이 있어야 하지만, 없으면 0점에서 시작한다(finalize_battle과 같다).
  insert into public.player_stats (user_id)
  values (v_battle.creator_id)
  on conflict (user_id) do nothing;

  select score into v_old_score
  from public.player_stats
  where user_id = v_battle.creator_id
  for update;

  v_new_score := greatest(v_old_score + v_delta, 0);

  update public.player_stats
  set score = v_new_score,
      solo_streak = case when p_result = 'kept' then solo_streak + 1 else 0 end
  where user_id = v_battle.creator_id;

  update public.battle_participants
  set score_delta_applied = v_new_score - v_old_score
  where battle_id = p_battle_id and user_id = v_battle.creator_id;

  -- 진행 중이던 판정은 여기서 끝난다(포기·창 만료). 늦게 도착한 판정은 claim/record가 종결을 보고 버린다.
  delete from public.ai_judgment_jobs where battle_id = p_battle_id;

  -- N2(같은 kind 'finished', 2026-12-01 오너 확정). 포기한 본인에게는 보내지 않는다(기존 규칙).
  -- outcome 키가 없고 is_solo·solo_result가 문구를 가른다(서버 notification_text.ts와 앱
  -- notification_line.dart가 같은 사실로 읽는다).
  if p_result <> 'forfeit' then
    perform public.enqueue_notification(
      v_battle.creator_id,
      'finished',
      p_battle_id,
      'finished:' || p_battle_id::text,
      jsonb_build_object(
        'title', v_battle.title,
        'battle_type', v_battle.type,
        'is_solo', true,
        'solo_result', p_result,
        'score_delta', v_new_score - v_old_score
      )
    );
  end if;
end;
$$;

comment on function public.finalize_solo_challenge is
  '혼자 도전 종결의 유일한 적용 지점: finished + result, 점수 ±1(하한 0), 연속 지킴(kept +1, 그 밖 0), '
  'score_delta_applied, 잡 삭제, 결과 알림(포기 제외). 승/패/무 카운터는 건드리지 않는다. 내부 전용.';

-- ---------------------------------------------------------------------------
-- settle_solo_challenge: 지금 끝났으면 끝낸다 (내부 전용, 멱등)
-- ---------------------------------------------------------------------------
-- 입력은 서버가 과거에 찍은 시각(시작 창·마감·유예)과 AI 결론뿐이라, 몇 번 언제 불려도 결과가 같다.
-- 부르는 곳: record_min_criteria_verdict(판정 기록), settle_due_solo_challenges(cron),
-- settle_my_solo_challenges(화면 깨우기), forfeit_battle·withdraw_ai_consent(포기 전 정산).
create function public.settle_solo_challenge(p_battle_id uuid)
returns text
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_battle public.battles%rowtype;
  v_solo public.solo_challenges%rowtype;
  v_sub public.battle_submissions%rowtype;
  v_result text;
begin
  select * into v_battle from public.battles where id = p_battle_id for update;

  if v_battle is null then
    raise exception '대결을 찾을 수 없습니다.';
  end if;

  if not v_battle.is_solo or v_battle.status <> 'active' then
    return v_battle.status;
  end if;

  select * into v_solo from public.solo_challenges where battle_id = p_battle_id for update;

  select * into v_sub
  from public.battle_submissions
  where battle_id = p_battle_id and user_id = v_battle.creator_id;

  v_result := public.solo_outcome(
    now(),
    v_solo.start_window_until,
    v_battle.deadline_at,
    v_solo.retry_deadline_at,
    v_solo.start_proved_at is not null,
    v_sub.id is not null,
    v_sub.meets_criteria,
    v_solo.finish_count
  );

  if v_result = 'wait' then
    return 'active';
  end if;

  perform public.finalize_solo_challenge(p_battle_id, v_result);
  return 'finished';
end;
$$;

comment on function public.settle_solo_challenge is
  '혼자 도전 하나를 solo_outcome으로 정산한다(멱등). 결과가 있으면 finalize_solo_challenge로 끝내고 '
  '''finished'', 아직이면 ''active'', 혼자 도전이 아니거나 이미 끝났으면 현재 status를 돌려준다. 내부 전용.';

-- ---------------------------------------------------------------------------
-- start_solo_row: 새 도전·다시 걸기의 공통 몸통 (내부 전용)
-- ---------------------------------------------------------------------------
-- 두 길은 제목·기준의 출처(증서 / 지난 기록)만 다르고 나머지는 글자 그대로 같다. 마감과 시작 창은
-- ** 이 문장의 now()부터 ** 흐른다(기준 생성·확인 시간은 들어가지 않는다 - spec 합격선).
-- 알림·캐시·AI 접촉이 없다. security invoker(부르는 두 RPC가 SECURITY DEFINER), EXECUTE 전부 회수.
create function public.start_solo_row(
  p_user uuid,
  p_title text,
  p_min_criteria jsonb,
  p_duration_minutes integer,
  p_replay_of uuid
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
begin
  -- 같은 사용자의 동시 시작을 직렬화해 하루 2회를 정확히 센다. ** 새 도전과 다시 걸기가 같은 키 **
  -- (합산 2회). 기준 생성 10회와는 다른 키다.
  perform pg_advisory_xact_lock(hashtext('solo_challenge:' || p_user::text));

  if public.solo_daily_used(p_user) >= public.solo_daily_limit() then
    raise exception using message = '오늘 혼자 도전 횟수를 다 썼습니다.', hint = 'SOLO_DAILY_LIMIT';
  end if;

  -- 사람 대결과 같은 테두리(R3). DB 제약(battles_duration_minutes_check)도 막지만 코드로 먼저 말한다.
  if p_duration_minutes is null or p_duration_minutes < 1 or p_duration_minutes > 10080 then
    raise exception using message = '마감은 1분부터 10080분까지 정할 수 있습니다.', hint = 'SOLO_DURATION_INVALID';
  end if;

  v_deadline_at := v_started_at + make_interval(mins => p_duration_minutes);

  -- pending을 거치지 않고 active로 시작한다. 참가자 행은 battles_create_participants 트리거가 생성자
  -- 하나만 만든다(상대가 없다). criteria_version은 1 고정이다.
  insert into public.battles (
    type, status, title, creator_id, opponent_id, started_at, deadline_at,
    duration_minutes, min_criteria, superiority_criteria, is_solo
  )
  values (
    'speed', 'active', p_title, p_user, null, v_started_at, v_deadline_at,
    p_duration_minutes, p_min_criteria, null, true
  )
  returning id into v_battle_id;

  insert into public.solo_challenges (battle_id, user_id, start_window_until, replay_of)
  values (
    v_battle_id,
    p_user,
    least(v_started_at + public.solo_start_window(), v_deadline_at),
    p_replay_of
  );

  return v_battle_id;
end;
$$;

comment on function public.start_solo_row is
  '혼자 도전 행을 만드는 공통 몸통(하루 2회 검사 -> 마감 검사 -> battles(active, is_solo) + '
  'solo_challenges(시작 창 = least(+5분, 마감))). start_solo_challenge·start_solo_replay만 부른다. '
  '알림·캐시·AI 접촉 없음. 내부 전용.';

-- ---------------------------------------------------------------------------
-- start_solo_challenge: 새 도전 (앱 RPC)
-- ---------------------------------------------------------------------------
-- 제목·기준은 기준 증서(criteria_checks)에서 온다 - battle-criteria가 만들고 사용자가 확인·수정해 확정한
-- 그 증서다. 거부 조건은 create_battle과 같다 + speed 증서만. ** 하루 2회 검사(공통 몸통)가 증서 소비보다
-- 앞이다 ** - 한도에 걸리면 증서가 살아 있다. 증명 불가로 차단된 증서는 provable=false라 여기에 닿지 못하므로
-- 그날의 횟수를 쓰지 않는다. 이 함수는 AI를 부르지 않는다(기준 생성은 앞 단계가 이미 했다).
create function public.start_solo_challenge(p_check_id uuid, p_duration_minutes integer)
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

  -- 동의 없이는 시작할 수 없다(R2, spec P0-5). 마무리 사진이 Google로 나간다.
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

  v_battle_id := public.start_solo_row(v_user, v_check.title, v_check.min_criteria, p_duration_minutes, null);

  update public.criteria_checks set consumed_at = now() where id = p_check_id;

  return v_battle_id;
end;
$$;

comment on function public.start_solo_challenge is
  '혼자 도전을 새로 건다(확정된 기준 증서 + 마감 분). 동의 필요, 증서 거부 조건은 create_battle과 같다'
  '(+ speed 증서만). 하루 2회 검사가 증서 소비보다 앞이다. AI를 부르지 않는다.';

-- ---------------------------------------------------------------------------
-- start_solo_replay: 다시 걸기 (앱 RPC, R12)
-- ---------------------------------------------------------------------------
-- ** 본문에 criteria_checks·begin_criteria_call·lookup_criteria_cache·put_criteria_cache·임베딩이 하나도
-- 없다 ** - "기준 생성·임베딩 0회, 10회 미소비, criteria-cache 미접촉"의 코드상 근거다. 제목·기준은 지난
-- battles 행의 값을 ** 그대로 ** 복사한다(재검사도 정리도 하지 않는다 - 글자가 같다).
--
-- 출처 조건 하나로 다시 걸 수 없는 것이 전부 걸린다: 진행 중(status), 남의 것(creator_id), 사람 대결·
-- 과거 봇전(is_solo가 false), 탈퇴 취소(cancelled).
create function public.start_solo_replay(p_source_battle_id uuid, p_duration_minutes integer)
returns uuid
language plpgsql
security definer set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_source public.battles%rowtype;
begin
  if auth.uid() is null then
    raise exception '로그인이 필요합니다.';
  end if;

  -- 지금 동의한 상태일 때만(spec R12 "동의"). 철회했다가 다시 동의하면 그 뒤로는 다시 걸 수 있다.
  perform 1 from public.ai_consents where user_id = v_user;
  if not found then
    raise exception using message = 'AI 데이터 제공 동의가 필요합니다.', hint = 'CONSENT_REQUIRED';
  end if;

  select b.* into v_source
  from public.battles b
  join public.solo_challenges s on s.battle_id = b.id
  where b.id = p_source_battle_id
    and b.is_solo
    and b.creator_id = v_user
    and b.status in ('finished', 'voided');

  if not found then
    raise exception using message = '이 기록은 다시 걸 수 없습니다.', hint = 'SOLO_REPLAY_INVALID';
  end if;

  return public.start_solo_row(
    v_user, v_source.title, v_source.min_criteria, p_duration_minutes, v_source.id
  );
end;
$$;

comment on function public.start_solo_replay is
  '끝난 내 혼자 도전(finished·voided)을 같은 제목·기준으로 다시 건다. 마감만 새로 받는다. 동의 필요, '
  '하루 2회를 새 도전과 합산한다. 기준 생성·임베딩·criteria-cache를 거치지 않는다.';

-- ---------------------------------------------------------------------------
-- get_solo_setup: 입구·시작 화면·다시 걸기 시트가 받는 값 (앱 RPC)
-- ---------------------------------------------------------------------------
-- 상한·창·유예 숫자를 앱이 하드코딩하지 않게 서버가 내준다(design §7 "5분은 서버 상수가 유일한 출처").
create function public.get_solo_setup()
returns jsonb
language plpgsql
security definer set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_limit integer;
  v_used integer;
  v_streak integer;
begin
  -- 가드가 첫 문장이다(가드 앞에 다른 함수 호출을 두지 않는다 - design §4.1).
  if auth.uid() is null then
    raise exception '로그인이 필요합니다.';
  end if;

  v_limit := public.solo_daily_limit();
  v_used := public.solo_daily_used(v_user);
  select solo_streak into v_streak from public.player_stats where user_id = v_user;

  return jsonb_build_object(
    'daily_limit', v_limit,
    'daily_left', greatest(v_limit - v_used, 0),
    'streak', coalesce(v_streak, 0),
    'start_window_seconds', extract(epoch from public.solo_start_window())::integer,
    'retry_grace_seconds', extract(epoch from public.solo_retry_grace())::integer,
    'finish_attempt_limit', public.solo_finish_attempt_limit()
  );
end;
$$;

comment on function public.get_solo_setup is
  '혼자 도전 사전 값: 하루 상한·오늘 남은 횟수·지금 연속 지킴(본인 것만)·시작 창 초·유예 초·마무리 '
  '판정 상한. 앱은 이 숫자를 하드코딩하지 않는다.';

-- ---------------------------------------------------------------------------
-- accept_solo_evidence: 시작 사진과 마무리 사진 접수 (Edge submit-solo-evidence 전용)
-- ---------------------------------------------------------------------------
-- 권한 예외: Edge 전용이라 CLAUDE.md의 auth.uid() 로그인 가드를 두지 않는다(service 롤에는 uid가 없다 -
-- accept_submission 선례). 사용자 id는 Edge가 JWT로 검증해 넘긴다. public·anon·authenticated에서
-- EXECUTE를 회수하고 service_role에만 준다.
--
-- 순서(design §4.4). 앞에서 걸리면 행을 남기지 않는다. ** 정산하지 않는다 ** - START_WINDOW_CLOSED·
-- DEADLINE_PASSED는 예외라 같은 트랜잭션의 정산까지 되돌린다. 결과는 앱의 깨우기나 cron이 같은 값으로 쓴다.
--
-- 증거 가드(경로 위조·시작 전 촬영·10분 대조)는 accept_submission과 ** 같은 문장·같은 힌트 ** 다.
-- 사진 없는 제출은 첫 세 줄에서 막힌다 - 시작 사진도 마무리 사진도 예외가 없다.
create function public.accept_solo_evidence(
  p_user_id uuid,
  p_battle_id uuid,
  p_object_path text,
  p_captured_at timestamptz,
  p_kind text
)
returns jsonb
language plpgsql
security definer set search_path = public
as $$
declare
  v_battle public.battles%rowtype;
  v_solo public.solo_challenges%rowtype;
  v_now timestamptz := now();
  v_my_submission public.battle_submissions%rowtype;
  v_replaced_path text;
  v_job_id bigint;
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

  if not v_battle.is_solo then
    raise exception using message = '혼자 도전이 아닙니다.', hint = 'SOLO_WRONG_PATH';
  end if;

  if p_user_id is distinct from v_battle.creator_id then
    raise exception '이 혼자 도전을 건 사람이 아닙니다.';
  end if;

  if p_kind is null or p_kind not in ('start', 'finish') then
    raise exception using message = '사진 종류가 올바르지 않습니다.', hint = 'BAD_REQUEST';
  end if;

  if v_battle.status <> 'active' then
    raise exception using message = '제출할 수 있는 상태가 아닙니다.', hint = 'SUBMISSION_LOCKED';
  end if;

  select * into v_solo from public.solo_challenges where battle_id = p_battle_id for update;

  -- 마감 검사. 시작 사진은 원래 마감, 마무리 사진은 재제출 기한(마감과 유예 마감 중 늦은 쪽). 유예는
  -- 첫 미달 뒤에만 생기므로 첫 마무리 제출은 사실상 원래 마감으로 검사된다.
  if (p_kind = 'start' and v_battle.deadline_at <= v_now)
     or (p_kind = 'finish'
         and public.solo_resubmit_until(v_battle.deadline_at, v_solo.retry_deadline_at) <= v_now) then
    raise exception using message = '마감이 지났습니다.', hint = 'DEADLINE_PASSED';
  end if;

  -- 경로 위조 차단. Storage 정책과 같은 규칙을 서버에서 한 번 더 본다.
  if p_object_path not like (p_battle_id::text || '/' || p_user_id::text || '/%') then
    raise exception '사진 경로가 올바르지 않습니다.';
  end if;

  -- 시작하기 전에 찍어 둔 사진은 이 도전의 증거가 아니다.
  if p_captured_at < v_battle.started_at then
    raise exception using message = '대결 시작 전에 찍은 사진입니다.', hint = 'CAPTURED_BEFORE_START';
  end if;

  -- 촬영과 수신이 10분 이상 벌어지면 거부한다. 기기 시계가 앞선 경우도 같으므로 절댓값으로 본다.
  if abs(extract(epoch from (v_now - p_captured_at))) >= 600 then
    raise exception using message = '촬영 시각과 수신 시각이 너무 벌어졌습니다.', hint = 'CAPTURE_TIME_MISMATCH';
  end if;

  if p_kind = 'start' then
    -- 받아들여진 시작 사진은 한 장이다(거부된 사진은 제출로 치지 않으므로 창이 남으면 다시 찍는다).
    if v_solo.start_proved_at is not null then
      raise exception using message = '이미 시작을 확인했습니다.', hint = 'START_ALREADY_PROVEN';
    end if;

    if v_now >= v_solo.start_window_until then
      raise exception using message = '시작 사진을 받는 시간이 지났습니다.', hint = 'START_WINDOW_CLOSED';
    end if;

    -- ** 동의 검사 없음, 잡 없음, AI 0회 ** - 시작 사진은 내용을 판정하지 않고 어디로도 보내지 않는다(R9).
    update public.solo_challenges
    set start_proved_at = v_now,
        start_proof = 'photo',
        start_photo_path = p_object_path,
        start_captured_at = p_captured_at
    where battle_id = p_battle_id;

    return jsonb_build_object('kind', 'start', 'battle_status', 'active');
  end if;

  -- finish: 사진이 Google로 나간다. 철회 뒤 남은 판이 있더라도 여기서 막는다.
  perform 1 from public.ai_consents where user_id = p_user_id;
  if not found then
    raise exception using message = 'AI 데이터 제공 동의가 필요합니다.', hint = 'CONSENT_REQUIRED';
  end if;

  if v_solo.start_proved_at is null and v_now >= v_solo.start_window_until then
    raise exception using message = '시작 사진을 받는 시간이 지났습니다.', hint = 'START_WINDOW_CLOSED';
  end if;

  -- 시작 사진을 마무리로 돌려 쓰지 못한다(내용을 안 보는 사진이 판정의 입구가 되지 않게).
  if v_solo.start_photo_path is not null and p_object_path = v_solo.start_photo_path then
    raise exception using message = '시작 사진은 마무리 사진으로 낼 수 없습니다.', hint = 'SOLO_START_PHOTO_REUSED';
  end if;

  select * into v_my_submission
  from public.battle_submissions
  where battle_id = p_battle_id and user_id = p_user_id
  for update;

  -- 판정 중에는 못 낸다(앞 사진의 결과가 나온 뒤에 재도전한다).
  if v_my_submission.id is not null and v_my_submission.meets_criteria is null then
    raise exception using message = 'AI가 앞 사진을 보고 있습니다.', hint = 'SOLO_JUDGING';
  end if;

  -- 마무리 판정은 도전당 최대 2회(R4). 유예 안에서도 1회뿐이다.
  if v_solo.finish_count >= public.solo_finish_attempt_limit() then
    raise exception using message = '마무리 사진은 두 번까지 낼 수 있습니다.', hint = 'SOLO_NO_ATTEMPTS_LEFT';
  end if;

  if v_my_submission.id is not null then
    -- 재도전은 덮어쓰기다(교체 경로와 같다). 첫 사진·첫 사유는 남지 않는다.
    v_replaced_path := v_my_submission.object_path;

    update public.battle_submissions
    set object_path = p_object_path,
        captured_at = p_captured_at,
        submitted_at = v_now,
        meets_criteria = null,
        verdict_source = null,
        reason = null,
        ai_model = null
    where id = v_my_submission.id;
  else
    insert into public.battle_submissions (battle_id, user_id, object_path, captured_at, submitted_at)
    values (p_battle_id, p_user_id, p_object_path, p_captured_at, v_now);

    update public.battle_participants
    set has_submitted = true
    where battle_id = p_battle_id and user_id = p_user_id;
  end if;

  -- 창 안의 마무리 제출은 시작 증명을 겸한다(spec R9). 판정 결과와 무관하다.
  update public.solo_challenges
  set finish_count = finish_count + 1,
      start_proved_at = coalesce(start_proved_at, v_now),
      start_proof = coalesce(start_proof, 'finish')
  where battle_id = p_battle_id;

  -- 판정 잡(사람 대결 최소 기준 재판정과 같은 잡). 이전 잡은 판정 기록 때 지워졌으므로 unique에 걸리지
  -- 않는다. Edge가 이 잡을 그 자리에서 한 번 돌린다(즉시 판정, design §1.3).
  perform public.ensure_ai_judgment_job(p_battle_id, 'min_criteria', p_user_id);

  select id into v_job_id
  from public.ai_judgment_jobs
  where battle_id = p_battle_id and kind = 'min_criteria' and target_id = p_user_id;

  return jsonb_build_object(
    'kind', 'finish',
    'job_id', v_job_id,
    'replaced_object_path', v_replaced_path,
    'battle_status', 'active'
  );
end;
$$;

comment on function public.accept_solo_evidence is
  '혼자 도전 사진 접수(서버 전용). start = 시작 증명(창 안, 한 장, 동의·잡·AI 없음), finish = 마무리 '
  '제출(동의 필요, 판정 중 거부, 최대 2회, 시작 사진 재사용 거부, 창 안이면 시작 증명 겸함) + 최소 기준 '
  '잡 생성. 증거 가드는 accept_submission과 같다. 정산하지 않는다. Edge 전용이라 로그인 가드를 두지 않는다.';

-- ---------------------------------------------------------------------------
-- settle_due_solo_challenges: 끝날 때가 된 혼자 도전을 정산한다 (cron 1분)
-- ---------------------------------------------------------------------------
-- 권한 예외: cron 전용이라 로그인 가드를 두지 않는다(cron에는 auth.uid()가 없다 - settle_expired_battles
-- 선례). EXECUTE는 전부 회수한다.
--
-- 고르는 것: 시작 창이 지났는데 시작 증명이 없는 판, 또는 마감이 지난 판. 유예 중인 판과 판정 중인 판도
-- 마감이 지났으므로 들어오지만 solo_outcome이 wait을 돌려 건드리지 않는다(사용자당 하루 최대 두 판이라
-- 매 분 다시 집혀도 비용이 작다). 한 판의 예외가 다른 판을 막지 않게 판마다 흡수한다.
create function public.settle_due_solo_challenges()
returns integer
language plpgsql
security definer set search_path = public
as $$
declare
  v_row record;
  v_settled integer := 0;
begin
  for v_row in
    select b.id
    from public.battles b
    join public.solo_challenges s on s.battle_id = b.id
    where b.is_solo
      and b.status = 'active'
      and ((s.start_proved_at is null and s.start_window_until <= now())
           or b.deadline_at <= now())
    order by b.deadline_at
    for update of b skip locked
  loop
    begin
      if public.settle_solo_challenge(v_row.id) = 'finished' then
        v_settled := v_settled + 1;
      end if;
    exception when others then
      raise warning '혼자 도전 정산 실패 (battle=%): %', v_row.id, sqlerrm;
    end;
  end loop;

  return v_settled;
end;
$$;

comment on function public.settle_due_solo_challenges is
  '시작 창 만료·마감 경과·유예 만료로 끝날 때가 된 혼자 도전을 정산하고 끝낸 수를 돌려준다. cron 전용이라 '
  '로그인 가드를 두지 않는다(cron에는 auth.uid()가 없다).';

-- ---------------------------------------------------------------------------
-- settle_my_solo_challenges: 내 혼자 도전 깨우기 (앱 RPC)
-- ---------------------------------------------------------------------------
-- 내 대결 탭·상세 화면이 목록을 읽기 전, 카운트다운이 0이 될 때 부른다. cron(최대 60초 지연)을 기다리지
-- 않고 "그 자리에서" 결과를 보이게 한다. 인자가 없고 시각 판단은 전부 서버다. 판마다 예외를 흡수한다 -
-- 한 판의 예외가 내 대결 탭 전체를 오류로 만들지 않게(봇 깨우기 선례).
create function public.settle_my_solo_challenges()
returns integer
language plpgsql
security definer set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_row record;
  v_settled integer := 0;
begin
  if auth.uid() is null then
    raise exception '로그인이 필요합니다.';
  end if;

  for v_row in
    select b.id
    from public.battles b
    join public.solo_challenges s on s.battle_id = b.id
    where b.is_solo
      and b.status = 'active'
      and b.creator_id = v_user
      and ((s.start_proved_at is null and s.start_window_until <= now())
           or b.deadline_at <= now())
    order by b.deadline_at
    for update of b skip locked
  loop
    begin
      if public.settle_solo_challenge(v_row.id) = 'finished' then
        v_settled := v_settled + 1;
      end if;
    exception when others then
      raise warning '혼자 도전 정산 실패 (battle=%): %', v_row.id, sqlerrm;
    end;
  end loop;

  return v_settled;
end;
$$;

comment on function public.settle_my_solo_challenges is
  '끝날 때가 된 내 혼자 도전을 지금 정산하고 끝낸 수를 돌려준다(화면 깨우기). 판마다 예외를 흡수한다.';

-- ---------------------------------------------------------------------------
-- 권한
-- ---------------------------------------------------------------------------
revoke execute on function public.get_solo_setup() from public, anon;
grant execute on function public.get_solo_setup() to authenticated;
revoke execute on function public.start_solo_challenge(uuid, integer) from public, anon;
grant execute on function public.start_solo_challenge(uuid, integer) to authenticated;
revoke execute on function public.start_solo_replay(uuid, integer) from public, anon;
grant execute on function public.start_solo_replay(uuid, integer) to authenticated;
revoke execute on function public.settle_my_solo_challenges() from public, anon;
grant execute on function public.settle_my_solo_challenges() to authenticated;

revoke execute on function public.accept_solo_evidence(uuid, uuid, text, timestamptz, text)
  from public, anon, authenticated;
grant execute on function public.accept_solo_evidence(uuid, uuid, text, timestamptz, text) to service_role;

revoke execute on function public.start_solo_row(uuid, text, jsonb, integer, uuid) from public, anon, authenticated;
revoke execute on function public.settle_solo_challenge(uuid) from public, anon, authenticated;
revoke execute on function public.finalize_solo_challenge(uuid, text) from public, anon, authenticated;
revoke execute on function public.settle_due_solo_challenges() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- cron: settle-solo-challenges (1분)
-- ---------------------------------------------------------------------------
-- 다른 작업과 트랜잭션을 공유하지 않는다(한 작업의 예외가 다른 정산을 되돌리지 않게 - mutual-judge 선례).
-- 봇 정산 작업(settle-bot-battles)을 위 ②에서 지웠으므로 작업 수는 그대로다. 시작 창·유예 만료의 최대
-- 지연은 60초이고 화면의 깨우기가 그 구간을 당긴다.
select cron.schedule(
  'settle-solo-challenges',
  '* * * * *',
  $$select public.settle_due_solo_challenges();$$
);

-- ---------------------------------------------------------------------------
-- 봇 점수표 — finalize_battle을 봇 이전 정의로 되돌렸으므로 이제 부르는 곳이 없다
-- ---------------------------------------------------------------------------
drop function if exists public.bot_outcome_score_delta(text);
