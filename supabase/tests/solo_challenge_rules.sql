-- 혼자 도전 규칙·스키마 테스트 (bot-redefine M1).
--
-- 로컬에 Docker가 없어 원격 DB에 직접 돌린다:
--   supabase db query --linked -f supabase/tests/solo_challenge_rules.sql
--
-- 마지막에 일부러 예외를 던져 트랜잭션 전체를 롤백하므로 실제 데이터는 남지 않는다. 결과:
--   SMOKE RESULT ok=true                    -> 통과
--   SMOKE RESULT ok=false FAILURES: ...     -> 어긋난 항목(기대값/실제값)
--
-- ** M1(20261201120000)만 적용된 상태에서 돌고, M2·M3 뒤에도 그대로 통과한다. ** M2가 만드는
-- 함수는 이 파일에 등장하지 않는다(그쪽 권한은 solo_challenge_flow_smoke.sql의 perm_*).
--
-- 확인하는 것 (design §10.1 rules 1~4)
--   outcome_*   1. solo_outcome 전수 표: §3.2의 1~7번 + 창·마감 경계 + 유예 칸
--   const_*     2. 상수 함수 값과 solo_resubmit_until의 null·앞·뒤
--   schema_*    3. 제약 거부 — 값은 거부한 제약 이름이다(혼자 도전의 상대·품질전·승자·도달 불가 상태·finish_count 3·잘못된 증명
--                  값·증명 짝 어긋남·유예인데 finish 0) + ** 사람 대결 finished + 승자 null은 여전히 거부 **
--   perm_*      4. 상수·순수 함수는 anon·authenticated가 못 부른다(solo_resubmit_until만 authenticated 허용)
--   streak_*    player_stats.solo_streak 기본값 0·음수 거부, get_player_card 키에 없음(정의 본문 검사)
do $$
declare
  -- 고정 시각(now()는 트랜잭션 안에서 고정이라 경계 표는 리터럴로 쓴다 — 개발자 메모의 함정 1).
  t0 timestamptz := '2026-12-01 12:00:00+09';
  w  timestamptz := '2026-12-01 12:05:00+09';   -- 시작 창 끝(= 시작 + 5분)
  d  timestamptz := '2026-12-01 12:30:00+09';   -- 마감(30분 도전)
  g  timestamptz := '2026-12-01 12:33:00+09';   -- 유예 마감(마감 + 3분)

  v_u uuid := gen_random_uuid();
  v_u2 uuid := gen_random_uuid();
  v_solo uuid;
  v_human uuid;
  v_hint text;

  v_actual jsonb := '{}'::jsonb;
  v_expected jsonb;
  v_diff text;

  -- 제약 거부 결과(거부되면 그 제약 이름, 받아들여지면 'accepted')
  v_rej_opponent text := 'accepted';
  v_rej_quality text := 'accepted';
  v_rej_winner text := 'accepted';
  v_rej_pending text := 'accepted';
  v_rej_judging text := 'accepted';
  v_rej_draw text := 'accepted';
  v_rej_count3 text := 'accepted';
  v_rej_proof_value text := 'accepted';
  v_rej_proof_pair text := 'accepted';
  v_rej_photo_pair text := 'accepted';
  v_rej_grace_zero text := 'accepted';
  v_rej_result_pair text := 'accepted';
  v_rej_result_value text := 'accepted';
  v_rej_human_nowinner text := 'accepted';
  v_rej_streak_negative text := 'accepted';
  v_ok_solo_finished text := 'rejected';
