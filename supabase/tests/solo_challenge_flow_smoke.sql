-- 혼자 도전 전체 흐름 스모크 (bot-redefine M2 + E1, M3 전·후 모두).
--
-- 로컬에 Docker가 없어 원격 DB에 직접 돌린다:
--   supabase db query --linked -f supabase/tests/solo_challenge_flow_smoke.sql
--
-- 마지막에 일부러 예외를 던져 트랜잭션 전체를 롤백하므로 실제 데이터는 남지 않는다. 결과:
--   SMOKE RESULT ok=true                    -> 통과
--   SMOKE RESULT ok=false FAILURES: ...     -> 어긋난 항목(기대값/실제값)
--
-- ** 전역 정산 함수(settle_due_solo_challenges·enqueue_deadline_reminders)를 부른다. 오너가 다른 기기로
-- 대결·혼자 도전 중일 때 돌리지 않는다 ** (롤백되지만 그 사이 잠금을 잡는다).
--
-- ** M3 전과 뒤 둘 다에서 통과한다. ** M3가 지우는 것을 보는 키(bot_gone_m3)는 기대값을
-- to_regprocedure('public.bot_user_id()')로 갈라 잡는다.
--
-- ## 전제가 되는 함정 (developer 메모 sql_smoke_test_now_frozen)
--   1. 같은 트랜잭션에서는 now()가 고정이다. "시간이 흘렀다"는 행의 시각(deadline_at·start_window_until·
--      retry_deadline_at)을 과거로 당겨 흉내 낸다.
--   2. 예외를 잡는 블록은 그 안의 DB 변경을 되돌린다(서브트랜잭션). 거부 단언은 ** 힌트 코드로만 ** 보고,
--      "행이 남지 않았다"를 독립 증거로 쓰지 않는다. 거부 전에 정산하는 forfeit_battle은 블록을 나온 뒤
--      멱등 함수(settle_my_solo_challenges)로 다시 만들고 모양을 읽는다.
--   3. 하루 상한이 2회다. 한 사용자로 여러 판을 치르므로 시작한 판은 바로 started_at을 하루 전으로 밀어
--      그날의 계수에서 뺀다(limit_* 절만 예외). 그래서 시작 전 촬영 검사는 started_at보다 이른 시각으로 본다.
--   4. 정산 호출을 jsonb_build_object 밖으로 뺀다(같은 statement의 읽기는 시작 시점 스냅샷을 본다).
--
-- ## 확인하는 것 (design §10.1 flow 1~26과 1:1)
--   start_new_*   1  증서로 시작: 모양·마감·시작 창·참가자 1행·증서 소비, 알림·캐시·잡 행 수 불변
--   start_consent_* 2 동의 없음 -> 새 도전·다시 걸기 모두 CONSENT_REQUIRED
--   limit_*       3  새 1 + 다시 걸기 1 -> 셋째는 두 RPC 모두 SOLO_DAILY_LIMIT, 증서 미소비,
--                    voided 반환, 포기 미반환, KST 경계
--   duration_*    4  0·10081 거부, 1·10080 통과
--   start_photo_* 5  시작 사진: proof=photo·잡 0 / 두 번째 START_ALREADY_PROVEN / 창 뒤 START_WINDOW_CLOSED /
--                    시작 전 촬영 / 10분 차 / 촬영 시각 null
--   finish_in_window_* 6  시작 사진 없이 창 안 마무리 -> proof=finish, count 1, 잡 1
--   kept_*        7  통과 -> finished/kept, +1, 연속 +1, 전적 불변, 잡 0, finished 알림(is_solo)
--   retry_kept_*  8  미달(유예 없음) -> 재제출 -> 통과
--   below_*       9  미달 두 번 / 미달 1회 + 마감 경과 / 셋째 제출 / 횟수 가드
--   judging_lock_* 10 판정 전 두 번째 제출 SOLO_JUDGING
--   late_verdict_* 11 마감 뒤 통과 기록 -> kept, 그 전에 cron이 돌아도 active
--   grace_*      11b  재도전 유예 (a)~(i)
--   not_started_* 12 / deadline_passed_* 13 / void_* 14 / forfeit_* 15 / streak_* 16 / floor_* 17
--   replay_*     18  다시 걸기: 글자 그대로·replay_of·증서/호출/캐시 불변, 다시 걸 수 없는 넷
--   withdraw_*   19  철회 영향 값·철회·그 뒤 다시 걸기 막힘·재동의 후 통과
--   delete_*     20  탈퇴 -> cancelled, 잡 0, 시작 사진 경로 null, player_stats 없음
--   reminder_*   21  마감 임박 알림 대상
--   wrong_path_* 22  accept_submission의 SOLO_WRONG_PATH, 시작 사진 재사용
--   rls_*        23  남의 혼자 도전이 보이지 않는다, 전적 카드에 연속 지킴이 없다
--   bot_gone_*   24  봇 함수·cron 없음(M2), 봇 컬럼·프로필·captured_at not null(M3 뒤)
--   human_*      25  사람 대결 속도전·품질전 한 판씩 + 불복 잡
--   storage_*    26  업로드 정책: 사람 대결 마감 전/뒤, 혼자 도전 유예 전/중/뒤, 남의 폴더
--   perm_*          권한 표
do $$
declare
  v_a uuid := gen_random_uuid();   -- 동의한 주 사용자
  v_b uuid := gen_random_uuid();   -- 동의하지 않은 사용자
  v_c uuid := gen_random_uuid();   -- 사람 대결 생성자
  v_d uuid := gen_random_uuid();   -- 사람 대결 참가자
  v_e uuid := gen_random_uuid();   -- 탈퇴 사용자
  v_f uuid := gen_random_uuid();   -- 하루 2회 계수 전용
  v_g uuid := gen_random_uuid();   -- 철회 전용
  v_h uuid := gen_random_uuid();   -- 다른 사용자(RLS·남의 기록)
  v_s uuid := gen_random_uuid();   -- 연속 지킴 순서 전용
  v_z uuid := gen_random_uuid();   -- 점수 하한 전용(0점)

  v_crit jsonb := '["끝난 모습이 보인다"]'::jsonb;

  v_base_cache integer;
  v_base_calls integer;
  v_base_checks integer;
  v_base_jobs integer;
  v_base_outbox integer;

  v_check uuid;
  v_check2 uuid;
  v_id uuid;
  v_s1 uuid; v_s5 uuid; v_s5b uuid; v_s6 uuid; v_s8 uuid; v_s9 uuid; v_s9b uuid; v_s9c uuid;
  v_s10 uuid; v_s11 uuid; v_g_a uuid; v_g_b uuid; v_g_c uuid; v_g_d uuid; v_g_e uuid; v_g_h uuid;
  v_s12 uuid; v_s13 uuid; v_s14 uuid; v_s15 uuid; v_s15b uuid; v_s15c uuid; v_s18 uuid;
  v_f1 uuid; v_f2 uuid; v_f3 uuid;
  v_g1 uuid; v_g2 uuid; v_gh uuid;
  v_e1 uuid; v_h1 uuid; v_h_solo uuid;
  v_r1 uuid; v_r2 uuid; v_r3 uuid; v_r4 uuid; v_r5 uuid;
  v_hq uuid; v_hs uuid; v_hr uuid;
  v_k1 uuid;
  v_rep1 uuid; v_rep2 uuid; v_rep3 uuid;

  v_setup jsonb;
  v_res jsonb;
  v_text text;
  v_text2 text;
  v_int integer;
  v_int2 integer;
  v_ts timestamptz;
  v_impact jsonb;
  v_withdraw jsonb;
  v_streak_seq text := '';
  v_count_before integer;
  v_count_after integer;

  v_actual jsonb := '{}'::jsonb;
  v_expected jsonb;
  v_diff text;
  v_m3 boolean := to_regprocedure('public.bot_user_id()') is null;
