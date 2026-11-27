-- bot-battle-judged C단계: 운영자 고정 주제 묶음을 걷어낸다 (T9).
--
-- ###########################################################################
-- ##  이 마이그레이션은 되돌릴 수 없다(파괴적).                             ##
-- ##    - bot_battle_topics 테이블과 그 8행이 사라진다                      ##
-- ##    - battles.bot_topic_id 컬럼과 그 안의 값이 사라진다                 ##
-- ##  되돌리려면 8행의 제목·기준·기간을 손으로 다시 넣어야 하고,            ##
-- ##  어느 대결이 어느 주제였는지는 ** 복구할 수 없다. **                   ##
-- ###########################################################################
--
-- ** 과거 기록은 안전하다. ** start_bot_battle이 주제의 title을 battles.title에 **복사해** 두었으므로
-- 주제 행이 사라져도 내 기록 목록에서 제목이 그대로 보인다(spec T9, 메인 세션 확인). 잃는 것은
-- "그 제목이 어느 주제 행에서 왔는지"뿐이고, 주제 묶음 자체가 없어지는 변경이라 그 값에 쓸 자리가 없다.
--
-- ** 2026-11-27 리뷰 실측: 원격에 연습 대결 행이 0개다 ** (`battles where is_bot` = 0,
-- `not is_bot and bot_topic_id is not null` = 0). 즉 지금 이 저장소의 원격에서는 ** 잃을 기록이
-- 아예 없어 ** 위 안전함이 자동으로 참이다. 아래 확인 질의는 그래도 한 번 더 본다(다른 환경·시간이
-- 지난 뒤의 적용을 위해).
--
-- ## 적용 전 확인 질의 (오너가 직접 — 둘 다 0이어야 한다)
--   -- ① 판정자 없이 남은 연습 대결이 없는지(A단계 백필이 끝났는지)
--   select count(*) from public.battles where is_bot and bot_judge is null;
--   -- ② 주제가 붙은 사람 대결이 없는지(제약이 막고 있었지만 한 번 더 본다)
--   select count(*) from public.battles where not is_bot and bot_topic_id is not null;
--
--   -- 참고(지워지는 것의 크기. 0이 아니어도 된다 — 무엇이 사라지는지 눈으로 보는 용도다)
--   select count(*) from public.bot_battle_topics;                      -- 8
--   select count(*) from public.battles where bot_topic_id is not null; -- 과거 연습 기록 수
--
-- ## 순서를 바꾸지 않는다
-- ** C는 반드시 B(20261127120100) 뒤다. ** C를 먼저 적용하면 옛 start_bot_battle(uuid)이 없는
-- 테이블을 참조해 연습 대결 시작이 깨진다. B가 새 start RPC 둘을 이미 만들어 둔 뒤에 옛 경로를 지운다.
--
-- 근거: docs/specs/bot-battle-judged/design.md §0.1(지우는 것)·§9(C단계),
--       같은 폴더 spec.md T9·T2("주제는 언제나 사용자가 쓴다")·"깨뜨리는 것" 7.
--       ** 쓰이지 않는 구조를 "나중에 쓸 수도 있으니" 남기지 않는다 ** (CLAUDE.md: 범위 밖을 위한
--       미래 대비 추상화 금지). 예시 제목으로도 남기지 않는다 - 예시 목록은 묶음의 다른 이름이다.

-- ---------------------------------------------------------------------------
-- 옛 RPC 둘
-- ---------------------------------------------------------------------------
-- 앱은 B단계가 만든 get_bot_battle_setup·start_bot_battle_self·start_bot_battle_ai를 쓴다.
-- 이 둘이 사라지면 **옛 앱 빌드의 주제 화면이 오류를 보여 준다**(기능 하나가 멈추는 것이고 데이터는
-- 안전하다). 배포 전이라 스토어에 올라간 빌드가 없다.
drop function public.list_bot_battle_topics();
drop function public.start_bot_battle(uuid);

-- ---------------------------------------------------------------------------
-- battles.bot_topic_id
-- ---------------------------------------------------------------------------
-- 짝 제약(battles_bot_topic_pair_check)은 ** A단계가 이미 지웠다 ** — 그 제약이 남아 있으면 A·B만
-- 적용된 구간에서 연습 시작이 제약 위반으로 전부 실패하기 때문이다(2026-11-27 reviewer 차단 1,
-- 근거는 20261127120000의 그 자리 주석). 그 제약이 하던 일은 battles_bot_judge_pair_check가
-- 이어받았다("판정자 없는 연습도, 판정자가 붙은 사람 대결도 없다").
--
-- FK(bot_battle_topics 참조)가 컬럼과 함께 사라진다. 그래서 아래 drop table이 막히지 않는다.
alter table public.battles drop column bot_topic_id;

-- battles_bot_active_idx·battles_bot_creator_started_idx는 **그대로 둔다** - 둘 다 bot_topic_id를
-- 쓰지 않고 새 정산·계수(settle_due_bot_battles·bot_daily_battles_used)가 그대로 탄다.

-- ---------------------------------------------------------------------------
-- bot_battle_topics 테이블(8행 + RLS)
-- ---------------------------------------------------------------------------
-- 읽는 경로가 list_bot_battle_topics 하나였고 그것을 위에서 지웠다. RLS 정책은 0개였으므로
-- 함께 사라질 정책도 없다.
drop table public.bot_battle_topics;

-- 주제가 사라졌으므로 status 주석의 "주제" 언급도 더 이상 사실이 아니다. 같은 자리에 지금 사실을
-- 적어 둔다(연습 대결이 판정 창에 머무는 경우가 생겼다 - AI 판정 대기).
comment on column public.battles.status is
  'pending(모집 중) -> active(매칭됨, 제출 창) -> judging(상호 판정 창, 두 유형 공통) -> '
  'finished(승자 있음) | draw | voided(AI 재판정이 끝내 실패) | cancelled. '
  'disputed는 유료 재심용 개념으로만 남고 MVP의 어떤 함수도 이 값을 쓰지 않는다. '
  '연습 대결(is_bot)은 pending을 거치지 않고 active로 시작하며 draw에 도달하는 경로가 없다. '
  '** judging에 머무는 경우는 AI 판정을 기다리는 연습 대결(bot_judge=ai)뿐이고 ** 내가 판정하는 '
  '연습 대결은 판정 창이 열리는 트랜잭션에서 종결된다. voided는 AI 판정 실패로 도달할 수 있다.';

comment on column public.battles.is_bot is
  '연습 봇과의 대결인지. 모집(pending)을 거치지 않고 시작 즉시 active가 되고, 판정 창이 열리는 '
  '시점은 봇의 목표 시각 또는 마감이다. ** 내 사진을 누가 판정하는지는 bot_judge가 말한다. ** '
  '점수는 bot_outcome_score_delta를 쓰고 승/패/무 카운터에는 들어가지 않는다. 클라이언트는 이 값 '
  '하나로 배지·분기를 고르므로 봇 uuid가 앱 코드에 들어가지 않는다.';
