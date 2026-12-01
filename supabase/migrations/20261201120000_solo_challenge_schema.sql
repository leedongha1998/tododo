-- bot-redefine M1: 혼자 도전 스키마 — battles.is_solo, solo_challenges, player_stats.solo_streak,
-- 상수 함수, 결론 순수 함수 solo_outcome.
--
-- 근거: docs/specs/bot-redefine/spec.md(2026-12-01 확정판, R1~R16), design.md §1~§3·§9.3 M1.
--
-- ** 이 파일은 추가만 한다. ** 사람 대결·봇전 행에서 새 제약은 전부 참이다(is_solo 기본값 false).
-- 이 단계만 적용된 상태에서는 혼자 도전을 만드는 RPC가 없어 is_solo=true인 행이 생길 수 없다
-- (M2가 start_solo_challenge·start_solo_replay를 만든다). 봇 구조는 건드리지 않는다(M2·M3 몫).
--
-- 혼자 도전 = battles 한 행(is_solo) + solo_challenges 한 행(1:1). 상대가 없고(opponent_id null),
-- 승자가 없고(winner_id null), 결과는 solo_challenges.result가 말한다. 상태는 기존 7개의 부분집합
-- (active -> finished | voided | cancelled)이고 새 상태를 만들지 않는다(design 원칙 1·2).

-- ---------------------------------------------------------------------------
-- battles: is_solo + 모양 제약 + finished의 "승자 있음" 예외
-- ---------------------------------------------------------------------------
alter table public.battles add column is_solo boolean not null default false;

-- 모양: 속도전으로 저장하고(마감·제출 원장·AI 최소 기준 잡을 그대로 쓴다) 상대·우열 기준·승자가 없다.
-- 상태: pending(모집)·judging(상호 판정 창)·draw·disputed에 도달하지 않는다. AI 판정은 active 안에서
-- 돈다(design §1.2 - 미달 뒤 재도전을 위해 judging -> active로 되돌아가는 전이를 만들지 않는다).
alter table public.battles
  add constraint battles_solo_shape_check
    check (not is_solo or (type = 'speed' and opponent_id is null
                           and superiority_criteria is null and winner_id is null)),
  add constraint battles_solo_status_check
    check (not is_solo or status in ('active', 'finished', 'voided', 'cancelled'));

-- finished는 승자가 있다(20260915120100). 혼자 도전의 finished(지킴·못 지킴)만 예외다.
alter table public.battles drop constraint battles_finished_has_winner;
alter table public.battles add constraint battles_finished_has_winner
  check (status <> 'finished' or winner_id is not null or is_solo);

comment on column public.battles.is_solo is
  '혼자 도전(bot-redefine)인지. 상대·승자가 없고 type은 speed로 저장한다. 모집(pending)을 거치지 '
  '않고 active로 시작하며 judging에 들어가지 않는다(마무리 사진의 AI 판정은 active 안에서 돈다). '
  '결과(지킴/못 지킴과 사유)는 solo_challenges.result, 점수 반영값은 battle_participants.'
  'score_delta_applied, 연속 지킴은 player_stats.solo_streak.';

-- 하루 2회 계수(solo_daily_used)와 정산 cron(settle_due_solo_challenges)이 전체 스캔을 하지 않게.
create index battles_solo_creator_started_idx
  on public.battles (creator_id, started_at) where is_solo;
create index battles_solo_active_idx
  on public.battles (deadline_at) where is_solo and status = 'active';

