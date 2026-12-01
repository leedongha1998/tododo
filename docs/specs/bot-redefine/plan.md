# bot-redefine 작업 계획 (developer)

- 입력: `spec.md`(2026-12-01 확정판, R1~R16), `design.md`(§9.3이 단계, §10이 테스트), `CLAUDE.md`, dev-standards 스킬
- 메인 세션이 전한 오너 결정(2026-12-01):
  - **design 결정 2 → A안, 과거 봇전 기록은 완전히 지운다.** design의 M3 "봇 행이 0이 아니면 멈춘다" 단언을
    **"남은 과거 봇전 행이 있어도 지운다"**로 바꾼다. 지운 행 수를 `raise notice`로 남긴다.
  - **design 결정 7 → 재도전 유예 5분**(design 그대로).
  - **design 결정 1(2차 마이그레이션 `20261127120000/100/200` 처리)은 미정.** 원격 확인(Q1·Q5) 전이라 세 파일은
    **지우지도 고치지도 않는다.** 새 마이그레이션은 "없음 / A / A+B / A+B+C" 어느 상태에서 시작해도 같은 끝에 닿게 쓴다.
- 이름: 코드 `solo`(`is_solo`, `solo_challenges`), 화면 **"혼자 도전"**(오너 확정).

---

## CLAUDE.md·dev-standards와의 충돌 점검 — 구현을 멈출 충돌은 없다

- `CLAUDE.md` 도메인 규칙의 **연습 대결(봇전) 조항, "둘 다 승자가 있다", "판정은 두 단계", "사진 없는 제출은 봇에게만",
  "한도는 기준 생성 10회 하나뿐", 동의 조항의 "봇전은 가능", 코딩 규칙의 `settle_my_bot_battles` 예외**는 이 기능이
  적용되는 순간 낡는다. spec(R1~R16)과 design("메인 세션이 CLAUDE.md에서 고칠 조항" 1~13)이 **오너 승인 아래 명시적으로**
  그 조항을 바꾸므로 구현을 멈출 충돌이 아니라 **문서 갱신 과제**다(앞선 `bot-battle-judged` plan과 같은 판단).
  `CLAUDE.md`는 developer가 고치지 않는다 — 아래 "메인 세션이 고칠 것"에 목록을 옮겼다.
- **spec 합격선 한 줄과 오너 결정 A가 어긋난다**: spec P0-4·수용 기준 "과거 봇전 기록이 제목과 결과를 잃지 않고
  보이며, 그때 반영된 점수가 바뀌지 않는다". 오너가 2026-12-01에 **완전 삭제(A)**를 골랐으므로 "기록이 보인다"는
  성립하지 않는다(오너 결정이 spec보다 나중이고 더 구체적이다). "점수가 바뀌지 않는다"는 지킨다(아래 결정 필요 1).
- 그 밖(에러를 삼키지 않는다와 그 예외 목록, RPC 권한 두 겹, 로그인 가드, `is distinct from`, 판정 로직은 DB,
  테스트 없이 판정 로직 수정 금지, 새 화면 하나 = 새 커밋 하나, 사용자 FK는 `profiles`)은 모두 지킨다.

---

## 단계 (design §9.3)

| 단계 | 파일 | 되돌릴 수 있나 | 내용 |
|---|---|---|---|
| **E0** | `supabase/functions/submit-evidence/index.ts`, `_shared/schemas.ts`, `_shared/schemas_test.ts` | 예 | `p_self_verdict`를 보내지 않는 판으로 되돌린다(커밋 `4b64322`의 역). 4인자·5인자(기본값) `accept_submission` 어느 쪽에도 맞는다 |
| **M1** | `supabase/migrations/20261201120000_solo_challenge_schema.sql` | 예(추가만) | `battles.is_solo` + 제약 둘 + `battles_finished_has_winner` 완화 + 인덱스 둘, `solo_challenges`(+RLS), `player_stats.solo_streak`, 상수 함수 6개, `solo_outcome`(순수) |
| **M2** | `supabase/migrations/20261201120100_solo_challenge_rpc.sql` | 아니오(함수 교체) | ① 진행 중 봇전 `cancelled` ② 봇 함수 `drop if exists` 전부 + cron `settle-bot-battles` 해제 ③ design §4.6 재정의(봇 이전 정의 + 혼자 도전 분기, `accept_submission` 4인자 재생성, Storage 업로드 정책 교체) ④ 새 함수(§4.2) ⑤ cron `settle-solo-challenges` |
| **E1** | `supabase/functions/submit-solo-evidence/index.ts`(신규), `_shared/{schemas,errors,evidence_storage,notification_text,dispute_judge}.ts` + 테스트, `supabase/config.toml` | 예 | 시작·마무리 사진 접수 + 마무리 즉시 판정 |
| **M3** | `supabase/migrations/20261201120200_bot_removal.sql` | **아니오(파괴적)** | **오너 결정 A**: 과거 봇전 행과 딸린 행 전부 삭제(행 수 `raise notice`) → 봇 컬럼·제약·인덱스·테이블·봇 `profiles` 행·`bot_user_id()` 드롭, `verdict_source`·`min_verdict` CHECK 봇 이전 값, `captured_at not null` 복구 |
| **D** | `lib/…`, `test/…` | — | 봇 코드 걷어내기 + 혼자 도전 화면(§5) |
| **L** | `lib/core/strings.dart`(동의 문구) + 철회 확인 | — | §8.1 확정 문안 그대로. `privacy.html`은 오너 몫 |

