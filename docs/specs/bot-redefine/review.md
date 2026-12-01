# bot-redefine 리뷰 (reviewer, 2026-12-01)

- 범위: 커밋 `8a09b2d..d1bb73d`(브랜치 `claude/vigilant-tesla-bhu27w`, 15커밋)
- 기준: `spec.md`(R1~R16) / `design.md` §1~§10 / `plan.md`(진행 기록 포함) / `CLAUDE.md` / dev-standards
- 이 리뷰가 직접 돌린 것: **없음.** 마이그레이션 셋·스모크 둘·Edge·앱 코드를 읽고, 공용 함수 15개를
  design §4.6의 기준 파일 정의와 **스크립트로 뽑아 diff**했다(아래 "확인했고 문제가 없는 자리").
  `flutter analyze`/`flutter test`(1025)는 메인 세션이 확인했다. SQL은 이번에도 한 줄도 실행되지 않았다.

## 결론: 원격 적용 가능 / 차단 0건 (단, 경고 1의 "롤백 드라이런"을 M2 커밋 전에 한 번 돌릴 것)

네 시작 상태(원격에 `20261127*`이 없음 / A / A+B / A+B+C)에서 M1 → M2 → M3를 차례로 손으로 추적했고
**실행 시 깨지는 자리를 찾지 못했다.** 제약 이름·함수 시그니처별 drop·FK 순서·cron 해제/등록·GRANT/REVOKE·
SECURITY DEFINER 가드·RLS·Storage 정책 모두 네 상태에서 같은 끝에 닿는다. 사람 대결 경로는 기준 정의와
**글자 단위로** 같고(분기 추가만 있다), 봇 이전 정의로 되돌리면서 그 사이 별명·알림·마감 알림 변경을
덮어쓴 자리도 없다.

다만 "사람 눈으로 추적했다"는 "실행했다"를 대신하지 못한다. 가장 비용이 큰 위험은 **M2가 되돌릴 수 없는
함수 교체인데 그것을 검증하는 스모크가 M2를 커밋한 뒤에야 돌 수 있다**는 순서 문제다. 경고 1이 그 구간을
없애는 방법(같은 트랜잭션에서 M1+M2(+M3)+스모크를 돌리고 롤백)이다.

---

## 차단

없음.

---

## 경고

### 경고 1. 되돌릴 수 없는 M2·M3를 커밋하기 **전에** 실제 원격 상태로 한 번 실행해 볼 길이 있는데 계획에 없다

- `plan.md` "원격 적용 순서" 3~7: M1 push → 규칙 SQL → **M2 push(되돌릴 수 없음)** → E1 → 흐름 스모크.
  즉 M2에 구문 밖의 실수(잘못된 컬럼명, 타입 불일치, 잠금 순서, 스모크 기대값 오류)가 있으면 **이미 커밋된
  뒤에** 알게 된다. M3는 그보다 더 나쁘다(행 삭제).
- 스모크 둘은 이미 "끝에서 예외를 던져 전부 롤백"하는 모양이고, Postgres DDL·`cron.schedule`(테이블 insert)·
  `drop policy`/`create policy`는 전부 트랜잭션 안에서 되돌아간다. 그러니 **마이그레이션 본문과 스모크를 한
  트랜잭션에 이어 붙여** 원격에서 돌리면 아무것도 남기지 않고 "실제 원격 상태(Q1이 말하는 그 상태)에서 M1→M2
  가 실행되는가"와 "그 끝에서 스모크가 통과하는가"를 동시에 본다.

수정 예 — 저장소 밖(스크래치)에서 파일을 이어 붙여 돌린다:

```bash
# 저장소에 커밋하지 않는다. 마지막 스모크의 raise가 트랜잭션 전체(M1·M2 포함)를 되돌린다.
{ echo 'begin;';
  cat supabase/migrations/20261201120000_solo_challenge_schema.sql \
      supabase/migrations/20261201120100_solo_challenge_rpc.sql \
      supabase/tests/solo_challenge_rules.sql;      # rules도 끝에서 롤백 예외 -> 여기서 멈춘다
} > /tmp/dry_m1m2_rules.sql
{ echo 'begin;';
  cat supabase/migrations/20261201120000_solo_challenge_schema.sql \
      supabase/migrations/20261201120100_solo_challenge_rpc.sql \
      supabase/migrations/20261201120200_bot_removal.sql \
      supabase/tests/solo_challenge_flow_smoke.sql;
} > /tmp/dry_m1m2m3_flow.sql
supabase db query --linked -f /tmp/dry_m1m2_rules.sql
supabase db query --linked -f /tmp/dry_m1m2m3_flow.sql   # M3 없이 한 번, 있이 한 번 돌려도 된다
```

- 주의: 도는 동안 `battles` 테이블에 ACCESS EXCLUSIVE 잠금이 잡힌다(M1의 `alter table`) — 배포 전이라
  감수할 만하지만 오너가 다른 기기로 앱을 쓰는 중에는 돌리지 않는다. `db query`가 첫 오류에서 멈추면
  연결이 닫히며 트랜잭션은 커밋되지 않는다(명시적 `begin;`이 있으므로 문장별 자동 커밋도 없다).
- 이것이 통과한 뒤에 계획대로 단계별 push를 하면, push는 "이미 한 번 실행된 SQL"을 커밋하는 일이 된다.

### 경고 2. M3의 삭제 경로(봇 행이 0이 아닐 때)는 어떤 테스트도 실행하지 않는다

- `supabase/migrations/20261201120200_bot_removal.sql:29-99`의 do 블록은 자식 8종을 명시적으로 지우고 손상
  검사를 한다. 그런데 2026-11-27 실측으로 원격 봇전 행은 0개였고, 흐름 스모크의 `bot_gone_m3`
  (`supabase/tests/solo_challenge_flow_smoke.sql:920-927`)는 **지운 뒤의 부재**만 본다. 원격이 0행이면
  `delete` 여덟 줄은 0행을 지우고 끝나므로 "행이 있을 때 FK·순서·손상 검사가 맞는가"는 원격 적용에서도
  검증되지 않은 채 남는다(Q2가 0이 아니면 **처음 실행되는 순간이 실제 삭제**다).
- 정적으로는 맞다고 본다: `battles(id)`를 가리키는 FK는 전부 `on delete cascade`이고
  (`notification_dismissals`는 outbox를 cascade로 따른다), 봇을 가리키는 `no action` FK(`battles.winner_id`·
  `forfeited_by`, `battle_judgments.superior_id`, 새 `solo_challenges.user_id`)는 손상 검사(86-98)가 덮거나
  봇과 무관하다. 그래도 Q2 > 0이면 실행 전에 한 번 돌려 볼 것.
- 수정 예: 경고 1의 드라이런에서 M2와 M3 사이에 **가짜 봇전 한 판**(봇 제출 행 `captured_at null` 포함, outbox
  1행 + dismissal 1행, 2차 B가 적용된 상태면 `battle_judgments(min_verdict='deferred')` 1행)을 insert하고
  M3의 NOTICE 숫자가 1/1/…로 나오는지 본다. 넣는 열은 원격 상태(Q1)에 따라 다르다(`bot_topic_id` 또는
  `bot_judge`가 pair 제약을 갖는다) — 그 상태의 봇 스키마에 맞춰 적는다.

### 경고 3. M3는 "봇전 점수를 되돌릴 근거"까지 지운다 — Q2 > 0이면 결정 필요 1을 M3 **전에** 받아야 한다

- `plan.md` 결정 필요 1은 "되돌리지 않는다, 원하면 M3에 단계를 더한다"로 열려 있다. 그런데 되돌리는 데 필요한
  유일한 자료가 봇전 `battle_participants.score_delta_applied`이고, M3(`20261201120200_bot_removal.sql:68`)가
  바로 그 행을 지운다. **M3 뒤에는 결정을 바꿀 수 없다**(되돌릴 양을 다시 계산할 데이터가 없다).