-- ---------------------------------------------------------------------------
-- solo_challenges: 혼자 도전에만 있는 사실 (1:1)
-- ---------------------------------------------------------------------------
-- 시작 사진은 판정 대상이 아니므로 battle_submissions(판정 원장, 참가자당 한 행)에 넣지 않는다
-- (design §1.5). 넣으면 마무리 제출과 unique가 부딪치고 "제출 행이 있는가"로 읽는 기존 코드가
-- 시작 사진을 마무리로 오해한다.
create table public.solo_challenges (
  battle_id uuid primary key references public.battles (id) on delete cascade,
  user_id uuid not null references public.profiles (id),
  -- least(시작 + 5분, 마감). 이 시각까지 시작 증명이 없으면 못 지킴(시작하지 않음).
  start_window_until timestamptz not null,
  -- 시작 증명의 서버 수신 시각과 수단(photo = 시작 사진, finish = 창 안 마무리 제출).
  start_proved_at timestamptz,
  start_proof text
    constraint solo_challenges_start_proof_check check (start_proof in ('photo', 'finish')),
  -- 'photo'일 때만. 탈퇴 시 경로만 null이 된다(battle_submissions.object_path와 같은 규칙).
  start_photo_path text,
  start_captured_at timestamptz,
  -- 받아들인 마무리 제출 수 = 마무리 판정 요청 수. 상한 2는 solo_finish_attempt_limit()이 유일한
  -- 출처이고 이 CHECK는 같은 값을 적은 이중 안전장치다(바꿀 때 함께 고친다).
  finish_count smallint not null default 0
    constraint solo_challenges_finish_count_check check (finish_count between 0 and 2),
  -- 재도전 유예 마감(design §1.7). 첫 미달이 마감 5분 전 이후(마감 뒤 포함)에 기록되면 그 기록
  -- 시각 + 5분. 서버(record_min_criteria_verdict)만 쓴다.
  retry_deadline_at timestamptz,
  result text
    constraint solo_challenges_result_check
      check (result in ('kept', 'not_started', 'below_criteria', 'deadline_passed', 'forfeit')),
  result_at timestamptz,
  -- 다시 걸기의 출처(R12). 출처 기록이 지워지면(탈퇴로는 지워지지 않는다) 끊긴다.
  replay_of uuid references public.battles (id) on delete set null,
  created_at timestamptz not null default now(),
  constraint solo_start_proof_pair check ((start_proved_at is null) = (start_proof is null)),
  constraint solo_start_photo_pair check ((start_proof = 'photo') = (start_captured_at is not null)),
  constraint solo_retry_grace_check check (retry_deadline_at is null or finish_count >= 1),
  constraint solo_result_pair check ((result is null) = (result_at is null))
);

comment on table public.solo_challenges is
  '혼자 도전(battles.is_solo)의 1:1 보조 행: 시작 창·시작 증명·시작 사진·마무리 판정 횟수·재도전 '
  '유예·결과 사유·다시 걸기 출처. 쓰기는 서버 함수만(start_solo_row·accept_solo_evidence·'
  'record_min_criteria_verdict·finalize_solo_challenge·delete_account). 본인 행만 읽는다.';
comment on column public.solo_challenges.start_window_until is
  '시작 증명 창의 끝 = least(시작 + solo_start_window(), 마감). 서버 시각.';
comment on column public.solo_challenges.start_proof is
  'photo = 창 안에 시작 사진을 받았다(내용은 판정하지 않는다, AI 0회), finish = 창 안에 마무리 '
  '제출이 확정됐다(그 제출 트랜잭션에서 채운다). null = 아직 증명 없음.';
comment on column public.solo_challenges.retry_deadline_at is
  '재도전 유예 마감(design §1.7). 첫 마무리 판정이 미달이고 그 기록 시각에 마감까지 '
  'solo_retry_grace()만큼 남지 않았으면 기록 시각 + 유예. 유예는 두 번째 사진을 받는 시간만 '
  '늘리고 횟수는 늘리지 않는다(finish_count <= 2). 조건상 언제나 battles.deadline_at보다 뒤다.';
comment on column public.solo_challenges.result is
  'kept(지킴) / not_started(5분 안에 시작 증명 없음) / below_criteria(마무리 기준 미달) / '
  'deadline_passed(마감까지 마무리 없음) / forfeit(포기, 동의 철회 포함). voided·cancelled면 null.';

alter table public.solo_challenges enable row level security;

create policy "users can view their own solo challenges"
  on public.solo_challenges for select
  to authenticated
  using (user_id = auth.uid());