### M3를 오너 결정 A로 바꾼 자리 (design §9.3 M3 대비)

- design: "Q2 행 0(A안)·Q3 0·Q4 0/0이 아니면 `raise exception`". → **바꿈**: 단언을 없애고 **남은 행을 지운다.**
- 지우는 순서와 FK(전부 `battles(id) on delete cascade`를 따라간다 — 20260818220100:38, 20260915120100:70·152,
  20260916130000:78, 20260920120000:63, 20260922120000:147, 20261029120000:60, `notification_dismissals`는
  `notification_outbox(id) on delete cascade` 20261116120000:32):
  1. 대상 집합 = `battles where is_bot`(진행 중 봇전은 M2가 이미 `cancelled`로 닫았다 — 그래도 상태와 무관하게 전부).
  2. 행 수를 테이블별로 세어 `raise notice`: `battles`, `battle_participants`, `battle_submissions`, `battle_judgments`,
     `notification_outbox`(+`notification_dismissals`), `ai_judgment_jobs`, `criteria_checks`(2차 ⓐ가 증서를 소비하며
     `battle_id`를 적었다).
  3. **cascade에 기대지 않고 자식부터 명시적으로 지운다**(지운 수를 셀 수 있고, 어떤 FK가 cascade가 아니어도 순서로 막히지 않는다):
     `notification_dismissals` → `notification_outbox` → `ai_judgment_jobs` → `battle_judgments` → `battle_submissions`
     → `battle_participants` → `criteria_checks`(battle_id) → `battles`.
  4. 봇 `profiles` 행 앞에 봇을 가리키는 **cascade 아닌** 참조가 남지 않았는지 확인한다: `battles.winner_id`·
     `forfeited_by`·`opponent_id`, `battle_judgments.superior_id`(봇전만 봇을 가리키므로 3에서 사라진다). 남아 있으면
     `raise exception`(사람 대결 행이 봇을 가리키는 것은 데이터 손상이다 — 조용히 지우지 않는다).
  5. 봇 `profiles` 행을 지운다. cascade로 함께 사라지는 봇 소유 행(`player_stats`·`nickname_states` 등)은 원래 없다
     (봇은 `player_stats`가 없고 별명 재설정에서 빠졌다 — 20261124140100:38·72).
- **점수(봇전 ±1)는 되돌리지 않는다**(결정 필요 1).
- **Storage의 봇전 증거 사진**: Supabase는 `storage.objects`의 SQL 직접 삭제를 막는다(Storage API로만 지운다).
  그래서 M3는 사진을 지우지 못한다 → 아래 "오너 운영 절차 S"로 지운다.

---

## 순서와 커밋 계획

순서는 design §9.3을 따르되 **앱(D)을 봇 걷어내기 → 혼자 도전 순**으로 나눈다(새 화면 하나 = 커밋 하나).

| # | 커밋 | 파일 | 테스트 |
|---|---|---|---|
| 1 | `docs: 혼자 도전 구현 계획` | 이 파일 | — |
| 2 | `fix: submit-evidence에서 자기 판정 인자를 걷어낸다 (E0)` | E0 세 파일 | `schemas_test.ts`(self_verdict가 와도 무시) |
| 3 | `feat: 혼자 도전 스키마와 결론 함수 (M1)` | M1 + `supabase/tests/solo_challenge_rules.sql` | 규칙 SQL(design §10.1 rules 1~4) |
| 4 | `feat: 혼자 도전 시작·제출·정산 RPC와 봇 함수 걷어내기 (M2)` | M2 | (흐름 스모크는 6번) |
| 5 | `feat: 혼자 도전 증거 접수와 즉시 판정 (submit-solo-evidence, E1)` | E1 | deno: schemas·evidence_storage·notification_text·errors |
| 6 | `test: 혼자 도전 흐름 스모크` | `supabase/tests/solo_challenge_flow_smoke.sql`, 봇 스모크 둘 삭제 | design §10.1 flow 1~26 |
| 7 | `feat: 봇 구조를 지운다 — 과거 봇전 행 포함 (M3)` | M3 | flow 스모크 #24 |
| 8 | `refactor: 앱에서 연습 대결(봇) 코드를 걷어낸다` | 봇 화면·규칙·모델·문구·테스트 삭제, 상세·증거·기록·입구의 봇 분기 제거 | 기존 테스트에서 봇 기대값 제거 |
| 9 | `feat: 혼자 도전 모델·규칙·레포지토리` | `solo_challenge.dart`, `solo_setup.dart`, `solo_rules.dart`, `Battle.isSolo`, `PlayerStats.soloStreak`, 레포·프로바이더 | `solo_rules_test.dart`(design §10.2 전부) |
| 10 | `feat: 혼자 도전 입구와 시작 화면` | `solo_entry_card.dart`, `solo_start_screen.dart`, `solo_start_sheet.dart`, 찾기 탭·내 대결 빈 상태 | 위젯: 시트의 5분 규칙, 다시 걸기 모드 읽기 전용 |
| 11 | `feat: 혼자 도전 진행·결과 화면` | `solo_challenge_view.dart`, `BattleDetailScreen` 분기 | 위젯: startWindow 첫 버튼, retryGrace |
| 12 | `feat: 내 대결·기록 목록의 혼자 도전과 다시 걸기` | 내 대결 카드, 기록 타일 | — |
| 13 | `feat: 혼자 도전 결과 알림 문구 (앱 알림함)` | `notification_line.dart` + strings | `notificationLine('finished', is_solo)` |
| 14 | `feat: 동의 고지를 혼자 도전 기준으로 고친다 (L)` | §8.1 확정 문안 + 철회 확인 줄 | `aiConsentWithdrawLines` |
| 15 | `docs: 혼자 도전 진행 기록` | 이 파일의 "진행 기록" | — |

