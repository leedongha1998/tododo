-- 드라이런 전용: M3가 지우는 행을 전부 갖춘 "가짜 과거 봇전" 한 판을 넣는다 (bot-redefine 리뷰 경고 2).
--
-- ** 단독으로 돌리지 않는다. ** supabase/tests/dry_run_solo_migrations.sh가 `begin;` + M1 + M2 + 이 파일 + M3 +
-- dry_run_m3_check.sql + 흐름 스모크를 한 트랜잭션에 이어 붙이고, 스모크 끝의 예외가 전부 되돌린다.
--
-- 원격 봇 스키마는 2차(bot-battle-judged) 적용 상태에 따라 다르다 — 그 상태를 보고 열을 고른다:
--   없음  : bot_topic_id + battles_bot_topic_pair_check(주제 필수), 'self'/'deferred' 값 없음
--   A, A+B: bot_judge + battles_bot_judge_pair_check(판정자 필수), bot_topic_id 열은 남음, 'self'/'deferred' 허용
--   A+B+C : bot_topic_id·bot_battle_topics 없음
-- 봇 구조(is_bot 열·bot_user_id())가 아예 없으면(이미 M3가 적용된 상태) 아무것도 넣지 않고 건너뛴다.
--
-- 넣는 것(M3 do 블록의 삭제 대상과 1:1): battles 1, battle_participants 2(사용자·봇), battle_submissions 2
-- (봇 행은 사진·촬영 시각 없음), battle_judgments 2(가능하면 봇 행 'deferred'), notification_outbox 1,
-- notification_dismissals 1, ai_judgment_jobs 1, criteria_checks 1(battle_id가 이 판).
create temp table dryrun_fake_bot (battle_id uuid, user_id uuid, outbox_id bigint);

do $$
declare
  v_has_is_bot boolean := exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'battles' and column_name = 'is_bot');
  v_has_topic_col boolean := exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'battles' and column_name = 'bot_topic_id');
  v_has_judge_col boolean := exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'battles' and column_name = 'bot_judge');
  v_has_self boolean := coalesce((
    select pg_get_constraintdef(oid) like '%self%' from pg_constraint
    where conname = 'battle_submissions_verdict_source_check'), false);
  v_has_deferred boolean := coalesce((
    select pg_get_constraintdef(oid) like '%deferred%' from pg_constraint
    where conname = 'battle_judgments_min_verdict_check'), false);
  v_bot uuid;
  v_user uuid := gen_random_uuid();
  v_battle uuid := gen_random_uuid();
  v_topic uuid;
  v_outbox bigint;
  v_crit jsonb := '["싱크대가 비어 있다"]'::jsonb;
begin
  if not v_has_is_bot or to_regprocedure('public.bot_user_id()') is null then
    raise notice 'DRYRUN fake bot battle: 봇 구조가 없어 건너뛴다(이미 M3 뒤 상태).';
    return;
  end if;
  v_bot := public.bot_user_id();

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (v_user, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
          'dryrun-fake-bot@example.invalid', '{}'::jsonb, now(), now());

  if v_has_topic_col then
    execute 'select id from public.bot_battle_topics order by sort_order limit 1' into v_topic;
    if v_topic is null then
      execute $q$insert into public.bot_battle_topics (title, min_criteria, duration_minutes)
                 values ('드라이런 주제', '["싱크대가 비어 있다"]'::jsonb, 10) returning id$q$ into v_topic;
    end if;
  end if;

  -- 열 집합이 상태마다 다르므로 동적 SQL로 넣는다.
  execute format(
    'insert into public.battles (id, type, status, title, creator_id, opponent_id, winner_id,
       duration_minutes, min_criteria, started_at, deadline_at, finished_at, is_bot%s%s)
     values ($1, ''speed'', ''finished'', ''드라이런 봇전'', $2, $3, $2, 10, $4,
       now() - interval ''1 hour'', now() - interval ''50 minutes'', now() - interval ''50 minutes'', true%s%s)',
    case when v_has_topic_col then ', bot_topic_id' else '' end,
    case when v_has_judge_col then ', bot_judge' else '' end,
    -- 주제 id는 리터럴로 끼운다(쓰지 않는 $n을 using에 넘기면 "파라미터 타입을 정할 수 없다"로 실패한다).
    case when v_has_topic_col then ', ' || quote_literal(v_topic) || '::uuid' else '' end,
    case when v_has_judge_col then ', ''self''' else '' end)
  using v_battle, v_user, v_bot, v_crit;

  -- 생성자 참가자 행은 트리거가 만든다. 봇 행을 더하고 결과를 적는다(점수 반영값 1 — M3는 되돌리지 않는다).
  insert into public.battle_participants (battle_id, user_id, has_submitted) values (v_battle, v_bot, true);
  update public.battle_participants
  set has_submitted = true, outcome = 'win', score_delta_applied = 1
  where battle_id = v_battle and user_id = v_user;
  update public.battle_participants set outcome = 'loss' where battle_id = v_battle and user_id = v_bot;

  insert into public.battle_submissions
    (battle_id, user_id, object_path, captured_at, submitted_at, meets_criteria, verdict_source)
  values
    (v_battle, v_user, v_battle::text || '/' || v_user::text || '/p.jpg', now() - interval '55 minutes',
     now() - interval '55 minutes', true, case when v_has_self then 'self' else 'auto' end),
    -- 봇 행: 사진도 촬영 시각도 없다(M3가 captured_at not null을 복구하기 전에 사라져야 하는 행).
    (v_battle, v_bot, null, null, now() - interval '52 minutes', true, 'auto');

  insert into public.battle_judgments (battle_id, judge_id, min_verdict, auto)
  values
    (v_battle, v_user, 'approve', true),
    (v_battle, v_bot, case when v_has_deferred then 'deferred' else 'approve' end, true);

  insert into public.notification_outbox (recipient_id, kind, battle_id, dedup_key, payload)
  values (v_user, 'finished', v_battle, 'finished:' || v_battle::text,
          jsonb_build_object('title', '드라이런 봇전', 'outcome', 'win', 'score_delta', 1))
  returning id into v_outbox;
  insert into public.notification_dismissals (user_id, notification_id) values (v_user, v_outbox);

  insert into public.ai_judgment_jobs (battle_id, kind, target_id) values (v_battle, 'min_criteria', v_user);

  insert into public.criteria_checks (user_id, action, title, type, min_criteria, provable, battle_id)
  values (v_user, 'check', '드라이런 봇전', 'speed', v_crit, true, v_battle);

  insert into dryrun_fake_bot values (v_battle, v_user, v_outbox);
  raise notice 'DRYRUN fake bot battle: 넣었다(topic_col=%, judge_col=%, self=%, deferred=%). '
               'M3 NOTICE의 봇전 판 수가 원격 실제 수 + 1이어야 한다.',
    v_has_topic_col, v_has_judge_col, v_has_self, v_has_deferred;
end $$;