-- 쓰기 정책은 두지 않는다. 기본 그랜트도 회수해 두 겹으로 막는다.
revoke insert, update, delete on table public.solo_challenges from anon, authenticated;

create index solo_challenges_user_idx on public.solo_challenges (user_id);

-- ---------------------------------------------------------------------------
-- player_stats.solo_streak: 연속 지킴 (R10)
-- ---------------------------------------------------------------------------
-- 마지막 못 지킴 이후 지킴이 몇 번 이어졌는가. 지킴 +1, 못 지킴 0, 무효·안 한 날 그대로.
-- 쓰는 곳은 finalize_solo_challenge 하나다. 본인 행만 읽히고(RLS) get_player_card는 키를 골라
-- 담으므로(score·wins·losses·draws) 남에게 새지 않는다. 기능이 켜지는 날 모두 0(백필 없음).
alter table public.player_stats
  add column solo_streak integer not null default 0
    constraint player_stats_solo_streak_check check (solo_streak >= 0);

comment on column public.player_stats.solo_streak is
  '혼자 도전 연속 지킴("N번 연속 지킴"). 지킴마다 +1, 못 지킴이 확정되면 0, 무효·도전 없는 날은 '
  '그대로. 점수를 주지 않는다. 본인만 본다(get_player_card에 넣지 않는다).';

-- ---------------------------------------------------------------------------
-- 상수 함수 — 값의 유일한 출처 (design §2.3)
-- ---------------------------------------------------------------------------
create function public.solo_daily_limit()
returns integer
language sql
immutable
parallel safe
as $$ select 2 $$;

comment on function public.solo_daily_limit is
  '혼자 도전 하루 상한(KST 자정, 시작 기준, 새 도전과 다시 걸기 합산). 내부 전용.';

create function public.solo_start_window()
returns interval
language sql
immutable
parallel safe
as $$ select interval '5 minutes' $$;

comment on function public.solo_start_window is
  '시작 증명 창의 길이(R9). 시작한 순간부터, 마감이 더 이르면 마감까지. 내부 전용.';

create function public.solo_retry_grace()
returns interval
language sql
immutable
parallel safe
as $$ select interval '5 minutes' $$;

comment on function public.solo_retry_grace is
  '재도전 유예의 길이(design §1.7, 2026-12-01 오너 결정 7). 시작 증명 창과 같은 값. 내부 전용.';

create function public.solo_finish_attempt_limit()
returns integer
language sql
immutable
parallel safe
as $$ select 2 $$;

comment on function public.solo_finish_attempt_limit is
  '도전 하나의 마무리 제출(= 마무리 AI 판정) 상한(R4). solo_challenges.finish_count CHECK의 2와 '
  '같은 값이다(바꿀 때 함께 고친다). 내부 전용.';

-- 재제출 기한 = 마감과 유예 마감 중 늦은 쪽. accept_solo_evidence·solo_outcome·Storage 업로드
-- 정책 세 자리가 이 함수 하나로 같은 식을 쓴다(design §1.7 "어디서 서버가 보나").
--
-- authenticated에 EXECUTE를 주는 이유: Storage 업로드 정책 식(사용자 롤로 평가된다)에 들어간다
-- (bot_user_id()가 CHECK 식에 들어가 authenticated에 열어 둔 것과 같은 이유). 시각 둘을 받아 큰
-- 쪽을 돌려줄 뿐 아무것도 읽지 않으므로 열어도 새는 것이 없다.
create function public.solo_resubmit_until(p_deadline_at timestamptz, p_retry_deadline_at timestamptz)
returns timestamptz
language sql
immutable
parallel safe
as $$ select greatest(p_deadline_at, coalesce(p_retry_deadline_at, p_deadline_at)) $$;

comment on function public.solo_resubmit_until is
  '혼자 도전 마무리 사진을 받는 마지막 시각 = greatest(마감, coalesce(유예 마감, 마감)). 유예는 '
  '늘리기만 한다. Storage 업로드 정책 식에서 쓰므로 authenticated에도 EXECUTE를 준다.';