- spec P0-4 수용 기준의 "점수가 바뀌지 않는다"는 지켜지지만, 기록이 사라지므로 **설명할 기록이 없는 점수**가
  남는다(plan이 스스로 적은 대가). Q2가 0이면 이 경고는 소멸한다.
- 수정 예(둘 중 하나):
  1. Q2 > 0이면 M3 적용 전에 오너에게 결정 필요 1을 확인받는다(메인 세션).
  2. 결정을 미루려면 M3의 NOTICE에 사용자별 합계를 함께 남긴다 — 나중에라도 되돌릴 수 있게.

```sql
  -- M3 do 블록, 삭제 전에
  raise notice 'bot-redefine M3: 봇전 점수 반영 합계(user:sum) %',
    (select string_agg(user_id::text || ':' || sum_delta, ', ')
     from (select p.user_id, sum(coalesce(p.score_delta_applied, 0)) as sum_delta
           from public.battle_participants p
           where p.battle_id = any (v_ids) and p.user_id <> v_bot
           group by p.user_id) s);
```

(`supabase db push`가 NOTICE를 화면에 보여 주지 않을 수 있다 — 제안 3. 그 경우 같은 질의를 M3 전에
읽기 전용으로 돌려 결과를 남기는 것이 확실하다.)

### 경고 4. `CLAUDE.md`가 고쳐지기 전까지 이 구현은 그 문서의 도메인 규칙과 정면으로 어긋난다

- 지금 `CLAUDE.md`의 "연습 대결(봇전)" 조항·"둘 다 승자가 있다"·"판정은 두 단계"·"사진 없는 제출은 봇에게만"·
  "한도는 기준 생성 10회 하나뿐"·동의의 "봇전은 가능"·에러 예외 목록의 `settle_my_bot_battles`(178행)는 전부
  이 구현과 반대다. 구현은 spec/design(오너 승인)을 따랐으므로 결함이 아니라 **문서 동기화 과제**이고,
  `plan.md` "메인 세션이 고칠 것" 1~13에 목록이 정확히 있다.
- 다만 이것은 병합 조건이다: 특히 `lib/features/battle/domain/battle_providers.dart:59-70`의
  `wakeSoloSettlement`가 실패를 `debugPrint`로만 남기는 것은 **지금 문서의 예외 목록에 없는 이름**
  (`settle_my_solo_challenges`)이라, 문서를 고치지 않은 채 병합하면 "에러를 삼키지 않는다" 위반으로 읽힌다.
- 수정 예: 같은 커밋 묶음에서 `CLAUDE.md` 178행의 함수 이름을 `settle_my_solo_challenges`로, 봇전 조항을
  "혼자 도전" 조항으로 바꾼다(plan 목록 그대로). `TODO_BACKLOG.md`·`bot-battle*/spec.md` 추기도 함께.

### 경고 5. 남은 시간·날짜 문구를 `solo_rules.dart`가 새로 만든다 — `lib/core`에 같은 규칙과 문구가 이미 있다

- `lib/features/battle/domain/solo_rules.dart:165-189`: `'1분 미만'`, `'$days일 $hours시간'`, `'$minutes분'`,
  `['월','화',…]`, `'오전'/'오후'`, `'${month}월 ${day}일 (…)'`를 직접 쓴다.
- 코딩 규칙 "하드코딩된 문자열은 `lib/core/strings.dart`에 모은다" 이탈이고, 규칙도 갈라진다:
  `lib/core/remaining_time.dart`의 `formatRemaining`은 "대결과 개인 투두가 **같은 규칙**으로 말해야 같은 시각이
  화면마다 달라 보이지 않는다"는 이유로 모은 함수인데, 이 함수는 1분 미만을 `초`로 말하고
  `soloLeftAmount`는 `1분 미만`으로 말한다. 날짜·오전/오후 형식도 `strings.dart:586-593`(`notificationTime`)에 이미 있다.
- 수정 예:

```dart
// solo_rules.dart
String soloLeftAmount(Duration left) =>
    left.isNegative ? formatRemaining(Duration.zero) : formatRemaining(left);
// 1분 미만을 굳이 다르게 말해야 한다면 그 문구만 strings.dart에 두고(AppStrings.soloLessThanMinute)
// 날짜 줄은 strings.dart의 notificationTime(586행)처럼 AppStrings에 함수로 둔다(요일 포함).
```

### 경고 6. 결과 배너가 도메인 getter를 두고 상태 조건을 위젯에서 다시 쓴다

- `lib/features/battle/presentation/solo_challenge_view.dart:533,540,546`:
  `status == 'finished' && result == 'kept'`, `status == 'finished' || status == 'voided'`.
- 같은 판단이 이미 `solo_rules.dart`의 `canReplaySolo`(146-153)와 `soloPhaseOf`(62-68)에 있고 유닛 테스트도
  거기에 붙어 있다. dev-standards "위젯에 상태 전이 조건을 직접 쓰지 않는다 — domain getter로 올린다" 이탈이다.
  판정 계산은 아니므로(서버 값을 읽기만 한다) 경고에 둔다.
- 수정 예: `final canReplay = canReplaySolo(isSolo: true, creatorId: detail.battle.creatorId, myId: me, status: status);`
  `kept`는 `soloPhaseOf(...) == SoloPhase.kept` 또는 `SoloDetail`에 `bool get isKept` 하나를 둔다.

---

## 제안

### 제안 1. M2 머리에 "E0가 먼저"를 한 줄 적자 (앞선 리뷰 제안 5와 같은 자리)

- 원격에 2차 B 시대의 `submit-evidence`(언제나 `p_self_verdict`를 보낸다)가 배포돼 있는 상태(Q5)에서 E0보다
  M2를 먼저 push하면, M2가 5인자 `accept_submission`을 지우는 순간 **사람 대결 제출이 전부 실패한다**
  (PostgREST가 그 인자 집합의 함수를 못 찾는다). plan "원격 적용 순서" 2번이 E0를 먼저 두어 막고 있지만,
  `20261201120100_solo_challenge_rpc.sql:1-28` 머리말은 E1(뒤)만 말하고 E0(앞)는 말하지 않는다.
- 수정 예: 머리말 5행 아래에
  `-- ** 이 파일보다 먼저 Edge submit-evidence(E0 판)를 배포한다 ** - 옛 판은 p_self_verdict를 보내므로 아래에서 5인자 accept_submission이 사라지는 순간 사람 대결 제출이 끊긴다.`

### 제안 2. `get_solo_setup`의 DECLARE가 로그인 가드보다 먼저 함수를 부른다

- `20261201120100_solo_challenge_rpc.sql:1819` `v_limit integer := public.solo_daily_limit();` — design §4.1이
  "**첫 문장** 가드, 가드 앞에 다른 함수 호출을 두지 않는다(2차 리뷰 제안 3)"라고 적은 바로 그 모양이다.
  상수 함수라 해는 없다.
- 수정 예: `v_limit integer;`로 선언하고 가드 뒤에서 `v_limit := public.solo_daily_limit();`.

### 제안 3. M3의 기록을 NOTICE에만 맡기지 말자

- plan 7번은 "출력의 `NOTICE`(테이블별 지운 행 수)를 메인 세션에 남긴다"고 하는데, `supabase db push`가 서버
  NOTICE를 표시하는지는 CLI 판에 따라 다르다. 못 보면 되돌릴 수 없는 삭제의 유일한 기록이 사라진다.
- 수정 예: M3 push 직전에 같은 수를 읽기 전용으로 센다(Q2를 자식 테이블까지 넓힌 질의). 경고 3의 사용자별
  합계도 같은 질의에 넣는다.

### 제안 4. M3의 대상 집합이 주석의 의도보다 넓다

- `20261201120200_bot_removal.sql:45-47` `where is_bot or opponent_id = v_bot` — 주석(26-28행)은 "봇을 가리키는
  사람 대결 행은 손상이니 조용히 지우지 않고 멈춘다"인데, `is_bot = false`이면서 `opponent_id = 봇`인 행은
  이 조건에 걸려 **조용히 지워진다**. `battles_bot_opponent_check`가 그런 행을 막으므로 실제로는 생길 수 없지만,
  손상 검사가 겨냥한 모양과 선별 조건이 서로 모순이다.
