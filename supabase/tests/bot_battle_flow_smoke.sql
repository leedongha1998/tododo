-- 연습 대결 전체 흐름 스모크 (bot-battle-judged B·C단계).
--
-- 로컬에 Docker가 없어 원격 DB에 직접 돌린다:
--   supabase db query --linked -f supabase/tests/bot_battle_flow_smoke.sql
--
-- 마지막에 일부러 예외를 던져 트랜잭션 전체를 롤백하므로 실제 데이터는 남지 않는다. 결과:
--   SMOKE RESULT ok=true                    -> 통과
--   SMOKE RESULT ok=false FAILURES: ...     -> 어긋난 항목(기대값/실제값)
--
-- ** B 직후와 C 직후 둘 다에서 통과한다. ** C가 지우는 것을 보는 두 키(perm_topics_table·
-- reveal_battle_bot_cols)는 기대값을 `to_regclass('public.bot_battle_topics')`로 갈라 잡는다
-- (2026-11-27 reviewer 경고 1 — "원래 실패하는 둘"을 사람이 기억하는 상태를 만들지 않는다).
--
-- ** 이 파일은 2026-11-27에 다시 썼다. ** 앞 판(bot-battle)은 "운영자 주제 묶음 + 자동 승인"을
-- 고정했는데 그 둘이 사라졌다(T9·T1). 지금 고정하는 것은 ** 판정이 있다는 것 ** 이다.
--
-- ## 전제가 되는 함정 넷 (앞 판에서 비싸게 배운 것)
--   1. ** 같은 트랜잭션에서는 now()가 고정이다. ** "시간이 흘렀다"는 행의 시각을 과거로 미는
--      방식으로 흉내 낸다(봇의 submitted_at을 당겨 t_bot 경과를, 내 submitted_at을 더 당겨
--      "봇보다 먼저 냈다"를). pg_sleep으로는 차이가 생기지 않는다.
--   2. ** 예외를 잡는 블록은 그 안의 DB 변경을 되돌린다 ** (서브트랜잭션). 그래서 "거부되는지"를
--      보려고 감싼 호출은 거부 전에 한 일까지 함께 사라진다.
--   3. ** 정산 호출을 jsonb_build_object 밖으로 뺀다. ** 같은 statement 안에 두면 뒤따르는 읽기가
--      statement 시작 시점 스냅샷을 보아 정산 **전** 상태를 읽는다(2026-11-24에 두 키가 그렇게
--      어긋났다).
--   4. ** 하루 상한이 2회다. ** 한 사용자로 여러 판을 치러야 하므로, 시작한 판은 바로
--      started_at을 어제로 밀어 그날의 계수에서 뺀다(limit_* 절만 예외 — 거기서 계수를 본다).
--
-- ## 확인하는 것 (design.md §10.1의 1~12·18~27과 1:1)
--   start_self_*      1. 시작 1판의 모양: active·speed·bot_judge=self·마감 = 시작+10분,
--                        제목·기준 복사, 참가자 2행, 사진 없는 봇 제출 행(t_bot 300~510초·마감 전),
--                        알림 0행
--   start_self_default_* 2. 기준을 null/[]/공백으로 주면 서버의 기본 문장 한 줄이 들어간다
--   start_self_invalid_* 3. 빈 제목·공백·61자·6줄·101자 거부 + 거부가 행을 남기지 않는다
--   start_ai_*        4. 증서로 시작하면 bot_judge=ai, 증서가 소비되고 재사용은 거부된다
--                        (ⓐ의 **판정 흐름**은 덩어리 3 — 아래 "다루지 않는 것")
--   limit_*           5. 하루 2회를 두 길이 합쳐서 쓴다 / KST 경계 초기화 / 포기 미반환 / voided 반환
--   self_win_*        6. 통과 + t_bot 전 -> 승 +1, 승/패 카운터는 그대로, 잡 0행
--   reveal_*          22. t_bot 전 1행(내 것만) / 종결 후 2행 / battles에 t_bot 칸이 없다
--   self_cl_*         7. 통과 + t_bot 뒤 -> 완료한 패배 -1 (그 트랜잭션에서 종결)
--   self_fail_*       8. 미달 -> 패배 -1, verdict_source='self', ** 잡 0행 ** (ⓑ에 AI가 없다)
--   self_none_*       9. 미제출 + 마감 -> 패배 -1
--   self_required_*  10. 판정 없이 제출하면 거부된다(= "판정되지 않은 제출"이 만들어지지 않는다)
--   self_forbidden_* 11. 사람 대결·AI 판정에 자기 판정을 넣으면 거부된다(가장 위험한 전파)
--   replace_*        12. 미달 -> 다시 찍어 통과(제출 시각 갱신) / t_bot 뒤 교체는 잠김
--   forfeit_*        18. 포기 -> 봇 승, forfeit -1, 잡 0행, 봇에게 알림 0행
--   wall_*           19. 연습 대결에 submit_judgment는 BOT_NO_JUDGMENT로 막힌다(새 벽)
--   safety_*         20. 판정 기한 경과 자동 승인이 ** 내 결론을 덮지 않는다 ** (아래 주의)
--   defense_*        21. 결론 없는 ⓑ 제출을 만들어 두면 창이 열릴 때 false로 적히고 종결된다
--   consent_*        23. 동의 0행으로 ⓑ 전 과정 통과, ⓐ 시작은 CONSENT_REQUIRED,
--                        철회가 ** ⓐ만 ** 포기 처리하고 개수·제목이 ⓑ를 세지 않는다
--   delete_*         24. 탈퇴 -> 진행 중 연습이 승자 없이 cancelled, 점수 변동 0
--   expose_*         25. get_player_card(봇) 거부, 모집 목록에 봇·연습 0건
--   perm_*           26. anon은 시작 RPC를 부를 수 없다 / 주제 테이블이 사라졌다
--   human_*          27. 사람 대결 회귀: +3/-1, 전적 카운터, verdict_source='opponent',
--                        불복이 잡을 만드는 조건 그대로, ** 'deferred'는 사람이 넣을 수 없다 **
--   schema_*         A단계 제약 셋이 잘못된 값을 거부한다
--   gate_*           ⓑ가 AI와 닿는 테이블에 행을 남기지 않는다
--
-- ## safety_*의 기대가 design §10.1-20의 문장과 다르다 (의도된 차이)
-- 그 문장("판정 행 없이 judging에 세우고 기한을 넘기면 ⓑ가 통과되지 않는다")은
-- close_expired_judging_windows의 코드와 어긋난다 — 그 함수는 **빠진 판정 행을 넣으면서** 상대
-- 제출을 meets_criteria=true로 만든다. 지켜 주는 것은 그 함수가 아니라
-- ** open_judging_window가 봇의 deferred 행을 같은 트랜잭션에 함께 넣는 것 ** 이다(그래서
-- on conflict do nothing이 걸려 if found가 거짓이 된다). 그래서 이 절은 **도달 가능한 상태**를
-- 본다: 판정 행이 있는 ⓑ가 judging에 남아 기한을 넘겨도 내 미달 결론이 통과로 바뀌지 않는다.
--
--   ai_pending_*     13. ** ⓐ는 판정 창에 머물고 재판정 잡이 딱 1건 생긴다 **(resolve_battle의
--                        새 조건식 자체의 회귀 — 틀려서 잡이 생기지 않으면 ⓐ가 judging에 영구히
--                        갇힌다). resolve_battle을 다시 불러도 1건(멱등)
--   ai_none_*        17. ⓐ 미제출 + 마감 -> 패배 -1, ** 잡 0행 **(판정 호출 0회)
--
-- ## 이 파일이 다루지 않는 것 (덩어리 3에서 더한다)
--   ** 14~16번만 빠진다 **(ai_pass·ai_fail / ai_once / ai_void): 그 셋은
--   record_min_criteria_verdict로 AI 결과를 적어야 하고 그 함수가 **임대 토큰**을 요구하므로
--   claim_ai_judgment까지 끌고 와야 한다(기존 ai_rejudgment_smoke.sql의 모양을 따른다).
--   ** 13·17은 토큰이 필요 없어 이번에 넣었다 ** — 2026-11-27 reviewer 차단 2가 그 구분을 짚었다
--   (앞 판 주석은 13~17을 뭉뚱그려 "토큰이 필요하다"고 적어 틀렸다).
do $$
declare
  v_bot uuid := public.bot_user_id();
  v_a uuid := gen_random_uuid();   -- 동의한 사용자(ⓑ 대부분의 경로)
  v_b uuid := gen_random_uuid();   -- 동의하지 않은 사용자
  v_c uuid := gen_random_uuid();   -- 사람 대결 회귀 - 생성자
  v_d uuid := gen_random_uuid();   -- 사람 대결 회귀 - 참가자
  v_e uuid := gen_random_uuid();   -- 탈퇴 사용자
  v_f uuid := gen_random_uuid();   -- 하루 2회 계수 전용(다른 절의 밀기에 영향받지 않게 분리)
  v_g uuid := gen_random_uuid();   -- 철회 범위 전용(ⓑ와 ⓐ를 함께 들고 있어야 한다)

  v_title text := '설거지하기';
  v_crit jsonb := '["싱크대 안에 씻지 않은 그릇이나 컵이 보이지 않는다", "싱크대 바닥에 음식물 찌꺼기가 남아 있지 않다"]'::jsonb;

  v_b_win uuid;       -- ⓑ2 승
  v_b_cl uuid;        -- ⓑ3 완료한 패배
  v_b_fail uuid;      -- ⓑ4 기준 미달 패배
  v_b_none uuid;      -- ⓑ1 미제출
  v_b_rep uuid;       -- T17 교체
  v_b_req uuid;       -- 판정 없는 제출 거부
  v_b_fbd uuid;       -- 자기 판정 금지(사람 대결)
  v_b_ai uuid;        -- ⓐ 시작 모양 + 13번(판정 창에 머물고 잡 1건)
  v_b_ai_none uuid;   -- ⓐ 17번(미제출 + 마감)
  v_b_def uuid;       -- §1.5 방어선
  v_b_safe uuid;      -- 판정 기한 경과 안전망
  v_b_wall uuid;      -- submit_judgment 벽
  v_b_fft uuid;       -- 포기
  v_b_nc uuid;        -- 동의 없는 사용자의 ⓑ
  v_b_del uuid;       -- 탈퇴로 취소되는 판
  v_g_self uuid;      -- 철회: 그대로 남는 ⓑ
  v_g_ai uuid;        -- 철회: 포기되는 ⓐ
  v_h uuid;           -- 사람 대결(상호 승인)
  v_h_ai uuid;        -- 사람 대결(불복 -> 잡 생성)
  v_f_1 uuid;
  v_f_2 uuid;

  v_check_ai uuid;
  v_check_q uuid;        -- 품질전 증서(ⓐ는 speed 증서만 받는다)
  v_check_none uuid;     -- 17번용
  v_check_limit uuid;
  v_check_g uuid;
  v_check_consent uuid;

  -- C단계가 적용됐는지. 이 파일은 B 직후와 C 직후 둘 다에서 통과해야 하므로, C가 지우는 것을 보는
  -- 두 키의 기대값을 이 값으로 갈라 잡는다(reviewer 경고 1).
  v_topics_gone boolean := to_regclass('public.bot_battle_topics') is null;

  v_base_cache integer;
  v_base_jobs integer;
  v_setup jsonb;
  v_accept jsonb;
  v_impact jsonb;
  v_withdraw jsonb;
  v_default_line text;
  v_ratio_ok boolean := true;
  v_settle_one text;
  v_settle_exp integer;
  v_closed integer;
  v_reveal_before integer := -1;
  v_reveal_after integer := -1;
  v_reveal_judge text := '(못 읽음)';
  v_hint text;
  v_rep_at timestamptz;

  v_err_title_empty text := '(거부되지 않음)';
  v_err_title_blank text := '(거부되지 않음)';
  v_err_title_long text := '(거부되지 않음)';
  v_err_crit_rows text := '(거부되지 않음)';
  v_err_crit_long text := '(거부되지 않음)';
  v_err_reuse text := '(거부되지 않음)';
  v_err_quality text := '(거부되지 않음)';
  v_err_required text := '(거부되지 않음)';
  v_err_fbd_human text := '(거부되지 않음)';
  v_err_fbd_ai text := '(거부되지 않음)';
  v_err_locked text := '(거부되지 않음)';
  v_err_limit_self text := '(거부되지 않음)';
  v_err_limit_ai text := '(거부되지 않음)';
  v_err_consent_ai text := '(거부되지 않음)';
  v_err_wall_judging text := '(거부되지 않음)';
  v_err_wall_finished text := '(거부되지 않음)';
  v_err_deferred text := '(거부되지 않음)';
  v_err_card text := '(거부되지 않음)';
  v_err_perm_anon text := '(거부되지 않음)';
  v_err_judge_bad text := '(거부되지 않음)';
  v_err_source_bad text := '(거부되지 않음)';
  v_err_verdict_bad text := '(거부되지 않음)';
  v_err_pair_null text := '(거부되지 않음)';
  v_err_pair_human text := '(거부되지 않음)';

  v_recruit_bot integer := -1;

  v_actual jsonb := '{}'::jsonb;
  v_expected jsonb;
  v_diff text;