begin
  -- -------------------------------------------------------------------------
  -- 1. solo_outcome 전수 표 (인자 순서: now, 창, 마감, 유예, 증명?, 마무리?, 통과?, 횟수)
  -- -------------------------------------------------------------------------
  v_actual := v_actual || jsonb_build_object(
    -- 시작 미증명
    'outcome_unproved_in_window', public.solo_outcome(w - interval '1 second', w, d, null, false, false, null, 0),
    'outcome_unproved_at_window', public.solo_outcome(w, w, d, null, false, false, null, 0),   -- 표 4
    'outcome_unproved_after', public.solo_outcome(d, w, d, null, false, false, null, 0),
    -- 증명 + 마무리 없음
    'outcome_working', public.solo_outcome(d - interval '1 second', w, d, null, true, false, null, 0),
    'outcome_deadline_passed', public.solo_outcome(d, w, d, null, true, false, null, 0),       -- 표 7
    -- 통과(마감 뒤 판정이어도 kept — 마감은 판정을 대신하지 않는다)
    'outcome_kept', public.solo_outcome(t0, w, d, null, true, true, true, 1),                  -- 표 1·3
    'outcome_kept_second', public.solo_outcome(t0, w, d, null, true, true, true, 2),           -- 표 2
    'outcome_kept_late', public.solo_outcome(d + interval '1 hour', w, d, null, true, true, true, 1),
    -- 판정 중: 마감·유예가 지나도 기다린다
    'outcome_judging', public.solo_outcome(t0, w, d, null, true, true, null, 1),
    'outcome_judging_late', public.solo_outcome(d + interval '1 hour', w, d, null, true, true, null, 1),
    'outcome_judging_grace_over', public.solo_outcome(g + interval '1 hour', w, d, g, true, true, null, 2),
    -- 미달
    'outcome_below_retry_open', public.solo_outcome(d - interval '1 second', w, d, null, true, true, false, 1),
    'outcome_below_retry_closed', public.solo_outcome(d, w, d, null, true, true, false, 1),    -- 표 6
    'outcome_below_twice', public.solo_outcome(t0, w, d, null, true, true, false, 2),          -- 표 5
    -- 유예 칸
    'outcome_grace_wait', public.solo_outcome(g - interval '1 second', w, d, g, true, true, false, 1),
    'outcome_grace_over', public.solo_outcome(g, w, d, g, true, true, false, 1),
    -- 유예가 마감보다 앞이어도 마감이 쓰인다(greatest — 유예는 늘리기만 한다)
    'outcome_grace_before_deadline', public.solo_outcome(d - interval '1 second', w, d,
                                                         d - interval '10 minutes', true, true, false, 1),
    -- 유예는 횟수를 늘리지 않는다
    'outcome_grace_count2', public.solo_outcome(g - interval '1 second', w, d, g, true, true, false, 2),
    -- 5분 이하 도전: 창과 마감이 같다
    'outcome_short_unproved', public.solo_outcome(d, d, d, null, false, false, null, 0),
    'outcome_short_kept', public.solo_outcome(d - interval '1 second', d, d, null, true, true, true, 1)
  );

  -- -------------------------------------------------------------------------
  -- 2. 상수
  -- -------------------------------------------------------------------------
  v_actual := v_actual || jsonb_build_object(
    'const_daily_limit', public.solo_daily_limit()::text,
    'const_start_window', public.solo_start_window()::text,
    'const_retry_grace', public.solo_retry_grace()::text,
    'const_attempt_limit', public.solo_finish_attempt_limit()::text,
    'const_resubmit_null', (public.solo_resubmit_until(d, null) = d)::text,
    'const_resubmit_before', (public.solo_resubmit_until(d, d - interval '1 minute') = d)::text,
    'const_resubmit_after', (public.solo_resubmit_until(d, g) = g)::text
  );

  -- -------------------------------------------------------------------------
  -- 3. 제약
  -- -------------------------------------------------------------------------
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (v_u, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
          'solo-rules@example.invalid', '{}'::jsonb, now(), now()),
         (v_u2, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
          'solo-rules-2@example.invalid', '{}'::jsonb, now(), now());

  insert into public.battles (type, status, title, creator_id, started_at, deadline_at,
                              duration_minutes, min_criteria, is_solo)
  values ('speed', 'active', '규칙 스모크', v_u, now(), now() + interval '30 minutes', 30,
          '["보인다"]'::jsonb, true)
  returning id into v_solo;

  insert into public.solo_challenges (battle_id, user_id, start_window_until)
  values (v_solo, v_u, now() + interval '5 minutes');

  v_actual := v_actual || jsonb_build_object(
    'schema_participants', (select count(*)::text from public.battle_participants where battle_id = v_solo),
    'schema_streak_default', (select solo_streak::text from public.player_stats where user_id = v_u),
    'schema_finish_default', (select finish_count::text from public.solo_challenges where battle_id = v_solo)
  );

  begin
    update public.battles set opponent_id = v_u2 where id = v_solo;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_opponent := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;
  begin
    update public.battles set type = 'quality', superiority_criteria = '["더 낫다"]'::jsonb where id = v_solo;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_quality := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;
  begin
    update public.battles set status = 'finished', winner_id = v_u, finished_at = now() where id = v_solo;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_winner := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;
  begin
    update public.battles set status = 'pending' where id = v_solo;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_pending := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;
  begin
    update public.battles
    set status = 'judging', judging_opened_at = now(), judge_deadline_at = now() + interval '24 hours'
    where id = v_solo;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_judging := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;
  begin
    update public.battles set status = 'draw', finished_at = now() where id = v_solo;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_draw := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;
  -- 혼자 도전의 finished + 승자 없음은 받는다(이 블록은 예외를 던져 되돌린다).
  begin
    update public.battles set status = 'finished', finished_at = now() where id = v_solo;
    v_ok_solo_finished := 'accepted';
    raise exception 'rollback';
  exception when others then null; end;

  begin
    update public.solo_challenges set finish_count = 3 where battle_id = v_solo;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_count3 := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;
  begin
    update public.solo_challenges set start_proved_at = now(), start_proof = 'x' where battle_id = v_solo;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_proof_value := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;
  begin
    update public.solo_challenges set start_proved_at = now() where battle_id = v_solo;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_proof_pair := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;
  begin
    update public.solo_challenges set start_proved_at = now(), start_proof = 'photo' where battle_id = v_solo;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_photo_pair := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;
  begin
    update public.solo_challenges set retry_deadline_at = now() + interval '5 minutes' where battle_id = v_solo;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_grace_zero := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;
  begin
    update public.solo_challenges set result = 'kept' where battle_id = v_solo;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_result_pair := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;
  begin
    update public.solo_challenges set result = 'won', result_at = now() where battle_id = v_solo;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_result_value := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;
  begin
    update public.player_stats set solo_streak = -1 where user_id = v_u;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_streak_negative := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;

  -- 사람 대결: finished + 승자 null은 여전히 거부(완화가 사람 대결로 번지지 않는다).
  insert into public.battles (type, status, title, creator_id, min_criteria)
  values ('speed', 'pending', '사람 대결 규칙', v_u, '["보인다"]'::jsonb)
  returning id into v_human;
  begin
    update public.battles set status = 'finished', finished_at = now() where id = v_human;
  exception when others then
    get stacked diagnostics v_hint = constraint_name;
    v_rej_human_nowinner := coalesce(nullif(v_hint, ''), 'rejected:' || sqlstate);
  end;

  v_actual := v_actual || jsonb_build_object(
    'schema_opponent', v_rej_opponent,
    'schema_quality', v_rej_quality,
    'schema_winner', v_rej_winner,
    'schema_pending', v_rej_pending,
    'schema_judging', v_rej_judging,
    'schema_draw', v_rej_draw,
    'schema_solo_finished_no_winner', v_ok_solo_finished,
    'schema_finish_count3', v_rej_count3,
    'schema_proof_value', v_rej_proof_value,
    'schema_proof_pair', v_rej_proof_pair,
    'schema_photo_pair', v_rej_photo_pair,
    'schema_grace_without_finish', v_rej_grace_zero,
    'schema_result_pair', v_rej_result_pair,
    'schema_result_value', v_rej_result_value,
    'schema_streak_negative', v_rej_streak_negative,
    'schema_human_finished_no_winner', v_rej_human_nowinner,
    'schema_human_is_solo', (select is_solo::text from public.battles where id = v_human)
  );

  -- -------------------------------------------------------------------------
  -- 4. 권한
  -- -------------------------------------------------------------------------
  v_actual := v_actual || jsonb_build_object(
    'perm_constants_auth', concat_ws('/',
      has_function_privilege('authenticated', 'public.solo_daily_limit()', 'execute')::text,
      has_function_privilege('authenticated', 'public.solo_start_window()', 'execute')::text,
      has_function_privilege('authenticated', 'public.solo_retry_grace()', 'execute')::text,
      has_function_privilege('authenticated', 'public.solo_finish_attempt_limit()', 'execute')::text,
      has_function_privilege('authenticated', 'public.solo_daily_used(uuid)', 'execute')::text,
      has_function_privilege('authenticated',
        'public.solo_outcome(timestamptz,timestamptz,timestamptz,timestamptz,boolean,boolean,boolean,integer)',
        'execute')::text),
    'perm_constants_anon', concat_ws('/',
      has_function_privilege('anon', 'public.solo_daily_limit()', 'execute')::text,
      has_function_privilege('anon', 'public.solo_daily_used(uuid)', 'execute')::text,
      has_function_privilege('anon',
        'public.solo_outcome(timestamptz,timestamptz,timestamptz,timestamptz,boolean,boolean,boolean,integer)',
        'execute')::text),
    'perm_resubmit_until', concat_ws('/',
      has_function_privilege('authenticated', 'public.solo_resubmit_until(timestamptz,timestamptz)', 'execute')::text,
      has_function_privilege('anon', 'public.solo_resubmit_until(timestamptz,timestamptz)', 'execute')::text),
    'perm_table_write', concat_ws('/',
      has_table_privilege('authenticated', 'public.solo_challenges', 'insert')::text,
      has_table_privilege('authenticated', 'public.solo_challenges', 'update')::text,
      has_table_privilege('authenticated', 'public.solo_challenges', 'delete')::text),
    'perm_rls', (select relrowsecurity::text from pg_class where oid = 'public.solo_challenges'::regclass),
    -- 연속 지킴은 남에게 보이는 유일한 경로(get_player_card)에 들어가지 않는다.
    'streak_not_in_card', (position('solo_streak' in pg_get_functiondef('public.get_player_card(uuid)'::regprocedure)) = 0)::text
  );

  v_expected := jsonb_build_object(
    'outcome_unproved_in_window', 'wait',
    'outcome_unproved_at_window', 'not_started',
    'outcome_unproved_after', 'not_started',
    'outcome_working', 'wait',
    'outcome_deadline_passed', 'deadline_passed',
    'outcome_kept', 'kept',
    'outcome_kept_second', 'kept',
    'outcome_kept_late', 'kept',
    'outcome_judging', 'wait',
    'outcome_judging_late', 'wait',
    'outcome_judging_grace_over', 'wait',
    'outcome_below_retry_open', 'wait',
    'outcome_below_retry_closed', 'below_criteria',
    'outcome_below_twice', 'below_criteria',
    'outcome_grace_wait', 'wait',
    'outcome_grace_over', 'below_criteria',
    'outcome_grace_before_deadline', 'wait',
    'outcome_grace_count2', 'below_criteria',
    'outcome_short_unproved', 'not_started',
    'outcome_short_kept', 'kept',
    'const_daily_limit', '2',
    'const_start_window', '00:05:00',
    'const_retry_grace', '00:05:00',
    'const_attempt_limit', '2',
    'const_resubmit_null', 'true',
    'const_resubmit_before', 'true',
    'const_resubmit_after', 'true',
    'schema_participants', '1',
    'schema_streak_default', '0',
    'schema_finish_default', '0',
    'schema_opponent', 'battles_solo_shape_check',
    'schema_quality', 'battles_solo_shape_check',
    'schema_winner', 'battles_solo_shape_check',
    'schema_pending', 'battles_solo_status_check',
    'schema_judging', 'battles_solo_status_check',
    'schema_draw', 'battles_solo_status_check',
    'schema_solo_finished_no_winner', 'accepted',
    'schema_finish_count3', 'solo_challenges_finish_count_check',
    'schema_proof_value', 'solo_challenges_start_proof_check',
    'schema_proof_pair', 'solo_start_proof_pair'
  ) || jsonb_build_object(
    'schema_photo_pair', 'solo_start_photo_pair',
    'schema_grace_without_finish', 'solo_retry_grace_check',
    'schema_result_pair', 'solo_result_pair',
    'schema_result_value', 'solo_challenges_result_check',
    'schema_streak_negative', 'player_stats_solo_streak_check',
    'schema_human_finished_no_winner', 'battles_finished_has_winner',
    'schema_human_is_solo', 'false',
    'perm_constants_auth', 'false/false/false/false/false/false',
    'perm_constants_anon', 'false/false/false',
    'perm_resubmit_until', 'true/false',
    'perm_table_write', 'false/false/false',
    'perm_rls', 'true',
    'streak_not_in_card', 'true'
  );

  select coalesce(string_agg(format('%s expected=%s actual=%s', e.key, e.value,
                                    coalesce(a.value::text, 'null')), '; '), '')
  into v_diff
  from jsonb_each(v_expected) e
  left join jsonb_each(v_actual) a on a.key = e.key
  where a.value is distinct from e.value;

  raise exception 'SMOKE RESULT ok=% %', v_diff = '',
    case when v_diff = '' then '' else ' FAILURES: ' || v_diff end;
end $$;