---

## 테스트와 검증 명령

| 검증 | 명령 | 어디서 |
|---|---|---|
| Dart 정적 분석 | `flutter analyze` | 이 컨테이너(설치되면) / 오너 PC |
| Dart 유닛·위젯 | `flutter test` | 같음 |
| Edge 순수 함수 | `deno test supabase/functions/_shared/` | 같음 |
| SQL 규칙(M1 뒤) | `supabase db query --linked -f supabase/tests/solo_challenge_rules.sql` | 오너(원격) — 끝에서 롤백 |
| SQL 흐름(E1 뒤, M3 전·후) | `supabase db query --linked -f supabase/tests/solo_challenge_flow_smoke.sql` | 오너(원격) — 끝에서 롤백. **오너가 다른 기기로 대결 중일 때 돌리지 않는다**(전역 정산 함수를 부른다) |
| 기존 SQL 회귀 | design §10.1 "기존 스모크 회귀" 13개 | 오너(원격) |
| 릴리스 빌드 | `flutter build apk --release --dart-define-from-file=env.json; echo EXIT=$?` | **오너 PC**(Android SDK가 이 컨테이너에 없다) |

---

## 원격 적용 순서 (오너가 실행, 단계마다 확인)

> **같은 작업에서 M1·M2·M3 세 파일을 만들었다. `supabase db push`는 대기 중인 마이그레이션을 전부 적용한다.**
> 뒤 단계 파일을 잠시 `supabase/migrations/` 밖에 두고 `db push --dry-run`으로 그 단계 하나만 나오는지 본 뒤 적용한다.
> 특히 **M3(파괴적)는 M2·E1 뒤 흐름 스모크가 통과한 뒤에만** 폴더에 되돌려 놓는다.

0. **사전 확인(읽기 전용, design §9.1 Q1~Q5)** — 결과를 메인 세션에 남긴다.
   ```sql
   select version from supabase_migrations.schema_migrations where version like '20261127%' order by 1;  -- Q1
   select status, count(*) from public.battles where is_bot group by 1;                                   -- Q2
   select count(*) from public.battle_submissions where captured_at is null;                              -- Q3
   ```
   (Q4는 2차 A가 적용됐을 때만: `verdict_source='self'`, `min_verdict='deferred'` 행 수.) Q5: 배포된 `submit-evidence`가
   `p_self_verdict`를 보내는가(배포 이력).
1. **Q1에 따른 2차 파일 처리**(결정 필요 2, 메인 세션이 오너 답을 받아 처리):
   - Q1 = 없음 → `20261127120000/100/200` 세 파일을 저장소에서 지운다(권고). 남겨도 M2·M3가 같은 끝에 닿는다.
   - Q1 = 일부(예: `…120000`만) → 적용된 파일만 남기고 나머지를 지운다.
   - Q1 = 셋 다 → 그대로 둔다.
   - 어느 경우든 `supabase migration list`로 원격·로컬 이력이 어긋나지 않는지 본다.
