-- bot-redefine M3: 봇 구조를 지운다 — 과거 봇전 행 포함. ** 되돌릴 수 없다(파괴적). **
--
-- 근거: docs/specs/bot-redefine/design.md §0.1·§2.6·§2.7·§9.3 M3, 2026-12-01 오너 결정 2 → ** A안: 과거
-- 봇전 기록은 완전히 지운다. ** design의 M3는 "봇 행이 0이 아니면 멈춘다"는 단언이었으나 오너 결정으로
-- ** 남은 과거 봇전 행이 있어도 지운다 ** 로 바뀌었다(plan.md "M3를 오너 결정 A로 바꾼 자리").
--
-- ** 적용 순서 **: M2(20261201120100) + Edge submit-solo-evidence 배포 + 흐름 스모크 통과 뒤에만 이 파일을
-- migrations/ 폴더에 되돌려 놓고 `db push --dry-run`으로 이 파일 하나만 나오는지 본 뒤 적용한다.
-- ** 적용 전에 오너 운영 절차 S의 6a 질의로 봇전 증거 사진 폴더 목록을 뽑아 둔다 ** (plan.md). Supabase는
-- storage.objects의 SQL 직접 삭제를 막으므로 이 파일은 사진 파일을 지우지 못한다 - 지운 행 수와 함께
-- 사진은 Storage API로 따로 지운다(6b 고아 질의로 사후에도 찾을 수 있다).
--
-- ** 점수(봇전 ±1)는 되돌린다 ** (2026-12-01 오너 결정, plan.md 결정 필요 1). 기록을 지우면 그 점수를 설명할
-- 근거가 사라지므로 점수도 봇전 이전으로 돌린다. 되돌리는 양은 각 판에 ** 실제로 반영된 ** 값
-- (`battle_participants.score_delta_applied`, 하한에 걸렸으면 그만큼 작게 기록돼 있다)의 사용자별 합이고,
-- 결과에도 하한 0을 건다. 승/패/무 전적은 봇전과 섞인 적이 없어 손대지 않는다.
--
-- ## 어느 상태에서 시작해도 같은 끝에 닿는다 (design §9.2)
-- 2차 마이그레이션(20261127120000/100/200)이 원격에 없음/A/A+B/A+B+C 어느 쪽이어도 같은 끝이다:
-- bot_topic_id·bot_battle_topics(C가 지웠을 수 있다)와 bot_judge(A가 만들었을 때만 있다)·그 제약들은
-- 전부 `if exists`다.
--
-- ## 지우는 순서와 FK
-- battles(id)를 가리키는 자식은 전부 on delete cascade다(battle_participants·battle_submissions·
-- battle_judgments·notification_outbox·ai_judgment_jobs·criteria_checks.battle_id). notification_dismissals는
-- notification_outbox(id) on delete cascade다. ** cascade에 기대지 않고 자식부터 명시적으로 지운다 ** -
-- 테이블별로 지운 수를 셀 수 있고, 어떤 FK가 cascade가 아니어도 순서로 막히지 않는다.
-- 봇 profiles 행을 지우기 전에 봇을 가리키는 ** 사람 대결 쪽 ** 참조가 남았는지 본다. profiles(id)를
-- 가리키는 battles.opponent_id·creator_id는 on delete cascade라, 사람 대결 행이 봇을 가리키고 있으면 봇
-- 프로필 삭제가 그 사람 대결까지 지운다. 그런 행은 데이터 손상이므로 ** 조용히 지우지 않고 멈춘다. **
do $$
declare
  v_bot uuid := public.bot_user_id();
  v_ids uuid[];
  v_battles integer;
  v_participants integer;
  v_submissions integer;
  v_judgments integer;
  v_outbox integer;
  v_dismissals integer;
  v_jobs integer;
  v_checks integer;
  v_battles_deleted integer;
  v_scores_restored integer;
