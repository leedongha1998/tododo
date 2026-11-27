# bot-battle-judged 작업 계획 (developer)

- 입력: `spec.md`(2026-11-26 4차 확정본, T1~T19), `design.md`(§11이 작업 순서), `CLAUDE.md`, dev-standards 스킬
- 이번 세션의 범위: **덩어리 1 + 2 + 5 + 6(ⓑ·스키마 몫)** — 즉 **ⓐ는 SQL만 쓰고 앱은 붙이지 않는다.**
- 순서는 design.md §11을 그대로 따른다(1 → 2 → 3 → 4~6). 다만 오너 지시로 **2가 끝난 지점에서 멈춘다.**
  5·6은 "앱이 자기 동작과 반대로 말하는 것"과 "판정·전이 회귀가 비는 것"을 막으려고 2와 함께 당겨 왔다.

## 오너가 답한 다섯 (design.md `## 결정 필요`)

| # | 답 | 이 계획에 반영된 자리 |
|---|---|---|
| 1 | **ⓐ를 배포 전에 넣는다. 단 덩어리 2에서 멈춘다** | SQL은 A·B·C 전부 쓴다(ⓐ RPC 포함). 앱은 ⓑ만. 3단계 표 참고 |
| 2 | 철회 확인 문장에서 **점수를 뺀다** / **대상 제목 표시 P0 유지** | B에 `active_titles` 반환을 넣었다. **문구·화면은 덩어리 4·7**(ⓐ를 켤 때) |
| 3 | 과거 기록 `bot_judge='auto'` 백필 승인 | A의 `update`(승/패·점수는 손대지 않는다) |
| 4 | ⓑ 기본 기준 문장은 초안대로 | A의 `bot_self_criteria_default()` = `사진에 내가 하기로 한 일을 끝낸 모습이 보인다` |
| 5 | B 적용 직후 `functions deploy submit-evidence`는 메인 세션 | §"적용 순서"에 그대로 적었다 |

## CLAUDE.md·dev-standards와의 충돌 점검 — **구현을 멈출 충돌은 없다**

- `CLAUDE.md` "도메인 규칙"의 연습 대결 조항은 **이 기능이 적용되는 순간 낡는다**(하루 3회, AI 호출
  0회, 자동 승인, 운영자 고정 묶음, 동의 고지의 "봇전은 가능"). spec이 그 조항을 **오너 승인 아래
  명시적으로 뒤집었으므로**(spec "깨뜨리는 것" 1·2·5·6·8) 구현을 멈출 충돌이 아니라 **문서 갱신
  과제**다. `CLAUDE.md`는 developer가 고치지 않는다 — **메인 세션 몫**으로 아래 "넘기는 것"에 적었다.
- 그 밖(에러를 삼키지 않는다와 그 예외 목록, RPC 권한 두 겹, 로그인 가드, `is distinct from`,
  판정 로직은 DB, 테스트 없이 판정 로직 수정 금지, 새 화면 하나 = 새 커밋 하나)은 모두 지켰다.

---

## 덩어리별 상태

| 덩어리 | 내용 | 이번 세션 |
|---|---|---|
| **1. 스키마 + 지우기**(A·C) | `bot_judge`·세 CHECK·백필·T9 제거 | **했다**(파일만. 적용은 메인 세션) |
| **2. ⓑ 한 길 전체**(B 일부 + 앱) | `start_bot_battle_self`, `accept_submission` 5인자, `open_judging_window` 분기, 시작 화면, 판정 자리, 통과 확인 시트, 결과 문구 | **했다** |
| **3. ⓐ 한 길 전체** | **SQL은 했다**(`start_bot_battle_ai`·`resolve_battle` 한 줄·`submit_judgment` 벽) **+ 그 SQL의 스모크 13·17·4번**(리뷰 차단 2). **앱은 하지 않았다** — 기준 생성 단계, 동의 관문 끼어들기, AI 대기 화면, `voided`·횟수 반환 문구, 판정자 기본값(T10-d) | **멈춤 지점** |
| **4. 고지 네 자리 + 방침** | §8 | **하지 않았다**(ⓐ가 켜지기 전에 고치면 그 문장이 거짓이다) |
| **5. "하루 3번" → 2번** | §7.1의 다섯 자리(문구 셋 + SQL 둘) | **했다** |
| **6. 스모크 다시 쓰기** | §10.1 | **1~13·17~27을 했다**(리뷰 뒤 13·17을 당겨 왔다 — 임대 토큰이 필요 없다). 남은 것은 **14~16**(AI 결과 기록·1판 1회·무효)이고 덩어리 3 몫이다. **파일은 한 줄도 돌려 보지 못했다**(원격 금지) |
| 7. 철회 확인의 대상 제목 | `active_titles` + 새 문구 | SQL만. 화면은 덩어리 4와 같은 커밋 |
| 8. ⓐ 차단 → ⓑ 전환 버튼 | `botBattleSwitchToSelf` | 덩어리 3 |
| 9. 목록 카드 판정자 태그 | — | **하지 않는다**(spec이 요구하지 않는다) |
| 10. P1-1~P1-4 | — | **배포 후** |

