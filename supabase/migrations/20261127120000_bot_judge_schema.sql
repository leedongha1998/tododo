-- bot-battle-judged A단계: 판정자 컬럼·두 새 허용값·하루 2회 상한. **추가만 하므로 되돌릴 수 있다.**
--
-- 근거: docs/specs/bot-battle-judged/design.md §2(데이터 모델)·§9(A단계),
--       같은 폴더 spec.md T1·T10·T11·T13(오너 확정), 오너 답변 3(과거 기록 'auto' 백필 승인).
--
-- 이 단계가 하는 일 한 줄
--   **연습 대결에 "누가 판정하는가"를 적는 칸을 만들고, 그 판정 결과가 들어갈 두 값을 허용한다.**
--   판정을 실제로 받고 쓰는 함수는 B단계다. 이 파일에는 RPC가 없다.
--
-- 핵심 규칙
--   - **사람 대결은 한 줄도 달라지지 않는다.** 새 컬럼은 is_bot 행에만 붙고(pair_check), 새 허용값
--     ('self'·'deferred')을 쓰는 자리는 B단계의 봇 분기뿐이다. CHECK를 **넓히기만** 하므로 기존 행은
--     전부 그대로 통과한다.
--   - **과거 연습 기록은 'auto'로 백필한다**(오너 승인). 그 판들은 실제로 "판정 없이 자동 승인"됐다 -
--     'self'/'ai'를 넣으면 거짓이고, 비워 두면 아래 pair_check에 걸린다. **승/패와 점수는 손대지
--     않는다**(점수표가 안 바뀌므로 기록의 뜻도 안 바뀐다). 앱은 이 값에 판정자 줄·태그를 그리지
--     않는다.
--   - **하루 상한의 출처가 함수 하나가 된다.** 리터럴 3이 박혀 있던 두 자리(start_bot_battle·
--     list_bot_battle_topics)는 B·C단계에서 사라진다.
--
-- ** A만 적용된 구간에서는 연습 대결 시작이 실패한다 ** - 옛 start_bot_battle(uuid)이 bot_judge를
-- 쓰지 않아 battles_bot_judge_pair_check에 걸린다. 배포 전이고 스토어 빌드가 없어 감수하되, A와 B를
-- **같은 작업 세션에서 이어** 적용해 그 구간을 분 단위로 묶는다(design §9). 사람 대결·제출·판정·정산은
-- 이 파일에서 아무 영향이 없다.
--
-- 적용 전 확인(오너) — 아래 두 질의로 백필 대상 수를 먼저 본다(지울 것은 없고 채우기만 한다).
--   select count(*) from public.battles where is_bot;                          -- 백필 대상 수(실측 0)
--   select count(*) from public.battles where not is_bot and bot_topic_id is not null;  -- 0이어야 한다
--
-- ** 이 파일은 옛 제약 battles_bot_topic_pair_check를 지운다 **(아래 근거). 제약 하나를 지우는 것은
-- 되돌릴 수 있고(같은 CHECK를 다시 add하면 된다) 컬럼·테이블은 건드리지 않으므로 "추가만 한다"는
-- 성질은 그대로다.