2. **E0**: `supabase functions deploy submit-evidence` — 어느 상태에서든 먼저 배포해도 사람 대결 제출이 끊기지 않는다.
2b. **롤백 드라이런 — M1·M2를 push하기 전에 반드시 먼저**(리뷰 경고 1·2): `supabase/tests/dry_run_solo_migrations.sh`.
   `begin;` + M1 + M2 + 규칙 스모크, 그리고 `begin;` + M1 + M2 + **가짜 봇전 한 판**(봇 제출 행·판정·알림·치운 기록·
   AI 잡·기준 증서까지) + M3 + 삭제 확인 + 흐름 스모크를 원격에서 한 트랜잭션씩 돌리고 스모크 끝의 예외로 전부
   되돌린다. 원격의 2차 적용 상태(없음/A/A+B/A+B+C)를 그대로 둔 채 돌고, 봇 구조가 이미 없으면 가짜 봇전을 건너뛴다.
   **통과 기준**: 1) 마지막 줄 `SMOKE RESULT ok=true` 2) NOTICE `DRYRUN M3 CHECK ok=true` + 마지막 줄 `SMOKE RESULT ok=true`.
   M3 NOTICE의 봇전 판 수는 "원격 실제 수 + 1"이다. 실패하면 push하지 않고 메인 세션에 출력을 넘긴다.
   도는 동안 battles에 배타 잠금이 잡히므로 오너가 다른 기기로 앱을 쓰는 중에는 돌리지 않는다.
   이 뒤의 단계별 push는 "이미 한 번 실행된 SQL"을 커밋하는 일이 된다.
3. **M1**: M2·M3 파일을 폴더 밖으로 → `supabase db push --dry-run`(M1 하나) → `supabase db push`
   → `supabase db query --linked -f supabase/tests/solo_challenge_rules.sql`(마지막 줄이 롤백 예외 + `OK` 목록).
4. **M2 → E1을 한 작업 세션에서 이어 한다**(M2와 E1 사이에는 혼자 도전 사진을 낼 수 없다):
   M2를 폴더로 → dry-run(M2 하나) → push → `supabase functions deploy submit-solo-evidence`.