---

## 작업 순서 (실제로 한 순서 — 바꾼 자리는 아래 "순서를 바꾼 것"에 적었다)

1. **마이그레이션 A**(`20261127120000_bot_judge_schema.sql`) — 추가만, 되돌릴 수 있다.
2. **마이그레이션 B**(`20261127120100_bot_judge_rpc.sql`) — 새 RPC 넷 + 고치는 함수 여섯.
3. **마이그레이션 C**(`20261127120200_bot_topics_drop.sql`) — **파괴적.** 파일 머리에 그 사실과
   적용 전 확인 질의 둘을 적었다(`nickname`의 2단계 마이그레이션이 선례다).
4. **Edge**: `_shared/schemas.ts`에 `self_verdict` 파싱 + `submit-evidence`가 5번째 인자로 전달.
   `schemas_test.ts`에 케이스 넷.
5. **문구**(`lib/core/strings.dart`): 삭제 8 / 고침 3(하루 3번 → 2번) / 추가 36.
6. **모델·레포지토리·프로바이더**: `Battle.botJudge`, `BotBattleSetup`(새 파일), `bot_battle_topic.dart`
   삭제, `fetchBotBattleSetup`·`startBotBattleSelf`, `submitEvidence(selfVerdict:)`,
   `botBattleSetupProvider`.
7. **도메인 규칙**(`bot_battle_rules.dart`): `BotJudge`·`BotSelfJudgeStep`·단계 전이 함수,
   `botResultSubtitle` 4분기, `botVerdictLine`, `validateBotTitle`, `validateSelfCriteriaList`,
   오류 코드 셋. `BattleDetail`의 봇 getter 교체.
8. **시작 화면**(`bot_battle_start_screen.dart` 신규) + 시작 확인 시트. 입구 두 자리의 대상 화면 교체.
9. **ⓑ 판정 자리**(`bot_self_judgment.dart` 신규) + `MyEvidenceSection`에 끼우기 + 통과 확인 시트.
10. **상세·결과**: `judging` 분기 갈아 끼우기, 판정 기한 줄 숨기기, 판정자 태그, 판정 출처 줄,
    주기 재조회 조건.
11. **테스트**: Dart 유닛(§10.2의 ⓑ·공통 몫) → 위젯(§10.3) → SQL 스모크(§10.1의 1~12·18~27).
12. `flutter analyze` 0 / `flutter test` 통과 / `deno test supabase/functions/_shared/` 통과.

### 실제로 만든 테스트 파일

| 파일 | 무엇을 고정하나 |
|---|---|
| `test/features/battle/domain/bot_battle_rules_test.dart` | 결과 부제 4분기(ⓐ표의 `voided`까지), 판정 출처 줄, **ⓑ 단계 전이(T18 — 제출로 가는 길이 미달·통과 확인 둘뿐)**, 입력 규칙, 오류 코드 → 문구 |
| `test/features/battle/domain/bot_battle_detail_test.dart` | `botJudge`·`isSelfJudged`·`myVerdictLine`·주기 재조회(ⓐ judging에서 true), **판정 기한 줄이 연습에서 null**, 두 길 모두 상호 판정을 묻지 않음 |
| `test/features/battle/data/bot_battle_setup_test.dart` | 상한·남은 횟수·기본 문장이 **서버 값**임 |
| `test/features/battle/bot_battle_start_test.dart` | 시작 화면: 제목 없으면 시작 불가, 판정자 두 칸이 대등, 0회면 함께 막힘, 기준 비우고 시작, 시트가 말하는 사실, 거부 문구 |
| `test/features/battle/bot_self_judgment_test.dart` | **T18**: 통과를 눌러도 제출이 일어나지 않음 / 확인 자리에 기준·사진이 함께 있음 / 물러나면 아무것도 올라가지 않음 / 미달은 확인 없이 제출 / ⓐ에는 이 단계가 없음 |
| `test/features/battle/bot_battle_test.dart` | 상세·결과: 판정자 태그, ⓐ 대기 한 줄, 기준 미달 패배 문장, 판정 출처 줄, 기록 카드 |
| `supabase/tests/bot_battle_rules.sql` | (고쳐 씀) 점수표 불변 + 판정자 컬럼·제약 넷·새 허용값 둘·하루 2회·기본 문장·데이터 불변식·권한 |
| `supabase/tests/bot_battle_flow_smoke.sql` | (다시 씀) §10.1의 **1~13·17~27** + `schema_*`·`gate_*`·`perm_grants`. **B 직후와 C 직후 둘 다에서 통과한다**(C가 지우는 것을 보는 두 키의 기대값을 단계로 갈라 잡는다) |