-- ---------------------------------------------------------------------------
-- battles.bot_judge: ⓐ(AI 판정) / ⓑ(내 판정) / auto(이 변경 전의 과거 기록)
-- ---------------------------------------------------------------------------
-- ** t_bot처럼 숨길 값이 아니다. ** 사용자가 직접 고른 값이고, spec은 오히려 "시작 뒤 화면에서 누가
-- 판정했는지가 보인다"를 요구한다(spec "판정자 선택과 동의 관문"). 그래서 battles 행에 두고 참가자가
-- 읽게 한다 - t_bot은 반대 이유로 봇의 제출 행에 있다(모체 design §1.4).
--
-- 옛 bot_topic_id와 그 짝 제약은 **C단계**에서 지운다. 이 파일에서 같이 지우지 않는 이유는 그쪽이
-- 되돌릴 수 없는 파괴적 변경이라 적용 단계를 따로 끊어야 하기 때문이다(design §9).
-- ** 옛 짝 제약을 여기서 지운다(C가 아니라 A에서). **
-- 2026-11-27 reviewer 차단 1: 이 줄이 C에 있으면 A·B만 적용된 구간에서 start_bot_battle_row의
-- insert가 is_bot=true, bot_topic_id=null이 되어 `(null is not null) = true` → false로 제약을
-- 위반한다. 즉 ** 두 길의 시작이 어느 경로로도 성공하지 못하고 ** B 직후 스모크는 첫 호출에서
-- 죽는다(실패 목록도 나오지 않는다). 제약 하나를 지우는 것은 되돌릴 수 있으므로(C가 지우는
-- 테이블·컬럼과 성질이 다르다) A에 있어도 이 파일의 "추가만 한다"는 성질이 깨지지 않는다.
--
-- 이 제약이 하던 일("주제 없는 연습도, 주제가 붙은 사람 대결도 없다")은 아래
-- battles_bot_judge_pair_check가 그대로 이어받는다. 컬럼 자체는 C가 지운다.
alter table public.battles drop constraint battles_bot_topic_pair_check;

alter table public.battles
  add column bot_judge text;

-- 과거 기록(2026-11-20 ~ 이 변경 전). aggregate 없이 한 번에 채운다.
-- ** 2026-11-27 리뷰 실측: 원격의 연습 대결 행은 0개다 ** (`select count(*) from battles where
-- is_bot` = 0). 그래서 이 update는 지금 0행을 고치고, 아래 pair_check도 기존 행에서 모두 참이다.
-- 다른 환경(앞으로 생길 데이터·다른 프로젝트)을 위해 남긴다.
update public.battles set bot_judge = 'auto' where is_bot and bot_judge is null;

-- pair_check가 옛 bot_topic_pair_check의 일을 그대로 한다: **판정자 없는 연습도, 판정자가 붙은 사람
-- 대결도 없다.** 이 제약이 "ⓑ의 자기 판정이 사람 대결로 번지지 않는다"의 바닥이다 - B단계의
-- accept_submission이 bot_judge를 보고 가르므로, 사람 대결 행에 그 값이 있을 수 없어야 한다.
alter table public.battles
  add constraint battles_bot_judge_check
    check (bot_judge is null or bot_judge in ('ai', 'self', 'auto')),
  add constraint battles_bot_judge_pair_check
    check ((bot_judge is not null) = is_bot);

comment on column public.battles.bot_judge is
  '연습 대결에서 내 사진을 판정하는 주체. ai = AI(Gemini)가 판정 창이 열릴 때 한 번 본다(동의 '
  '필요, 기준 생성 10회 한도를 쓴다), self = 내가 제출 자리에서 직접 판정한다(AI 호출 0회, 동의 '
  '불필요), auto = 이 변경(bot-battle-judged) 전에 판정 없이 자동 승인된 과거 기록. '
  '** 사람 대결은 언제나 null이다 **(battles_bot_judge_pair_check). 시작 뒤에 바꿀 수 없다 - 이 '
  '컬럼을 update하는 함수를 만들지 않는다(쓰는 자리는 두 start RPC의 insert뿐이다).';

-- ---------------------------------------------------------------------------
-- battle_submissions.verdict_source: 'self' 추가
-- ---------------------------------------------------------------------------
-- opponent = 상대가 승인 / auto = 판정 기한 경과 자동 승인 + 봇의 제출이 판정 없이 유효한 완료임 /
-- ai = AI 재판정 / ** self = 내가 내 증거를 판정했다(ⓑ) **.
--
-- reason은 ⓑ에서 언제나 null이다(자유 텍스트 사유를 만들지 않는다 - 판정 선택지는 정해진 버튼뿐).
alter table public.battle_submissions
  drop constraint battle_submissions_verdict_source_check;

