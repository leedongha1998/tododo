-- 연습 대결 규칙·스키마 표 테스트 (bot-battle A단계 + bot-battle-judged A단계).
--
-- 로컬에 Docker가 없어 원격 DB에 직접 돌린다:
--   supabase db query --linked -f supabase/tests/bot_battle_rules.sql
--
-- SELECT만 한다(쓰기 없음). 결과는 케이스마다 한 행이고 ok 열이 전부 true여야 한다.
-- 마지막 행(case_no 99)은 전체 요약이다.
--
-- ** 20261127120000(A단계)까지 적용된 상태에서 돌 수 있어야 하고, B·C가 적용된 뒤에도 그대로
-- 통과해야 한다. ** 그래서 B가 만드는 함수(start_bot_battle_self 등)와 C가 지우는 것
-- (bot_battle_topics·bot_topic_id)은 **이 파일에 등장하지 않는다** — 그쪽은
-- bot_battle_flow_smoke.sql이 본다(권한 표는 그 파일의 perm_grants, 주제 테이블 소멸은
-- perm_topics_table·reveal_battle_bot_cols).
--
-- 2026-11-27에 고쳐 썼다: 운영자 주제 묶음 8행 케이스(30~35)와 그 테이블 권한 케이스(54·55)를
-- 지웠다(T9로 테이블 자체가 사라진다). 대신 판정자 컬럼·두 새 허용값·하루 2회 상한·기본 기준
-- 문장을 더했다.
--
-- 확인하는 것
--   1~6    연습 대결 점수표가 ** 한 값도 바뀌지 않음 ** (승 +1, 그 밖 -1) — T11
--   7~12   ** 사람 대결 점수표가 한 값도 바뀌지 않음 ** (회귀. mutual_judge_rules.sql과 같은 값을
--          한 번 더 고정한다 — 두 파일이 어긋나면 사람 대결 점수가 바뀐 것이다)
--   20~23  봇 계정: 고정 id, profiles 1행, 묘비 아님, player_stats 0행
--   30~33  하루 2회 상한 함수와 ⓑ 기본 기준 문장(서버가 유일한 출처다)
--   40~47  스키마: 판정자 컬럼·제약 넷, 새 허용값 둘(self·deferred), captured_at 완화, 인덱스
--   50~53  과거·현재 데이터의 불변식: is_bot이면 판정자가 있고, 사람 대결에는 없다
--   60~63  권한: bot_user_id는 authenticated까지(CHECK 식에서 쓴다), 점수표·상한·기본 문장은 차단
with
bot_score_cases (case_no, description, expected, outcome) as (
  select 1, '연습 승 +1 (사람 대결은 +3)', '1', 'win'
  union all
  select 2, '연습 완료한 패배 -1', '-1', 'completed_loss'
  union all
  select 3, '연습 완료 못 한 패배·기준 미달 -1 (사람 대결은 -3)', '-1', 'loss'
  union all
  select 4, '연습 포기 -1 (사람 대결은 -3)', '-1', 'forfeit'
  union all
  select 5, '연습 draw -1 (도달하지 않지만 null을 돌려주지 않는다)', '-1', 'draw'
  union all
  select 6, '잘못된 outcome은 null', 'null', '엉뚱한 값'
),
human_score_cases (case_no, description, expected, outcome) as (
  select 7, '사람 대결 승 +3 (그대로)', '3', 'win'
  union all
  select 8, '사람 대결 완료한 패배 -1 (그대로)', '-1', 'completed_loss'
  union all
  select 9, '사람 대결 완료 못 한 패배 -3 (그대로)', '-3', 'loss'
  union all
  select 10, '사람 대결 포기 -3 (그대로)', '-3', 'forfeit'
  union all
  select 11, '사람 대결 draw -1 (그대로)', '-1', 'draw'
  union all
  select 12, '사람 대결 잘못된 outcome은 null (그대로)', 'null', '엉뚱한 값'
),
results as (
  select c.case_no, c.description, c.expected,
         coalesce(public.bot_outcome_score_delta(c.outcome)::text, 'null') as actual
  from bot_score_cases c
  union all
  select c.case_no, c.description, c.expected,
         coalesce(public.outcome_score_delta(c.outcome)::text, 'null')
  from human_score_cases c

  -- 봇 계정
  union all
  select 20, '봇 id는 고정 상수다', '00000000-0000-0000-0000-00000000b07b',
         public.bot_user_id()::text
  union all
  select 21, '봇 profiles 행 1개, 이름은 "연습 봇"', '1/연습 봇',
         (select concat_ws('/', count(*)::text, max(display_name))
          from public.profiles where id = public.bot_user_id())
  union all
  select 22, '봇은 묘비가 아니다(deleted_at null)', 'true',
         (select (deleted_at is null)::text from public.profiles where id = public.bot_user_id())
  union all
  select 23, '봇의 player_stats 행은 없다(전적을 집계하지 않는다)', '0',
         (select count(*)::text from public.player_stats where user_id = public.bot_user_id())

  -- 하루 2회 상한과 ⓑ 기본 기준 문장
  union all
  select 30, '하루 상한은 2회다(두 길이 합쳐서 쓴다 — T11)', '2',
         public.bot_daily_battle_limit()::text
  union all
  select 31, 'ⓑ 기본 기준은 사람 대결 기준과 같은 모양이다(화면이 같은 위젯으로 그린다)', 'true',
         public.is_criteria_list(public.bot_self_criteria_default())::text
  union all
  select 32, 'ⓑ 기본 기준은 한 줄이다(기준은 언제나 1줄 이상이라 "기준 없음" 분기가 없다)', '1',
         jsonb_array_length(public.bot_self_criteria_default())::text
  union all
  select 33, 'ⓑ 기본 기준 문장의 유일한 출처가 이 함수다(앱은 받아서 보여 준다)',
         '사진에 내가 하기로 한 일을 끝낸 모습이 보인다',
         (public.bot_self_criteria_default() ->> 0)

  -- 스키마
  union all
  select 40, 'battles.bot_judge 컬럼이 있다(판정자)', '1',
         (select count(*)::text from information_schema.columns
          where table_schema = 'public' and table_name = 'battles' and column_name = 'bot_judge')
  union all
  select 41, 'battles 연습 대결 제약 4개(판정자 값·판정자 짝·속도전 전용·상대가 봇)', '4',
         (select count(*)::text from pg_constraint
          where conrelid = 'public.battles'::regclass
            and conname in ('battles_bot_judge_check',
                            'battles_bot_judge_pair_check',
                            'battles_bot_speed_only_check',
                            'battles_bot_opponent_check'))
  union all
  select 42, '판정자 값은 ai·self·auto 셋뿐이다', 'true',
         (select (pg_get_constraintdef(oid) like '%''ai''%'
              and pg_get_constraintdef(oid) like '%''self''%'
              and pg_get_constraintdef(oid) like '%''auto''%')::text
          from pg_constraint
          where conrelid = 'public.battles'::regclass
            and conname = 'battles_bot_judge_check')
  union all
  select 43, '판정자 짝 제약은 "판정자 있음 = 연습 대결"이다', 'true',
         (select (pg_get_constraintdef(oid) like '%is_bot%')::text
          from pg_constraint
          where conrelid = 'public.battles'::regclass
            and conname = 'battles_bot_judge_pair_check')
  union all
  select 44, 'verdict_source에 self가 들어갔다(내가 내 증거를 판정했다)', 'true',
         (select (pg_get_constraintdef(oid) like '%''self''%')::text
          from pg_constraint
          where conrelid = 'public.battle_submissions'::regclass
            and conname = 'battle_submissions_verdict_source_check')
  union all
  select 45, 'min_verdict에 deferred가 들어갔다(봇은 판정하지 않는다)', 'true',
         (select (pg_get_constraintdef(oid) like '%''deferred''%')::text
          from pg_constraint
          where conrelid = 'public.battle_judgments'::regclass
            and conname = 'battle_judgments_min_verdict_check')
  union all
  select 46, 'battle_submissions.captured_at이 null을 받는다(봇 행만)', 'YES',
         (select is_nullable from information_schema.columns
          where table_schema = 'public' and table_name = 'battle_submissions'
            and column_name = 'captured_at')
  union all
  select 47, 'battles 연습 대결 조건부 인덱스 2개(정산·계수가 그대로 탄다)', '2',
         (select count(*)::text from pg_indexes
          where schemaname = 'public' and tablename = 'battles'
            and indexname in ('battles_bot_active_idx', 'battles_bot_creator_started_idx'))

  -- 데이터 불변식(백필 포함)
  union all
  select 50, '** 판정자 없는 연습 대결이 없다 **(A단계 백필이 끝났다)', '0',
         (select count(*)::text from public.battles where is_bot and bot_judge is null)
  union all
  select 51, '** 판정자가 붙은 사람 대결이 없다 **(가장 위험한 전파의 바닥)', '0',
         (select count(*)::text from public.battles where not is_bot and bot_judge is not null)
  union all
  select 52, '연습 대결은 전부 속도전이다(품질전 연습은 성립하지 않는다)', '0',
         (select count(*)::text from public.battles where is_bot and type <> 'speed')
  union all
  select 53, '사진 없는 제출은 봇 행뿐이다', '0',
         (select count(*)::text from public.battle_submissions
          where captured_at is null and user_id <> public.bot_user_id())

  -- 권한
  union all
  select 60, 'authenticated는 bot_user_id를 실행할 수 있다(CHECK 식에서 쓴다)', 'true',
         has_function_privilege('authenticated', 'public.bot_user_id()', 'execute')::text
  union all
  select 61, 'anon은 bot_user_id를 실행할 수 없다', 'false',
         has_function_privilege('anon', 'public.bot_user_id()', 'execute')::text
  union all
  select 62, 'authenticated는 연습 점수표·하루 상한을 실행할 수 없다', 'false/false',
         concat_ws('/',
           has_function_privilege('authenticated', 'public.bot_outcome_score_delta(text)', 'execute')::text,
           has_function_privilege('authenticated', 'public.bot_daily_battle_limit()', 'execute')::text)
  union all
  select 63, 'anon·authenticated는 기본 기준 문장을 직접 읽을 수 없다(RPC로만 받는다)', 'false/false',
         concat_ws('/',
           has_function_privilege('anon', 'public.bot_self_criteria_default()', 'execute')::text,
           has_function_privilege('authenticated', 'public.bot_self_criteria_default()', 'execute')::text)
)
select case_no, description, expected, actual, expected = actual as ok
from results
union all
select 99, '전체', count(*)::text || '케이스',
       count(*) filter (where expected = actual)::text || ' 통과',
       bool_and(expected = actual)
from results
order by case_no;