begin
  -- 봇전 = is_bot 하나로 고른다(상태와 무관하게 전부 - 진행 중이던 판은 M2가 이미 cancelled로 닫았다).
  -- opponent_id = 봇이면서 is_bot이 아닌 행은 여기서 고르지 않는다 - battles_bot_opponent_check가 막아 생길
  -- 수 없지만, 생겼다면 아래 손상 검사가 잡아 ** 조용히 지우지 않고 멈춘다 ** (리뷰 제안 4).
  select coalesce(array_agg(id), '{}') into v_ids
  from public.battles
  where is_bot;

  v_battles := coalesce(array_length(v_ids, 1), 0);

  -- 점수 되돌리기(오너 결정): 지우기 전에, 봇전으로 반영된 점수의 사용자별 합을 뺀다.
  update public.player_stats s
     set score = greatest(0, s.score - t.bot_sum)
    from (
      select p.user_id, sum(p.score_delta_applied) as bot_sum
      from public.battle_participants p
      where p.battle_id = any (v_ids)
        and p.user_id is distinct from v_bot
        and p.score_delta_applied is not null
      group by p.user_id
    ) t
   where s.user_id = t.user_id
     and t.bot_sum <> 0;
  get diagnostics v_scores_restored = row_count;

  delete from public.notification_dismissals d
  using public.notification_outbox o
  where o.id = d.notification_id and o.battle_id = any (v_ids);
  get diagnostics v_dismissals = row_count;

  delete from public.notification_outbox where battle_id = any (v_ids);
  get diagnostics v_outbox = row_count;

  delete from public.ai_judgment_jobs where battle_id = any (v_ids);
  get diagnostics v_jobs = row_count;

  delete from public.battle_judgments where battle_id = any (v_ids);
  get diagnostics v_judgments = row_count;

  delete from public.battle_submissions where battle_id = any (v_ids);
  get diagnostics v_submissions = row_count;

  delete from public.battle_participants where battle_id = any (v_ids);
  get diagnostics v_participants = row_count;

  delete from public.criteria_checks where battle_id = any (v_ids);
  get diagnostics v_checks = row_count;

  delete from public.battles where id = any (v_ids);
  get diagnostics v_battles_deleted = row_count;

  raise notice 'bot-redefine M3: 과거 봇전 % 판을 지웠다 (battles %, battle_participants %, '
               'battle_submissions %, battle_judgments %, notification_outbox %, '
               'notification_dismissals %, ai_judgment_jobs %, criteria_checks %). '
               '봇전 점수를 사용자 %명에게서 되돌렸다.',
    v_battles, v_battles_deleted, v_participants, v_submissions, v_judgments, v_outbox,
    v_dismissals, v_jobs, v_checks, v_scores_restored;

  -- 봇을 가리키는 것이 남았으면 사람 대결 쪽 데이터 손상이다. 봇 프로필 삭제가 cascade로 그 행을
  -- 지우기 전에 멈춘다(트랜잭션 전체가 되돌아간다 - 위 삭제도 함께).
  if exists (
       select 1 from public.battles b
       where v_bot in (b.creator_id, b.opponent_id, b.winner_id, b.forfeited_by)
     )
     or exists (select 1 from public.battle_participants where user_id = v_bot)
     or exists (select 1 from public.battle_submissions where user_id = v_bot)
     or exists (
       select 1 from public.battle_judgments where judge_id = v_bot or superior_id = v_bot
     )
     or exists (select 1 from public.notification_outbox where recipient_id = v_bot)
     or exists (select 1 from public.ai_judgment_jobs where target_id = v_bot) then
    raise exception 'bot-redefine M3: 봇전이 아닌 행이 연습 봇을 가리킨다. 지우지 않고 멈춘다.';
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 봇 제약·인덱스·컬럼·주제 테이블
-- ---------------------------------------------------------------------------
alter table public.battles
  drop constraint if exists battles_bot_topic_pair_check,
  drop constraint if exists battles_bot_judge_check,
  drop constraint if exists battles_bot_judge_pair_check,
  drop constraint if exists battles_bot_speed_only_check,
  drop constraint if exists battles_bot_opponent_check;

drop index if exists public.battles_bot_active_idx;
drop index if exists public.battles_bot_creator_started_idx;

-- bot_topic_id가 bot_battle_topics를 가리키므로 컬럼을 먼저 지운다(2차 C가 적용됐으면 둘 다 이미 없다).
alter table public.battles
  drop column if exists bot_topic_id,
  drop column if exists bot_judge,
  drop column if exists is_bot;

drop table if exists public.bot_battle_topics;

-- ---------------------------------------------------------------------------
-- 2차 A가 넓힌 값 둘을 봇 이전으로 되돌린다
-- ---------------------------------------------------------------------------
-- 'self'(내가 판정)와 'deferred'(봇은 판정하지 않는다)는 봇전 행에만 있었고 위에서 함께 지워졌다.
-- 남은 행이 있으면 아래 add constraint가 실패해 트랜잭션 전체가 되돌아간다(조용히 고치지 않는다).
alter table public.battle_submissions
  drop constraint if exists battle_submissions_verdict_source_check;
alter table public.battle_submissions
  add constraint battle_submissions_verdict_source_check
    check (verdict_source in ('opponent', 'auto', 'ai'));