### 순서를 바꾼 것

- **§11은 "1 → 2"지만 C(지우기)를 1에서 B보다 **뒤**에 적용하도록 파일 번호를 B 다음으로 뒀다.**
  이유는 design §9 그대로다 — C를 B보다 먼저 적용하면 옛 `start_bot_battle(uuid)`이 없는 테이블을
  참조해 깨진다. 파일 세 개의 타임스탬프 순서가 그 적용 순서를 강제한다.
- **문구(5)를 모델(6)보다 먼저 했다.** 모델·화면이 그 상수를 바로 쓰므로 반대로 하면 중간에
  컴파일되지 않는 상태가 길어진다.
- **덩어리 5("하루 3번")를 6보다 먼저, 2 안에서 했다.** `botBattleStartNoticeScore`는 **새 시작 확인
  시트가 쓰는 문구**라 2와 분리되지 않는다(분리하면 새 시트가 거짓을 말하는 중간 상태가 생긴다).

---

## 커밋 묶음 (메인 세션이 이 단위로 나눠 커밋한다 — 새 화면 하나 = 커밋 하나)

| # | 제목(안) | 담는 파일 |
|---|---|---|
| 1 | `feat: 연습 대결 — 판정자 컬럼과 하루 2회 상한 (A단계)` | `supabase/migrations/20261127120000_bot_judge_schema.sql`, `supabase/tests/bot_battle_rules.sql` |
| 2 | `feat: 연습 대결 — 두 길의 시작·판정 RPC (B단계)` | `supabase/migrations/20261127120100_bot_judge_rpc.sql` |
| 3 | `feat: 연습 대결 — 운영자 주제 묶음을 걷어낸다 (C단계)` | `supabase/migrations/20261127120200_bot_topics_drop.sql` |
| 4 | `feat: 제출에 자기 판정을 함께 받는다 (submit-evidence)` | `supabase/functions/_shared/schemas.ts`, `schemas_test.ts`, `supabase/functions/submit-evidence/index.ts` |
| 5 | `feat: 연습 대결 시작 화면 — 제목·판정자·내 기준` | `lib/core/strings.dart`, `lib/features/battle/data/{battle.dart,bot_battle_setup.dart,battle_repository.dart}`, `bot_battle_topic.dart` 삭제, `domain/{battle_providers,bot_battle_rules,battle_detail}.dart`, `presentation/bot_battle_start_screen.dart`, `bot_battle_topics_screen.dart` 삭제, `battle_recruits_screen.dart`·`my_battles_screen.dart`(입구 두 자리), `test/features/battle/{bot_battle_start_test.dart,data/bot_battle_setup_test.dart,domain/bot_battle_rules_test.dart}` |
| 6 | `feat: 내가 판정하는 연습 대결 — 제출 자리의 판정과 통과 확인` | `presentation/{bot_self_judgment.dart,evidence_section.dart}`, `test/features/battle/bot_self_judgment_test.dart` |
| 7 | `feat: 연습 대결 결과에 판정자를 적는다` | `presentation/battle_detail_screen.dart`, `features/profile/presentation/battle_records_screen.dart`, `test/features/battle/{bot_battle_test.dart,domain/bot_battle_detail_test.dart}` |
| 8 | `test: 연습 대결 두 길 스모크 다시 쓰기` | `supabase/tests/bot_battle_flow_smoke.sql` |

> 5·6·7을 가른 기준은 **화면 단위**다 — 5는 새 화면(시작), 6은 상세 안의 새 자리(판정·확인 시트),
> 7은 결과 표시다. 1~3은 적용 단계가 다르므로 반드시 나눈다(한 커밋이면 `db push`가 함께 적용한다).
>
> **5가 가장 크다**(문구·모델·레포지토리·프로바이더·도메인 규칙이 그 화면 없이는 컴파일되지 않는다).
> 더 쪼개려면 "문구 + 모델·레포지토리·도메인"과 "화면 + 입구"로 둘로 가를 수 있는데, 그러면 앞
> 커밋이 **쓰는 자리 없는 코드**가 된다 — 쪼개지 않는 쪽을 골랐다.
> `battle_chips.dart`는 **고치지 않았다**(기존 `neutralTagStyle`을 그대로 썼다).