- 수정 예: 선별을 `where is_bot`만으로 두면 손상 검사(86-89)가 그 행을 잡아 멈춘다.

### 제안 5. 남은 봇 흔적 두 줄

- `20261124140000_nickname.sql:69`의 `nickname_states` 주석("bot_battle_topics와 같은 모양")은 M3 뒤 없는 테이블을
  가리킨다. 예약어 `연습봇`(같은 파일 139행)은 사칭 방지로 남겨도 되지만 근거 문장이 "시스템이 화면에 대신
  쓰는 이름"이라 사실과 달라진다. 별명 표를 바꾸는 마이그레이션이 생길 때 함께 고친다(그때
  `assert_nickname_pool_valid()` 규칙을 따른다). 지금 고칠 필요는 없다 — `TODO_BACKLOG.md` 45번 줄 정리와 묶는다.

---

## 확인했고 문제가 없는 자리

### 네 시작 상태 추적 (M1 → M2 → M3)

| 대상 | 없음 | A | A+B | A+B+C |
|---|---|---|---|---|
| M1 `drop constraint battles_finished_has_winner`(if exists 없음) | 20260915120100에서 만든 뒤 아무도 지우지 않았다 → 있음 | 같음 | 같음 | 같음 |
| M1 새 CHECK가 기존 행에서 참인가 | `is_solo` 기본 false → 전부 참. 봇 finished는 승자가 있다 | 같음 | 같음 | 같음 |
| M2 ① `is_bot` 참조 | 있음(20261120) | 있음 | 있음 | 있음(C는 `bot_topic_id`만 지운다) |
| M2 봇 함수 drop(시그니처별, if exists) | 1차 6개 존재·삭제, 2차 6개 없음 | 1차 + A의 2개(`bot_daily_battle_limit()`·`bot_self_criteria_default()`) | + B의 4개(`start_bot_battle_row(uuid,text,jsonb,text)` 등) 시그니처 일치 | C가 이미 지운 2개는 no-op |
| M2 `accept_submission` | 4인자(봇판) 삭제 → 4인자 재생성 + GRANT 재기록(789-791) | 같음 | 5인자(B) 삭제, 4인자 없음 → 생성 | 같음 |
| M2 `create or replace`가 오버로드를 새로 만들지 않는가 | 되돌린 11개 전부 기준·봇판과 시그니처·반환형 동일(스크립트로 대조) | 같음 | `submit_judgment(uuid,text,uuid)`·`resolve_battle(uuid)` 동일 | 같음 |
| M2 cron | `settle-bot-battles` 해제(`cron.job`에서 jobid로) → `settle-solo-challenges` 등록, 작업 수 5 유지 | 같음 | 같음 | 같음 |
| M2 이후 봇 객체를 참조하는 함수 | **0개** — 모든 함수의 최신 정의에서 `bot`을 찾아 봤다(주석 제외). 남은 것은 M3가 지우는 `bot_user_id()`뿐 | 같음 | 같음 | 같음 |
| M3 제약 drop(if exists) → 인덱스 → 컬럼 → 테이블 순서 | `bot_topic_pair`·`speed_only`·`opponent` 존재, `bot_judge*` 없음 | `bot_topic_pair` 없음(A가 지움), `bot_judge*` 있음 | 같음 | `bot_topic_id`·`bot_battle_topics` 없음 → no-op |
| M3 `verdict_source`·`min_verdict` CHECK 재생성 | 원래 값과 같은 것으로 교체(이름은 자동 명명 `<table>_<col>_check`와 일치) | `'self'`·`'deferred'`는 봇 행에만 → 삭제 뒤 참 | 같음 | 같음 |
| M3 `captured_at set not null` | 20261120 전에는 not null이었고 null은 봇 행뿐 | 같음 | 같음 | 같음 |
| M3 `drop function bot_user_id()`(cascade 없음) | 의존하던 CHECK 둘을 먼저 지웠다. 인덱스·정책·SQL `begin atomic` 본문에 쓰인 곳 없음 | 같음 | 같음 | 같음 |
| M3 봇 `profiles` 삭제 | `profiles_id_fkey`는 20260902213000에서 끊겼다. 봇을 가리키는 `no action` FK는 손상 검사가 덮는다 | 같음 | 같음 | 같음 |