begin
  -- -------------------------------------------------------------------------
  -- 도우미(pg_temp - 이 트랜잭션과 함께 사라진다)
  -- -------------------------------------------------------------------------
  -- 거부 코드: 힌트가 있으면 힌트, 없으면 'msg:' + 메시지, 통과하면 'accepted'. 통과한 호출의 효과는 남는다.
  execute $f$
    create function pg_temp.smoke_hint(p_sql text) returns text language plpgsql as $b$
    declare v_hint text; v_msg text;
    begin
      execute p_sql;
      return 'accepted';
    exception when others then
      get stacked diagnostics v_hint = pg_exception_hint, v_msg = message_text;
      return coalesce(nullif(v_hint, ''), 'msg:' || v_msg);
    end $b$
  $f$;

  execute $f$
    create function pg_temp.smoke_as(p_user uuid) returns void language plpgsql as $b$
    begin
      perform set_config('request.jwt.claims',
        json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
    end $b$
  $f$;

  execute $f$
    create function pg_temp.smoke_check(p_user uuid, p_title text) returns uuid language plpgsql as $b$
    declare v_id uuid;
    begin
      insert into public.criteria_checks (user_id, action, title, type, min_criteria, provable)
      values (p_user, 'generate', p_title, 'speed', '["끝난 모습이 보인다"]'::jsonb, true)
      returning id into v_id;
      return v_id;
    end $b$
  $f$;

  -- 새 도전을 걸고 started_at을 하루 전으로 밀어 그날의 계수에서 뺀다(함정 3).
  execute $f$
    create function pg_temp.smoke_start(p_user uuid, p_minutes integer, p_title text) returns uuid
    language plpgsql as $b$
    declare v_check uuid; v_id uuid;
    begin
      perform pg_temp.smoke_as(p_user);
      v_check := pg_temp.smoke_check(p_user, p_title);
      v_id := public.start_solo_challenge(v_check, p_minutes);
      update public.battles set started_at = started_at - interval '1 day' where id = v_id;
      return v_id;
    end $b$
  $f$;

  execute $f$
    create function pg_temp.smoke_photo(p_user uuid, p_battle uuid, p_name text, p_kind text)
    returns jsonb language plpgsql as $b$
    begin
      return public.accept_solo_evidence(
        p_user, p_battle, format('%s/%s/%s.jpg', p_battle, p_user, p_name), now(), p_kind);
    end $b$
  $f$;

  -- 그 대결의 최소 기준 잡을 임대해 결과를 적는다(Edge runDisputeJudgment가 하는 일).
  execute $f$
    create function pg_temp.smoke_verdict(p_battle uuid, p_meets boolean) returns text
    language plpgsql as $b$
    declare v_job bigint; v_claim jsonb;
    begin
      select id into v_job from public.ai_judgment_jobs
      where battle_id = p_battle and kind = 'min_criteria';
      v_claim := public.claim_ai_judgment(v_job);
      return public.record_min_criteria_verdict(
        v_job, (v_claim ->> 'token')::uuid, p_meets,
        case when p_meets then '끝난 모습이 보인다' else '끝난 모습이 보이지 않는다' end,
        'smoke-model') ->> 'result';
    end $b$
  $f$;

  -- 4회 연속 실패(시도 사이 next_attempt_at을 당긴다). 마지막 결과를 돌려준다.
  execute $f$
    create function pg_temp.smoke_fail_all(p_battle uuid) returns text language plpgsql as $b$
    declare v_job bigint; v_claim jsonb; v_res jsonb; v_i integer;
    begin
      select id into v_job from public.ai_judgment_jobs
      where battle_id = p_battle and kind = 'min_criteria';
      for v_i in 1..4 loop
        update public.ai_judgment_jobs
        set next_attempt_at = now() - interval '1 second', lease_until = null, lease_token = null
        where id = v_job;
        v_claim := public.claim_ai_judgment(v_job);
        v_res := public.record_ai_judgment_failure(v_job, (v_claim ->> 'token')::uuid, 'AI 실패 ' || v_i);
      end loop;
      return v_res ->> 'result';
    end $b$
  $f$;

  -- -------------------------------------------------------------------------
  -- 0. 기준선 + 사용자
  -- -------------------------------------------------------------------------
  select count(*) into v_base_cache from public.criteria_cache;
  select count(*) into v_base_jobs from public.ai_judgment_jobs;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  select u.id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
         'solo-smoke-' || u.tag || '@example.invalid', '{}'::jsonb, now(), now()
  from (values (v_a, 'a'), (v_b, 'b'), (v_c, 'c'), (v_d, 'd'), (v_e, 'e'), (v_f, 'f'),
               (v_g, 'g'), (v_h, 'h'), (v_s, 's'), (v_z, 'z')) as u(id, tag);

  -- 하한 0에 걸려 점수 변화가 가려지지 않게 10점에서 시작한다(v_z만 0점).
  update public.player_stats set score = 10
  where user_id in (v_a, v_b, v_c, v_d, v_e, v_f, v_g, v_h, v_s);

  perform pg_temp.smoke_as(v_a); perform public.give_ai_consent('2026-09-14');
  perform pg_temp.smoke_as(v_c); perform public.give_ai_consent('2026-09-14');
  perform pg_temp.smoke_as(v_d); perform public.give_ai_consent('2026-09-14');
  perform pg_temp.smoke_as(v_e); perform public.give_ai_consent('2026-09-14');
  perform pg_temp.smoke_as(v_f); perform public.give_ai_consent('2026-09-14');
  perform pg_temp.smoke_as(v_g); perform public.give_ai_consent('2026-09-14');
  perform pg_temp.smoke_as(v_h); perform public.give_ai_consent('2026-09-14');
  perform pg_temp.smoke_as(v_s); perform public.give_ai_consent('2026-09-14');
  perform pg_temp.smoke_as(v_z); perform public.give_ai_consent('2026-09-14');
  -- v_b는 동의하지 않는다.

  select count(*) into v_base_outbox from public.notification_outbox where recipient_id = v_a;

  -- -------------------------------------------------------------------------
  -- 1. 새 도전 시작 모양
  -- -------------------------------------------------------------------------
  perform pg_temp.smoke_as(v_a);
  v_setup := public.get_solo_setup();
  v_check := pg_temp.smoke_check(v_a, '설거지');
  v_s1 := public.start_solo_challenge(v_check, 30);

  v_actual := v_actual || jsonb_build_object(
    'start_setup', concat_ws('/', v_setup ->> 'daily_limit', v_setup ->> 'daily_left', v_setup ->> 'streak',
                             v_setup ->> 'start_window_seconds', v_setup ->> 'retry_grace_seconds',
                             v_setup ->> 'finish_attempt_limit'),
    'start_new_shape', (select concat_ws('/', b.type, b.status, b.is_solo::text, (b.opponent_id is null)::text,
                                         (b.winner_id is null)::text, (b.superiority_criteria is null)::text,
                                         b.duration_minutes::text, b.criteria_version::text)
                        from public.battles b where b.id = v_s1),
    'start_new_copied', (select concat_ws('/', b.title, (b.min_criteria = v_crit)::text)
                         from public.battles b where b.id = v_s1),
    'start_new_deadline', (select (b.deadline_at = b.started_at + interval '30 minutes')::text
                           from public.battles b where b.id = v_s1),
    'start_new_window', (select (s.start_window_until = b.started_at + interval '5 minutes')::text
                         from public.battles b join public.solo_challenges s on s.battle_id = b.id
                         where b.id = v_s1),
    'start_new_solo_row', (select concat_ws('/', (s.user_id = v_a)::text, s.finish_count::text,
                                            coalesce(s.start_proof, 'null'), coalesce(s.result, 'null'),
                                            (s.replay_of is null)::text)
                           from public.solo_challenges s where s.battle_id = v_s1),
    'start_new_participants', (select concat_ws('/', count(*)::text, bool_and(user_id = v_a)::text)
                               from public.battle_participants where battle_id = v_s1),
    'start_new_check_consumed', (select (consumed_at is not null)::text
                                 from public.criteria_checks where id = v_check),
    'start_new_outbox', (select count(*)::text from public.notification_outbox where battle_id = v_s1),
    'start_new_jobs', (select count(*)::text from public.ai_judgment_jobs where battle_id = v_s1),
    'start_new_cache_delta', ((select count(*) from public.criteria_cache) - v_base_cache)::text
  );
  update public.battles set started_at = started_at - interval '1 day' where id = v_s1;

  -- 5분 이하 도전: 시작 창은 마감과 같다.
  v_id := pg_temp.smoke_start(v_a, 3, '짧은 도전');
  v_actual := v_actual || jsonb_build_object(
    'start_new_short_window', (select (s.start_window_until = b.deadline_at)::text
                               from public.battles b join public.solo_challenges s on s.battle_id = b.id
                               where b.id = v_id)
  );

  -- -------------------------------------------------------------------------
  -- 2. 동의 없음
  -- -------------------------------------------------------------------------
  perform pg_temp.smoke_as(v_b);
  v_check := pg_temp.smoke_check(v_b, '동의 없음');
  v_actual := v_actual || jsonb_build_object(
    'start_consent_new', pg_temp.smoke_hint(format('select public.start_solo_challenge(%L, 30)', v_check)),
    'start_consent_replay', pg_temp.smoke_hint(format('select public.start_solo_replay(%L, 30)', v_s1)),
    -- 동의 없는 사용자도 사전 값은 읽는다(화면이 동의 안내를 띄운다).
    'start_consent_setup', pg_temp.smoke_hint('select public.get_solo_setup()')
  );

  -- -------------------------------------------------------------------------
  -- 3. 하루 2회 (v_f — 이 절만 started_at을 밀지 않는다)
  -- -------------------------------------------------------------------------
  perform pg_temp.smoke_as(v_f);
  v_check := pg_temp.smoke_check(v_f, '하루 1');
  v_f1 := public.start_solo_challenge(v_check, 30);
  perform public.forfeit_battle(v_f1);                       -- 포기는 돌려주지 않는다
  v_f2 := public.start_solo_replay(v_f1, 30);                -- 다시 걸기도 같은 2회를 쓴다
  v_check := pg_temp.smoke_check(v_f, '하루 3');
  v_setup := public.get_solo_setup();
  v_actual := v_actual || jsonb_build_object(
    'limit_left_after_two', v_setup ->> 'daily_left',
    'limit_third_new', pg_temp.smoke_hint(format('select public.start_solo_challenge(%L, 30)', v_check)),
    'limit_third_replay', pg_temp.smoke_hint(format('select public.start_solo_replay(%L, 30)', v_f1)),
    'limit_check_alive', (select (consumed_at is null)::text from public.criteria_checks where id = v_check)
  );
  -- 무효는 돌려준다.
  perform public.void_battle(v_f2);
  v_f3 := public.start_solo_challenge(v_check, 30);
  v_actual := v_actual || jsonb_build_object(
    'limit_voided_returned', (v_f3 is not null)::text,
    'limit_used_after_void', public.solo_daily_used(v_f)::text
  );
  -- KST 경계: 어제(KST) 마지막 초에 시작한 판은 오늘 계수에 들지 않는다.
  update public.battles
  set started_at = (((now() at time zone 'Asia/Seoul')::date)::timestamp at time zone 'Asia/Seoul')
                   - interval '1 second'
  where id = v_f1;
  v_actual := v_actual || jsonb_build_object('limit_kst_boundary', public.solo_daily_used(v_f)::text);

  -- -------------------------------------------------------------------------
  -- 4. 마감 테두리
  -- -------------------------------------------------------------------------
  perform pg_temp.smoke_as(v_a);
  v_check := pg_temp.smoke_check(v_a, '테두리');
  v_actual := v_actual || jsonb_build_object(
    'duration_zero', pg_temp.smoke_hint(format('select public.start_solo_challenge(%L, 0)', v_check)),
    'duration_over', pg_temp.smoke_hint(format('select public.start_solo_challenge(%L, 10081)', v_check)),
    'duration_null', pg_temp.smoke_hint(format('select public.start_solo_challenge(%L, null)', v_check))
  );
  v_id := pg_temp.smoke_start(v_a, 1, '1분');
  v_actual := v_actual || jsonb_build_object(
    'duration_one', (select duration_minutes::text from public.battles where id = v_id));
  v_id := pg_temp.smoke_start(v_a, 10080, '7일');
  v_actual := v_actual || jsonb_build_object(
    'duration_max', (select duration_minutes::text from public.battles where id = v_id));

  -- -------------------------------------------------------------------------
  -- 5. 시작 사진
  -- -------------------------------------------------------------------------
  v_s5 := pg_temp.smoke_start(v_a, 30, '시작 사진');
  v_res := pg_temp.smoke_photo(v_a, v_s5, 'start', 'start');
  v_actual := v_actual || jsonb_build_object(
    'start_photo_result', concat_ws('/', v_res ->> 'kind', v_res ->> 'battle_status'),
    'start_photo_row', (select concat_ws('/', start_proof, (start_proved_at = now())::text,
                                         (start_photo_path = format('%s/%s/start.jpg', v_s5, v_a))::text,
                                         (start_captured_at is not null)::text, finish_count::text)
                        from public.solo_challenges where battle_id = v_s5),
    'start_photo_jobs', (select count(*)::text from public.ai_judgment_jobs where battle_id = v_s5),
    'start_photo_submissions', (select count(*)::text from public.battle_submissions where battle_id = v_s5),
    'start_photo_again', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_a, v_s5, format('%s/%s/start2.jpg', v_s5, v_a), 'start'))
  );

  v_s5b := pg_temp.smoke_start(v_a, 30, '창 닫힘');
  v_actual := v_actual || jsonb_build_object(
    'start_photo_before_start', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, %L, %L)',
      v_a, v_s5b, format('%s/%s/x.jpg', v_s5b, v_a),
      (select started_at - interval '1 hour' from public.battles where id = v_s5b), 'start')),
    'start_photo_mismatch', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, %L, %L)',
      v_a, v_s5b, format('%s/%s/x.jpg', v_s5b, v_a), now() - interval '11 minutes', 'start')),
    'start_photo_null_capture', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, null, %L)',
      v_a, v_s5b, format('%s/%s/x.jpg', v_s5b, v_a), 'start')),
    'start_photo_forged_path', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_a, v_s5b, format('%s/%s/x.jpg', v_s5b, v_h), 'start')),
    'start_photo_other_user', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_h, v_s5b, format('%s/%s/x.jpg', v_s5b, v_h), 'start')),
    'start_photo_bad_kind', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_a, v_s5b, format('%s/%s/x.jpg', v_s5b, v_a), 'middle'))
  );
  update public.solo_challenges set start_window_until = now() - interval '1 second' where battle_id = v_s5b;
  v_actual := v_actual || jsonb_build_object(
    'start_photo_window_closed', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_a, v_s5b, format('%s/%s/x.jpg', v_s5b, v_a), 'start')),
    'start_photo_window_closed_finish', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_a, v_s5b, format('%s/%s/x.jpg', v_s5b, v_a), 'finish'))
  );

  -- -------------------------------------------------------------------------
  -- 6·7. 창 안 마무리 -> 시작 증명 겸함 -> 통과
  -- -------------------------------------------------------------------------
  v_s6 := pg_temp.smoke_start(v_a, 30, '창 안 마무리');
  v_res := pg_temp.smoke_photo(v_a, v_s6, 'f1', 'finish');
  v_actual := v_actual || jsonb_build_object(
    'finish_in_window_result', concat_ws('/', v_res ->> 'kind', v_res ->> 'battle_status',
                                         (v_res ->> 'job_id' is not null)::text),
    'finish_in_window_row', (select concat_ws('/', start_proof, finish_count::text,
                                              (start_photo_path is null)::text)
                             from public.solo_challenges where battle_id = v_s6),
    'finish_in_window_jobs', (select concat_ws('/', count(*)::text, max(kind), bool_and(target_id = v_a)::text)
                              from public.ai_judgment_jobs where battle_id = v_s6),
    'finish_in_window_has_submitted', (select has_submitted::text from public.battle_participants
                                       where battle_id = v_s6 and user_id = v_a)
  );

  select solo_streak into v_int from public.player_stats where user_id = v_a;
  v_text := pg_temp.smoke_verdict(v_s6, true);
  v_actual := v_actual || jsonb_build_object(
    'kept_record_result', v_text,
    'kept_shape', (select concat_ws('/', b.status, (b.winner_id is null)::text, s.result,
                                    (s.result_at is not null)::text, (b.forfeited_by is null)::text)
                   from public.battles b join public.solo_challenges s on s.battle_id = b.id
                   where b.id = v_s6),
    'kept_participant', (select concat_ws('/', coalesce(outcome, 'null'), score_delta_applied::text)
                         from public.battle_participants where battle_id = v_s6 and user_id = v_a),
    'kept_streak_delta', ((select solo_streak from public.player_stats where user_id = v_a) - v_int)::text,
    'kept_submission', (select concat_ws('/', meets_criteria::text, verdict_source, (reason is not null)::text)
                        from public.battle_submissions where battle_id = v_s6),
    'kept_jobs', (select count(*)::text from public.ai_judgment_jobs where battle_id = v_s6),
    'kept_notify', (select concat_ws('/', count(*)::text, max(kind), max(payload ->> 'is_solo'),
                                     max(payload ->> 'solo_result'), max(payload ->> 'score_delta'),
                                     (max(payload ->> 'outcome') is null)::text)
                    from public.notification_outbox where battle_id = v_s6)
  );

  -- -------------------------------------------------------------------------
  -- 8. 미달(마감 넉넉, 유예 없음) -> 재제출 -> 통과
  -- -------------------------------------------------------------------------
  v_s8 := pg_temp.smoke_start(v_a, 30, '재도전 통과');
  perform pg_temp.smoke_photo(v_a, v_s8, 'start', 'start');
  perform pg_temp.smoke_photo(v_a, v_s8, 'f1', 'finish');
  v_text := pg_temp.smoke_verdict(v_s8, false);
  v_actual := v_actual || jsonb_build_object(
    'retry_kept_first', v_text,
    'retry_kept_after_first', (select concat_ws('/', b.status, s.finish_count::text,
                                                (s.retry_deadline_at is null)::text)
                               from public.battles b join public.solo_challenges s on s.battle_id = b.id
                               where b.id = v_s8)
  );
  v_res := pg_temp.smoke_photo(v_a, v_s8, 'f2', 'finish');
  v_actual := v_actual || jsonb_build_object(
    'retry_kept_replaced', ((v_res ->> 'replaced_object_path') = format('%s/%s/f1.jpg', v_s8, v_a))::text,
    'retry_kept_second_row', (select concat_ws('/', s.finish_count::text, (sub.meets_criteria is null)::text,
                                               (sub.object_path = format('%s/%s/f2.jpg', v_s8, v_a))::text)
                              from public.solo_challenges s
                              join public.battle_submissions sub on sub.battle_id = s.battle_id
                              where s.battle_id = v_s8)
  );
  v_text := pg_temp.smoke_verdict(v_s8, true);
  v_actual := v_actual || jsonb_build_object(
    'retry_kept_final', concat_ws('/', v_text,
      (select result from public.solo_challenges where battle_id = v_s8),
      (select score_delta_applied::text from public.battle_participants where battle_id = v_s8)));

  -- -------------------------------------------------------------------------
  -- 9. 기준 미달
  -- -------------------------------------------------------------------------
  v_s9 := pg_temp.smoke_start(v_a, 30, '미달 두 번');
  perform pg_temp.smoke_photo(v_a, v_s9, 'f1', 'finish');
  perform pg_temp.smoke_verdict(v_s9, false);
  perform pg_temp.smoke_photo(v_a, v_s9, 'f2', 'finish');
  v_text := pg_temp.smoke_verdict(v_s9, false);
  v_actual := v_actual || jsonb_build_object(
    'below_twice', concat_ws('/', v_text,
      (select concat_ws('/', b.status, s.result, s.finish_count::text)
       from public.battles b join public.solo_challenges s on s.battle_id = b.id where b.id = v_s9),
      (select score_delta_applied::text from public.battle_participants where battle_id = v_s9)),
    'below_third_submit', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_a, v_s9, format('%s/%s/f3.jpg', v_s9, v_a), 'finish'))
  );

  v_s9b := pg_temp.smoke_start(v_a, 30, '미달 후 마감');
  perform pg_temp.smoke_photo(v_a, v_s9b, 'f1', 'finish');
  perform pg_temp.smoke_verdict(v_s9b, false);
  update public.battles set deadline_at = now() - interval '1 second' where id = v_s9b;
  perform public.settle_due_solo_challenges();
  v_actual := v_actual || jsonb_build_object(
    'below_deadline', (select concat_ws('/', b.status, s.result, (s.retry_deadline_at is null)::text)
                       from public.battles b join public.solo_challenges s on s.battle_id = b.id
                       where b.id = v_s9b));

  -- 횟수 가드(정상 흐름에서는 두 번째 미달이 즉시 종결이라 닿지 않는다 — 가드만 따로 두드린다).
  v_s9c := pg_temp.smoke_start(v_a, 30, '횟수 가드');
  perform pg_temp.smoke_photo(v_a, v_s9c, 'f1', 'finish');
  perform pg_temp.smoke_verdict(v_s9c, false);
  update public.solo_challenges set finish_count = 2 where battle_id = v_s9c;
  v_actual := v_actual || jsonb_build_object(
    'below_attempt_guard', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_a, v_s9c, format('%s/%s/f2.jpg', v_s9c, v_a), 'finish')));

  -- -------------------------------------------------------------------------
  -- 10. 판정 중 잠금
  -- -------------------------------------------------------------------------
  v_s10 := pg_temp.smoke_start(v_a, 30, '판정 중');
  perform pg_temp.smoke_photo(v_a, v_s10, 'f1', 'finish');
  v_actual := v_actual || jsonb_build_object(
    'judging_lock', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_a, v_s10, format('%s/%s/f2.jpg', v_s10, v_a), 'finish')),
    'judging_lock_start', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_a, v_s10, format('%s/%s/s.jpg', v_s10, v_a), 'start'))
  );

  -- -------------------------------------------------------------------------
  -- 11. 늦은 판정 — 마감은 판정을 대신하지 않는다
  -- -------------------------------------------------------------------------
  v_s11 := pg_temp.smoke_start(v_a, 30, '늦은 판정');
  perform pg_temp.smoke_photo(v_a, v_s11, 'f1', 'finish');
  update public.battles set deadline_at = now() - interval '1 minute' where id = v_s11;
  perform public.settle_due_solo_challenges();
  v_text := (select status from public.battles where id = v_s11);
  v_text2 := pg_temp.smoke_verdict(v_s11, true);
  v_actual := v_actual || jsonb_build_object(
    'late_verdict_before', v_text,
    'late_verdict_after', concat_ws('/', v_text2, (select result from public.solo_challenges where battle_id = v_s11)));

  -- -------------------------------------------------------------------------
  -- 11b. 재도전 유예
  -- -------------------------------------------------------------------------
  -- (a) 마감 뒤 첫 미달 -> 유예 부여 -> 유예 안 재제출 -> 통과
  v_g_a := pg_temp.smoke_start(v_a, 30, '유예 통과');
  perform pg_temp.smoke_photo(v_a, v_g_a, 'f1', 'finish');
  update public.battles set deadline_at = now() - interval '1 minute' where id = v_g_a;
  select solo_streak into v_int from public.player_stats where user_id = v_a;
  v_count_before := public.solo_daily_used(v_a);
  v_text := pg_temp.smoke_verdict(v_g_a, false);
  perform public.settle_due_solo_challenges();
  v_actual := v_actual || jsonb_build_object(
    'grace_a_granted', concat_ws('/', v_text,
      (select concat_ws('/', b.status, (s.retry_deadline_at = now() + interval '5 minutes')::text,
                        (s.retry_deadline_at > b.deadline_at)::text)
       from public.battles b join public.solo_challenges s on s.battle_id = b.id where b.id = v_g_a)),
    'grace_a_resubmit', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_a, v_g_a, format('%s/%s/f2.jpg', v_g_a, v_a), 'finish')),
    -- (i) 유예는 새 도전이 아니다 - 하루 계수가 바뀌지 않는다.
    'grace_i_daily', (public.solo_daily_used(v_a) = v_count_before)::text
  );
  v_text := pg_temp.smoke_verdict(v_g_a, true);
  v_actual := v_actual || jsonb_build_object(
    'grace_a_kept', concat_ws('/', v_text,
      (select result from public.solo_challenges where battle_id = v_g_a),
      (select score_delta_applied::text from public.battle_participants where battle_id = v_g_a),
      ((select solo_streak from public.player_stats where user_id = v_a) - v_int)::text));

  -- (b)(f)(g) 유예 중 시작 사진 거부, 유예 마감 뒤 재제출 거부, 정산은 below
  v_g_b := pg_temp.smoke_start(v_a, 30, '유예 만료');
  perform pg_temp.smoke_photo(v_a, v_g_b, 'f1', 'finish');
  update public.battles set deadline_at = now() - interval '1 minute' where id = v_g_b;
  perform pg_temp.smoke_verdict(v_g_b, false);
  v_actual := v_actual || jsonb_build_object(
    'grace_f_start', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_a, v_g_b, format('%s/%s/s.jpg', v_g_b, v_a), 'start')));
  update public.solo_challenges set retry_deadline_at = now() - interval '1 second' where battle_id = v_g_b;
  v_actual := v_actual || jsonb_build_object(
    'grace_g_after', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_a, v_g_b, format('%s/%s/f2.jpg', v_g_b, v_a), 'finish')));
  perform public.settle_due_solo_challenges();
  v_actual := v_actual || jsonb_build_object(
    'grace_b_below', (select concat_ws('/', b.status, s.result)
                      from public.battles b join public.solo_challenges s on s.battle_id = b.id
                      where b.id = v_g_b),
    'grace_b_streak', (select solo_streak::text from public.player_stats where user_id = v_a));

  -- (c) 마감 3분 전 첫 미달 -> 유예(기록 + 5분, 마감 뒤)
  v_g_c := pg_temp.smoke_start(v_a, 30, '유예 3분 전');
  perform pg_temp.smoke_photo(v_a, v_g_c, 'f1', 'finish');
  update public.battles set deadline_at = now() + interval '3 minutes' where id = v_g_c;
  perform pg_temp.smoke_verdict(v_g_c, false);
  v_actual := v_actual || jsonb_build_object(
    'grace_c', (select concat_ws('/', b.status, (s.retry_deadline_at = now() + interval '5 minutes')::text,
                                 (s.retry_deadline_at > b.deadline_at)::text)
                from public.battles b join public.solo_challenges s on s.battle_id = b.id where b.id = v_g_c));

  -- (d) 마감 6분 전 첫 미달 -> 유예 없음
  v_g_d := pg_temp.smoke_start(v_a, 30, '유예 6분 전');
  perform pg_temp.smoke_photo(v_a, v_g_d, 'f1', 'finish');
  update public.battles set deadline_at = now() + interval '6 minutes' where id = v_g_d;
  perform pg_temp.smoke_verdict(v_g_d, false);
  v_actual := v_actual || jsonb_build_object(
    'grace_d', (select concat_ws('/', b.status, (s.retry_deadline_at is null)::text)
                from public.battles b join public.solo_challenges s on s.battle_id = b.id where b.id = v_g_d));

  -- (e) 유예 안 두 번째 미달 -> 유예 재부여 없음, 즉시 below
  v_g_e := pg_temp.smoke_start(v_a, 30, '유예 안 미달');
  perform pg_temp.smoke_photo(v_a, v_g_e, 'f1', 'finish');
  update public.battles set deadline_at = now() - interval '1 minute' where id = v_g_e;
  perform pg_temp.smoke_verdict(v_g_e, false);
  -- 유예 시각을 1분 당겨 둔다(같은 트랜잭션이라 재부여되면 now() + 5분으로 바뀌어 보인다).
  update public.solo_challenges set retry_deadline_at = now() + interval '4 minutes' where battle_id = v_g_e;
  perform pg_temp.smoke_photo(v_a, v_g_e, 'f2', 'finish');
  v_text := pg_temp.smoke_verdict(v_g_e, false);
  v_actual := v_actual || jsonb_build_object(
    'grace_e', concat_ws('/', v_text,
      (select concat_ws('/', s.result, (s.retry_deadline_at = now() + interval '4 minutes')::text)
       from public.solo_challenges s where s.battle_id = v_g_e)));

  -- (h) 유예 중 포기 -> forfeit
  v_g_h := pg_temp.smoke_start(v_a, 30, '유예 중 포기');
  perform pg_temp.smoke_photo(v_a, v_g_h, 'f1', 'finish');
  update public.battles set deadline_at = now() - interval '1 minute' where id = v_g_h;
  perform pg_temp.smoke_verdict(v_g_h, false);
  perform pg_temp.smoke_as(v_a);
  perform public.forfeit_battle(v_g_h);
  v_actual := v_actual || jsonb_build_object(
    'grace_h', (select concat_ws('/', b.status, s.result, (b.forfeited_by = v_a)::text)
                from public.battles b join public.solo_challenges s on s.battle_id = b.id where b.id = v_g_h));

  -- -------------------------------------------------------------------------
  -- 12·13. 창 놓침 / 마감 지남 (화면 깨우기 경로)
  -- -------------------------------------------------------------------------
  v_s12 := pg_temp.smoke_start(v_a, 30, '창 놓침');
  update public.solo_challenges set start_window_until = now() - interval '1 second' where battle_id = v_s12;
  v_s13 := pg_temp.smoke_start(v_a, 30, '마감 지남');
  perform pg_temp.smoke_photo(v_a, v_s13, 'start', 'start');
  update public.battles set deadline_at = now() - interval '1 second' where id = v_s13;
  perform pg_temp.smoke_as(v_a);
  v_int := public.settle_my_solo_challenges();
  v_actual := v_actual || jsonb_build_object(
    'not_started', (select concat_ws('/', b.status, s.result,
                                     (select score_delta_applied::text from public.battle_participants p
                                      where p.battle_id = b.id))
                    from public.battles b join public.solo_challenges s on s.battle_id = b.id where b.id = v_s12),
    'not_started_jobs', (select count(*)::text from public.ai_judgment_jobs where battle_id = v_s12),
    'deadline_passed', (select concat_ws('/', b.status, s.result)
                        from public.battles b join public.solo_challenges s on s.battle_id = b.id where b.id = v_s13),
    'settle_my_count_positive', (v_int >= 2)::text
  );

  -- -------------------------------------------------------------------------
  -- 14. AI 판정이 재시도까지 실패 -> 무효
  -- -------------------------------------------------------------------------
  v_s14 := pg_temp.smoke_start(v_a, 30, '무효');
  perform pg_temp.smoke_photo(v_a, v_s14, 'f1', 'finish');
  select score, solo_streak into v_int, v_int2 from public.player_stats where user_id = v_a;
  v_text := pg_temp.smoke_fail_all(v_s14);
  v_actual := v_actual || jsonb_build_object(
    'void_result', v_text,
    'void_shape', (select concat_ws('/', b.status, coalesce(s.result, 'null'), (s.retry_deadline_at is null)::text,
                                    coalesce((select score_delta_applied::text from public.battle_participants p
                                              where p.battle_id = b.id), 'null'))
                   from public.battles b join public.solo_challenges s on s.battle_id = b.id where b.id = v_s14),
    'void_stats_same', (select (score = v_int and solo_streak = v_int2)::text
                        from public.player_stats where user_id = v_a),
    'void_notify', (select concat_ws('/', count(*)::text, max(kind))
                    from public.notification_outbox where battle_id = v_s14),
    'void_jobs', (select count(*)::text from public.ai_judgment_jobs where battle_id = v_s14)
  );

  -- -------------------------------------------------------------------------
  -- 15. 포기
  -- -------------------------------------------------------------------------
  v_s15 := pg_temp.smoke_start(v_a, 30, '포기');
  perform pg_temp.smoke_as(v_a);
  perform public.forfeit_battle(v_s15);
  v_s15b := pg_temp.smoke_start(v_a, 30, '판정 중 포기');
  perform pg_temp.smoke_photo(v_a, v_s15b, 'f1', 'finish');
  perform pg_temp.smoke_as(v_a);
  perform public.forfeit_battle(v_s15b);
  v_s15c := pg_temp.smoke_start(v_a, 30, '창 뒤 포기');
  update public.solo_challenges set start_window_until = now() - interval '1 second' where battle_id = v_s15c;
  perform pg_temp.smoke_as(v_a);
  v_text := pg_temp.smoke_hint(format('select public.forfeit_battle(%L)', v_s15c));
  -- 거부 예외가 그 정산까지 되돌렸다(함정 2). 멱등 정산으로 다시 만들고 모양을 읽는다.
  perform public.settle_my_solo_challenges();
  v_actual := v_actual || jsonb_build_object(
    'forfeit_shape', (select concat_ws('/', b.status, s.result, (b.forfeited_by = v_a)::text,
                                       (b.winner_id is null)::text)
                      from public.battles b join public.solo_challenges s on s.battle_id = b.id where b.id = v_s15),
    'forfeit_notify', (select count(*)::text from public.notification_outbox where battle_id = v_s15),
    'forfeit_streak', (select solo_streak::text from public.player_stats where user_id = v_a),
    'forfeit_judging', (select concat_ws('/', s.result,
                                         (select count(*)::text from public.ai_judgment_jobs j where j.battle_id = s.battle_id))
                        from public.solo_challenges s where s.battle_id = v_s15b),
    'forfeit_after_window', v_text,
    'forfeit_after_window_settled', (select result from public.solo_challenges where battle_id = v_s15c)
  );
  -- 남의 혼자 도전은 포기할 수 없다(생성자만 참가자다).
  perform pg_temp.smoke_as(v_h);
  v_actual := v_actual || jsonb_build_object(
    'forfeit_other_user', pg_temp.smoke_hint(format('select public.forfeit_battle(%L)', v_s5)));

  -- -------------------------------------------------------------------------
  -- 16. 연속 지킴 순서 (v_s): kept, kept, below, voided, kept -> 1, 2, 0, 0, 1
  -- -------------------------------------------------------------------------
  v_k1 := pg_temp.smoke_start(v_s, 30, '연속 1');
  perform pg_temp.smoke_photo(v_s, v_k1, 'f1', 'finish');
  perform pg_temp.smoke_verdict(v_k1, true);
  v_streak_seq := (select solo_streak::text from public.player_stats where user_id = v_s);

  v_k1 := pg_temp.smoke_start(v_s, 30, '연속 2');
  perform pg_temp.smoke_photo(v_s, v_k1, 'f1', 'finish');
  perform pg_temp.smoke_verdict(v_k1, true);
  v_streak_seq := v_streak_seq || '/' || (select solo_streak::text from public.player_stats where user_id = v_s);

  v_k1 := pg_temp.smoke_start(v_s, 30, '연속 끊김');
  perform pg_temp.smoke_photo(v_s, v_k1, 'f1', 'finish');
  perform pg_temp.smoke_verdict(v_k1, false);
  perform pg_temp.smoke_photo(v_s, v_k1, 'f2', 'finish');
  perform pg_temp.smoke_verdict(v_k1, false);
  v_streak_seq := v_streak_seq || '/' || (select solo_streak::text from public.player_stats where user_id = v_s);

  v_k1 := pg_temp.smoke_start(v_s, 30, '연속 무효');
  perform pg_temp.smoke_photo(v_s, v_k1, 'f1', 'finish');
  perform pg_temp.smoke_fail_all(v_k1);
  v_streak_seq := v_streak_seq || '/' || (select solo_streak::text from public.player_stats where user_id = v_s);

  v_k1 := pg_temp.smoke_start(v_s, 30, '연속 다시');
  perform pg_temp.smoke_photo(v_s, v_k1, 'f1', 'finish');
  perform pg_temp.smoke_verdict(v_k1, true);
  v_streak_seq := v_streak_seq || '/' || (select solo_streak::text from public.player_stats where user_id = v_s);

  -- 안 한 날: 도전 없이 정산을 돌려도 값이 그대로다.
  perform public.settle_due_solo_challenges();
  v_actual := v_actual || jsonb_build_object(
    'streak_sequence', v_streak_seq,
    'streak_idle', (select solo_streak::text from public.player_stats where user_id = v_s),
    'streak_counters', (select concat_ws('/', score::text, wins::text, losses::text, draws::text)
                        from public.player_stats where user_id = v_s)
  );

  -- -------------------------------------------------------------------------
  -- 17. 점수 하한
  -- -------------------------------------------------------------------------
  v_id := pg_temp.smoke_start(v_z, 30, '하한');
  update public.solo_challenges set start_window_until = now() - interval '1 second' where battle_id = v_id;
  perform pg_temp.smoke_as(v_z);
  perform public.settle_my_solo_challenges();
  v_actual := v_actual || jsonb_build_object(
    'floor', concat_ws('/', (select result from public.solo_challenges where battle_id = v_id),
                       (select score::text from public.player_stats where user_id = v_z),
                       (select score_delta_applied::text from public.battle_participants where battle_id = v_id)),
    'floor_notify_body_delta', (select payload ->> 'score_delta' from public.notification_outbox
                                where battle_id = v_id and kind = 'finished')
  );

  -- -------------------------------------------------------------------------
  -- 18. 다시 걸기
  -- -------------------------------------------------------------------------
  perform pg_temp.smoke_as(v_a);
  select count(*) into v_base_checks from public.criteria_checks where user_id = v_a;
  select count(*) into v_base_calls from public.ai_criteria_calls where user_id = v_a;
  select count(*) into v_base_cache from public.criteria_cache;

  v_rep1 := public.start_solo_replay(v_s6, 45);    -- 지킴에서
  update public.battles set started_at = started_at - interval '1 day' where id = v_rep1;
  v_rep2 := public.start_solo_replay(v_s9, 10);    -- 못 지킴에서
  update public.battles set started_at = started_at - interval '1 day' where id = v_rep2;
  v_rep3 := public.start_solo_replay(v_s14, 30);   -- 무효에서
  update public.battles set started_at = started_at - interval '1 day' where id = v_rep3;

  -- 남의 혼자 도전(v_h)과 사람 대결(아래 25에서 만드는 것과 별개로 여기서 하나).
  v_h_solo := pg_temp.smoke_start(v_h, 30, '남의 도전');
  perform pg_temp.smoke_as(v_h);
  perform public.forfeit_battle(v_h_solo);
  insert into public.battles (type, status, title, creator_id, opponent_id, duration_minutes,
                              min_criteria, started_at, deadline_at)
  values ('speed', 'active', '사람 대결', v_a, v_h, 30, v_crit, now(), now() + interval '30 minutes')
  returning id into v_h1;
  insert into public.battle_participants (battle_id, user_id) values (v_h1, v_h);
  update public.battles set status = 'finished', winner_id = v_a, finished_at = now() where id = v_h1;

  perform pg_temp.smoke_as(v_a);
  v_actual := v_actual || jsonb_build_object(
    'replay_same_words', (select bool_and(r.title = s.title and r.min_criteria = s.min_criteria)::text
                          from (values (v_rep1, v_s6), (v_rep2, v_s9), (v_rep3, v_s14)) as x(rid, sid)
                          join public.battles r on r.id = x.rid
                          join public.battles s on s.id = x.sid),
    'replay_of', (select string_agg((sc.replay_of = x.sid)::text, '/' order by x.n)
                  from (values (1, v_rep1, v_s6), (2, v_rep2, v_s9), (3, v_rep3, v_s14)) as x(n, rid, sid)
                  join public.solo_challenges sc on sc.battle_id = x.rid),
    'replay_shape', (select concat_ws('/', b.status, b.is_solo::text, b.duration_minutes::text,
                                      (b.deadline_at = b.started_at + interval '1 day' + interval '45 minutes')::text)
                     from public.battles b where b.id = v_rep1),
    'replay_checks_delta', ((select count(*) from public.criteria_checks where user_id = v_a) - v_base_checks)::text,
    'replay_calls_delta', ((select count(*) from public.ai_criteria_calls where user_id = v_a) - v_base_calls)::text,
    'replay_cache_delta', ((select count(*) from public.criteria_cache) - v_base_cache)::text,
    'replay_active', pg_temp.smoke_hint(format('select public.start_solo_replay(%L, 30)', v_s5)),
    'replay_other', pg_temp.smoke_hint(format('select public.start_solo_replay(%L, 30)', v_h_solo)),
    'replay_human', pg_temp.smoke_hint(format('select public.start_solo_replay(%L, 30)', v_h1)),
    'replay_missing', pg_temp.smoke_hint(format('select public.start_solo_replay(%L, 30)', gen_random_uuid())),
    'replay_duration', pg_temp.smoke_hint(format('select public.start_solo_replay(%L, 0)', v_s6))
  );

  -- -------------------------------------------------------------------------
  -- 19. 동의 철회
  -- -------------------------------------------------------------------------
  v_g1 := pg_temp.smoke_start(v_g, 30, '설거지');
  perform pg_temp.smoke_photo(v_g, v_g1, 'start', 'start');
  v_g2 := pg_temp.smoke_start(v_g, 60, '책상 정리');
  insert into public.battles (type, status, title, creator_id, opponent_id, duration_minutes,
                              min_criteria, started_at, deadline_at)
  values ('speed', 'active', '사람과 대결', v_g, v_c, 30, v_crit, now(), now() + interval '30 minutes')
  returning id into v_gh;
  insert into public.battle_participants (battle_id, user_id) values (v_gh, v_c);
  update public.player_stats set solo_streak = 4 where user_id = v_g;

  perform pg_temp.smoke_as(v_g);
  v_impact := public.get_consent_withdrawal_impact();
  v_withdraw := public.withdraw_ai_consent();
  v_actual := v_actual || jsonb_build_object(
    'withdraw_impact', concat_ws('/', v_impact ->> 'active_count', v_impact ->> 'pending_count',
                                 v_impact ->> 'solo_count', v_impact ->> 'solo_streak',
                                 jsonb_array_length(v_impact -> 'targets')::text),
    'withdraw_impact_kinds', (select string_agg(t ->> 'kind', ',' order by t ->> 'kind')
                              from jsonb_array_elements(v_impact -> 'targets') t),
    'withdraw_result', concat_ws('/', v_withdraw ->> 'forfeited', v_withdraw ->> 'cancelled',
                                 v_withdraw ->> 'solo_forfeited'),
    'withdraw_solos', (select string_agg(concat_ws(':', b.status, s.result), ',')
                       from public.battles b join public.solo_challenges s on s.battle_id = b.id
                       where b.id in (v_g1, v_g2)),
    'withdraw_human', (select concat_ws('/', status, (winner_id = v_c)::text) from public.battles where id = v_gh),
    'withdraw_streak', (select solo_streak::text from public.player_stats where user_id = v_g),
    'withdraw_replay_blocked', pg_temp.smoke_hint(format('select public.start_solo_replay(%L, 30)', v_g1)),
    'withdraw_record_kept', (select count(*)::text from public.solo_challenges where battle_id in (v_g1, v_g2))
  );
  perform public.give_ai_consent('2026-12-01');
  v_actual := v_actual || jsonb_build_object(
    'withdraw_replay_after_consent', pg_temp.smoke_hint(format('select public.start_solo_replay(%L, 30)', v_g1)));

  -- -------------------------------------------------------------------------
  -- 20. 탈퇴
  -- -------------------------------------------------------------------------
  v_e1 := pg_temp.smoke_start(v_e, 30, '탈퇴 전 도전');
  perform pg_temp.smoke_photo(v_e, v_e1, 'start', 'start');
  perform pg_temp.smoke_photo(v_e, v_e1, 'f1', 'finish');
  perform pg_temp.smoke_as(v_e);
  perform public.delete_account();
  v_actual := v_actual || jsonb_build_object(
    'delete_shape', (select concat_ws('/', b.status, coalesce(s.result, 'null'), (s.start_photo_path is null)::text)
                     from public.battles b join public.solo_challenges s on s.battle_id = b.id where b.id = v_e1),
    'delete_jobs', (select count(*)::text from public.ai_judgment_jobs where battle_id = v_e1),
    'delete_stats', (select count(*)::text from public.player_stats where user_id = v_e),
    'delete_notify', (select count(*)::text from public.notification_outbox where battle_id = v_e1)
  );

  -- -------------------------------------------------------------------------
  -- 21. 마감 임박 알림
  -- -------------------------------------------------------------------------
  v_r1 := pg_temp.smoke_start(v_a, 60, '알림 시작 전');
  v_r2 := pg_temp.smoke_start(v_a, 60, '알림 시작 후');
  perform pg_temp.smoke_photo(v_a, v_r2, 'start', 'start');
  v_r3 := pg_temp.smoke_start(v_a, 60, '알림 판정 중');
  perform pg_temp.smoke_photo(v_a, v_r3, 'f1', 'finish');
  v_r4 := pg_temp.smoke_start(v_a, 60, '알림 첫 미달');
  perform pg_temp.smoke_photo(v_a, v_r4, 'f1', 'finish');
  perform pg_temp.smoke_verdict(v_r4, false);
  v_r5 := pg_temp.smoke_start(v_a, 60, '알림 유예');
  perform pg_temp.smoke_photo(v_a, v_r5, 'f1', 'finish');
  update public.battles set deadline_at = now() - interval '1 minute' where id = v_r5;
  perform pg_temp.smoke_verdict(v_r5, false);
  -- 문턱 = min(6시간, 60분의 절반 = 30분). 마감을 10분 뒤로 당겨 문턱 안에 넣는다(r5는 마감 뒤 유예 중).
  update public.battles set deadline_at = now() + interval '10 minutes' where id in (v_r1, v_r2, v_r3, v_r4);
  perform public.enqueue_deadline_reminders();
  perform public.enqueue_deadline_reminders();
  v_actual := v_actual || jsonb_build_object(
    'reminder_counts', (select string_agg(
                          (select count(*)::text from public.notification_outbox o
                           where o.battle_id = x.id and o.kind = 'deadline_soon'), '/' order by x.n)
                        from (values (1, v_r1), (2, v_r2), (3, v_r3), (4, v_r4), (5, v_r5)) as x(n, id))
  );

  -- -------------------------------------------------------------------------
  -- 22. 잘못된 경로
  -- -------------------------------------------------------------------------
  v_actual := v_actual || jsonb_build_object(
    'wrong_path_accept_submission', pg_temp.smoke_hint(format(
      'select public.accept_submission(%L, %L, %L, now())', v_a, v_s5, format('%s/%s/h.jpg', v_s5, v_a))),
    'wrong_path_start_reused', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_a, v_s5, format('%s/%s/start.jpg', v_s5, v_a), 'finish')),
    'wrong_path_human_to_solo', pg_temp.smoke_hint(format(
      'select public.accept_solo_evidence(%L, %L, %L, now(), %L)',
      v_a, v_gh, format('%s/%s/h.jpg', v_gh, v_a), 'finish'))
  );

  -- -------------------------------------------------------------------------
  -- 23. RLS
  -- -------------------------------------------------------------------------
  perform pg_temp.smoke_as(v_h);
  begin
    execute 'set local role authenticated';
    select count(*) into v_int from public.solo_challenges where battle_id = v_s5;
    select count(*) into v_int2 from public.battles where id = v_s5;
    execute 'reset role';
  exception when others then
    execute 'reset role';
    v_int := -2;
  end;
  perform pg_temp.smoke_as(v_a);
  begin
    execute 'set local role authenticated';
    select count(*) into v_count_before from public.solo_challenges where battle_id = v_s5;
    execute 'reset role';
  exception when others then
    execute 'reset role';
    v_count_before := -2;
  end;
  v_actual := v_actual || jsonb_build_object(
    'rls_other_solo', concat_ws('/', v_int::text, v_int2::text),
    'rls_own_solo', v_count_before::text,
    'rls_card_keys', (select string_agg(k, ',' order by k)
                      from jsonb_object_keys(public.get_player_card(v_a)) as t(k))
  );

  -- -------------------------------------------------------------------------
  -- 24. 봇이 사라졌다
  -- -------------------------------------------------------------------------
  v_actual := v_actual || jsonb_build_object(
    'bot_gone_functions', (select bool_and(to_regprocedure(f) is null)::text
                           from unnest(array[
                             'public.start_bot_battle(uuid)', 'public.list_bot_battle_topics()',
                             'public.get_bot_battle_setup()', 'public.start_bot_battle_self(text,jsonb)',
                             'public.start_bot_battle_ai(uuid)',
                             'public.start_bot_battle_row(uuid,text,jsonb,text)',
                             'public.settle_bot_battle(uuid)', 'public.settle_due_bot_battles()',
                             'public.settle_my_bot_battles()', 'public.bot_daily_battles_used(uuid)',
                             'public.bot_daily_battle_limit()', 'public.bot_self_criteria_default()',
                             'public.bot_outcome_score_delta(text)',
                             'public.accept_submission(uuid,uuid,text,timestamptz,boolean)']) as f),
    'bot_gone_cron', concat_ws('/',
      (select count(*)::text from cron.job where jobname = 'settle-bot-battles'),
      (select count(*)::text from cron.job where jobname = 'settle-solo-challenges')),
    'bot_gone_m3', case when not v_m3 then 'skipped(M3 전)' else concat_ws('/',
      (to_regclass('public.bot_battle_topics') is null)::text,
      (select count(*)::text from information_schema.columns
       where table_schema = 'public' and table_name = 'battles'
         and column_name in ('is_bot', 'bot_judge', 'bot_topic_id')),
      (select is_nullable from information_schema.columns
       where table_schema = 'public' and table_name = 'battle_submissions' and column_name = 'captured_at'),
      (select count(*)::text from public.profiles where id = '00000000-0000-0000-0000-00000000b07b'))
    end
  );

  -- -------------------------------------------------------------------------
  -- 25. 사람 대결 회귀
  -- -------------------------------------------------------------------------
  -- 속도전: 둘 다 승인 -> 동순위면 먼저 기록된 쪽(생성자) 승. c +3, d 완료한 패배 -1.
  insert into public.battles (type, status, title, creator_id, opponent_id, duration_minutes,
                              min_criteria, started_at, deadline_at)
  values ('speed', 'active', '사람 속도전', v_c, v_d, 1440, v_crit, now(), now() + interval '1 day')
  returning id into v_hs;
  insert into public.battle_participants (battle_id, user_id) values (v_hs, v_d);
  perform public.accept_submission(v_c, v_hs, format('%s/%s/p.jpg', v_hs, v_c), now());
  v_res := public.accept_submission(v_d, v_hs, format('%s/%s/p.jpg', v_hs, v_d), now());
  perform pg_temp.smoke_as(v_c); perform public.submit_judgment(v_hs, 'approve', null);
  perform pg_temp.smoke_as(v_d); perform public.submit_judgment(v_hs, 'approve', null);

  -- 품질전: 둘 다 승인 + 둘 다 c가 낫다 -> c 승 +3, d 패 -3.
  insert into public.battles (type, status, title, creator_id, opponent_id, duration_minutes,
                              min_criteria, superiority_criteria, started_at, deadline_at)
  values ('quality', 'active', '사람 품질전', v_c, v_d, 1440, v_crit, '["더 깔끔하다"]'::jsonb,
          now(), now() + interval '1 day')
  returning id into v_hq;
  insert into public.battle_participants (battle_id, user_id) values (v_hq, v_d);
  perform public.accept_submission(v_c, v_hq, format('%s/%s/p.jpg', v_hq, v_c), now());
  perform public.accept_submission(v_d, v_hq, format('%s/%s/p.jpg', v_hq, v_d), now());
  perform pg_temp.smoke_as(v_c); perform public.submit_judgment(v_hq, 'approve', v_c);
  perform pg_temp.smoke_as(v_d); perform public.submit_judgment(v_hq, 'approve', v_c);

  -- 불복 -> 잡 1(min_criteria, target = 불복당한 사람), judging 유지.
  insert into public.battles (type, status, title, creator_id, opponent_id, duration_minutes,
                              min_criteria, started_at, deadline_at)
  values ('speed', 'active', '사람 불복', v_c, v_d, 1440, v_crit, now(), now() + interval '1 day')
  returning id into v_hr;
  insert into public.battle_participants (battle_id, user_id) values (v_hr, v_d);
  perform public.accept_submission(v_c, v_hr, format('%s/%s/p.jpg', v_hr, v_c), now());
  perform public.accept_submission(v_d, v_hr, format('%s/%s/p.jpg', v_hr, v_d), now());
  perform pg_temp.smoke_as(v_d); perform public.submit_judgment(v_hr, 'reject', null);
  perform pg_temp.smoke_as(v_c); perform public.submit_judgment(v_hr, 'approve', null);

  v_actual := v_actual || jsonb_build_object(
    'human_open_status', v_res ->> 'battle_status',
    'human_speed', (select concat_ws('/', status, (winner_id = v_c)::text) from public.battles where id = v_hs),
    'human_speed_outcomes', (select string_agg(concat_ws(':', outcome, score_delta_applied::text), ','
                                               order by (user_id = v_c) desc)
                             from public.battle_participants where battle_id = v_hs),
    'human_quality_outcomes', (select string_agg(concat_ws(':', outcome, score_delta_applied::text), ','
                                                 order by (user_id = v_c) desc)
                               from public.battle_participants where battle_id = v_hq),
    'human_stats', (select string_agg(concat_ws(':', score::text, wins::text, losses::text, draws::text,
                                                solo_streak::text), ',' order by (user_id = v_c) desc)
                    from public.player_stats where user_id in (v_c, v_d)),
    'human_verdict_source', (select string_agg(distinct verdict_source, ',')
                             from public.battle_submissions where battle_id = v_hs),
    'human_reject', (select concat_ws('/', b.status,
                                      (select concat_ws(':', count(*)::text, max(kind), bool_and(target_id = v_c)::text)
                                       from public.ai_judgment_jobs j where j.battle_id = b.id))
                     from public.battles b where b.id = v_hr),
    'human_judge_deferred', pg_temp.smoke_hint(format('select public.submit_judgment(%L, %L, null)', v_hr, 'deferred'))
  );
  -- 혼자 도전은 judging이 될 수 없어 자기 사진을 판정하는 길이 없다(생성자 세션으로 두드린다).
  perform pg_temp.smoke_as(v_a);
  v_actual := v_actual || jsonb_build_object(
    'human_solo_judgment', pg_temp.smoke_hint(format('select public.submit_judgment(%L, %L, null)', v_s5, 'approve'))
  );

  -- -------------------------------------------------------------------------
  -- 26. Storage 업로드 정책 (사용자 롤로 실제 insert를 시도한다 — 통과하면 블록 안에서 되돌린다)
  -- -------------------------------------------------------------------------
  execute $f$
    create function pg_temp.smoke_upload(p_user uuid, p_name text) returns text language plpgsql as $b$
    begin
      perform set_config('request.jwt.claims',
        json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
      begin
        execute 'set local role authenticated';
        insert into storage.objects (bucket_id, name) values ('battle_evidence', p_name);
        execute 'reset role';
        raise exception 'smoke-upload-allowed';
      exception
        when insufficient_privilege then
          execute 'reset role';
          return 'denied';
        when others then
          execute 'reset role';
          if sqlerrm = 'smoke-upload-allowed' then return 'allowed'; end if;
          if sqlstate = '42501' then return 'denied'; end if;
          return 'error:' || sqlstate || ':' || sqlerrm;
      end;
    end $b$
  $f$;

  -- 사람 대결: 마감 전 허용, 마감 뒤 거부(변경 전과 같다).
  insert into public.battles (type, status, title, creator_id, opponent_id, duration_minutes,
                              min_criteria, started_at, deadline_at)
  values ('speed', 'active', '정책 사람', v_c, v_d, 30, v_crit, now(), now() + interval '30 minutes')
  returning id into v_id;
  insert into public.battle_participants (battle_id, user_id) values (v_id, v_d);
  v_text := pg_temp.smoke_upload(v_c, format('%s/%s/p.jpg', v_id, v_c));
  update public.battles set deadline_at = now() - interval '1 second' where id = v_id;
  v_text2 := pg_temp.smoke_upload(v_c, format('%s/%s/p.jpg', v_id, v_c));
  v_actual := v_actual || jsonb_build_object('storage_human', concat_ws('/', v_text, v_text2));

  -- 혼자 도전: 마감 전 허용 / 마감 뒤 유예 없음 거부 / 유예 안 허용 / 유예 뒤 거부 / 남의 폴더 거부.
  v_id := pg_temp.smoke_start(v_a, 30, '정책 혼자');
  v_text := pg_temp.smoke_upload(v_a, format('%s/%s/p.jpg', v_id, v_a));
  update public.battles set deadline_at = now() - interval '1 second' where id = v_id;
  v_text2 := pg_temp.smoke_upload(v_a, format('%s/%s/p.jpg', v_id, v_a));
  update public.solo_challenges set finish_count = 1, retry_deadline_at = now() + interval '3 minutes'
  where battle_id = v_id;
  v_actual := v_actual || jsonb_build_object(
    'storage_solo', concat_ws('/', v_text, v_text2,
      pg_temp.smoke_upload(v_a, format('%s/%s/q.jpg', v_id, v_a)),
      pg_temp.smoke_upload(v_h, format('%s/%s/q.jpg', v_id, v_h))));
  update public.solo_challenges set retry_deadline_at = now() - interval '1 second' where battle_id = v_id;
  v_actual := v_actual || jsonb_build_object(
    'storage_solo_grace_over', pg_temp.smoke_upload(v_a, format('%s/%s/r.jpg', v_id, v_a)));

  -- -------------------------------------------------------------------------
  -- 권한
  -- -------------------------------------------------------------------------
  v_actual := v_actual || jsonb_build_object(
    'perm_app_rpcs', concat_ws('/',
      has_function_privilege('authenticated', 'public.get_solo_setup()', 'execute')::text,
      has_function_privilege('authenticated', 'public.start_solo_challenge(uuid,integer)', 'execute')::text,
      has_function_privilege('authenticated', 'public.start_solo_replay(uuid,integer)', 'execute')::text,
      has_function_privilege('authenticated', 'public.settle_my_solo_challenges()', 'execute')::text),
    'perm_app_rpcs_anon', concat_ws('/',
      has_function_privilege('anon', 'public.get_solo_setup()', 'execute')::text,
      has_function_privilege('anon', 'public.start_solo_challenge(uuid,integer)', 'execute')::text,
      has_function_privilege('anon', 'public.start_solo_replay(uuid,integer)', 'execute')::text,
      has_function_privilege('anon', 'public.settle_my_solo_challenges()', 'execute')::text),
    'perm_internal_auth', concat_ws('/',
      has_function_privilege('authenticated', 'public.accept_solo_evidence(uuid,uuid,text,timestamptz,text)', 'execute')::text,
      has_function_privilege('authenticated', 'public.start_solo_row(uuid,text,jsonb,integer,uuid)', 'execute')::text,
      has_function_privilege('authenticated', 'public.settle_solo_challenge(uuid)', 'execute')::text,
      has_function_privilege('authenticated', 'public.finalize_solo_challenge(uuid,text)', 'execute')::text,
      has_function_privilege('authenticated', 'public.settle_due_solo_challenges()', 'execute')::text,
      has_function_privilege('authenticated', 'public.accept_submission(uuid,uuid,text,timestamptz)', 'execute')::text),
    'perm_service', concat_ws('/',
      has_function_privilege('service_role', 'public.accept_solo_evidence(uuid,uuid,text,timestamptz,text)', 'execute')::text,
      has_function_privilege('service_role', 'public.accept_submission(uuid,uuid,text,timestamptz)', 'execute')::text),
    'gate_jobs_total_delta', ((select count(*) from public.ai_judgment_jobs) - v_base_jobs >= 0)::text,
    'gate_a_counters', (select concat_ws('/', wins::text, losses::text, draws::text)
                        from public.player_stats where user_id = v_a)
  );

  v_expected := jsonb_build_object(
    'start_setup', '2/2/0/300/300/2',
    'start_new_shape', 'speed/active/true/true/true/true/30/1',
    'start_new_copied', '설거지/true',
    'start_new_deadline', 'true',
    'start_new_window', 'true',
    'start_new_solo_row', 'true/0/null/null/true',
    'start_new_participants', '1/true',
    'start_new_check_consumed', 'true',
    'start_new_outbox', '0',
    'start_new_jobs', '0',
    'start_new_cache_delta', '0',
    'start_new_short_window', 'true',
    'start_consent_new', 'CONSENT_REQUIRED',
    'start_consent_replay', 'CONSENT_REQUIRED',
    'start_consent_setup', 'accepted',
    'limit_left_after_two', '0',
    'limit_third_new', 'SOLO_DAILY_LIMIT',
    'limit_third_replay', 'SOLO_DAILY_LIMIT',
    'limit_check_alive', 'true',
    'limit_voided_returned', 'true',
    'limit_used_after_void', '2',
    'limit_kst_boundary', '1',
    'duration_zero', 'SOLO_DURATION_INVALID',
    'duration_over', 'SOLO_DURATION_INVALID',
    'duration_null', 'SOLO_DURATION_INVALID',
    'duration_one', '1',
    'duration_max', '10080',
    'start_photo_result', 'start/active',
    'start_photo_row', 'photo/true/true/true/0',
    'start_photo_jobs', '0',
    'start_photo_submissions', '0',
    'start_photo_again', 'START_ALREADY_PROVEN',
    'start_photo_before_start', 'CAPTURED_BEFORE_START',
    'start_photo_mismatch', 'CAPTURE_TIME_MISMATCH',
    'start_photo_null_capture', 'msg:촬영 시각이 필요합니다.',
    'start_photo_forged_path', 'msg:사진 경로가 올바르지 않습니다.',
    'start_photo_other_user', 'msg:이 혼자 도전을 건 사람이 아닙니다.',
    'start_photo_bad_kind', 'BAD_REQUEST',
    'start_photo_window_closed', 'START_WINDOW_CLOSED',
    'start_photo_window_closed_finish', 'START_WINDOW_CLOSED'
  ) || jsonb_build_object(
    'finish_in_window_result', 'finish/active/true',
    'finish_in_window_row', 'finish/1/true',
    'finish_in_window_jobs', '1/min_criteria/true',
    'finish_in_window_has_submitted', 'true',
    'kept_record_result', 'finished',
    'kept_shape', 'finished/true/kept/true/true',
    'kept_participant', 'null/1',
    'kept_streak_delta', '1',
    'kept_submission', 'true/ai/true',
    'kept_jobs', '0',
    'kept_notify', '1/finished/true/kept/1/true',
    'retry_kept_first', 'active',
    'retry_kept_after_first', 'active/1/true',
    'retry_kept_replaced', 'true',
    'retry_kept_second_row', '2/true/true',
    'retry_kept_final', 'finished/kept/1',
    'below_twice', 'finished/finished/below_criteria/2/-1',
    'below_third_submit', 'SUBMISSION_LOCKED',
    'below_deadline', 'finished/below_criteria/true',
    'below_attempt_guard', 'SOLO_NO_ATTEMPTS_LEFT',
    'judging_lock', 'SOLO_JUDGING',
    'judging_lock_start', 'START_ALREADY_PROVEN',
    'late_verdict_before', 'active',
    'late_verdict_after', 'finished/kept',
    'grace_a_granted', 'active/active/true/true',
    'grace_a_resubmit', 'accepted',
    'grace_i_daily', 'true',
    'grace_a_kept', 'finished/kept/1/1',
    'grace_f_start', 'DEADLINE_PASSED',
    'grace_g_after', 'DEADLINE_PASSED',
    'grace_b_below', 'finished/below_criteria',
    'grace_b_streak', '0',
    'grace_c', 'active/true/true',
    'grace_d', 'active/true',
    'grace_e', 'finished/below_criteria/true',
    'grace_h', 'finished/forfeit/true',
    'not_started', 'finished/not_started/-1',
    'not_started_jobs', '0',
    'deadline_passed', 'finished/deadline_passed',
    'settle_my_count_positive', 'true'
  ) || jsonb_build_object(
    'void_result', 'voided',
    'void_shape', 'voided/null/true/null',
    'void_stats_same', 'true',
    'void_notify', '1/voided',
    'void_jobs', '0',
    'forfeit_shape', 'finished/forfeit/true/true',
    'forfeit_notify', '0',
    'forfeit_streak', '0',
    'forfeit_judging', 'forfeit/0',
    'forfeit_after_window', 'SOLO_ALREADY_SETTLED',
    'forfeit_after_window_settled', 'not_started',
    'forfeit_other_user', 'msg:이 대결의 참가자가 아닙니다.',
    'streak_sequence', '1/2/0/0/1',
    'streak_idle', '1',
    -- 10점 시작: +1 +1 -1 (무효 0) +1 = 12, 승/패/무는 그대로
    'streak_counters', '12/0/0/0',
    'floor', 'not_started/0/0',
    'floor_notify_body_delta', '0',
    'replay_same_words', 'true',
    'replay_of', 'true/true/true',
    'replay_shape', 'active/true/45/true',
    'replay_checks_delta', '0',
    'replay_calls_delta', '0',
    'replay_cache_delta', '0',
    'replay_active', 'SOLO_REPLAY_INVALID',
    'replay_other', 'SOLO_REPLAY_INVALID',
    'replay_human', 'SOLO_REPLAY_INVALID',
    'replay_missing', 'SOLO_REPLAY_INVALID',
    'replay_duration', 'SOLO_DURATION_INVALID',
    'withdraw_impact', '1/0/2/4/3',
    'withdraw_impact_kinds', 'battle,solo,solo',
    'withdraw_result', '1/0/2',
    'withdraw_solos', 'finished:forfeit,finished:forfeit',
    'withdraw_human', 'finished/true',
    'withdraw_streak', '0',
    'withdraw_replay_blocked', 'CONSENT_REQUIRED',
    'withdraw_record_kept', '2',
    'withdraw_replay_after_consent', 'accepted',
    'delete_shape', 'cancelled/null/true',
    'delete_jobs', '0',
    'delete_stats', '0'
  ) || jsonb_build_object(
    'delete_notify', '0',
    'reminder_counts', '0/1/0/1/0',
    'wrong_path_accept_submission', 'SOLO_WRONG_PATH',
    'wrong_path_start_reused', 'SOLO_START_PHOTO_REUSED',
    'wrong_path_human_to_solo', 'SOLO_WRONG_PATH',
    'rls_other_solo', '0/0',
    'rls_own_solo', '1',
    'rls_card_keys', 'deleted,display_name,draws,losses,score,user_id,wins',
    'bot_gone_functions', 'true',
    'bot_gone_cron', '0/1',
    'bot_gone_m3', case when not v_m3 then 'skipped(M3 전)' else 'true/0/NO/0' end,
    'human_open_status', 'judging',
    'human_speed', 'finished/true',
    'human_speed_outcomes', 'win:3,completed_loss:-1',
    'human_quality_outcomes', 'win:3,loss:-3',
    -- c: 10 +3(19절 철회로 v_g가 포기한 대결) +3(속도전) +3(품질전) = 19, 불복 대결은 judging.
    -- d: 10 -1 -3 = 6. 연속 지킴은 사람 대결과 무관하게 0.
    'human_stats', '19:3:0:0:0,6:0:2:0:0',
    'human_verdict_source', 'opponent',
    'human_reject', 'judging/1:min_criteria:true',
    'human_judge_deferred', 'msg:판정 값이 올바르지 않습니다.',
    'human_solo_judgment', 'JUDGING_NOT_OPEN',
    'storage_human', 'allowed/denied',
    'storage_solo', 'allowed/denied/allowed/denied',
    'storage_solo_grace_over', 'denied',
    'perm_app_rpcs', 'true/true/true/true',
    'perm_app_rpcs_anon', 'false/false/false/false',
    'perm_internal_auth', 'false/false/false/false/false/false',
    'perm_service', 'true/true',
    'gate_jobs_total_delta', 'true',
    'gate_a_counters', '0/0/0'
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