alter table public.battle_submissions
  add constraint battle_submissions_verdict_source_check
    check (verdict_source in ('opponent', 'auto', 'ai', 'self'));

comment on column public.battle_submissions.verdict_source is
  '최소 기준 결론을 누가 냈는지. opponent = 상대의 승인, auto = 판정 기한 경과 자동 승인(연습 '
  '대결에서는 봇의 제출 행이 판정 없이 유효한 완료라는 뜻), ai = AI 재판정, '
  '** self = 연습 대결에서 내가 내 사진을 직접 판정했다 **(bot_judge = self). '
  'self인 행의 reason은 언제나 null이다(사유를 받지 않는다).';

-- ---------------------------------------------------------------------------
-- battle_judgments.min_verdict: 'deferred' 추가
-- ---------------------------------------------------------------------------
-- ** 봇은 의견을 가진 척하지 않는다. ** ⓐ에서 "봇이 불복했다"(reject)로 모델링하면 재판정 잡이
-- 공짜로 생기지만, spec이 그 모델링을 금지했다 - 봇은 비교할 사진도 의견도 없고, "거짓 불복은 이득이
-- 되지 않게"라는 장치의 뜻과 섞이면 사람 대결 쪽 설명이 흐려진다(spec "깨뜨리는 것" 3).
--
-- min_verdict_effect는 approve가 아닌 **모든 non-null 값에서 meets_criteria를 본다.** 그래서 이 값
-- 하나로 그 순수 함수를 한 줄도 고치지 않고 ⓐ·ⓑ의 결론이 흐른다(design §1.1).
alter table public.battle_judgments
  drop constraint battle_judgments_min_verdict_check;

alter table public.battle_judgments
  add constraint battle_judgments_min_verdict_check
    check (min_verdict in ('approve', 'reject', 'deferred'));

comment on column public.battle_judgments.min_verdict is
  '상대 제출의 최소 기준 통과 여부. approve = 승인, reject = 불복(AI가 다시 본다), '
  '** deferred = 이 판정자는 판정하지 않는다 - 이 제출의 결론은 다른 자리(AI 또는 제출자 본인)가 '
  '정한다. ** deferred는 연습 대결의 봇 행에만 쓰이고(open_judging_window가 auto=true로 넣는다) '
  'submit_judgment는 이 값을 받지 않는다(사람이 넣을 수 없다).';

-- ---------------------------------------------------------------------------
-- bot_daily_battle_limit(): 하루 상한의 유일한 출처
-- ---------------------------------------------------------------------------
-- 2회이고 **두 길이 합쳐서 쓴다**(spec T11). 3회에서 줄어든 근거는 하루 상한의 역할이 "점수 수확
-- 억제"에서 **비용 상한**으로 옮겨간 것이다 - 두 판 모두 ⓐ인 최악의 경우가 사용자당 하루 6요청이다.
--
-- 함수로 두는 이유: 리터럴이 박힌 자리가 둘 있었고(start_bot_battle의 >= 3, list_bot_battle_topics의
-- 'daily_limit', 3) 그 둘이 어긋나면 화면과 서버가 다른 숫자를 말한다. 앱도 이 값을 서버에서 받는다
-- (get_bot_battle_setup).
create function public.bot_daily_battle_limit()
returns integer
language sql
immutable
parallel safe
as $$ select 2 $$;

comment on function public.bot_daily_battle_limit is
  '연습 대결 하루 상한(KST 자정 경계). ** 두 길(AI 판정·내 판정)이 합쳐서 쓴다 ** - 각각 2회가 '
  '아니다. 상한 숫자가 코드에 나타나는 유일한 자리다(앱도 get_bot_battle_setup으로 받아 그린다). '
  '내부 전용.';