### 사람 대결 회귀 — design §4.6 기준 파일과 글자 단위 대조 (diff -w)

| 함수 | 기준 | 기준과의 차이 |
|---|---|---|
| `enqueue_notification` | 20260920120000 | `create` → `create or replace`만 |
| `open_judging_window`·`finalize_battle`·`resolve_battle` | 20261103120000 / 20261103120000 / 20261029120000 | **0줄** |
| `submit_judgment`·`get_player_card` | 20260922120000 / 20260917120000 | `or replace`만 |
| `accept_submission` | 20261103120000 | `is_solo` 거부 분기 + 반환 `battle_status` 재조회(사람 대결에서 값 동일, design 권고대로) |
| `forfeit_battle` | 20261029120000 | 참가자 검사 뒤 `is_solo` 분기만 |
| `withdraw_ai_consent`·`get_consent_withdrawal_impact` | 20260916120000 | `and not is_solo` + 혼자 도전 루프·키 추가만 |
| `enqueue_deadline_reminders` | 20261124120000 | `bot_user_id()` 줄 → `not b.is_solo` 갈래(사람 조건 글자 그대로) + 혼자 도전 갈래 |
| `delete_account` | **20261124140000(별명)** | `solo_challenges.start_photo_path = null` 3줄만 — 별명 단계(`nickname_states` 삭제)가 그대로 있다 |
| `claim_ai_judgment`·`fail_ai_judgment`·`record_min_criteria_verdict` | 20261029120000 | 상태 검사 `or (is_solo and status='active')` + 기록 끝의 혼자 도전 분기만 |
| Storage 업로드 정책 | 20260922120000(그 뒤 바꾼 마이그레이션 없음 — `20261124130000`은 delete 정책만 지웠다) | `deadline_at > now()`에 `or (b.is_solo and …)` 갈래만. 사람 대결은 `is_solo=false`라 변경 전과 동치 |

- 봇판 정의(20261120·20261127)와 기준 정의의 차이도 따로 뽑아 봤다 — 봇 분기 외의 수정(버그 수정 등)이
  봇판에만 들어가 있다가 이번 되돌림으로 사라지는 경우를 찾으려고. **없었다.**
- `settle_expired_battles`(20260922120000)는 `opponent_id is not null`로 고르므로 혼자 도전 행을 집지 않는다
  (집었다면 `finalize_battle`의 "상대 없음" 예외나 `battles_solo_status_check`에 걸렸을 자리).
  `join_battle`·`cancel_battle`·`update_battle_criteria`는 `pending` 전용이라 혼자 도전에 닿지 않는다.

### 판정·정산 로직

- **시작 증명 5분**: 창 = `least(시작+5분, 마감)`. 거부(`accept_solo_evidence`의 `v_now >= start_window_until`)와
  결론(`solo_outcome`의 `p_now >= p_start_window_until`)과 Storage(`> now()`)의 경계가 같은 방향이다.
  창 안 마무리가 `start_proof='finish'`로 증명을 겸하고, 창 밖 + 미증명 마무리는 `START_WINDOW_CLOSED`.
- **AI 판정 재사용**: 같은 잡 테이블·같은 `ensure_ai_judgment_job`(유일 인덱스 + `on conflict do nothing`)·
  같은 `runDisputeJudgment`. 판정 중(`meets_criteria is null`)이면 두 번째 제출이 `SOLO_JUDGING`이라 잡이 겹치지
  않고, 기록 때 잡을 지우므로 재도전의 잡이 유일 인덱스에 걸리지 않는다. 혼자 도전 잡은 `active`에서만
  집히고 기록된다(사람 대결은 `is_solo=false`라 새 갈래에 걸릴 수 없다).