-- 오늘(KST) 시작한 혼자 도전 수. 원장 없이 battles를 센다(봇전 계수 식 그대로). voided만 빼서
-- 그날의 횟수를 돌려준다 - 포기·시작 증명 실패·지킴·못 지킴·취소는 센다(spec). 새 도전과 다시
-- 걸기가 같은 행을 만들므로 합산이 구조로 성립한다.
create function public.solo_daily_used(p_user uuid)
returns integer
language sql
stable
set search_path = public
as $$
  select count(*)::integer
  from public.battles
  where is_solo
    and creator_id = p_user
    and status <> 'voided'
    and started_at >= (((now() at time zone 'Asia/Seoul')::date)::timestamp at time zone 'Asia/Seoul')
$$;

comment on function public.solo_daily_used is
  '오늘(KST) 이 사용자가 시작한 혼자 도전 수(voided 제외). 상한은 solo_daily_limit(). 내부 전용.';

revoke execute on function public.solo_daily_limit() from public, anon, authenticated;
revoke execute on function public.solo_start_window() from public, anon, authenticated;
revoke execute on function public.solo_retry_grace() from public, anon, authenticated;
revoke execute on function public.solo_finish_attempt_limit() from public, anon, authenticated;
revoke execute on function public.solo_daily_used(uuid) from public, anon, authenticated;
revoke execute on function public.solo_resubmit_until(timestamptz, timestamptz) from public, anon;
grant execute on function public.solo_resubmit_until(timestamptz, timestamptz) to authenticated;

-- ---------------------------------------------------------------------------
-- solo_outcome: "지금 끝났는가, 끝났다면 무엇인가" (순수 함수, design §1.4)
-- ---------------------------------------------------------------------------
-- 결과를 정하는 다섯 자리(마무리 판정 기록, 시작 창 만료, 마감·유예 만료, 포기 전 정산, 화면의
-- 깨우기)가 전부 이 함수를 부른다. 데이터를 읽지 않으므로 같은 입력이면 누가 언제 불러도 같다.
-- 포기는 이 함수의 결과가 아니라 사용자 행동이다(forfeit_battle이 wait일 때만 포기로 끝낸다).
--
-- 마감은 판정을 대신하지 않는다: 판정 중(meets null)이면 마감·유예가 지나도 wait이고, 통과면
-- 판정이 마감 뒤에 끝나도 kept다(제출 자체는 받은 창 안이었다 - accept_solo_evidence가 보장).
create function public.solo_outcome(
  p_now timestamptz,
  p_start_window_until timestamptz,
  p_deadline_at timestamptz,
  p_retry_deadline_at timestamptz,
  p_start_proved boolean,
  p_has_finish boolean,
  p_finish_meets boolean,
  p_finish_count integer
)
returns text
language sql
immutable
set search_path = public
as $$
  select case
    when not coalesce(p_start_proved, false) then
      case when p_now >= p_start_window_until then 'not_started' else 'wait' end
    when coalesce(p_has_finish, false) then
      case
        when p_finish_meets is true then 'kept'
        when p_finish_meets is null then 'wait'
        when p_finish_count >= public.solo_finish_attempt_limit() then 'below_criteria'
        when p_now >= public.solo_resubmit_until(p_deadline_at, p_retry_deadline_at)
          then 'below_criteria'
        else 'wait'
      end
    when p_now >= p_deadline_at then 'deadline_passed'
    else 'wait'
  end
$$;

comment on function public.solo_outcome is
  '혼자 도전 결론(순수): wait | kept | not_started | below_criteria | deadline_passed. 시작 미증명이면 '
  '창 만료로 not_started, 마무리가 있으면 통과 kept / 판정 중 wait / 미달은 횟수를 다 썼거나 재제출 '
  '기한(solo_resubmit_until)이 지나면 below_criteria, 마무리가 없으면 마감 경과로 deadline_passed. '
  '내부 전용.';

revoke execute on function public.solo_outcome(
  timestamptz, timestamptz, timestamptz, timestamptz, boolean, boolean, boolean, integer
) from public, anon, authenticated;