---

## 적용 순서 (메인 세션이 오너 확인을 받아 한다 — developer는 원격을 건드리지 않았다)

> ### ⚠️ **`submit-evidence`는 B(`20261127120100`) 적용 뒤에 배포한다.**
> 새 Edge는 `p_self_verdict`를 **언제나** 보내므로, 4인자 `accept_submission`만 있는 동안 배포하면
> PostgREST가 그 인자 집합을 가진 함수를 찾지 못해 **연습 대결뿐 아니라 사람 대결 제출까지 전부
> 실패한다.** 반대 방향(B만 적용 + 옛 Edge)은 안전하다 — 다섯째 인자에 기본값이 있어 옛 호출이
> 그대로 받아진다(reviewer 제안 5·확인). 같은 경고를 `submit-evidence/index.ts` 머리에도 적었다.

1. **B·C 파일을 `supabase/migrations/` 밖으로** 옮긴다 → `supabase db push --dry-run`에 **A 하나만**
   → `db push` → `supabase db query --linked -f supabase/tests/bot_battle_rules.sql`.
2. **B만 되돌린다** → `--dry-run`에 B 하나 → `db push` →
   **즉시 `supabase functions deploy submit-evidence`**(오너 결정 5) →
   `db query --linked -f supabase/tests/bot_battle_flow_smoke.sql`.
3. **C를 되돌린다** → `--dry-run`에 C 하나 → **적용 전 확인 질의 둘이 0인지**(파일 머리에 적혀 있다
   — 2026-11-27 실측으로 이미 0/0이다) → `db push` → **스모크를 다시 돌린다**
   (`perm_topics_table`·`reveal_battle_bot_cols` 두 키의 기대값이 단계에 따라 저절로 갈린다).
4. 앱 커밋·빌드: `flutter analyze` 0, `flutter test`, **릴리스 빌드까지**
   (`flutter build apk --release --dart-define-from-file=env.json`, `EXIT=$?` 따로 확인).
5. **A만 적용된 구간에서는 연습 대결 시작이 실패한다**(옛 `start_bot_battle`이 `bot_judge`를 쓰지 않아
   `battles_bot_judge_pair_check`에 걸린다). 배포 전이고 스토어 빌드가 없어 감수하되 **A와 B를 같은
   작업 세션에서 이어 적용**한다. 사람 대결·제출·판정·정산은 A에서 영향이 없다.
   - **A·B·C를 한 세션에서 이어 적용하고 스모크를 C 뒤에 한 번** 돌리는 쪽도 된다(reviewer 권고).
     스모크가 두 단계 모두에서 유효하므로 어느 쪽이든 결과를 읽을 수 있다.
6. **스모크는 `settle_expired_battles()`·`close_expired_judging_windows()`를 전역으로 부른다.**
   끝에서 롤백하므로 데이터는 안전하지만, **오너가 다른 기기로 대결을 돌리고 있는 동안에는 돌리지
   않는다**(reviewer 지적).

---

## 멈춤 지점에서 오너가 실기기로 볼 것 (design §10.5)

- ⓑ 한 판: 제목 쓰고 시작 → 촬영 → **기준과 사진을 보며 통과/미달** → 통과 확인 시트에서
  **물러나기**(아무것도 올라가지 않는다) → 다시 통과 → 결과에 `내가 통과라고 판정했어요`.
- 미달 → `다시 찍기` → 통과(교체: 제출 시각이 갱신된다).
- 기준을 **비우고** 시작했을 때 판정 자리에 기본 문장 한 줄이 보이는지.
- 시작 화면에서 `AI가 판정`을 골랐을 때 **사실 블록은 보이고 시작 버튼이 없는지**(아래 "임시" 참고).
- 하루 2회 소진 안내.

---

## 이번 세션에서 임시로 둔 것 (덩어리 3에서 반드시 지운다)

| 자리 | 지금 | 덩어리 3에서 |
|---|---|---|
| 시작 화면의 판정자 기본값 | **언제나 `'self'`** | **T10-d**(동의한 사용자 `'ai'`, 아니면 `'self'`, 도착 전에는 아무 쪽도 고르지 않음) |
| 입구 힌트 `botBattleEntryHint` | `제목을 쓰고 바로 시작해요. 하루 2번까지.` | `제목을 쓰고 **판정자를 골라** 바로 시작해요. 하루 2번까지.` (reviewer 경고 8 — ⓐ에 시작 버튼이 없는 동안 "골라 바로 시작"은 절반만 참이다) |
| `AI가 판정`을 골랐을 때 | 사실 블록 + `botBattleJudgeAiNotReady` 안내 + **시작 버튼 없음** | `AI 기준 만들기` 버튼 → `[generating]` → `[criteria]` → `start_bot_battle_ai` |
| `botBattleJudgeAiNotReady` 문구 | 있다(임시) | **지운다** |
| `startBotBattleAi` 레포지토리 메서드 | **없다**(부르는 자리가 없는 코드를 남기지 않는다) | 더한다 |
| 동의 관문 끼어들기 | 없다 | ⓐ를 고르는 순간 동의 화면(spec P0-2) |