comment on column public.battle_submissions.verdict_source is
  '최소 기준 결론을 누가 정했는지: opponent(상대가 승인) / auto(판정 기한 경과로 자동 승인) / '
  'ai(불복 후 AI 재판정, 혼자 도전에서는 마무리 사진의 AI 판정). null이면 아직 결론이 없다.';

alter table public.battle_judgments
  drop constraint if exists battle_judgments_min_verdict_check;
alter table public.battle_judgments
  add constraint battle_judgments_min_verdict_check
    check (min_verdict in ('approve', 'reject'));

comment on column public.battle_judgments.min_verdict is
  '상대 제출의 최소 기준 통과 여부. approve = 승인, reject = 불복(AI가 다시 본다).';

-- ---------------------------------------------------------------------------
-- 사진 없는 제출의 예외를 스키마에서 지운다 (design §2.6)
-- ---------------------------------------------------------------------------
-- 봇 제출 행(captured_at null)은 위에서 봇전과 함께 지워졌다. 사람·혼자 도전 제출 경로는 첫 줄에서
-- p_captured_at is null을 거부하므로 null 행이 남아 있을 수 없다 - 남아 있으면 set not null이 실패해 멈춘다.
alter table public.battle_submissions
  drop constraint if exists battle_submissions_captured_at_check;
alter table public.battle_submissions
  alter column captured_at set not null;

comment on column public.battle_submissions.captured_at is
  '앱이 보낸 촬영 시각. 거부 판단(대조)에만 쓰고 승부와 AI 전송에는 쓰지 않는다. 예외 없이 not null이다 '
  '(사진 없는 제출은 어떤 경로로도 없다).';

comment on column public.battle_participants.has_submitted is
  '이 사람이 증거를 제출했는지. 시각·사진·통과 여부는 담지 않으므로 상대에게 보여도 된다.';

-- ---------------------------------------------------------------------------
-- 봇 profiles 행과 bot_user_id()
-- ---------------------------------------------------------------------------
-- 봇은 player_stats·nickname_states 행이 없다(20261120120000, 20261124140100:38·72). 위 do 블록이 봇을
-- 가리키는 행이 없음을 확인했으므로 cascade로 함께 사라지는 사람 데이터가 없다.
-- bot_user_id()는 위에서 지운 두 CHECK 식에만 들어 있었다.
delete from public.profiles where id = '00000000-0000-0000-0000-00000000b07b';

drop function if exists public.bot_user_id();

comment on column public.battles.status is
  'pending(모집 중) -> active(매칭됨, 제출 창) -> judging(상호 판정 창, 두 유형 공통) -> '
  'finished(승자 있음 - 혼자 도전은 승자 없이 지킴/못 지킴) | draw | voided(AI 판정이 끝내 실패) | '
  'cancelled. disputed는 유료 재심용 개념으로만 남고 MVP의 어떤 함수도 이 값을 쓰지 않는다. '
  '혼자 도전(is_solo)은 pending을 거치지 않고 active로 시작하며 judging에 들어가지 않는다 '
  '(active -> finished | voided | cancelled, 마무리 사진의 AI 판정은 active 안에서 돈다).';

-- ---------------------------------------------------------------------------
-- 남은 봇 흔적 — 지운 테이블을 가리키던 주석 (리뷰 제안 5)
-- ---------------------------------------------------------------------------
-- 20261124140000_nickname.sql이 이 테이블 주석에서 "bot_battle_topics와 같은 모양"이라고 했는데 그 테이블은
-- 위에서 사라졌다. 표 내용은 바꾸지 않으므로 assert_nickname_pool_valid()를 부를 필요가 없다(주석만).
-- 예약어 '연습봇'은 사칭 방지로 남긴다 - 근거 문장 정리는 별명 표를 바꾸는 다음 마이그레이션 몫이다(plan.md).
comment on table public.nickname_words is
  '무작위 기본 별명(형용사 + 공백 + 명사)의 단어표. 운영자가 마이그레이션으로만 넣는다. '
  '** 운영 규칙: 이 테이블이나 nickname_blocked_terms를 바꾸는 마이그레이션은 마지막 줄에 '
  'select public.assert_nickname_pool_valid(); 를 둔다 ** - 새 금칙어가 기본 별명 조합과 겹치면 '
  '그 마이그레이션이 적용 시점에 실패하게 해, 가입(handle_new_user) 시점에 실패하지 않게 한다. '
  'RLS 켜고 정책 0개 + revoke all - 앱에 내려보내지 않는다.';