revoke execute on function public.bot_daily_battle_limit() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- bot_self_criteria_default(): ⓑ에서 기준을 비웠을 때 들어가는 한 줄
-- ---------------------------------------------------------------------------
-- ** 이 문장은 서버 규칙이고 앱에 복사하지 않는다. ** 10분 뒤 내가 이 문장으로 판정하므로 판정 기준
-- 그 자체다 - 앱이 같은 문장을 또 들고 있으면 두 자리가 어긋난다. 시작 화면은 get_bot_battle_setup이
-- 내준 값을 입력 칸 아래에 그대로 보여 준다.
--
-- 문안은 오너 답변 4(초안 승인). "눈으로 확인할 수 있는 최종 상태"라는 기존 기준 작성 규칙과 같은
-- 모양이라, 판정할 때 읽으면 무엇을 보라는 말인지가 분명하다.
--
-- is_criteria_list를 통과하는 모양이어야 한다(문자열 1~5개, 줄당 100자). 그래서 기준은 ⓑ에서도
-- **언제나 1줄 이상**이고, 화면에 "기준 없음" 분기가 생기지 않는다.
create function public.bot_self_criteria_default()
returns jsonb
language sql
immutable
parallel safe
as $$ select '["사진에 내가 하기로 한 일을 끝낸 모습이 보인다"]'::jsonb $$;

comment on function public.bot_self_criteria_default is
  '연습 대결(내가 판정)에서 기준을 비우고 시작했을 때 battles.min_criteria에 복사되는 한 줄. '
  '** 이 문장의 유일한 출처가 이 함수다 ** - 앱은 get_bot_battle_setup으로 받아 보여 주기만 한다. '
  '판정 기준으로 실제로 쓰이는 문장이므로 "눈으로 확인할 수 있는 최종 상태" 모양으로 적었다. 내부 전용.';

revoke execute on function public.bot_self_criteria_default() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- bot_daily_battles_used: 상한 함수 분리 + voided 제외 (재정의)
-- ---------------------------------------------------------------------------
-- 기준: 20261120120100_bot_battle_rpc.sql. 바뀐 것은 **조건 한 줄**이다.
--
-- ** voided는 그날의 횟수를 돌려준다 **(spec T13). AI 재판정이 자동 재시도까지 실패한 것은 사용자
-- 잘못이 아니고, 횟수까지 잃으면 이중 손해다. 원장을 두지 않았으므로 "반환" 코드가 따로 없고
-- status <> 'voided' 한 조건이 전부다.
--
-- 포기(forfeit)·취소(cancelled)는 그대로 센다 - 돌려주면 "주제가 마음에 안 들면 포기하고 다시"가
-- 무한이 된다(모체 결정). cancelled는 탈퇴뿐이라 돌려받을 사용자가 없다.
--
-- 하루 경계는 기준 생성 10회와 같은 식(KST 자정)이다. 함수 호출을 컬럼에 씌우지 않아
-- battles_bot_creator_started_idx를 그대로 탄다.
create or replace function public.bot_daily_battles_used(p_user_id uuid)
returns integer
language sql
stable
set search_path = public
as $$
  select count(*)::integer
  from public.battles
  where is_bot
    and creator_id = p_user_id
    and status <> 'voided'
    and started_at >= (((now() at time zone 'Asia/Seoul')::date)::timestamp at time zone 'Asia/Seoul')
$$;

comment on function public.bot_daily_battles_used is
  '오늘(KST) 이 사용자가 시작한 연습 대결 수. 원장 없이 battles 행을 센다. ** voided는 세지 않는다 ** '
  '(AI 판정이 끝내 실패한 판은 그날의 횟수를 돌려준다 - spec T13). 포기·취소는 그대로 센다. '
  '상한은 bot_daily_battle_limit()이고 두 길이 합쳐서 쓴다. 기준 생성 하루 10회와는 별개의 한도다. '
  '내부 전용.';