- **재도전 1회**: `finish_count >= solo_finish_attempt_limit()` 거부 + CHECK `between 0 and 2` 이중.
- **유예 5분**: 부여 자리가 `record_min_criteria_verdict`(1017-1024) 하나, 같은 트랜잭션에서 정산하므로
  "미달 기록 → 마감 경과로 below 확정"이 유예보다 먼저 올 수 없다. 거부(`solo_resubmit_until <= now`)·결론
  (`>=`)·Storage(`>`)가 같은 함수로 같은 경계를 쓴다. 유예 중 cron은 `wait`로 건드리지 않는다.
- **무효와 하루 2회 반환**: `fail_ai_judgment` 4회 → `void_battle`(20261106120000, `active` 허용) → `voided`.
  `solo_daily_used`가 `status <> 'voided'`로 세므로 그날 시작분이면 돌아온다. 점수·연속 지킴 무변경.
- **±1·하한 0·연속 지킴**: `finalize_solo_challenge` 하나가 `player_stats` 행 잠금 아래 적용한다.
  `wins/losses/draws`·`outcome`은 건드리지 않는다. 포기·철회 포함 kept 외 전부 0으로.
- **경쟁 상태**: cron·깨우기는 `for update of b skip locked`라 같은 판을 둘이 집지 않고, 정산은 행 잠금 아래
  `status='active'`를 다시 보므로 이중 적용이 없다. 포기·철회·접수는 대기형 잠금이라 cron이 먼저 끝냈으면
  끝난 상태를 보고 거부한다(철회 루프는 `for update` 재평가로 그 판을 건너뛴다). 잡이 남아 있는 동안
  `solo_outcome`은 언제나 `wait`라서 cron 정산이 잡 행 잠금을 기다리는 경로가 없다. 남은 한 가지 —
  포기(대결 → 잡 순)와 판정 기록(잡 → 대결 순)이 동시에 오면 교착이 날 수 있지만, 사람 대결의 포기가 이미
  같은 순서이고 기록 트랜잭션은 Gemini 호출 뒤의 짧은 구간뿐이며 Postgres가 한쪽을 끊는다(어느 쪽이
  끊겨도 결과는 일관된다). 새 위험이 아니다.
- **`t_bot` 잔재**: 앱·Edge 코드에 `bot`/`봇` 참조 0(테스트의 `BOT_DAILY_LIMIT`가 "더 이상 코드가 아니다"를 보는
  한 줄뿐). DB 주석은 M3가 `battles.status`·`has_submitted`·`captured_at`을 다시 썼고, 남은 봇 주석은 M2/M3가
  지우는 객체의 것과 제안 5의 두 줄뿐이다.

### Edge `submit-solo-evidence`·Storage

- JWT: `verify_jwt = true`(`config.toml`) + 본문에서 `getUserId(req)`로 다시 확인, 제출자는 JWT의 id.
  `parseSubmitSoloEvidenceRequest`가 `parseSubmitEvidenceRequest`를 그대로 불러 **본인 폴더 경로** 규칙을 공유한다.
- 촬영 시각: `accept_submission`과 같은 문장·같은 힌트(시작 전 촬영, 10분 절댓값). 시작 사진도 예외 없다.
- 거부된 사진 정리: `isReferenced`가 `solo_challenges.start_photo_path`도 보므로 "거부될 마무리 요청에 시작
  사진 경로를 넣어 서버가 지우게 하기"가 막힌다. 같은 경로로 두 번째 마무리를 내면 `replaced_object_path`가
  자기 자신이지만 참조가 있어 지우지 않는다.
- **사람 대결 사진의 새 노출 없음**: 조회(select) 정책은 손대지 않았다. 업로드 정책의 새 갈래는 `b.is_solo`
  행에만 열리고, 혼자 도전 행의 참가자는 생성자 하나뿐이다. 정책 식이 쓰는 `solo_resubmit_until`은 시각 둘을
  받는 순수 함수라 `authenticated` EXECUTE가 아무것도 새지 않는다.