5. **흐름 스모크**: `supabase db query --linked -f supabase/tests/solo_challenge_flow_smoke.sql` + 기존 회귀 13개.
   (#24 `bot_gone_*`은 M3 전에는 "건너뜀"으로 찍힌다.)
6. **오너 운영 절차 S — Storage의 봇전 증거 사진 목록을 M3 전에 뽑는다**(M3 뒤에는 대결 행이 없어 어느 폴더가
   봇전이었는지 알 수 없다. 단 아래 6b의 고아 질의로 사후에도 찾을 수 있다).
   ```sql
   -- 6a. M3 전: 봇전 폴더 목록
   select o.name from storage.objects o
   where o.bucket_id = 'battle_evidence'
     and split_part(o.name, '/', 1) in (select id::text from public.battles where is_bot)
   order by 1;
   ```
6c. **M3 전 기록 남기기(리뷰 경고 3·제안 3) — 읽기 전용, 결과를 메인 세션에 보관한다.** M3는 봇전 점수를
   되돌릴 수 있는 유일한 자료(`battle_participants.score_delta_applied`)까지 지운다. **M3 뒤에는 결정 필요 1을 바꿀 수
   없다** — Q2 > 0이면 이 결과를 들고 오너에게 결정 필요 1을 먼저 확인받는다. `db push`가 NOTICE를 보여 주지 않을 수
   있으므로 지울 행 수도 여기서 센다.
   ```sql
   -- 봇전 점수 반영 합계(사용자별) 백업
   select p.user_id, sum(coalesce(p.score_delta_applied, 0)) as bot_score_sum, count(*) as bot_battles
   from public.battle_participants p
   join public.battles b on b.id = p.battle_id
   where b.is_bot and p.user_id <> '00000000-0000-0000-0000-00000000b07b'
   group by p.user_id order by 1;
   -- M3가 지울 행 수(테이블별)
   with ids as (select id from public.battles where is_bot)
   select
     (select count(*) from ids) as battles,
     (select count(*) from public.battle_participants where battle_id in (select id from ids)) as participants,
     (select count(*) from public.battle_submissions where battle_id in (select id from ids)) as submissions,
     (select count(*) from public.battle_judgments where battle_id in (select id from ids)) as judgments,
     (select count(*) from public.notification_outbox where battle_id in (select id from ids)) as outbox,
     (select count(*) from public.notification_dismissals d join public.notification_outbox o on o.id = d.notification_id
       where o.battle_id in (select id from ids)) as dismissals,
     (select count(*) from public.ai_judgment_jobs where battle_id in (select id from ids)) as jobs,
     (select count(*) from public.criteria_checks where battle_id in (select id from ids)) as checks;
   ```
7. **M3**: M3를 폴더로 → dry-run(M3 하나) → push. 출력의 `NOTICE`(테이블별 지운 행 수)를 메인 세션에 남긴다.
   → 흐름 스모크 다시(#24가 통과로 바뀐다).
8. **Storage 정리(오너)**: 6a의 경로 또는 아래 고아 질의 결과를 Storage API로 지운다.
   ```sql
   -- 6b. M3 뒤: 어느 대결에도 속하지 않는 증거 사진(= 지운 봇전의 사진 + 탈퇴 정리 실패분)
   select o.name from storage.objects o
   where o.bucket_id = 'battle_evidence'
     and not exists (select 1 from public.battles b where b.id::text = split_part(o.name, '/', 1))
   order by 1;
   ```
   지우기: 대시보드 Storage 화면에서 폴더 단위 삭제, 또는 CLI `supabase storage rm --linked -r ss:///battle_evidence/<battle_id>`
   (경로 형식은 CLI 판에 따라 다르다 — `supabase storage ls --linked ss:///battle_evidence/`로 먼저 확인).
9. **D·L**: 오너 PC에서 `flutter analyze` → `flutter test` → `flutter build apk --release --dart-define-from-file=env.json; echo EXIT=$?`
   → 실기기 체크리스트(design §10.5).
10. `privacy.html`(오너)과 앱 문구를 **같은 시행일**로 맞춘다(DEPLOY.md 고지 묶음 — 메인 세션).

### 쪼갠 구간의 안전성
- E0만: 사람 대결 정상. 2차 B가 적용돼 있었다면 봇 ⓑ 제출만 실패(배포 전이라 감수 — design §9.3).
- M1까지: 동작 변화 없음.
- M2까지(E1 전): 봇전 시작 경로가 사라진다(옛 앱 빌드의 봇 화면은 오류 토스트, 데이터 안전). 혼자 도전은 시작되지만 사진을
  못 낸다 → E1을 바로 잇는다.
- M3: 실패하면 트랜잭션 전체가 되돌아간다(마이그레이션 한 파일 = 한 트랜잭션).

---

## 위험

| 위험 | 대응 |
|---|---|
| 기준 파일("봇 이전 마지막 정의")에서 옮겨 적으며 사람 대결 경로를 한 글자라도 바꾸는 것 | 기준 정의를 스크립트로 그대로 뽑아 붙이고, 분기만 손으로 더한다. 흐름 스모크 #25(사람 대결 한 판씩)·기존 회귀 13개 |
| 2차 파일 적용 상태가 넷 중 무엇이든 M2가 깨지지 않아야 한다 | 봇 객체는 전부 `drop … if exists`(함수는 시그니처별), `accept_submission`은 4·5인자 둘 다 `if exists` 드롭 후 4인자 재생성, 제약은 `drop constraint if exists` |
| M3가 되돌릴 수 없다 | 오너 결정 A. 폴더 밖에 두고 단계 확인 뒤 적용, 행 수 `NOTICE`, 봇을 가리키는 사람 대결 행이 있으면 예외로 멈춘다 |
| SQL을 이 컨테이너에서 한 줄도 실행하지 못한다(로컬 Postgres 없음) | 스모크 두 파일을 오너가 원격에서 돌린다. 보고에 "실행하지 않았다"고 정확히 적는다 |
| 인라인 판정(최대 ~40초)이 Edge 실행 제한·앱 요청 타임아웃에 걸림 | 판정 함수는 `MIN_CRITERIA_TIMEOUT_MS=30s`. 앱은 응답 대신 상세를 다시 읽으므로 응답을 못 받아도 결과는 폴링으로 보인다. 임대 3분이 넘으면 cron 재시도 |
| 옛 앱 빌드가 `get_consent_withdrawal_impact`의 `active_titles`를 읽는다 | 새 반환에는 없다(키 기준 파싱이라 빈 목록으로 읽힌다). 배포 전이라 옛 빌드 사용자는 오너뿐 |

---

## 결정 필요

> 2026-12-01 리뷰 경고 3: 결정 필요 1은 **M3 전에** 받아야 한다(M3가 되돌릴 자료를 지운다). 위 6c의 백업 질의로
> 사용자별 합계를 남겨 두면 결정을 미룰 수 있다.

1. **봇전으로 반영된 점수(±1)를 되돌리지 않는다 — 근거는 spec P0-4**("이미 쌓인 봇전 기록은 그대로 두고, 그때 반영된 점수를
   되돌리지 않는다"). 다만 그 문장은 **기록이 남는다는 전제**에서 쓰였고, 오너 결정 A로 기록이 지워지면 **설명할 기록이 없는
   점수**가 남는다. 원격 봇전 행이 2026-11-27 실측 0행이라 실제 영향은 Q2 결과에 달렸다. 되돌리려면 M3에서
   `player_stats.score`를 봇전 `battle_participants.score_delta_applied` 합만큼 빼야 하는데, 하한 0 때문에 정확히 되돌릴 수
   없다(하한에 걸린 만큼은 이미 깎이지 않았다). **이 구현은 되돌리지 않는다.** 오너가 되돌리기를 원하면 M3에 그 단계를 더한다.
2. **2차 마이그레이션 파일 셋 처리 — Q1 결과 대기**(위 "원격 적용 순서" 1). 이 구현은 세 파일을 건드리지 않았다.
3. **Storage 사진 삭제는 SQL로 할 수 없다** — 오너 운영 절차 S(위 6·8)로 지운다. 지우지 않으면 비용만 남고(개인정보는
   본인 사진) 기능에는 영향이 없다.

## 메인 세션이 고칠 것 (developer는 쓰지 않는다)

### CLAUDE.md (design "메인 세션이 CLAUDE.md에서 고칠 조항" 그대로)
1. "대결 유형은 두 가지… 둘 다 승자가 있다" — 혼자 도전 예외(승자 없음, `type='speed'`로 저장, 결과는 `solo_challenges.result`).
2. "판정은 두 단계다" — 혼자 도전은 마무리 사진을 AI가 바로 판정하는 한 단계(사람 대결 최소 기준 재판정과 같은 질문·잡), 도전당 최대 2회.
3. 증거 규칙의 "사진 없는 제출은 봇에게만 허용되는 예외" 구절 삭제(M3로 `captured_at not null` 복구 — 예외 없음).
4. 기준 조항 — 다시 걸기는 지난 확정 기준을 복사하고 **`criteria-cache`를 읽지도 쓰지도 않는다**(캐시는 "AI 원본만 담는다"는 보안 성질과 함께), 기준 생성 10회를 쓰지 않는다.
5. 상태 전이 — 혼자 도전은 `active → finished | voided | cancelled`이고 `judging`을 거치지 않는다. `finished`의 "승자 있음"에 혼자 도전 예외.
6. 점수 — 혼자 도전 지킴 +1 / 못 지킴(시작하지 않음·기준 미달·마감 지남·포기) -1 / 무효·취소 0, 하한 0, 점수는 섞고 승/패/무 전적은 섞지 않는다. **연속 지킴**(`player_stats.solo_streak`) 규칙 한 문단.
7. 한도 — "혼자 도전 하루 2회(KST 자정, 시작 기준, 새 도전과 다시 걸기 합산, 무효만 반환)".
8. 동의 — 거부 시 남는 것은 개인 할 일뿐, 철회는 진행 중 혼자 도전을 포기 처리한다(design §8.1 확정 문안).
9. "연습 대결(봇전)" 조항 전체 → "혼자 도전" 조항(시작 증명 5분, 마감 1~10080분, AI 판정 최대 2회, 다시 걸기, 연속 지킴, 재도전 유예 5분, 동의 필요).
10. "현재 단계"의 봇전 문장과 friends 근거(spec "friends 근거" 절).
11. 코딩 규칙 예외 "봇전 정산 깨우기(`settle_my_bot_battles`)" → **`settle_my_solo_challenges`**로 이름만 바꿔 같은 근거로 유지.
12. 알림 문구 두 자리 — `finished` 종결 알림이 `is_solo`일 때 "지켰어요/못 지켰어요"로 갈린다(같은 kind).
13. "마감은 판정을 대신하지 않는다" 뒤 한 문장 — 혼자 도전의 첫 마무리 판정이 미달이고 그 기록 시각에 마감까지 5분이 남지 않았으면(이미 지났어도) 기록 시각부터 5분 동안 마지막 사진을 받는다(`solo_challenges.retry_deadline_at`, 서버 시각). 사람 대결에는 없다.
- 덧붙여: 과거 봇전 기록은 **M3로 지워졌다**(오너 결정 A) — "봇은 모집 목록·상대 전적·알림 수신자·사용자 검색에 나타나지 않는다" 같은 봇 숨김 문장도 함께 지운다. "개발 명령어"에 새 명령은 없다(`supabase functions deploy submit-solo-evidence`는 기존 `deploy <name>` 형식).

### TODO_BACKLOG.md
- **지울 줄**(봇전이 사라져 대상이 없다): 35(주제 묶음 확장), 36(난이도 선택), 37(봇전 증거 품질 억제), 38(봇전 통계),
  39(프로필 봇전 전적 줄), 40(사용자 검색에서 연습 봇 빼기 — 봇 행이 M3로 사라진다), 41(봇전 일률 -1 벌점), 43(봇전 `judging` 카드),
  50·53(bot-battle-judged 범위 밖 두 줄 — 53은 아래 "할 일 목록에서 바로 걸기"로 바뀐다), 그 밖 50~54 중 봇전 전용 줄.
- **남길 줄**: 42(사람 대결의 "정산 전 포기" 구간 — 사람 대결 문제), 45(보안 점검 — 문장 안의 "연습 봇" 사칭 예시만 고친다), 55(무료 AI 판정 한도의 유료 확장 — R16, 다시 넣지 않는다).
- **새로 넣을 줄**(spec "다음 단계에 넘기는 메모"):
  - 혼자 도전을 아는 사람에게 걸기(friends 기획 첫 후보, 남은 빈자리 두 가지의 후보).
  - 사진으로 증명하기 어려운 할 일(공부·글쓰기)을 이 타깃에게 어떻게 줄지.
  - 할 일 목록에서 바로 혼자 도전 걸기(R6).
  - 앱 한 줄 정체성과 첫 화면 재작성(R8).
  - 혼자 도전을 거는 빈도와 돌아오는 비율 관측 수단 + 쉬운 할 일·긴 마감·같은 기준 다시 걸기로의 쏠림, 시작 사진 내용 우회.
  - 프로필의 혼자 도전 기록 줄("지킨 약속 M/N")과 최고 연속 지킴(P1-2).
  - 재도전 유예가 생겨도 알림이 가지 않는다(design §1.7 "대가") — 앱을 떠나 있던 사용자는 유예를 모른 채 지나갈 수 있다.
  - **넣지 않는다**: 예약 시작, 과거의 나 봇, 연속 기록 보호, 기간 약속(R11·R13·R14).

### 그 밖
- `docs/specs/bot-battle/spec.md`·`bot-battle-judged/spec.md`에 "bot-redefine으로 대체됐다" 추기.
- `DEPLOY.md` 고지 묶음에 이번 문구 수정(같은 시행일), `privacy.html`(오너, design §8.2), 개인정보처리방침 수집 항목이 시작 사진을 덮는지 확인.

---

## 진행 기록 (2026-12-01)

### 한 일 — 커밋 순서

| 커밋 | 내용 |
|---|---|
| `624f899` | 이 계획 |
| `9cf2ecb` | E0 — submit-evidence에서 self_verdict 제거(4b64322의 역) + 테스트 |
| `780e196` | M1 — 스키마·상수·solo_outcome + `supabase/tests/solo_challenge_rules.sql` |
| `6375242` | M2 — 봇 함수 제거, 공용 함수 11개 봇 이전 정의로 되돌림 + 혼자 도전 갈래, 새 함수, Storage 정책, cron |
| `62e6e77` | E1 — submit-solo-evidence + _shared(schemas·errors·evidence_storage·notification_text·dispute_judge 타입) + deno 테스트 |
| `d4b9147` | M3 — 과거 봇전 행 포함 봇 구조 삭제(오너 결정 A) |
| `e33ccc8` | 흐름 스모크 + 봇 스모크 삭제 + 기존 스모크 셋(deadline_reminder·nickname_flow·ai_consent) 봇 키 정리 |
| `f656b17` | 앱 봇 코드 제거(봇 분기만 들어갔던 파일은 dd58433 정의로 되돌림) |
| `7ec6193` | 혼자 도전 모델·규칙·레포지토리·프로바이더 + 유닛 테스트 |
| `03ceb4e` | 입구 카드·시작 화면·시작 확인 시트(화면) |
| `e60a6b3` | 진행·결과 화면(화면) |
| `313afcc` | 내 대결 카드·기록 줄·다시 걸기 입구(화면) |
| `540b1f5` | 앱 알림함 결과 줄 |
| `02215c8` | 동의 고지 확정 문안 + 철회 확인 줄 |

### 순서를 바꾼 것과 이유
- 계획표의 6(흐름 스모크)·7(M3)은 그대로였고, **앱은 "봇 걷어내기 → 모델 → 화면" 순**으로 했다. 봇 걷어내기를 먼저
  한 이유: 봇 분기만 들어간 파일을 봇 작업 직전 정의(`dd58433`)로 통째로 되돌릴 수 있어(그 사이 봇 커밋 외 변경이
  없음을 `git log`로 확인) 손으로 걷는 것보다 사람 대결 화면이 봇 이전과 글자 그대로 같다는 근거가 단단하다.

### design과 다르게 한 작은 것
- `_shared/dispute_judge.ts`: design은 "무변경"이지만 결과 타입 유니온에 `'active'`를 더했다(타입만, 런타임 동작 무변경).
  혼자 도전에서 `record_min_criteria_verdict`가 `active`를 돌려주기 때문이다.
- `solo_challenges.replay_of`에 `on delete set null`을 달았다(출처 행이 지워져도 다시 건 기록이 막히지 않게).
- design §5.4의 `AppPanel.tone(warning)`: 이 저장소의 `AppTone`에 warning이 없어 재도전 안내는 danger, 5분 규칙은 info로 그렸다.
- `soloErrorStartWindowClosed`는 "5분" 숫자를 하드코딩하지 않으려고 "시간이 지나 …"로 썼다(나머지 5분 문장은 서버 값을 끼운다).
  예외: 기록 줄의 "N분 안에 시작 사진을…" 사유는 사전 값을 아직 못 읽은 잠깐 5로 그린다(`SoloRecordTile`).
- 상세 화면이 먼저 "혼자 도전인가"를 읽으므로(`battleIsSoloProvider`) 상세 진입 시 `fetchBattle`이 한 번 더 일어난다.
  기존 테스트 둘을 그에 맞췄다(알림 탭 테스트의 호출 수 1→2, VS 인트로 테스트에 한 프레임).
- 프로필의 "무효는 점수·전적에 들지 않는다" 안내(`hasVoidedRecord`)는 사람 대결 무효만 본다(혼자 도전 무효는 기록 줄이 직접 말한다).

### 검증 (이 컨테이너에서 실제로 돌린 것)
- Flutter **3.47.9**(저장소 `pubspec.lock`과 같은 SDK 묶음, 3.50.1은 SDK 고정 패키지가 달라 lock이 바뀌어 쓰지 않았다):
  `flutter analyze` → **No issues found**(EXIT 0), `flutter test` → **1025개 전부 통과**(EXIT 0).
- Deno 2.6.6: `deno test supabase/functions/_shared/` → **76 passed, 0 failed**(EXIT 0). 단 `deno.land`·`esm.sh`가 이
  환경의 프록시 정책으로 막혀(403) **스크래치패드의 import map으로 같은 판을 jsr(@std/assert·@std/encoding 0.224.0)·
  npm(@supabase/supabase-js 2.45.4)에서 받아** 돌렸다. 저장소 파일은 바꾸지 않았다. `deno check`(submit-evidence·
  submit-solo-evidence)도 같은 방식으로 통과.
- SQL: **실행하지 못했다**(로컬 Postgres 없음). `pglast`(libpg_query)로 새 마이그레이션 셋·스모크 다섯의 SQL·PL/pgSQL
  **구문만** 검사해 오류 0. 스모크의 기대값(특히 `storage_*` — Supabase storage 내부 트리거에 따라 `error:`로 나올 수
  있다)은 원격에서 처음 확인된다.
- 릴리스 빌드: **하지 않았다**(Android SDK 없음). 오너 PC 몫.

### 리뷰(`review.md`, 차단 0·경고 6·제안 5) 반영 — 2026-12-01

| 항목 | 반영 |
|---|---|
| 경고 1·2 | `supabase/tests/dry_run_solo_migrations.sh` + `dry_run_fake_bot_battle.sql` + `dry_run_m3_check.sql`. 원격 적용 순서 2b(M1·M2 push 전) |
| 경고 3 | 코드는 고치지 않았다. 원격 적용 순서 6c(점수 합계 백업 + 지울 행 수, M3 전 읽기 전용), 결정 필요 머리에 "M3 전에" |
| 경고 4 | CLAUDE.md·TODO_BACKLOG.md는 메인 세션 몫(손대지 않았다) |
| 경고 5 | `soloLeftAmount`가 `formatRemaining`을 쓴다(1분 미만은 초), 날짜·요일·오전/오후 문구는 `AppStrings.soloDeadlineDate` |
| 경고 6 | 결과 배너 tone은 `soloPhaseOf` 단계로, 다시 걸기는 `canReplaySolo`로 |
| 제안 1 | M2 머리말에 "E0 먼저 배포"와 "커밋 전 드라이런" |
| 제안 2 | `get_solo_setup`: 로그인 가드 뒤에서 `solo_daily_limit()`을 부른다 |
| 제안 3 | 6c의 지울 행 수 질의(NOTICE에만 기대지 않는다) |
| 제안 4 | M3 선별을 `where is_bot`만으로 — 봇을 가리키는 비봇전 행은 손상 검사가 잡아 멈춘다 |
| 제안 5 | M3 끝에 `nickname_words` 주석을 봇 테이블 언급 없이 다시 쓴다(주석만이라 `assert_nickname_pool_valid()` 불필요). 예약어 `연습봇`의 근거 문장은 별명 표를 바꾸는 다음 마이그레이션 몫 — 메인 세션이 TODO_BACKLOG 45번 줄 정리와 묶는다 |

## 원격 적용 기록 (2026-12-01, 메인 세션이 관리 API로 실행)

- **사전 확인**: 2차 `20261127120000/100/200` 셋 다 원격에 적용돼 있었다 → **결정 필요 2: 세 파일을 그대로 둔다**(이력과 일치). 봇전 1판(`finished`), 사진 없는 제출 1(봇), 자기 판정 0. Storage 봇전 사진 0장 → 운영 절차 S는 할 일 없음.
- **롤백 드라이런**: 1회차에 스모크 기대값 표가 `jsonb_build_object` 100인자 한도(54023)에 걸려 테스트만 고쳤다(`65b309c`). 재실행에서 규칙·흐름 스모크 `ok=t`, M3 삭제 확인 `ok=t`(left 0×9). 원격 무변화를 확인했다.
- **E0** `submit-evidence`(v13) → **M1** → **M2**(cron `settle-solo-challenges` 등록, `settle-bot-battles` 해제) → **E1** `submit-solo-evidence`(v1). 배포 범위에 빠져 있던 **`send-notifications`(v8, 혼자 도전 푸시 문구)와 `delete-account`(v2, 시작 사진 참조 확인)** 도 함께 배포했다(`_shared` 변경을 쓰므로). `judge-dispute`·`battle-criteria`는 `_shared` 변경이 타입·무관 갈래뿐이라 배포하지 않았다.
- **결정 필요 1 → 오너: 봇전 점수를 되돌린다.** M3에 "봇전으로 실제 반영된 점수의 사용자별 합을 빼고 하한 0"을 일반 규칙으로 넣었다. 드라이런에서 해당 사용자 점수 2 → 3을 확인한 뒤 **M3 적용**. 이력에 `20261201120000/100/200` 기록.
- **회귀**: M2 뒤와 M3 뒤 두 번, `supabase/tests`의 스모크 21개 전부 `SMOKE RESULT ok=t`.
- 남은 것: 실기기 확인(오너), 릴리스 빌드(오너 PC — 이 컨테이너에 Android SDK 없음), `privacy.html` 같은 시행일 반영(오너, `todododo-legal`).