> **왜 ⓐ 칸을 아예 숨기지 않았나**: 오너가 "실기기로 겪어 본 뒤 3번의 범위를 다시 판단한다"고 했고,
> 그 판단의 재료가 **두 길의 사실 블록이 나란히 보이는 모습**이다. 대신 **거짓을 말하지 않게** 시작
> 버튼을 주지 않고 준비 중임을 한 줄로 적었다. 두 칸은 그대로 대등하다(배지·강조색 없음).

---

## 적용 후 확인 필요 (실행해 보지 못해 추측으로 쓴 자리)

로컬에 Docker가 없어 **SQL은 한 줄도 돌려 보지 못했다.** 아래는 문법·동작을 눈으로만 확인한 자리다.

1. **`accept_submission` 드롭 + 5인자 재생성**(B). 4인자 함수를 지우고 5인자(기본값)만 남기면
   PostgREST가 **이름 있는 네 인자 호출**을 그대로 받아 다섯째에 기본값을 채운다 — design §4.4의
   전제다. B 적용 직후 **옛 Edge로 사람 대결 제출이 되는지** 한 번 확인할 것(그 뒤 재배포).
2. ~~`drop function accept_submission`(4인자)이 의존 객체 없이 지워지는지~~ → **리뷰에서 해소됐다**:
   SQL 안에서 그 함수를 참조하는 것이 **자기 자신뿐**이고 원격에 오버로드가 하나뿐임을 reviewer가
   읽기 전용으로 확인했다(`cascade` 없이 지워진다).
3. **`get_consent_withdrawal_impact`의 반환 칸이 하나 늘었다**(`active_titles`). 앱은 아직 읽지 않지만
   **기존 두 칸의 이름·뜻이 그대로인지** 확인(철회 화면이 그 둘로 돈다).
4. **`bot_daily_battles_used` 재정의 뒤 인덱스를 그대로 타는지**(`battles_bot_creator_started_idx`).
   `status <> 'voided'` 한 조건이 늘었을 뿐이지만 계획이 바뀌면 전체 스캔이 된다.
5. **`t_bot` 구간이 300~510초인지**(10분 고정 × 50~85%). 식은 모체 그대로 복사했고 `greatest(30, …)`
   하한은 10분에서는 걸리지 않는다. 스모크 1번이 이 구간을 본다.
6. **`open_judging_window`의 결론 쓰기를 봇 행으로 좁힌 것**이 사람 대결에 영향이 없는지.
   그 분기는 `is_bot`일 때만 돌지만, 좁히지 않으면 **사용자 제출이 자동 통과로 돌아간다**(design이
   찾아낸 함정). 스모크 8·10·20·21이 본다.
7. **`'deferred'`가 `min_verdict_effect`를 한 줄도 고치지 않고 통과하는지**(design §1.1의 표).
   그 함수는 `approve`가 아닌 모든 non-null 값에서 `meets_criteria`를 보는 모양이어야 한다 —
   스모크 8·13이 결론으로 확인한다.