begin
  -- -------------------------------------------------------------------------
  -- 0. 기준선 + 사용자 일곱. 사용자 칸이 없는 두 테이블은 전체 수의 변화로 본다.
  -- -------------------------------------------------------------------------
  select count(*) into v_base_cache from public.criteria_cache;
  select count(*) into v_base_jobs from public.ai_judgment_jobs;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values
    (v_a, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
     'judged-smoke-a@example.invalid', '{"full_name":"판정스모크A"}'::jsonb, now(), now()),
    (v_b, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
     'judged-smoke-b@example.invalid', '{"full_name":"판정스모크B"}'::jsonb, now(), now()),
    (v_c, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
     'judged-smoke-c@example.invalid', '{"full_name":"판정스모크C"}'::jsonb, now(), now()),
    (v_d, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
     'judged-smoke-d@example.invalid', '{"full_name":"판정스모크D"}'::jsonb, now(), now()),
    (v_e, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
     'judged-smoke-e@example.invalid', '{"full_name":"판정스모크E"}'::jsonb, now(), now()),
    (v_f, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
     'judged-smoke-f@example.invalid', '{"full_name":"판정스모크F"}'::jsonb, now(), now()),
    (v_g, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
     'judged-smoke-g@example.invalid', '{"full_name":"판정스모크G"}'::jsonb, now(), now());

  -- 하한 0에 걸려 점수 변화가 가려지지 않게 10점에서 시작한다(v_b만 0점에서 +1을 본다).
  update public.player_stats set score = 10 where user_id in (v_a, v_c, v_d, v_e, v_f, v_g);

  perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
  perform public.give_ai_consent('2026-09-14');
  perform set_config('request.jwt.claims', json_build_object('sub', v_c, 'role', 'authenticated')::text, true);
  perform public.give_ai_consent('2026-09-14');
  perform set_config('request.jwt.claims', json_build_object('sub', v_d, 'role', 'authenticated')::text, true);
  perform public.give_ai_consent('2026-09-14');
  perform set_config('request.jwt.claims', json_build_object('sub', v_e, 'role', 'authenticated')::text, true);
  perform public.give_ai_consent('2026-09-14');
  perform set_config('request.jwt.claims', json_build_object('sub', v_f, 'role', 'authenticated')::text, true);
  perform public.give_ai_consent('2026-09-14');
  perform set_config('request.jwt.claims', json_build_object('sub', v_g, 'role', 'authenticated')::text, true);
  perform public.give_ai_consent('2026-09-14');
  -- v_b는 동의하지 않는다(아래 consent_* 항목).

  -- -------------------------------------------------------------------------
  -- 1. 시작 모양 (내가 판정) + 시작 화면이 받는 값
  -- -------------------------------------------------------------------------
  perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);

  v_setup := public.get_bot_battle_setup();
  v_default_line := (v_setup -> 'default_criteria' ->> 0);

  v_b_win := public.start_bot_battle_self(v_title, v_crit);

  -- t_bot 검사는 **행을 만지기 전에** 한다(아래에서 started_at·submitted_at을 민다).
  -- 10분 고정이므로 구간은 300~510초다.
  select bool_and(
           extract(epoch from (s.submitted_at - b.started_at)) >= 300
       and extract(epoch from (s.submitted_at - b.started_at)) <= 510
       and s.submitted_at < b.deadline_at
       and s.object_path is null
       and s.captured_at is null)
  into v_ratio_ok
  from public.battles b
  join public.battle_submissions s on s.battle_id = b.id and s.user_id = v_bot
  where b.id = v_b_win;

  v_actual := v_actual || jsonb_build_object(
    'start_setup_limit', (v_setup ->> 'daily_limit'),
    'start_setup_left', (v_setup ->> 'daily_left'),
    'start_setup_default_rows', jsonb_array_length(v_setup -> 'default_criteria')::text,
    'start_self_shape', (select concat_ws('/', b.type, b.status, b.bot_judge, b.is_bot::text,
                                          (b.opponent_id = v_bot)::text, b.duration_minutes::text)
                         from public.battles b where b.id = v_b_win),
    'start_self_copied', (select concat_ws('/', b.title, (b.min_criteria = v_crit)::text,
                                           (b.superiority_criteria is null)::text,
                                           b.criteria_version::text)
                          from public.battles b where b.id = v_b_win),
    'start_self_deadline', (select (b.deadline_at = b.started_at + interval '10 minutes')::text
                            from public.battles b where b.id = v_b_win),
    'start_self_participants', (select count(*)::text from public.battle_participants
                                where battle_id = v_b_win),
    'start_self_bot_row', (select concat_ws('/', count(*)::text,
                                            bool_and(object_path is null)::text,
                                            bool_and(captured_at is null)::text)
                           from public.battle_submissions
                           where battle_id = v_b_win and user_id = v_bot),
    -- 봇의 has_submitted는 판정 창이 열릴 때까지 거짓이다(t_bot이 새면 공개 범위가 깨진다).
    'start_self_bot_flag', (select has_submitted::text from public.battle_participants
                            where battle_id = v_b_win and user_id = v_bot),
    'start_self_notify', (select count(*)::text from public.notification_outbox
                          where battle_id = v_b_win),
    'tbot_ratio_ok', v_ratio_ok::text
  );

  -- 함정 4: 시작한 판은 바로 어제로 밀어 그날의 계수를 비운다(마감은 그대로 미래에 둔다).
  update public.battles set started_at = started_at - interval '1 day' where id = v_b_win;

  -- -------------------------------------------------------------------------
  -- 2. 기준은 선택 입력이다 — 비우면 서버의 기본 문장 한 줄
  -- -------------------------------------------------------------------------
  -- 세 가지 "비움"을 모두 같은 결과로 본다: null / 빈 배열 / 공백만 있는 줄.
  v_b_rep := public.start_bot_battle_self('기준 없이 연습', null);
  v_b_fail := public.start_bot_battle_self('기준 빈 배열', '[]'::jsonb);
  update public.battles set started_at = started_at - interval '1 day'
  where id in (v_b_rep, v_b_fail);

  v_b_none := public.start_bot_battle_self('기준 공백만', '["  ", ""]'::jsonb);
  update public.battles set started_at = started_at - interval '1 day' where id = v_b_none;

  v_actual := v_actual || jsonb_build_object(
    'start_self_default_null', (select (min_criteria = public.bot_self_criteria_default())::text
                                from public.battles where id = v_b_rep),
    'start_self_default_empty', (select (min_criteria = public.bot_self_criteria_default())::text
                                 from public.battles where id = v_b_fail),
    'start_self_default_blank', (select (min_criteria = public.bot_self_criteria_default())::text
                                 from public.battles where id = v_b_none),
    'start_self_default_rows', (select jsonb_array_length(min_criteria)::text
                                from public.battles where id = v_b_none),
    -- 앱이 그 문장을 들고 있지 않다는 것의 짝: 시작 화면이 받은 값과 실제 들어간 값이 같다.
    'start_self_default_same', (select (min_criteria ->> 0 = v_default_line)::text
                                from public.battles where id = v_b_none)
  );

  -- -------------------------------------------------------------------------
  -- 3. 제목·기준 거부. ** 거부는 행을 남기지 않는다. **
  -- -------------------------------------------------------------------------
  begin
    perform public.start_bot_battle_self('', null);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_title_empty := coalesce(v_hint, '(힌트 없음)');
  end;

  begin
    perform public.start_bot_battle_self('   ', null);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_title_blank := coalesce(v_hint, '(힌트 없음)');
  end;

  begin
    perform public.start_bot_battle_self(repeat('가', 61), null);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_title_long := coalesce(v_hint, '(힌트 없음)');
  end;

  begin
    perform public.start_bot_battle_self('여섯 줄', '["1","2","3","4","5","6"]'::jsonb);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_crit_rows := coalesce(v_hint, '(힌트 없음)');
  end;

  begin
    perform public.start_bot_battle_self('백한자', jsonb_build_array(repeat('가', 101)));
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_crit_long := coalesce(v_hint, '(힌트 없음)');
  end;

  -- ** "거부가 행을 남기지 않았다"를 여기서 세지 않는다. ** 위 호출들은 전부 begin … exception
  -- 블록(서브트랜잭션) 안에 있어, 구현이 거부 전에 행을 남겼더라도 블록을 빠져나올 때 되돌아간다 —
  -- 즉 무엇을 세도 0이 나오는 공허한 단언이다(이 파일 머리 "함정 2"가 그 성질을 적어 두었다).
  -- 한 트랜잭션 안에서는 독립 증거를 만들 수 없으므로 키를 두지 않고, 거부 자체는 아래 힌트 키가
  -- 본다(2026-11-27 reviewer 경고 4).
  v_actual := v_actual || jsonb_build_object(
    'start_self_invalid_empty', v_err_title_empty,
    'start_self_invalid_blank', v_err_title_blank,
    'start_self_invalid_long', v_err_title_long,
    'start_self_invalid_rows', v_err_crit_rows,
    'start_self_invalid_item', v_err_crit_long
  );

  -- -------------------------------------------------------------------------
  -- 4. AI 판정으로 시작 (증서 -> bot_judge='ai'). ** 판정 흐름은 덩어리 3이다. **
  -- -------------------------------------------------------------------------
  -- 증서는 battle-criteria가 만드는 행이다. 여기서는 그 함수를 부르지 않고(Gemini를 쓰지 않는다)
  -- 같은 모양의 행을 직접 넣어 start_bot_battle_ai의 계약만 본다.
  insert into public.criteria_checks (user_id, action, title, type, min_criteria, provable)
  values (v_a, 'generate', '책상 정리하기', 'speed',
          '["책상 위 물건이 치워져 상판이 드러나 있다"]'::jsonb, true)
  returning id into v_check_ai;

  v_b_ai := public.start_bot_battle_ai(v_check_ai);

  begin
    perform public.start_bot_battle_ai(v_check_ai);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_reuse := coalesce(v_hint, '(힌트 없음)');
  end;

  -- ** 품질전 증서는 받지 않는다 ** (`type <> 'speed'` — create_battle에 없는 이 함수만의 조건이고,
  -- 뚫리면 다른 제약이 잡아 주지 않는다: start_bot_battle_row가 type에 'speed'를 박고
  -- superiority_criteria를 null로 넣으므로 battles의 두 제약이 모두 통과해, 품질전용 최소 기준이
  -- 속도전 연습에 들어가고 우열 기준은 조용히 버려진다 — reviewer 경고 2).
  insert into public.criteria_checks (
    user_id, action, title, type, min_criteria, superiority_criteria, provable
  )
  values (v_a, 'generate', '품질 증서', 'quality',
          '["보인다"]'::jsonb, '["더 깔끔하다"]'::jsonb, true)
  returning id into v_check_q;

  begin
    perform public.start_bot_battle_ai(v_check_q);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_quality := coalesce(v_hint, '(힌트 없음)');
  end;

  v_actual := v_actual || jsonb_build_object(
    'start_ai_shape', (select concat_ws('/', b.type, b.status, b.bot_judge, b.is_bot::text,
                                        b.duration_minutes::text)
                       from public.battles b where b.id = v_b_ai),
    'start_ai_copied', (select concat_ws('/', b.title, (b.min_criteria = c.min_criteria)::text)
                        from public.battles b, public.criteria_checks c
                        where b.id = v_b_ai and c.id = v_check_ai),
    'start_ai_consumed', (select (consumed_at is not null)::text
                          from public.criteria_checks where id = v_check_ai),
    'start_ai_reuse', v_err_reuse,
    'start_ai_quality', v_err_quality,
    -- 판정 창이 열리기 전에는 잡이 없다(ⓐ의 판정은 그 창에서 한 번 돈다).
    'start_ai_jobs', (select count(*)::text from public.ai_judgment_jobs where battle_id = v_b_ai)
  );

  -- 아래 13·17번이 이 판을 쓴다. 그날의 계수만 비워 둔다(함정 4).
  update public.battles set started_at = started_at - interval '1 day' where id = v_b_ai;

  -- -------------------------------------------------------------------------
  -- 5. 하루 2회를 두 길이 합쳐서 쓴다 (v_f 전용 — 이 절만 started_at을 밀지 않는다)
  -- -------------------------------------------------------------------------
  perform set_config('request.jwt.claims', json_build_object('sub', v_f, 'role', 'authenticated')::text, true);

  insert into public.criteria_checks (user_id, action, title, type, min_criteria, provable)
  values (v_f, 'generate', '한도 시험', 'speed', '["보인다"]'::jsonb, true)
  returning id into v_check_limit;

  v_f_1 := public.start_bot_battle_self('한도 1', null);
  v_f_2 := public.start_bot_battle_self('한도 2', null);

  -- 세 번째는 ** 두 함수 모두 ** 거부한다(각각 2회가 아니다).
  begin
    perform public.start_bot_battle_self('한도 3', null);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_limit_self := coalesce(v_hint, '(힌트 없음)');
  end;

  begin
    perform public.start_bot_battle_ai(v_check_limit);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_limit_ai := coalesce(v_hint, '(힌트 없음)');
  end;

  v_actual := v_actual || jsonb_build_object(
    'limit_value', public.bot_daily_battle_limit()::text,
    'limit_used_2', public.bot_daily_battles_used(v_f)::text,
    'limit_third_self', v_err_limit_self,
    'limit_third_ai', v_err_limit_ai,
    -- 한도에 걸린 ⓐ 시도는 증서를 소비하지 않는다(자정 뒤에 쓸 수 있다 — 증서는 24시간 유효).
    -- 위 블록이 롤백되므로 이 값은 약한 증거다(강한 증거는 공통 몸통의 검사 순서다).
    'limit_check_alive', (select (consumed_at is null)::text
                          from public.criteria_checks where id = v_check_limit)
  );

  -- 포기는 횟수를 돌려주지 않는다(마음에 안 들면 포기하고 다시가 무한이 된다).
  perform public.forfeit_battle(v_f_1);
  v_actual := v_actual || jsonb_build_object(
    'limit_after_forfeit', public.bot_daily_battles_used(v_f)::text
  );

  -- voided는 돌려준다(T13 — 사용자 잘못이 아니다). 상태만 바꿔 계수를 본다.
  update public.battles set status = 'voided' where id = v_f_2;
  v_actual := v_actual || jsonb_build_object(
    'limit_after_voided', public.bot_daily_battles_used(v_f)::text
  );

  -- KST 경계: 어제 시작한 판은 그날의 계수에서 빠진다.
  update public.battles set started_at = started_at - interval '1 day' where id = v_f_1;
  v_actual := v_actual || jsonb_build_object(
    'limit_after_midnight', public.bot_daily_battles_used(v_f)::text
  );

  -- -------------------------------------------------------------------------
  -- 6. ⓑ2 승리: 통과 + 봇보다 이른 제출  /  22. 공개 범위
  -- -------------------------------------------------------------------------
  perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);

  -- 판정은 제출의 인자다 — 제출과 판정이 한 트랜잭션이라 "판정되지 않은 제출"이 존재할 수 없다.
  v_accept := public.accept_submission(
    v_a, v_b_win, v_b_win::text || '/' || v_a::text || '/p.jpg', now(), true);

  v_actual := v_actual || jsonb_build_object(
    -- 봇이 아직 공개되지 않았으므로 창은 열리지 않는다(교체가 살아 있다).
    'self_win_accept_opened', (v_accept ->> 'judging_opened'),
    'self_win_accept_status', (v_accept ->> 'battle_status'),
    'self_win_row', (select concat_ws('/', meets_criteria::text, verdict_source,
                                      (reason is null)::text)
                     from public.battle_submissions
                     where battle_id = v_b_win and user_id = v_a)
  );

  -- 공개 범위: t_bot 전에는 내 행만 보인다(봇 행은 서버가 내주지 않는다).
  begin
    execute 'set local role authenticated';
    select count(*) into v_reveal_before from public.battle_submissions where battle_id = v_b_win;
    select bot_judge into v_reveal_judge from public.battles where id = v_b_win;
    execute 'reset role';
  exception when others then
    execute 'reset role';
    v_reveal_before := -1;
  end;
  execute 'reset role';

  -- 시간이 흘렀다: 봇이 완료했고 내 제출은 그보다 일렀다.
  update public.battle_submissions set submitted_at = now() - interval '5 minutes'
  where battle_id = v_b_win and user_id = v_a;
  update public.battle_submissions set submitted_at = now() - interval '1 minute'
  where battle_id = v_b_win and user_id = v_bot;

  v_settle_one := public.settle_bot_battle(v_b_win);

  v_actual := v_actual || jsonb_build_object(
    'self_win_settle', v_settle_one,
    'self_win_shape', (select concat_ws('/', status, (winner_id = v_a)::text)
                       from public.battles where id = v_b_win),
    'self_win_outcome', (select concat_ws('/', outcome, score_delta_applied::text)
                         from public.battle_participants where battle_id = v_b_win and user_id = v_a),
    -- 봇의 판정 행은 'deferred'(판정하지 않는다)이고, 내 판정 행은 봇의 제출을 자동 승인한 것이다.
    'self_win_judgments', (select concat_ws('/',
                                  max(min_verdict) filter (where judge_id = v_bot),
                                  max(min_verdict) filter (where judge_id = v_a),
                                  bool_and(auto)::text)
                           from public.battle_judgments where battle_id = v_b_win),
    'self_win_bot_row', (select concat_ws('/', meets_criteria::text, verdict_source)
                         from public.battle_submissions
                         where battle_id = v_b_win and user_id = v_bot),
    -- ** 점수는 사람 대결과 섞이고 승/패/무 카운터는 섞이지 않는다. **
    'self_win_stats', (select concat_ws('/', score, wins, losses, draws)
                       from public.player_stats where user_id = v_a),
    'self_win_bot_stats', (select count(*)::text from public.player_stats where user_id = v_bot),
    'self_win_jobs', (select count(*)::text from public.ai_judgment_jobs where battle_id = v_b_win)
  );

  begin
    execute 'set local role authenticated';
    select count(*) into v_reveal_after from public.battle_submissions where battle_id = v_b_win;
    execute 'reset role';
  exception when others then
    execute 'reset role';
    v_reveal_after := -1;
  end;
  execute 'reset role';

  v_actual := v_actual || jsonb_build_object(
    'reveal_before', v_reveal_before::text,
    'reveal_after', v_reveal_after::text,
    -- bot_judge는 숨길 값이 아니다(사용자가 고른 값이고 화면이 그것으로 문구를 고른다).
    'reveal_judge_visible', v_reveal_judge,
    -- ** t_bot이 들어갈 칸이 battles에 없다 ** (봇의 제출 행에 있다). C단계 뒤에는 bot_judge뿐이다.
    'reveal_battle_bot_cols', (select string_agg(column_name, ',' order by column_name)
                               from information_schema.columns
                               where table_schema = 'public' and table_name = 'battles'
                                 and column_name like 'bot%')
  );

  -- -------------------------------------------------------------------------
  -- 7. ⓑ3 완료한 패배: t_bot 뒤 첫 제출은 **그 트랜잭션에서** 끝난다
  -- -------------------------------------------------------------------------
  v_b_cl := public.start_bot_battle_self('완료한 패배', v_crit);
  update public.battles set started_at = started_at - interval '1 day' where id = v_b_cl;
  update public.battle_submissions set submitted_at = now() - interval '1 minute'
  where battle_id = v_b_cl and user_id = v_bot;

  v_accept := public.accept_submission(
    v_a, v_b_cl, v_b_cl::text || '/' || v_a::text || '/p.jpg', now(), true);

  v_actual := v_actual || jsonb_build_object(
    'self_cl_accept_opened', (v_accept ->> 'judging_opened'),
    -- ** 'judging'이 아니라 'finished'여야 한다 ** (내가 판정하는 길은 그 자리에서 끝난다).
    'self_cl_accept_status', (v_accept ->> 'battle_status'),
    'self_cl_shape', (select concat_ws('/', status, (winner_id = v_bot)::text)
                      from public.battles where id = v_b_cl),
    'self_cl_outcome', (select concat_ws('/', outcome, score_delta_applied::text)
                        from public.battle_participants where battle_id = v_b_cl and user_id = v_a)
  );

  -- -------------------------------------------------------------------------
  -- 8. ⓑ4 기준 미달 패배. ** 이 절의 잡 0행이 "ⓑ에 AI가 끼어들지 않는다"의 핵심 회귀다. **
  -- -------------------------------------------------------------------------
  perform public.accept_submission(
    v_a, v_b_fail, v_b_fail::text || '/' || v_a::text || '/p.jpg', now(), false);

  update public.battle_submissions set submitted_at = now() - interval '5 minutes'
  where battle_id = v_b_fail and user_id = v_a;
  update public.battle_submissions set submitted_at = now() - interval '1 minute'
  where battle_id = v_b_fail and user_id = v_bot;

  v_settle_one := public.settle_bot_battle(v_b_fail);

  v_actual := v_actual || jsonb_build_object(
    'self_fail_settle', v_settle_one,
    -- 제출 시각이 봇보다 일러도 ** 유효한 완료가 없으므로 ** 봇이 이긴다.
    'self_fail_shape', (select concat_ws('/', status, (winner_id = v_bot)::text)
                        from public.battles where id = v_b_fail),
    'self_fail_outcome', (select concat_ws('/', outcome, score_delta_applied::text)
                          from public.battle_participants
                          where battle_id = v_b_fail and user_id = v_a),
    'self_fail_row', (select concat_ws('/', meets_criteria::text, verdict_source)
                      from public.battle_submissions
                      where battle_id = v_b_fail and user_id = v_a),
    'self_fail_jobs', (select count(*)::text from public.ai_judgment_jobs where battle_id = v_b_fail)
  );

  -- -------------------------------------------------------------------------
  -- 9. ⓑ1 미제출 + 마감 -> 기존 마감 정산이 집는다
  -- -------------------------------------------------------------------------
  update public.battles set deadline_at = now() - interval '1 minute' where id = v_b_none;
  update public.battle_submissions set submitted_at = now() - interval '5 minutes'
  where battle_id = v_b_none and user_id = v_bot;

  v_settle_exp := public.settle_expired_battles();

  v_actual := v_actual || jsonb_build_object(
    'self_none_settled_any', (v_settle_exp >= 1)::text,
    'self_none_shape', (select concat_ws('/', status, (winner_id = v_bot)::text)
                        from public.battles where id = v_b_none),
    'self_none_outcome', (select concat_ws('/', outcome, score_delta_applied::text)
                          from public.battle_participants
                          where battle_id = v_b_none and user_id = v_a),
    -- 사용자가 내지 않았으므로 봇이 판정할 것이 없다 -> 판정 행은 사용자 쪽 1개뿐이다.
    'self_none_judgments', (select concat_ws('/', count(*)::text,
                                             (max(judge_id::text) = v_a::text)::text)
                            from public.battle_judgments where battle_id = v_b_none)
  );

  -- -------------------------------------------------------------------------
  -- 10. 판정 없는 제출은 만들어지지 않는다 (= 자동 통과 복귀 방지)
  -- -------------------------------------------------------------------------
  v_b_req := public.start_bot_battle_self('판정 없는 제출', null);
  update public.battles set started_at = started_at - interval '1 day' where id = v_b_req;

  begin
    -- 다섯 번째 인자를 **빼고** 부른다(옛 Edge와 같은 모양).
    perform public.accept_submission(
      v_a, v_b_req, v_b_req::text || '/' || v_a::text || '/p.jpg', now());
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_required := coalesce(v_hint, '(힌트 없음)');
  end;

  -- 제출 행·has_submitted를 세지 않는다 — 위 호출이 서브트랜잭션 안이라 공허한 단언이 된다
  -- (reviewer 경고 4). "판정되지 않은 제출이 만들어지지 않는다"의 증거는 **거부 자체**이고,
  -- 그 거부가 유일한 제출 경로(accept_submission)에서 나므로 그 행이 생길 길이 없다.
  v_actual := v_actual || jsonb_build_object('self_required_hint', v_err_required);

  -- -------------------------------------------------------------------------
  -- 11. 자기 판정은 사람 대결·AI 판정으로 번지지 않는다 (가장 위험한 전파)
  -- -------------------------------------------------------------------------
  insert into public.battles (
    type, status, title, creator_id, opponent_id, duration_minutes,
    min_criteria, superiority_criteria, started_at, deadline_at
  )
  values (
    'speed', 'active', '자기 판정 금지', v_c, v_d, 1440,
    '["상판이 보인다"]'::jsonb, null, now(), now() + interval '1 day'
  )
  returning id into v_b_fbd;
  insert into public.battle_participants (battle_id, user_id) values (v_b_fbd, v_d);

  begin
    perform public.accept_submission(
      v_c, v_b_fbd, v_b_fbd::text || '/' || v_c::text || '/p.jpg', now(), true);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_fbd_human := coalesce(v_hint, '(힌트 없음)');
  end;

  begin
    perform public.accept_submission(
      v_a, v_b_ai, v_b_ai::text || '/' || v_a::text || '/p.jpg', now(), true);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_fbd_ai := coalesce(v_hint, '(힌트 없음)');
  end;

  -- 여기서도 "거부가 행을 남기지 않았다"를 세지 않는다 — 위 두 호출이 서브트랜잭션 안이라
  -- 공허한 단언이 된다(reviewer 경고 4, 위 3절의 같은 주석).
  v_actual := v_actual || jsonb_build_object(
    'self_forbidden_human', v_err_fbd_human,
    'self_forbidden_ai', v_err_fbd_ai
  );

  -- -------------------------------------------------------------------------
  -- 12. T17 교체: 미달 -> 다시 찍어 통과. 바꾸면 제출 시각이 갱신되고 다시 판정한다.
  -- -------------------------------------------------------------------------
  perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);

  perform public.accept_submission(
    v_a, v_b_rep, v_b_rep::text || '/' || v_a::text || '/p1.jpg', now(), false);

  -- "아까 냈다"를 흉내 내려고 과거로 민다. 교체가 그 값을 now()로 되돌리는지 본다.
  update public.battle_submissions set submitted_at = now() - interval '3 minutes'
  where battle_id = v_b_rep and user_id = v_a;
  select submitted_at into v_rep_at
  from public.battle_submissions where battle_id = v_b_rep and user_id = v_a;

  perform public.accept_submission(
    v_a, v_b_rep, v_b_rep::text || '/' || v_a::text || '/p2.jpg', now(), true);

  v_actual := v_actual || jsonb_build_object(
    'replace_row', (select concat_ws('/', meets_criteria::text, verdict_source,
                                     (object_path like '%p2.jpg')::text,
                                     (submitted_at > v_rep_at)::text)
                    from public.battle_submissions
                    where battle_id = v_b_rep and user_id = v_a),
    'replace_rows', (select count(*)::text from public.battle_submissions
                     where battle_id = v_b_rep and user_id = v_a)
  );

  -- t_bot이 지나면 교체는 닫힌다(상태가 아직 active여도).
  update public.battle_submissions set submitted_at = now() - interval '1 minute'
  where battle_id = v_b_rep and user_id = v_bot;

  begin
    perform public.accept_submission(
      v_a, v_b_rep, v_b_rep::text || '/' || v_a::text || '/p3.jpg', now(), true);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_locked := coalesce(v_hint, '(힌트 없음)');
  end;

  v_actual := v_actual || jsonb_build_object('replace_locked', v_err_locked);

  -- -------------------------------------------------------------------------
  -- 13. ⓐ는 판정 창에 머물고 재판정 잡이 딱 1건 생긴다
  -- -------------------------------------------------------------------------
  -- ** resolve_battle의 새 조건식 자체의 회귀다 ** (`deferred` + `bot_judge='ai'`). 그 조건이
  -- 틀려서 잡이 생기지 않으면 ⓐ는 judging에 영구히 갇힌다 — 그 상태를 꺼내 줄 장치가
  -- resolve_battle 하나이고 close_expired_judging_windows도 그 함수만 부른다.
  -- 임대 토큰이 필요 없으므로(AI 결과를 적지 않는다) 이번 범위에서 돌 수 있다.
  --
  -- ** 자기 판정을 보내지 않는다 ** (ⓐ다). 11번이 같은 판에 자기 판정을 넣어 거부되는 것을 봤고,
  -- 그 호출은 서브트랜잭션으로 되돌아갔으므로 이 판에는 아직 내 제출 행이 없다.
  perform public.accept_submission(
    v_a, v_b_ai, v_b_ai::text || '/' || v_a::text || '/p.jpg', now());

  update public.battle_submissions set submitted_at = now() - interval '1 minute'
  where battle_id = v_b_ai and user_id = v_bot;

  v_settle_one := public.settle_bot_battle(v_b_ai);
  -- 멱등: 다시 불러도 잡이 1건이어야 한다(ensure_ai_judgment_job의 on conflict do nothing).
  perform public.resolve_battle(v_b_ai);

  v_actual := v_actual || jsonb_build_object(
    -- ** ⓑ와 달리 'finished'가 아니다 ** — AI 판정을 기다리며 머문다.
    'ai_pending_status', v_settle_one,
    'ai_pending_bot_verdict', (select min_verdict from public.battle_judgments
                               where battle_id = v_b_ai and judge_id = v_bot),
    -- 결론은 아직 없다(AI가 적는다). 자동 통과가 끼어들지 않았다는 뜻이기도 하다.
    'ai_pending_my_row', (select coalesce(meets_criteria::text, 'null')
                          from public.battle_submissions
                          where battle_id = v_b_ai and user_id = v_a),
    'ai_pending_jobs', (select concat_ws('/', count(*)::text, max(kind),
                                         (max(target_id::text) = v_a::text)::text)
                        from public.ai_judgment_jobs where battle_id = v_b_ai)
  );

  -- -------------------------------------------------------------------------
  -- 17. ⓐ 미제출 + 마감 -> 패배 -1, ** 판정 호출 0회 **
  -- -------------------------------------------------------------------------
  insert into public.criteria_checks (user_id, action, title, type, min_criteria, provable)
  values (v_a, 'generate', '안 낸 판', 'speed', '["보인다"]'::jsonb, true)
  returning id into v_check_none;

  v_b_ai_none := public.start_bot_battle_ai(v_check_none);
  update public.battles
  set started_at = started_at - interval '1 day', deadline_at = now() - interval '1 minute'
  where id = v_b_ai_none;
  update public.battle_submissions set submitted_at = now() - interval '5 minutes'
  where battle_id = v_b_ai_none and user_id = v_bot;

  v_settle_exp := public.settle_expired_battles();

  v_actual := v_actual || jsonb_build_object(
    'ai_none_settled_any', (v_settle_exp >= 1)::text,
    'ai_none_shape', (select concat_ws('/', status, (winner_id = v_bot)::text)
                      from public.battles where id = v_b_ai_none),
    'ai_none_outcome', (select concat_ws('/', outcome, score_delta_applied::text)
                        from public.battle_participants
                        where battle_id = v_b_ai_none and user_id = v_a),
    -- ** 내지 않은 판에는 AI를 부르지 않는다 ** (잡 생성 조건이 "내 제출 행이 있다"를 함께 요구한다).
    'ai_none_jobs', (select count(*)::text from public.ai_judgment_jobs
                     where battle_id = v_b_ai_none)
  );

  -- -------------------------------------------------------------------------
  -- 18. 포기: 봇이 승자, forfeit -1, 잡 0행, 봇에게 알림 0행
  -- -------------------------------------------------------------------------
  v_b_fft := public.start_bot_battle_self('포기할 판', null);
  update public.battles set started_at = started_at - interval '1 day' where id = v_b_fft;

  perform public.forfeit_battle(v_b_fft);

  v_actual := v_actual || jsonb_build_object(
    'forfeit_shape', (select concat_ws('/', status, (winner_id = v_bot)::text,
                                       (forfeited_by = v_a)::text)
                      from public.battles where id = v_b_fft),
    'forfeit_outcome', (select concat_ws('/', outcome, score_delta_applied::text)
                        from public.battle_participants where battle_id = v_b_fft and user_id = v_a),
    'forfeit_jobs', (select count(*)::text from public.ai_judgment_jobs where battle_id = v_b_fft),
    'forfeit_notify', (select count(*)::text from public.notification_outbox
                       where battle_id = v_b_fft and recipient_id = v_bot)
  );

  -- -------------------------------------------------------------------------
  -- 19. 새 벽: 연습 대결에 submit_judgment가 들어올 자리가 없다
  -- -------------------------------------------------------------------------
  v_b_wall := public.start_bot_battle_self('벽 시험', null);
  update public.battles set started_at = started_at - interval '1 day' where id = v_b_wall;
  perform public.accept_submission(
    v_a, v_b_wall, v_b_wall::text || '/' || v_a::text || '/p.jpg', now(), true);

  -- (a) 판정 창이 열려 있는 상태(AI 판정이 머무는 자리와 같은 모양).
  update public.battles
  set status = 'judging', judging_opened_at = now(), judge_deadline_at = now() + interval '24 hours'
  where id = v_b_wall;

  begin
    perform public.submit_judgment(v_b_wall, 'reject', null);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_wall_judging := coalesce(v_hint, '(힌트 없음)');
  end;

  -- (b) 종결된 연습 대결에도 들어올 수 없다. ** 벽이 상태가 아니라 is_bot이라는 것이 핵심이다 **
  --     (앞 판에서는 JUDGING_NOT_OPEN·ALREADY_JUDGED 두 겹뿐이었다 — reviewer W3).
  update public.battles set status = 'finished', winner_id = v_bot, finished_at = now()
  where id = v_b_wall;

  begin
    perform public.submit_judgment(v_b_wall, 'approve', null);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_wall_finished := coalesce(v_hint, '(힌트 없음)');
  end;

  v_actual := v_actual || jsonb_build_object(
    'wall_judging', v_err_wall_judging,
    'wall_finished', v_err_wall_finished,
    -- 벽이 막았으므로 사람이 넣은 판정 행이 없다(서버가 넣은 자동 판정만 있다).
    'wall_manual_rows', (select count(*)::text from public.battle_judgments
                         where battle_id = v_b_wall and not auto)
  );

  -- -------------------------------------------------------------------------
  -- 20. 판정 기한 경과 자동 승인이 내 결론을 덮지 않는다 (위 머리 주석의 의도된 차이)
  -- -------------------------------------------------------------------------
  v_b_safe := public.start_bot_battle_self('안전망', null);
  update public.battles set started_at = started_at - interval '1 day' where id = v_b_safe;
  perform public.accept_submission(
    v_a, v_b_safe, v_b_safe::text || '/' || v_a::text || '/p.jpg', now(), false);

  -- open_judging_window가 쓰는 상태를 손으로 만든다(판정 두 행 + 봇 결론 + 기한 경과).
  -- 그 함수를 직접 부르면 같은 트랜잭션에서 종결되어 "창이 남은" 상태를 만들 수 없다.
  update public.battles
  set status = 'judging', judging_opened_at = now() - interval '25 hours',
      judge_deadline_at = now() - interval '1 hour'
  where id = v_b_safe;

  insert into public.battle_judgments (battle_id, judge_id, min_verdict, superior_id, auto)
  values (v_b_safe, v_a, 'approve', null, true),
         (v_b_safe, v_bot, 'deferred', null, true);

  update public.battle_participants set has_judged = true, has_submitted = true
  where battle_id = v_b_safe and user_id = v_bot;

  update public.battle_submissions
  set meets_criteria = true, verdict_source = 'auto', submitted_at = now() - interval '1 minute'
  where battle_id = v_b_safe and user_id = v_bot;

  v_closed := public.close_expired_judging_windows();

  v_actual := v_actual || jsonb_build_object(
    'safety_closed_any', (v_closed >= 1)::text,
    -- ** 내 결론은 그대로 false다 ** (자동 승인이 덮지 않았다 — 봇의 판정 행이 이미 있다).
    'safety_row', (select concat_ws('/', meets_criteria::text, verdict_source)
                   from public.battle_submissions where battle_id = v_b_safe and user_id = v_a),
    'safety_shape', (select concat_ws('/', status, (winner_id = v_bot)::text)
                     from public.battles where id = v_b_safe),
    'safety_outcome', (select concat_ws('/', outcome, score_delta_applied::text)
                       from public.battle_participants where battle_id = v_b_safe and user_id = v_a),
    'safety_jobs', (select count(*)::text from public.ai_judgment_jobs where battle_id = v_b_safe)
  );

  -- -------------------------------------------------------------------------
  -- 21. §1.5 방어선: 결론 없는 ⓑ 제출은 창이 열릴 때 false로 적힌다
  -- -------------------------------------------------------------------------
  -- 도달할 수 없는 상태다(accept_submission이 막는다). 그래도 두는 이유는 그 행이 어떤 사고로
  -- 생겼을 때 ** 대결이 judging에 영구히 갇히기 ** 때문이다 — ⓑ에는 AI도 24시간 기한도 없다.
  v_b_def := public.start_bot_battle_self('방어선', null);
  update public.battles set started_at = started_at - interval '1 day' where id = v_b_def;
  perform public.accept_submission(
    v_a, v_b_def, v_b_def::text || '/' || v_a::text || '/p.jpg', now(), true);

  update public.battle_submissions
  set meets_criteria = null, verdict_source = null
  where battle_id = v_b_def and user_id = v_a;
  update public.battle_submissions set submitted_at = now() - interval '1 minute'
  where battle_id = v_b_def and user_id = v_bot;

  v_settle_one := public.settle_bot_battle(v_b_def);

  v_actual := v_actual || jsonb_build_object(
    'defense_settle', v_settle_one,
    'defense_row', (select concat_ws('/', meets_criteria::text, verdict_source)
                    from public.battle_submissions where battle_id = v_b_def and user_id = v_a),
    'defense_outcome', (select concat_ws('/', outcome, score_delta_applied::text)
                        from public.battle_participants where battle_id = v_b_def and user_id = v_a)
  );

  -- -------------------------------------------------------------------------
  -- 23. 동의: ⓑ는 동의 없이 전 과정, ⓐ는 거부. 철회는 ⓐ만 멈춘다.
  -- -------------------------------------------------------------------------
  perform set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);

  v_b_nc := public.start_bot_battle_self('동의 없이', v_crit);
  perform public.accept_submission(
    v_b, v_b_nc, v_b_nc::text || '/' || v_b::text || '/p.jpg', now(), true);

  update public.battle_submissions set submitted_at = now() - interval '5 minutes'
  where battle_id = v_b_nc and user_id = v_b;
  update public.battle_submissions set submitted_at = now() - interval '1 minute'
  where battle_id = v_b_nc and user_id = v_bot;

  -- 함정 3: 정산 호출을 jsonb_build_object 밖으로 뺀다.
  v_settle_one := public.settle_bot_battle(v_b_nc);

  insert into public.criteria_checks (user_id, action, title, type, min_criteria, provable)
  values (v_b, 'generate', '동의 없이 AI', 'speed', '["보인다"]'::jsonb, true)
  returning id into v_check_consent;

  begin
    perform public.start_bot_battle_ai(v_check_consent);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_consent_ai := coalesce(v_hint, '(힌트 없음)');
  end;

  v_actual := v_actual || jsonb_build_object(
    'consent_rows', (select count(*)::text from public.ai_consents where user_id = v_b),
    'consent_self_settle', v_settle_one,
    'consent_self_outcome', (select concat_ws('/', outcome, score_delta_applied::text)
                             from public.battle_participants
                             where battle_id = v_b_nc and user_id = v_b),
    'consent_self_stats', (select concat_ws('/', score, wins, losses, draws)
                           from public.player_stats where user_id = v_b),
    'consent_ai_start', v_err_consent_ai
  );

  -- 철회 범위: v_g가 ⓑ와 ⓐ를 하나씩 들고 있다.
  perform set_config('request.jwt.claims', json_build_object('sub', v_g, 'role', 'authenticated')::text, true);

  v_g_self := public.start_bot_battle_self('남는 연습', null);

  insert into public.criteria_checks (user_id, action, title, type, min_criteria, provable)
  values (v_g, 'generate', '포기되는 연습', 'speed', '["보인다"]'::jsonb, true)
  returning id into v_check_g;
  v_g_ai := public.start_bot_battle_ai(v_check_g);

  v_impact := public.get_consent_withdrawal_impact();
  v_withdraw := public.withdraw_ai_consent();

  v_actual := v_actual || jsonb_build_object(
    -- ** ⓑ를 세지 않는다. ** 개수만 보여 주면 진행 중인 ⓑ가 있는 사용자가 0개를 버그로 읽는다.
    'consent_impact_active', (v_impact ->> 'active_count'),
    'consent_impact_pending', (v_impact ->> 'pending_count'),
    'consent_impact_titles', (select string_agg(t, ',' order by t)
                              from jsonb_array_elements_text(v_impact -> 'active_titles') t),
    'consent_withdraw_forfeited', (v_withdraw ->> 'forfeited'),
    -- ⓐ는 포기(패배)로 끝나고 ⓑ는 **그대로 진행 중**이다.
    'consent_withdraw_ai', (select concat_ws('/', status, (winner_id = v_bot)::text,
                                             (forfeited_by = v_g)::text)
                            from public.battles where id = v_g_ai),
    'consent_withdraw_self', (select status from public.battles where id = v_g_self),
    'consent_withdraw_rows', (select count(*)::text from public.ai_consents where user_id = v_g)
  );

  -- -------------------------------------------------------------------------
  -- 24. 탈퇴: 진행 중인 연습이 승자 없이 cancelled
  -- -------------------------------------------------------------------------
  perform set_config('request.jwt.claims', json_build_object('sub', v_e, 'role', 'authenticated')::text, true);

  v_b_del := public.start_bot_battle_self('탈퇴로 취소', null);
  perform public.accept_submission(
    v_e, v_b_del, v_b_del::text || '/' || v_e::text || '/p.jpg', now(), true);

  perform public.delete_account();

  v_actual := v_actual || jsonb_build_object(
    'delete_status', (select concat_ws('/', status, coalesce(winner_id::text, 'null'))
                      from public.battles where id = v_b_del),
    'delete_outcome', (select concat_ws('/', count(*)::text,
                              count(*) filter (where outcome is null)::text,
                              count(*) filter (where score_delta_applied is null)::text)
                       from public.battle_participants where battle_id = v_b_del),
    'delete_tombstone', (select (deleted_at is not null)::text
                         from public.profiles where id = v_e)
  );

  -- -------------------------------------------------------------------------
  -- 25. 봇이 사람처럼 나타나지 않는다
  -- -------------------------------------------------------------------------
  perform set_config('request.jwt.claims', json_build_object('sub', v_c, 'role', 'authenticated')::text, true);

  begin
    perform public.get_player_card(v_bot);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_card := coalesce(v_hint, '(힌트 없음)');
  end;

  select count(*) into v_recruit_bot
  from public.list_open_recruits(50) as t(item)
  where (t.item -> 'creator' ->> 'user_id')::uuid = v_bot
     or (t.item -> 'battle' ->> 'id')::uuid = any (
          array[v_b_win, v_b_cl, v_b_fail, v_b_none, v_b_rep, v_b_ai, v_b_del]);

  v_actual := v_actual || jsonb_build_object(
    'expose_player_card', v_err_card,
    'expose_recruits', v_recruit_bot::text,
    'expose_bot_alive', (select (deleted_at is null)::text from public.profiles where id = v_bot)
  );

  -- -------------------------------------------------------------------------
  -- 26. 권한: anon은 시작 RPC를 부를 수 없고, 주제 테이블은 사라졌다
  -- -------------------------------------------------------------------------
  begin
    execute 'set local role anon';
    perform public.start_bot_battle_self('anon', null);
    execute 'reset role';
  exception when insufficient_privilege then
    v_err_perm_anon := 'rejected';
  when others then
    v_err_perm_anon := '다른 오류: ' || sqlerrm;
  end;
  execute 'reset role';

  v_actual := v_actual || jsonb_build_object(
    'perm_anon_start', v_err_perm_anon,
    -- C단계가 적용되면 null이다(쓰이지 않는 구조를 남기지 않는다).
    'perm_topics_table',
      case when to_regclass('public.bot_battle_topics') is null then 'null' else 'exists' end,
    -- 권한 표. 앱이 부르는 셋만 authenticated이고 공통 몸통·상한·기본 문장·접수는 전부 막혀 있다
    -- (accept_submission은 Edge 전용이라 service_role만 부른다).
    'perm_grants', concat_ws('/',
      has_function_privilege('authenticated', 'public.get_bot_battle_setup()', 'execute')::text,
      has_function_privilege('authenticated', 'public.start_bot_battle_self(text,jsonb)', 'execute')::text,
      has_function_privilege('authenticated', 'public.start_bot_battle_ai(uuid)', 'execute')::text,
      has_function_privilege('anon', 'public.start_bot_battle_self(text,jsonb)', 'execute')::text,
      has_function_privilege('authenticated', 'public.start_bot_battle_row(uuid,text,jsonb,text)', 'execute')::text,
      has_function_privilege('authenticated', 'public.bot_daily_battle_limit()', 'execute')::text,
      has_function_privilege('authenticated', 'public.bot_self_criteria_default()', 'execute')::text,
      has_function_privilege('authenticated', 'public.accept_submission(uuid,uuid,text,timestamptz,boolean)', 'execute')::text,
      has_function_privilege('service_role', 'public.accept_submission(uuid,uuid,text,timestamptz,boolean)', 'execute')::text)
  );

  -- -------------------------------------------------------------------------
  -- 27. 사람 대결 회귀: 점수 +3/-1, 전적 카운터, 불복이 잡을 만드는 조건, deferred 거부
  -- -------------------------------------------------------------------------
  insert into public.battles (
    type, status, title, creator_id, opponent_id, duration_minutes,
    min_criteria, superiority_criteria, started_at, deadline_at
  )
  values (
    'speed', 'active', '사람 대결 회귀', v_c, v_d, 1440,
    '["상판이 보인다"]'::jsonb, null, now(), now() + interval '1 day'
  )
  returning id into v_h;
  insert into public.battle_participants (battle_id, user_id) values (v_h, v_d);

  perform public.accept_submission(v_c, v_h, v_h::text || '/' || v_c::text || '/p.jpg', now());
  perform public.accept_submission(v_d, v_h, v_h::text || '/' || v_d::text || '/p.jpg', now());

  -- 두 제출의 submitted_at이 같으므로(now() 고정) 동순위 처리로 먼저 기록된 쪽(생성자)이 이긴다.
  perform set_config('request.jwt.claims', json_build_object('sub', v_c, 'role', 'authenticated')::text, true);
  perform public.submit_judgment(v_h, 'approve', null);
  perform set_config('request.jwt.claims', json_build_object('sub', v_d, 'role', 'authenticated')::text, true);

  -- ** 'deferred'는 사람이 넣을 수 없다 ** (서버가 봇 행에만 쓴다). 힌트가 없어 메시지로 받는다.
  begin
    perform public.submit_judgment(v_h, 'deferred', null);
  exception when others then
    v_err_deferred := coalesce(sqlerrm, '(메시지 없음)');
  end;

  perform public.submit_judgment(v_h, 'approve', null);

  v_actual := v_actual || jsonb_build_object(
    'human_deferred', v_err_deferred,
    'human_shape', (select concat_ws('/', status, (winner_id = v_c)::text, is_bot::text,
                                      coalesce(bot_judge, 'null'))
                    from public.battles where id = v_h),
    'human_c_outcome', (select concat_ws('/', outcome, score_delta_applied::text)
                        from public.battle_participants where battle_id = v_h and user_id = v_c),
    'human_d_outcome', (select concat_ws('/', outcome, score_delta_applied::text)
                        from public.battle_participants where battle_id = v_h and user_id = v_d),
    'human_c_stats', (select concat_ws('/', score, wins, losses, draws)
                      from public.player_stats where user_id = v_c),
    'human_d_stats', (select concat_ws('/', score, wins, losses, draws)
                      from public.player_stats where user_id = v_d),
    'human_verdict_source', (select string_agg(distinct verdict_source, ',')
                             from public.battle_submissions where battle_id = v_h)
  );

  -- 불복은 그대로 AI 재판정 잡을 만든다(조건이 바뀌지 않았다 — ⓐ의 한 줄을 더했을 뿐이다).
  insert into public.battles (
    type, status, title, creator_id, opponent_id, duration_minutes,
    min_criteria, superiority_criteria, started_at, deadline_at
  )
  values (
    'speed', 'active', '불복 회귀', v_c, v_d, 1440,
    '["상판이 보인다"]'::jsonb, null, now(), now() + interval '1 day'
  )
  returning id into v_h_ai;
  insert into public.battle_participants (battle_id, user_id) values (v_h_ai, v_d);

  perform public.accept_submission(v_c, v_h_ai, v_h_ai::text || '/' || v_c::text || '/p.jpg', now());
  perform public.accept_submission(v_d, v_h_ai, v_h_ai::text || '/' || v_d::text || '/p.jpg', now());

  perform set_config('request.jwt.claims', json_build_object('sub', v_d, 'role', 'authenticated')::text, true);
  perform public.submit_judgment(v_h_ai, 'reject', null);   -- v_c의 제출을 불복
  perform set_config('request.jwt.claims', json_build_object('sub', v_c, 'role', 'authenticated')::text, true);
  perform public.submit_judgment(v_h_ai, 'approve', null);

  v_actual := v_actual || jsonb_build_object(
    'human_reject_status', (select status from public.battles where id = v_h_ai),
    'human_reject_jobs', (select concat_ws('/', count(*)::text, max(kind),
                                           (max(target_id::text) = v_c::text)::text)
                          from public.ai_judgment_jobs where battle_id = v_h_ai)
  );

  -- -------------------------------------------------------------------------
  -- schema_*: A단계 제약 셋이 잘못된 값을 거부한다
  -- -------------------------------------------------------------------------
  begin
    update public.battles set bot_judge = 'x' where id = v_b_win;
  exception when check_violation then
    v_err_judge_bad := 'rejected';
  when others then
    v_err_judge_bad := '다른 오류: ' || sqlerrm;
  end;

  begin
    update public.battle_submissions set verdict_source = 'x'
    where battle_id = v_b_win and user_id = v_a;
  exception when check_violation then
    v_err_source_bad := 'rejected';
  when others then
    v_err_source_bad := '다른 오류: ' || sqlerrm;
  end;

  begin
    update public.battle_judgments set min_verdict = 'x' where battle_id = v_b_win;
  exception when check_violation then
    v_err_verdict_bad := 'rejected';
  when others then
    v_err_verdict_bad := '다른 오류: ' || sqlerrm;
  end;

  -- 판정자 없는 연습 대결도,
  begin
    update public.battles set bot_judge = null where id = v_b_win;
  exception when check_violation then
    v_err_pair_null := 'rejected';
  when others then
    v_err_pair_null := '다른 오류: ' || sqlerrm;
  end;

  -- 판정자가 붙은 사람 대결도 없다.
  begin
    update public.battles set bot_judge = 'self' where id = v_h;
  exception when check_violation then
    v_err_pair_human := 'rejected';
  when others then
    v_err_pair_human := '다른 오류: ' || sqlerrm;
  end;

  v_actual := v_actual || jsonb_build_object(
    'schema_judge_value', v_err_judge_bad,
    'schema_source_value', v_err_source_bad,
    'schema_verdict_value', v_err_verdict_bad,
    'schema_pair_null', v_err_pair_null,
    'schema_pair_human', v_err_pair_human
  );

  -- -------------------------------------------------------------------------
  -- gate_*: ⓑ는 AI와 닿는 테이블에 행을 남기지 않는다
  -- -------------------------------------------------------------------------
  -- criteria_checks에는 ⓐ용으로 ** 내가 직접 넣은 증서 네 개 ** 만 있어야 한다(ⓑ 경로가 한 행도
  -- 더하지 않았다는 뜻이다). ai_criteria_calls는 battle-criteria만 쓰므로 0이다.
  perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);

  v_actual := v_actual || jsonb_build_object(
    'gate_checks', (select count(*)::text from public.criteria_checks
                    where user_id in (v_a, v_b, v_c, v_d, v_e, v_f, v_g)),
    'gate_calls', (select count(*)::text from public.ai_criteria_calls
                   where user_id in (v_a, v_b, v_c, v_d, v_e, v_f, v_g)),
    'gate_cache_delta', ((select count(*) from public.criteria_cache) - v_base_cache)::text,
    -- 잡은 둘이다: 사람 대결의 불복 한 건 + ⓐ의 판정 한 건(13번).
    'gate_jobs_delta', ((select count(*) from public.ai_judgment_jobs) - v_base_jobs)::text,
    -- ** ⓑ의 합격선은 "내가 판정하는 연습에 잡이 0건"이다. ** ⓐ는 반대로 1건 생겨야 하므로
    -- is_bot 전체로 세면 ⓐ에서 거짓이 될 규칙을 합격선으로 적는 것이 된다(reviewer 경고 5).
    'gate_jobs_self', (select count(*)::text from public.ai_judgment_jobs j
                       join public.battles b on b.id = j.battle_id
                       where b.is_bot and b.bot_judge = 'self'),
    -- ⓑ는 기준 생성 하루 10회를 1회도 쓰지 않는다.
    'gate_criteria_left', (public.get_my_limits() ->> 'criteria_calls_left')
  );

  -- -------------------------------------------------------------------------
  -- 기대값
  -- -------------------------------------------------------------------------
  v_expected := jsonb_build_object(
    -- 1. 시작 모양
    'start_setup_limit', '2',
    'start_setup_left', '2',
    'start_setup_default_rows', '1',
    'start_self_shape', 'speed/active/self/true/true/10',
    'start_self_copied', '설거지하기/true/true/1',
    'start_self_deadline', 'true',
    'start_self_participants', '2',
    'start_self_bot_row', '1/true/true',
    'start_self_bot_flag', 'false',
    'start_self_notify', '0',
    'tbot_ratio_ok', 'true',
    -- 2. 기준 기본 문장
    'start_self_default_null', 'true',
    'start_self_default_empty', 'true',
    'start_self_default_blank', 'true',
    'start_self_default_rows', '1',
    'start_self_default_same', 'true',
    -- 3. 입력 거부
    'start_self_invalid_empty', 'BOT_TITLE_INVALID',
    'start_self_invalid_blank', 'BOT_TITLE_INVALID',
    'start_self_invalid_long', 'BOT_TITLE_INVALID',
    'start_self_invalid_rows', 'BOT_CRITERIA_INVALID',
    'start_self_invalid_item', 'BOT_CRITERIA_INVALID'
  );

  v_expected := v_expected || jsonb_build_object(
    -- 4. ⓐ 시작
    'start_ai_shape', 'speed/active/ai/true/10',
    'start_ai_copied', '책상 정리하기/true',
    'start_ai_consumed', 'true',
    'start_ai_reuse', 'CHECK_INVALID',
    'start_ai_quality', 'CHECK_INVALID',
    'start_ai_jobs', '0',
    -- 5. 하루 2회
    'limit_value', '2',
    'limit_used_2', '2',
    'limit_third_self', 'BOT_DAILY_LIMIT',
    'limit_third_ai', 'BOT_DAILY_LIMIT',
    'limit_check_alive', 'true',
    'limit_after_forfeit', '2',
    'limit_after_voided', '1',
    'limit_after_midnight', '0'
  );

  v_expected := v_expected || jsonb_build_object(
    -- 6. ⓑ2 승리
    'self_win_accept_opened', 'false',
    'self_win_accept_status', 'active',
    'self_win_row', 'true/self/true',
    'self_win_settle', 'finished',
    'self_win_shape', 'finished/true',
    'self_win_outcome', 'win/1',
    'self_win_judgments', 'deferred/approve/true',
    'self_win_bot_row', 'true/auto',
    'self_win_stats', '11/0/0/0',
    'self_win_bot_stats', '0',
    'self_win_jobs', '0',
    -- 22. 공개 범위
    'reveal_before', '1',
    'reveal_after', '2',
    'reveal_judge_visible', 'self',
    -- C가 bot_topic_id를 지우기 전에는 두 칸이 보인다. ** 이 키가 단계 전환의 실제 단언이다 ** -
    -- 주제 테이블이 사라졌으면 그 컬럼도 함께 사라져야 한다(둘은 다른 카탈로그 사실이다).
    'reveal_battle_bot_cols',
      case when v_topics_gone then 'bot_judge' else 'bot_judge,bot_topic_id' end,
    -- 7. ⓑ3 완료한 패배
    'self_cl_accept_opened', 'true',
    'self_cl_accept_status', 'finished',
    'self_cl_shape', 'finished/true',
    'self_cl_outcome', 'completed_loss/-1'
  );

  v_expected := v_expected || jsonb_build_object(
    -- 8. ⓑ4 기준 미달
    'self_fail_settle', 'finished',
    'self_fail_shape', 'finished/true',
    'self_fail_outcome', 'loss/-1',
    'self_fail_row', 'false/self',
    'self_fail_jobs', '0',
    -- 9. ⓑ1 미제출
    'self_none_settled_any', 'true',
    'self_none_shape', 'finished/true',
    'self_none_outcome', 'loss/-1',
    'self_none_judgments', '1/true',
    -- 10. 판정 없는 제출
    'self_required_hint', 'BOT_SELF_VERDICT_REQUIRED',
    -- 11. 자기 판정 금지
    'self_forbidden_human', 'BOT_SELF_VERDICT_FORBIDDEN',
    'self_forbidden_ai', 'BOT_SELF_VERDICT_FORBIDDEN',
    -- 12. 교체
    'replace_row', 'true/self/true/true',
    'replace_rows', '1',
    'replace_locked', 'SUBMISSION_LOCKED'
  );

  v_expected := v_expected || jsonb_build_object(
    -- 13. ⓐ 판정 창 대기 + 잡 1건(멱등)
    'ai_pending_status', 'judging',
    'ai_pending_bot_verdict', 'deferred',
    'ai_pending_my_row', 'null',
    'ai_pending_jobs', '1/min_criteria/true',
    -- 17. ⓐ 미제출
    'ai_none_settled_any', 'true',
    'ai_none_shape', 'finished/true',
    'ai_none_outcome', 'loss/-1',
    'ai_none_jobs', '0',
    -- 18. 포기
    'forfeit_shape', 'finished/true/true',
    'forfeit_outcome', 'forfeit/-1',
    'forfeit_jobs', '0',
    'forfeit_notify', '0',
    -- 19. 새 벽
    'wall_judging', 'BOT_NO_JUDGMENT',
    'wall_finished', 'BOT_NO_JUDGMENT',
    'wall_manual_rows', '0',
    -- 20. 안전망
    'safety_closed_any', 'true',
    'safety_row', 'false/self',
    'safety_shape', 'finished/true',
    'safety_outcome', 'loss/-1',
    'safety_jobs', '0',
    -- 21. 방어선
    'defense_settle', 'finished',
    'defense_row', 'false',
    'defense_outcome', 'loss/-1'
  );

  v_expected := v_expected || jsonb_build_object(
    -- 23. 동의·철회
    'consent_rows', '0',
    'consent_self_settle', 'finished',
    'consent_self_outcome', 'win/1',
    'consent_self_stats', '1/0/0/0',
    'consent_ai_start', 'CONSENT_REQUIRED',
    'consent_impact_active', '1',
    'consent_impact_pending', '0',
    'consent_impact_titles', '포기되는 연습',
    'consent_withdraw_forfeited', '1',
    'consent_withdraw_ai', 'finished/true/true',
    'consent_withdraw_self', 'active',
    'consent_withdraw_rows', '0',
    -- 24. 탈퇴
    'delete_status', 'cancelled/null',
    'delete_outcome', '2/2/2',
    'delete_tombstone', 'true',
    -- 25. 봇 노출
    'expose_player_card', 'BOT_NO_STATS',
    'expose_recruits', '0',
    'expose_bot_alive', 'true',
    -- 26. 권한
    'perm_anon_start', 'rejected',
    -- 단계 라벨이다(같은 식에서 나오므로 그 자체가 단언은 아니다 — 위
    -- reveal_battle_bot_cols가 짝을 검사한다).
    'perm_topics_table', case when v_topics_gone then 'null' else 'exists' end,
    'perm_grants', 'true/true/true/false/false/false/false/false/true'
  );

  v_expected := v_expected || jsonb_build_object(
    -- 27. 사람 대결 회귀
    'human_deferred', '판정 값이 올바르지 않습니다.',
    'human_shape', 'finished/true/false/null',
    'human_c_outcome', 'win/3',
    'human_d_outcome', 'completed_loss/-1',
    'human_c_stats', '13/1/0/0',
    'human_d_stats', '9/0/1/0',
    'human_verdict_source', 'opponent',
    'human_reject_status', 'judging',
    'human_reject_jobs', '1/min_criteria/true',
    -- 제약
    'schema_judge_value', 'rejected',
    'schema_source_value', 'rejected',
    'schema_verdict_value', 'rejected',
    'schema_pair_null', 'rejected',
    'schema_pair_human', 'rejected',
    -- 합격선
    'gate_checks', '6',
    'gate_calls', '0',
    'gate_cache_delta', '0',
    'gate_jobs_delta', '2',
    'gate_jobs_self', '0',
    'gate_criteria_left', '10'
  );

  select coalesce(string_agg(format('%s expected=%s actual=%s', e.key, e.value,
                                    coalesce(a.value::text, 'null')), '; '), '')
  into v_diff
  from jsonb_each(v_expected) e
  left join jsonb_each(v_actual) a on a.key = e.key
  where a.value is distinct from e.value;

  raise exception 'SMOKE RESULT ok=% % (settle_expired=%, closed=%)', v_diff = '',
    case when v_diff = '' then '' else ' FAILURES: ' || v_diff end,
    v_settle_exp, v_closed;
end $$;