- 시작 사진은 AI 경로에 들어가지 않는다(`kind === 'start'`가 판정 전에 반환, SQL도 잡을 만들지 않는다).

### 앱

- 결과(지킴/못 지킴/사유/점수/연속)는 전부 서버 값(`status`·`solo_challenges.result`·`score_delta_applied`·
  `player_stats.solo_streak`)을 읽는다. `soloPhaseOf`는 서버가 `wait`인 칸을 진행 단계로 나눌 뿐 결과를
  내지 않고, 결과 칸은 `settling`(재조회 대기)이다. Edge 응답의 `judged`도 대기 문구에만 쓴다.
- 알림 문구 두 자리: 서버 `finishedText`의 `is_solo` 갈래(`지켰어요!`/`못 지켰어요` + 같은 점수 조각)와 앱
  `_finishedLine`의 갈래가 같은 키(`is_solo`·`solo_result`·`score_delta`)를 같은 사실로 읽는다. 느낌표 유무는
  사람 대결 줄의 기존 관례와 같다. `deadline_soon`·`voided` 문구는 혼자 도전에도 참이다.
- 동의 문구는 design §8.1 확정 문안과 글자 그대로 같다.
- `opponentId!`를 쓰는 두 목록(`battle_providers.dart:121-136`, `profile_providers.dart:38-46`)은 `!isSolo`로
  먼저 거른다. 상세 진입의 `battleIsSoloProvider` 실패는 사람 대결 경로로 내려가 그 경로가 오류를 보여 준다.

---

## 아직 아무도 보지 못한 자리 (테스트 공백)

| 자리 | 지금 보장하는 것 | 놓치는 것 |
|---|---|---|
| `solo_challenge_rules.sql` | 상수·`solo_outcome` 표·제약 거부(제약 이름까지) | **한 번도 실행되지 않았다.** 거부 단언이 기대하는 제약 이름은 Postgres가 CHECK를 이름순으로 평가한다는 전제에 기대므로 기대값이 다른 이름으로 나올 수 있다 |
| `solo_challenge_flow_smoke.sql` | design §10.1 flow 1~26의 **최종 상태 하나**(M2 뒤, M3 전·후) | 네 시작 상태 중 **어디서 왔는지**는 보지 않는다(경고 1). M3의 삭제 경로(경고 2). `storage_*`는 `set local role authenticated` + `storage.objects` 직접 insert에 기대므로 Supabase storage 내부 트리거에 따라 `error:`로 나올 수 있다(plan이 이미 적었다) |
| 경쟁 상태 | 없음 | 한 트랜잭션 안에서 `now()`가 고정이라 cron·깨우기·Edge 인라인·포기가 겹치는 순서는 SQL 스모크로 재현할 수 없다. 위 "경쟁 상태" 항목은 정적 추적뿐이다 |
| `submit-solo-evidence/index.ts` | `deno check` 통과, 하위 순수 함수(schemas·errors·evidence_storage·notification_text) 76건 | 오케스트레이션 자체(거부 시 정리, `replaced_object_path` 정리, 인라인 판정 결과 → `battle_status`)는 테스트가 없다(기존 `submit-evidence`와 같은 수준). 실기기 체크리스트(design §10.5)가 유일한 확인이다 |
| 인라인 판정 시간 | 판정 함수 타임아웃 30초, 임대 3분 | Edge 벽시계 한도·앱 `functions.invoke` 대기 중 화면 이탈 — 폴링(5초)으로 결과가 보이는지는 실기기에서만 확인된다 |
| 기존 회귀 13개 | 사람 대결 각 경로 | 이번 변경 뒤 원격에서 아직 안 돌았다. `deadline_reminder_smoke`·`nickname_flow_smoke`·`ai_consent_smoke`는 봇 키를 뺐으므로 **M2 뒤에만** 의미가 있다 |
| 릴리스 빌드 | — | 이 변경은 새 패키지가 없어 위험이 낮지만 plan대로 오너 PC에서 `flutter build apk --release …; echo EXIT=$?` |