8. **`submit_judgment`의 새 벽**(`BOT_NO_JUDGMENT`)이 사람 대결에 걸리지 않는지(스모크 19·27).
9. ~~백필이 실제 원격 행 수와 맞는지~~ → **리뷰 실측으로 해소됐다**: 원격의 연습 대결 행은 **0개**다
   (`battles where is_bot` 0, 미종결 0, 주제가 붙은 사람 대결 0, 주제 8행). 그래서 **A의 백필은
   0행을 고치고**, C의 "과거 기록이 제목을 잃지 않는지"는 **잃을 기록이 없어 자동으로 참**이며,
   `open_judging_window`의 `'auto'` 갈래는 **지금 도달하지 않는 보험**이다(아래 "설계와 다르게 한
   자리" 5번). 확인 질의 둘은 그대로 둔다 — 적용이 늦어지면 그 사이에 행이 생길 수 있다.
10. **ⓐ 쪽 SQL**. `resolve_battle`의 새 조건과 `start_bot_battle_ai`는 **스모크 13·17·4번이 이제
    덮는다**(reviewer 차단 2로 당겨 왔다 — 임대 토큰이 필요 없는 둘이다). 아직 비어 있는 것은
    **14~16번**(AI 결과 기록·1판 1회·무효)이고, 그 셋은 `claim_ai_judgment` 임대가 필요해 덩어리 3에서
    `ai_rejudgment_smoke.sql`의 모양으로 더한다. 그때까지 앱은 ⓐ를 시작할 수 없다(메서드가 없다).
11. **`settle_my_bot_battles`·`settle_due_bot_battles`를 고치지 않았는데** ⓑ가 `judging`을 지나가며
    끝나는지(두 함수는 `active`만 본다 → `open_judging_window`가 같은 트랜잭션에서 종결한다).
12. **스모크 두 파일을 한 줄도 돌려 보지 못했다**(원격 금지). 첫 실행에서 문법·기대값이 어긋날 수
    있고, 특히 아래 셋이 흔들릴 자리다.
    - `gate_jobs_delta = 2`·`gate_cache_delta = 0`은 **전역 카운트의 차이**라 다른 사용자의 활동이
      섞이면 어긋난다(앞 판도 같은 성질이었다). 2는 "사람 대결의 불복 1 + ⓐ의 판정 1"이다.
    - `human_deferred`는 **힌트가 없는 예외**라 메시지 문자열(`판정 값이 올바르지 않습니다.`)로
      비교한다 — 그 문장을 고치면 이 키가 깨진다.
    - `limit_*` 절만 `started_at`을 밀지 않는다. 다른 절의 밀기를 빠뜨리면 **엉뚱한 자리에서
      `BOT_DAILY_LIMIT`가 난다**(하루 2회라 자리가 좁다).
13. **`open_judging_window`를 손으로 부르는 자리가 스모크에 하나 있다**(`safety_*`의 상태 만들기는
    판정 두 행을 직접 insert한다). 그 함수의 봇 분기 모양이 바뀌면 그 자리를 함께 고친다.
14. **리뷰 뒤 더한 스모크 세 절**(`ai_pending_*`·`ai_none_*`·`start_ai_quality`)도 당연히 돌려 보지
    못했다. 특히 `ai_pending_*`은 **`settle_bot_battle`이 `'judging'`을 돌려준다**는 전제에 서 있다
    (ⓑ는 같은 자리에서 `'finished'`를 돌려준다) — 그 반환이 다르면 이 키 하나만 고치면 된다.
15. **스모크의 하루 2회 자리가 더 좁아졌다**(ⓐ 두 판이 늘었다). 절을 더할 때는 **시작 직후
    `started_at`을 어제로 미는 줄**을 빠뜨리지 말 것.

---

## 메인 세션에 넘기는 것 (developer가 고치지 않는 파일)

1. **`CLAUDE.md`의 연습 대결 조항 갱신** — 적용 뒤에 거짓이 되는 문장: "AI 호출 0회/대결이 합격선",
   "사용자는 판정하지 않는다 … 자동 승인", "주제·기준은 … 운영자가 미리 검수한 고정 묶음",
   "하루 3회 상한", "동의 없이도 봇전은 할 수 있다 … 세 자리를 함께 고친다". **덩어리 3·4가 끝난 뒤
   한 번에** 고치는 쪽이 낫다(지금 고치면 ⓐ가 없는 상태를 설명하지 못한다).
2. **`supabase functions deploy submit-evidence`**(B 적용 직후).
3. **`todododo-legal/privacy.html`**과 `DEPLOY.md` 한 줄 — **덩어리 4와 같은 시행일**.
4. **커밋**(위 묶음 1~8). developer는 커밋하지 않았다.

## 설계와 다르게 한 자리 (리뷰에서 먼저 볼 것)

1. **design §10.1-20의 기대가 코드와 어긋난다 — 테스트를 그 문장대로 쓰지 않았다.**
   그 항목은 *"판정 행 없이 `judging`에 세우고 기한을 넘겨 `close_expired_judging_windows()` →
   ⓑ는 자동 승인으로 통과되지 않는다(내 제출의 결론을 그 함수가 쓰지 않는다)"*라고 적었는데,
   그 함수는 **빠진 판정 행을 넣으면서 상대 제출을 `meets_criteria = true, verdict_source='auto'`로
   만든다**(`20260922120000_judging_window.sql`의 두 `if found` 블록). 즉 판정 행이 하나도 없는
   상태를 만들면 **ⓑ가 자동 통과된다** — 설계의 문장대로 쓴 테스트는 실패한다.
   - **실제 보증은 다른 자리에 있다**: `open_judging_window`가 봇의 `deferred` 행을 **상태 전이와
     같은 트랜잭션에** 넣으므로, 그 뒤 `close_expired`의 `insert ... on conflict do nothing`이
     충돌해 `if found`가 거짓이 되고 결론을 건드리지 않는다. 더해 ⓑ 방어선이 결론 없는 행을
     `false`로 적는다. 즉 **"판정 행이 없는 `judging` 연습 대결"은 도달할 수 없는 상태다.**
   - 그래서 스모크의 `safety_*`는 **도달 가능한 상태**를 본다(판정 두 행이 있는 ⓑ가 기한을 넘겨도
     내 미달 결론이 통과로 바뀌지 않는다). 파일 머리 주석에 이 차이를 적어 두었다.
   - **`close_expired_judging_windows`를 고치지 않았다.** design §0.3·§4.5가 "한 줄도 고치지
     않는다"로 못 박은 함수이고, 판정 로직이라 CLAUDE.md가 테스트 없는 수정을 금지한다. 더 두텁게
     막고 싶으면(예: 그 함수가 `is_bot`을 건너뛰게) **별도 결정으로** 올려야 한다 — 지금은
     도달 불가 상태라 급하지 않다.
2. **`botResultSubtitle`에 `judge` 인자를 두지 않았다.** design §5.8은 네 인자로 적었는데 ⓑ·ⓐ
   승부표의 **어느 칸도 판정자로 갈리지 않는다**(두 길의 결과·점수가 같다). 쓰지 않는 인자를 두면
   "판정자에 따라 결과 문구가 다르다"는 거짓 신호가 되므로 뺐고, 누가 판정했는지는
   `botVerdictLine`과 판정자 태그가 말한다(코드 주석에도 적어 두었다).
3. **문구 둘을 design §7.4에 없는 이름으로 더했다**: `botBattleStartSelf`(입력 화면의 주 버튼 —
   §5.2가 `[시작하기]`로만 적었다)와 **임시** `botBattleJudgeAiNotReady`(위 "임시로 둔 것").
4. **§7.4의 ⓐ 전용 문구 넷은 넣지 않았다**(`botBattleStartWithCriteria`·`botBattleSwitchToSelf`·
   `botBattleBlockedSelfHint`·`botBattleCriteriaLimitFallback`). 그 넷은 **기준 생성 단계에서만**
   쓰이고, 부르는 자리 없이 두면 쓰이지 않는 문구가 남는다(덩어리 3에서 화면과 함께 더한다).
5. **`open_judging_window`의 봇 분기에 `bot_judge = 'auto'` 갈래를 하나 더 뒀다**(설계에 없다).
   적용 순간 **진행 중이던 과거 기록**이 `judging`에 영구히 갇히는 것을 막는 자리다 — 그 판들은
   "판정이 없어요"를 보고 시작했으므로 **시작할 때의 규칙(자동 승인)으로** 끝낸다. 새 규칙으로
   미달 처리하면 사용자가 보고 시작한 약속을 깨는 것이 된다. 마이그레이션 B의 (4-b) 주석에 근거를
   적었다.
   - **2026-11-27 리뷰 실측으로 성질이 바뀌었다**: 원격에 연습 대결 행이 **0개**라 이 갈래는
     **지금 도달하지 않는 죽은 코드**다. 남겨 두는 이유는 다른 환경(앞으로 쌓일 데이터)에서 적용
     순간의 진행 중인 판을 위한 보험이고, 주석도 그 사실로 고쳤다. 지울지는 오너 판단이다.
6. **`submit_judgment`의 `BOT_NO_JUDGMENT` 벽이 상태 검사보다 앞이다** → design §10.1-19가 적은
   *"종결된 연습에 `submit_judgment` → `JUDGING_NOT_OPEN`"*이 더 이상 참이 아니다(`BOT_NO_JUDGMENT`가
   먼저 난다). **구현과 테스트는 일치하고 design만 낡았다**(스모크 `wall_finished`도
   `BOT_NO_JUDGMENT`를 기대한다). 벽이 **상태가 아니라 `is_bot`**이라 상태를 어떻게 꾸며도 연습
   대결에 사람의 승인/불복이 들어올 수 없으므로 **고치지 않는다**(2026-11-27 reviewer 경고 7).

## 결정 필요

없다. design.md의 다섯 결정은 전부 답을 받았고, 이번 범위에서 새로 생긴 판단은
"ⓐ 칸을 멈춤 지점에서 어떻게 보일까" 하나였는데 **거짓을 말하지 않는 쪽**(사실 블록은 보이고 시작
버튼은 없음)으로 정했다 — 위 "임시로 둔 것"에 되돌리는 방법까지 적었으므로 오너 판단을 기다릴
필요가 없다. 다만 멈춤 지점에서 그 모습이 마음에 들지 않으면 **칸을 숨기는 쪽으로 한 줄 바꿀 수 있다.**

## 2026-11-27 — A·B 원격 적용 (메인 세션)

오너 승인으로 `20261127120000_bot_judge_schema.sql`(A)과 `20261127120100_bot_judge_rpc.sql`(B)을
적용하고 `submit-evidence`를 재배포했다. **C(`20261127120200`)는 적용하지 않았다.**

절차: C를 `supabase/migrations/` 밖으로 옮겨 `db push --dry-run`으로 대기 목록이 A·B 둘뿐임을 확인
→ `begin;` + A + B + 테스트를 한 트랜잭션으로 보내 **롤백되는 드라이런** 2회(흐름 스모크, 규칙 표)
→ 원격에 잔재 없음 확인(`bot_judge` 컬럼 0, 새 함수 0) → `db push` → **B 다음에**
`functions deploy submit-evidence` → C 복구 → 전체 스모크.

**드라이런이 적용 전에 잡은 것 1건**:

| 자리 | 문제 | 고친 것 |
|---|---|---|
| `bot_battle_flow_smoke.sql` `forfeit_notify` | `notification_outbox`에 `user_id` 컬럼이 없다(실제 이름은 `recipient_id`). 첫 실행에서 `42703`으로 죽어 **SMOKE RESULT를 보지 못한다** | `recipient_id`로 |

**적용 뒤 전체 스모크가 잡은 낡은 픽스처 2건** (둘 다 다른 기능의 테스트. 구현은 무결했다):

| 파일 | 문제 | 고친 것 |
|---|---|---|
| `deadline_reminder_smoke.sql` | 봇전 픽스처가 `bot_topic_id`로 행을 넣어 **새 `battles_bot_judge_pair_check`를 위반**했다(`23514`). C가 그 컬럼을 지우면 어차피 깨질 자리였다 | 컬럼을 `bot_judge`로 바꾸고 `'self'`를 넣는다. 쓰이지 않게 된 `v_topic` 변수와 `bot_battle_topics` 조회도 지웠다 |
| `ai_consent_smoke.sql` | `get_consent_withdrawal_impact`가 B에서 `active_titles`를 더했는데 기대값이 낡았다 | 기대값에 `active_titles`를 더한다(오래된 순 최대 3개라 순서가 고정이다) |

결과: **원격 스모크 23개 전부 통과**(흐름 20개 `ok=t`, `bot_battle_rules` 36/36,
`mutual_judge_rules` 39/39, `nickname_rules` 114/114). 사람 대결·별명·알림 회귀 없음.

**남은 것**: C(되돌릴 수 없다 — `bot_battle_topics` drop, `battles.bot_topic_id` drop, 옛 RPC 둘 drop)는
오너 확인을 따로 받는다. 원격에 연습 대결 행이 0건이라 잃을 과거 기록은 없다.

## 2026-11-27 — C 원격 적용 (메인 세션)

오너 확인을 받고 `20261127120200_bot_topics_drop.sql`을 적용했다. **되돌릴 수 없다.**

**적용 전 확인 질의**(파일 머리의 둘 + 크기 둘): 판정자 없는 연습 대결 `0`, 주제가 붙은 사람 대결 `0`,
주제 행 `8`, **주제를 참조하는 대결 행 `0`**, 연습 대결 행 `0`. 즉 **실제로 사라진 것은 운영자 주제
8행뿐**이고 그것을 가리키는 대결이 하나도 없었다.

**C 전문을 그대로 돌리고 되돌리는 드라이런**(`begin;` + C + 흐름 스모크)으로 먼저 봤다 —
`SMOKE RESULT ok=t`. 주제 테이블이 사라진 상태에서도 스모크가 통과한다(경고 1에서 기대값을
`to_regclass`로 갈라 둔 것이 실제로 작동했다). 되돌린 뒤 테이블이 그대로 있는 것을 확인하고 적용했다.

**적용 후**: `bot_battle_topics` 없음, `battles.bot_topic_id` 없음, 옛 RPC 둘(`list_bot_battle_topics`·
`start_bot_battle`) 없음, 새 RPC 셋(`get_bot_battle_setup`·`start_bot_battle_self`·
`start_bot_battle_ai`) 있음. **원격 스모크 23개 전부 통과.**

이로써 **덩어리 1·2·5·6의 서버 쪽이 원격에 모두 올라갔다.** 남은 것은 앱 커밋, 실기기 확인,
그리고 덩어리 3(ⓐ 앱)·4(고지)다.
