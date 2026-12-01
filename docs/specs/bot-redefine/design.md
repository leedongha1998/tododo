# bot-redefine 설계 — 봇을 걷어내고 "혼자 도전"으로 바꾼다

## 참고

- spec: `docs/specs/bot-redefine/spec.md` (2026-12-01 확정판, R1~R16, `## 결정 필요` 없음)
- 걷어낼 대상의 설계: `docs/specs/bot-battle/design.md`(1차, 원격 적용됨), `docs/specs/bot-battle-judged/design.md`·`review.md`(2차, **원격 적용 여부 미확인** — §9)
- 재사용하는 판정 기계: `supabase/migrations/20261029120000_ai_rejudgment.sql`(`ai_judgment_jobs`·`claim_ai_judgment`·`record_min_criteria_verdict`·`fail_ai_judgment`·`void_battle`·`dispatch_ai_judgments`), `supabase/functions/_shared/dispute_judge.ts`(`runDisputeJudgment`), `_shared/prompts.ts`(최소 기준 재판정 프롬프트)
- 재사용하는 기준 생성: `supabase/functions/battle-criteria/index.ts`(동의 관문 → 캐시 → 10회 예약 → Gemini), `criteria_checks` 증서
- 알림: `20261124120000_deadline_reminders.sql`(N6), `_shared/notification_text.ts`, `lib/features/notification/domain/notification_line.dart`
- 동의: `20260916120000_ai_consent.sql`, `lib/core/strings.dart`의 `aiConsent*`, `ai_consent_settings_screen.dart`

> 이 문서가 다루는 것: spec의 요구를 화면·계약·데이터 흐름으로 옮긴 것과, **이미 원격에 있는 봇 구조를 걷어내는 경로**.
> 구현 순서·파일 목록·커밋 계획은 plan.md(developer) 몫이다. 코드 이름은 `solo`(`is_solo`, `solo_challenges`)로 쓰고,
> 화면 이름은 **"혼자 도전"**이다(2026-12-01 오너 확정).
>
> **2026-12-01 오너 답변 반영**: 결정 필요 3(이름 "혼자 도전") · 4(동의 고지 §8.1 승인 — 확정 문안) · 6(결과 알림을 문구만
> 갈라 보낸다)은 권고대로 확정했다. **5(늦은 첫 미달)는 권고와 다르게 "유예를 준다"로 정해졌고, 그 설계가 §1.7이다.**
> 1·2는 원격 확인 질의(§9.1 Q1~Q5) 결과를 기다린다.

---

## 설계 원칙 (8가지)

1. **혼자 도전은 `battles` 한 행이다 — 새 엔티티를 만들지 않는다.** 증거 버킷·Storage 정책·제출 원장·AI 판정 잡·알림 원장(`notification_outbox.battle_id` FK)·탈퇴 정리·기록 목록이 전부 `battles`에 매달려 있다. 따로 두면 그 일곱을 복제해야 하고, spec P0-6의 "기존 N6 그대로"가 성립하지 않는다(§1.1).
2. **새 상태를 만들지 않는다.** 혼자 도전의 전이는 `active → finished | voided | cancelled`이고, 기존 7개 상태의 부분집합이다. `pending`·`judging`·`draw`·`disputed`에 도달하지 않는다(제약으로 막는다).
3. **판정 기계를 새로 만들지 않는다.** 마무리 판정은 사람 대결의 **최소 기준 AI 재판정 잡 그대로**(같은 `claim` → 같은 프롬프트 → 같은 `record` → 같은 재시도 2·5·10분 → 4회 실패면 `void_battle`)다. 더하는 것은 "그 잡이 `active`인 혼자 도전에서도 돈다"는 조건 한 줄씩과, **제출 직후 그 잡을 Edge가 바로 한 번 돌리는 것**(즉시 판정)뿐이다.
4. **결론은 서버의 순수 함수 하나가 낸다.** `solo_outcome(...)`가 "지금 끝났는가, 끝났다면 무엇인가"를 계산하고 `finalize_solo_challenge`가 점수·연속 지킴을 한 트랜잭션에서 적용한다. 앱은 서버 값으로 문구를 고르기만 한다.
5. **사람 대결은 한 줄도 달라지지 않는다.** 고치는 공용 함수는 전부 "봇 분기를 빼고(봇 이전 정의로 되돌리고) 혼자 도전 분기를 더하는" 모양이며, 사람 대결 경로의 조건·점수·문구는 **봇 이전 정의와 글자 그대로 같다**(§4.6의 기준 파일 표).
6. **사진 없는 제출이 어떤 경로로도 생기지 않는다.** 봇 예외(`captured_at` null)를 걷어내고(§2.6), 시작 사진·마무리 사진 모두 기존 증거 가드(경로 위조·시작 전 촬영·10분 대조·마감)를 같은 코드로 지난다.
7. **AI를 부르는 자리를 셀 수 있게 둔다.** 기준 생성은 기존 `battle-criteria`(새 도전만), 마무리 판정은 잡(도전당 최대 2건). 시작 사진·다시 걸기·정산 경로에는 AI·캐시·10회 한도 함수 이름이 **하나도 없다**(합격선의 코드상 근거).
8. **쓰이지 않게 된 구조는 남기지 않는다.** 봇 계정·`t_bot`·ⓑ·주제 묶음·정산 cron·봇 화면·봇 문구를 같은 변경에서 걷어낸다. 과거 봇전 행이 실제로 있으면 그 행이 읽히는 데 필요한 최소만 남긴다(§9, 결정 필요 2).

---

## CLAUDE.md 도메인 규칙 대조

| 규칙 | 이 설계에서 |
|---|---|
| 대결 유형은 `speed`/`quality` 둘, 둘 다 승자가 있다 | 혼자 도전은 `type='speed'`로 저장하지만 **승자가 없다**(`winner_id` 언제나 null). 결과는 `solo_challenges.result`가 말한다 → **조항에 혼자 도전 예외를 적어야 한다**(아래 고칠 조항 1) |
| 판정은 두 단계(상호 → AI 재판정) | 혼자 도전은 **AI 한 단계**. 기계는 2단계의 잡을 그대로 쓴다 → 조항 2 |
| 판정 창·판정 기한 24시간·미판정은 승인 | **적용되지 않는다.** 혼자 도전은 `judging`에 들어가지 않고(제약), `judge_deadline_at`이 채워지지 않으며, 판정할 사람이 없다 |
| 증거는 앱 카메라 사진만, 촬영 시각 대조, 서버 시각 기준 | 그대로. 시작 사진에도 같은 가드. **봇 예외 문장을 지운다** → 조항 3 |
| 기준은 AI가 만들고 생성자가 확정, 증명 불가 차단 | 새 도전은 그대로(`battle-criteria` 무변경). **다시 걸기는 지난 확정 기준 복사**(AI·캐시 무접촉) → 조항 4 |
| 상태 전이 7개, 새 상태 금지, 속도전도 `judging`을 거친다 | 새 상태 없음. 혼자 도전은 `judging`을 **거치지 않는다**(AI 판정은 `active` 안에서 돈다 — "`judging`은 AI 판정 대기가 아니다"와 오히려 맞는다) → 조항 5 |
| 마감, 기간 1~10080분, `settle_expired_battles` | 기간 제약 그대로. 혼자 도전은 `settle_expired_battles`가 보지 않고(그 함수는 `opponent_id is not null`만 본다 — 무변경) **새 cron 작업**이 본다 |
| **마감은 판정을 대신하지 않는다** | 그대로 지킨다: 마감 전 제출의 판정이 마감 뒤에 끝나도 인정한다. 한 걸음 더 — **판정이 늦어 첫 미달이 마감 직전·직후에 도착하면 재도전 유예(5분)를 준다**(§1.7). 판정 시각이 사용자의 재도전 기회를 빼앗으면 "마감(시계)이 판정(결과)을 대신하는" 것이 되므로, 유예는 그 조항을 적용한 결과다 → 조항 13 |
| `draw`/`voided`/`disputed`를 합치지 않는다 | `draw`·`disputed` 미도달. `voided` = AI 판정이 재시도까지 실패(뜻 그대로) |
| 점수표, 하한 0, 랭킹 없음 | 사람 대결 표 불변. 혼자 도전 지킴 +1 / 못 지킴 -1 / 무효·취소 0, 하한 0 → 조항 6 |
| 한도는 기준 생성 10회 하나뿐 | 혼자 도전 하루 2회가 더 있다(봇전 하루 상한의 자리를 잇는다) → 조항 7 |
| 동의 전에는 기준 생성·대결 생성·참가 차단, 철회 시 진행 중 포기 | 혼자 도전도 **시작(새로·다시) 차단**, 철회 시 **진행 중 혼자 도전 포기** → 조항 8 |
| 모집 방식, 매칭 | 혼자 도전은 `pending`을 거치지 않아 모집 목록·`join_battle`·`cancel_battle`에 닿지 않는다 |
| 포기 = 패배, `forfeited_by` | 혼자 도전 포기 = 못 지킴(포기), `forfeited_by` 기록 |
| 대결은 2인만 | 혼자 도전은 참가자 행 **1개**. 3인 이상 구조는 만들지 않는다 |
| 판정 로직은 DB/Edge, 화면은 표시만 | 결과·점수·연속 지킴·유예 부여 전부 서버. 앱의 카운트다운은 표시용이고 판단은 서버 시각 |
| 사용자 FK는 `profiles` | `solo_challenges.user_id → profiles(id)` |
| 탈퇴: 묘비, 미종결 대결 `cancelled` | 그대로(`delete_account`가 이미 creator 기준으로 취소한다). 시작 사진 경로만 함께 끊는다 |

### 메인 세션이 CLAUDE.md에서 고칠 조항 (이 문서는 쓰지 않는다)

1. "대결 유형은 두 가지… 둘 다 승자가 있다" — 혼자 도전 예외(승자 없음, `type='speed'`로 저장, 결과는 `solo_challenges.result`).
2. "판정은 두 단계다" — 혼자 도전은 마무리 사진을 AI가 바로 판정하는 한 단계(사람 대결 최소 기준 재판정과 같은 질문·잡), 도전당 최대 2회.
3. 증거 규칙의 "사진 없는 제출은 봇에게만 허용되는 예외" 구절 삭제(§2.6 결과에 따라 "예외 없음"으로).
4. 기준 조항 — 다시 걸기는 지난 확정 기준을 복사하고 **`criteria-cache`를 읽지도 쓰지도 않는다**(캐시는 "AI 원본만 담는다"는 보안 성질과 함께 적는다), 기준 생성 10회를 쓰지 않는다.
5. 상태 전이 — 혼자 도전은 `active → finished | voided | cancelled`이고 `judging`을 거치지 않는다. `finished`의 "승자 있음"에 혼자 도전 예외.
6. 점수 — 혼자 도전 지킴 +1 / 못 지킴(시작하지 않음·기준 미달·마감 지남·포기) -1 / 무효·취소 0, 하한 0, 점수는 섞고 승/패/무 전적은 섞지 않는다. **연속 지킴**(`player_stats.solo_streak`) 규칙 한 문단.
7. 한도 — "혼자 도전 하루 2회(KST 자정, 시작 기준, 새 도전과 다시 걸기 합산, 무효만 반환)"를 더한다.
8. 동의 — 거부 시 남는 것은 개인 할 일뿐, 철회는 진행 중 혼자 도전을 포기 처리한다(§8.1 확정 문안).
9. "연습 대결(봇전)" 조항 전체 → "혼자 도전" 조항으로 교체(시작 증명 5분, 마감 1~10080분, AI 판정 최대 2회, 다시 걸기, 연속 지킴, 재도전 유예, 동의 필요).
10. "현재 단계"의 봇전 문장과 friends 근거(spec "friends 근거" 절).
11. 코딩 규칙 예외 "봇전 정산 깨우기(`settle_my_bot_battles`)" → **`settle_my_solo_challenges`**로 이름만 바꿔 같은 근거로 유지(§5.10).
12. 알림 문구 두 자리 — `finished` 종결 알림이 `is_solo`일 때 "지켰어요/못 지켰어요"로 갈린다(같은 kind, 2026-12-01 오너 확정).
13. "마감은 판정을 대신하지 않는다" 조항 뒤에 한 문장 — **혼자 도전의 첫 마무리 판정이 미달이고 그 기록 시각에 마감까지 5분이 남지 않았으면(이미 지났어도) 기록 시각부터 5분 동안 마지막 사진을 받는다**(`solo_challenges.retry_deadline_at`, 서버 시각). 사람 대결에는 없다.

---

## 0. 지우는 것 / 바꾸는 것 / 그대로 두는 것

### 0.1 지우는 것

| 자리 | 조치 |
|---|---|
| 봇 시작·정산 RPC 전부: `start_bot_battle(uuid)`, `list_bot_battle_topics()`, `get_bot_battle_setup()`, `start_bot_battle_self(text,jsonb)`, `start_bot_battle_ai(uuid)`, `start_bot_battle_row(uuid,text,jsonb,text)`, `settle_bot_battle(uuid)`, `settle_due_bot_battles()`, `settle_my_bot_battles()` | `drop function if exists`(어느 적용 상태에서도 통과, §9) |
| 봇 내부 함수: `bot_daily_battles_used(uuid)`, `bot_daily_battle_limit()`, `bot_self_criteria_default()`, `bot_outcome_score_delta(text)` | 같음 |
| cron `settle-bot-battles` | `cron.unschedule` → 새 작업 `settle-solo-challenges`(§4.8) |
| `bot_battle_topics` 테이블, `battles.bot_topic_id`, `battles_bot_topic_pair_check` | `if exists`로 드롭(2차 C가 적용됐으면 이미 없다) |
| `battles.bot_judge`, `battles_bot_judge_check`, `battles_bot_judge_pair_check` | `if exists`로 드롭(2차 A가 적용됐을 때만 있다) |
| `verdict_source`의 `'self'`, `min_verdict`의 `'deferred'` | CHECK를 봇 이전 값으로 되돌린다(그 값을 가진 행이 0일 때만 — §9 사전 확인) |
| `battle_submissions.captured_at` null 예외 | 봇 제출 행이 0이면 `not null` 복구 + `battle_submissions_captured_at_check` 드롭(§2.6) |
| `battles.is_bot`, 봇 제약 둘(`battles_bot_speed_only_check`·`battles_bot_opponent_check`), 봇 인덱스 둘, 봇 `profiles` 행, `bot_user_id()` | **봇전 행이 0이면 전부 드롭**(권고). 0이 아니면 과거 행 해석용으로 남긴다(결정 필요 2) |
| 공용 함수 안의 봇 분기 | `enqueue_notification`·`open_judging_window`·`accept_submission`·`finalize_battle`·`forfeit_battle`·`resolve_battle`·`submit_judgment`·`withdraw_ai_consent`·`get_consent_withdrawal_impact`·`enqueue_deadline_reminders`·`get_player_card`를 봇 이전 정의로 되돌린다(+혼자 도전 분기, §4.6) |
| Edge `submit-evidence`의 `self_verdict`, `_shared/schemas.ts`의 그 파싱 | 되돌린다(§4.7 — **배포 순서 주의**) |
| 앱: `bot_battle_start_screen.dart`, `bot_self_judgment.dart`, `domain/bot_battle_rules.dart`, `data/bot_battle_setup.dart`, `botBattleSetupProvider`, `BattleRepository`의 봇 메서드 셋, `Battle.isBot`/`botJudge`, `BattleDetail`의 봇 getter·`_BotOpponentRow`·`_BotSettlePoll`·`_BotDoneTile`, 찾기 탭 `_BotBattleEntryCard`, `submitEvidence(selfVerdict:)`, `submissionErrorMessage(isBot:)` 분기, `strings.dart`의 `botBattle*` 전부 | 삭제(혼자 도전 쪽으로 옮겨 쓸 조각은 §5에 이름을 적었다) |
| 테스트: `supabase/tests/bot_battle_rules.sql`, `bot_battle_flow_smoke.sql`, 봇 관련 Dart 테스트 | 삭제하고 §10의 혼자 도전 테스트로 대체 |

### 0.2 바꾸는 것(혼자 도전 분기를 더하는 기존 자리)

| 자리 | 바뀌는 것 |
|---|---|
| `claim_ai_judgment`, `record_min_criteria_verdict`, `fail_ai_judgment` | "대결이 `judging`이어야 한다" → "`judging`이거나, **`is_solo`이고 `active`**". `record_min_criteria_verdict`는 혼자 도전이면 **유예 부여(§1.7) → `settle_solo_challenge`**를 부르고 그 결과를 돌려준다 |
| `accept_submission` | 혼자 도전이면 거부(`SOLO_WRONG_PATH`) — 사람 대결 제출 경로로 혼자 도전 규칙을 우회하지 못하게 |
| `forfeit_battle` | 혼자 도전 분기(먼저 정산 → 이미 끝났으면 `SOLO_ALREADY_SETTLED`, 아니면 못 지킴(포기)) |
| `withdraw_ai_consent`, `get_consent_withdrawal_impact` | 진행 중 혼자 도전을 포기 대상에 넣고, 확인 화면용 값(개수·제목·연속 지킴)을 돌려준다 |
| `enqueue_deadline_reminders` | 봇 조건을 빼고 혼자 도전 조건을 더한다(§4.9) |
| `delete_account` | 시작 사진 경로를 끊는 한 줄 |
| `battles_finished_has_winner` | `or is_solo` |
| Storage 업로드 정책 `participants can upload evidence to own folder` | `b.deadline_at > now()`에 **"또는 이 혼자 도전의 유예가 남았다"** 한 갈래(§1.7). 사람 대결 행에서는 그 갈래가 언제나 거짓 |

### 0.3 그대로 두는 것(한 줄도 고치지 않는다)

`judging_gate`, `min_verdict_effect`, `mutual_speed_outcome`, `mutual_quality_outcome`, `outcome_score_delta`, `settle_expired_battles`(`opponent_id is not null` 필터가 혼자 도전을 이미 뺀다), `close_expired_judging_windows`, `void_battle`, `ensure_ai_judgment_job`, `record_superiority_verdict`, `record_ai_judgment_failure`, `dispatch_ai_judgments`, `create_battle`, `join_battle`, `cancel_battle`, `list_open_recruits`, `get_my_limits`, `begin_criteria_call`·`finish_criteria_call`·`fail_criteria_call`·`issue_cached_criteria_check`·`lookup_criteria_cache`·`put_criteria_cache`, `claim_notifications`, Storage 정책 중 업로드 정책을 뺀 나머지(조회·삭제), Edge `battle-criteria`·`judge-dispute`·`send-notifications`, `_shared/prompts.ts`·`dispute_judge.ts`·`gemini.ts`, 개인 투두·홈 위젯·알림함·별명.

---

## 1. 핵심 설계 결정

### 1.1 혼자 도전을 어디에 담는가 — `battles` + 1:1 보조 테이블

| 안 | 판단 |
|---|---|
| (가) 별도 테이블 하나(`solo_challenges`에 제목·기준·상태·제출까지) | **기각.** `notification_outbox.battle_id`·`ai_judgment_jobs.battle_id`가 `battles`를 가리키고, Storage 업로드·조회 정책·`battle_submissions` RLS·`delete-account`의 폴더 삭제가 전부 `battles` 기준이다. N6(spec P0-6 "기존 kind 그대로")와 AI 재판정 잡을 쓰려면 이 일곱을 복제해야 한다 |
| (나) `battles`에 혼자 도전 컬럼 열 개 | 기각. 사람 대결 행에서 영원히 null인 칸이 열 개 생기고, 시작 사진 경로가 `battles`에 섞여 증거 참조 검사(`isReferenced`)가 두 테이블을 보게 된다 — (다)와 비용이 같다 |
| **(다) `battles.is_solo` 플래그 + `solo_challenges`(1:1 보조)** | **고른다.** 상태·제목·기준·마감·제출·잡·알림은 `battles` 쪽 기계를 그대로 타고, 혼자 도전에만 있는 사실(시작 창·시작 증명·시작 사진·판정 횟수·재도전 유예·결과 사유·다시 걸기 출처)은 한 테이블에 모인다. 공용 함수는 `is_solo` 한 값으로 갈라 조인 없이 분기한다 |

### 1.2 AI 판정은 `active` 안에서 돈다 — `judging`을 쓰지 않는 이유

마무리 사진이 미달이면 **다시 낼 수 있어야 한다**(R4). 판정 중에 `judging`으로 옮기면 재도전을 위해 `judging → active`로 **되돌아가는 전이**가 생긴다(지금 없는 전이). 그래서 혼자 도전은 판정 내내 `active`에 머물고, "판정 중"은 **내 제출 행의 `meets_criteria is null` + 잡 존재**가 말한다. CLAUDE.md의 "`judging`은 'AI 판정 대기'가 아니다"와도 맞는다.

대가: AI 잡 함수 셋의 상태 검사에 `or (is_solo and status = 'active')`가 붙는다. 사람 대결은 그 조건에 걸릴 수 없다(`is_solo`가 false).

### 1.3 "즉시 판정" — 잡을 만들고, 같은 요청에서 Edge가 그 잡을 한 번 돌린다

```
앱 업로드 → submit-solo-evidence(Edge, kind=finish)
  → accept_solo_evidence(RPC)  : 제출 행 + 판정 횟수 +1 + ensure_ai_judgment_job(min_criteria, 나)
  → runDisputeJudgment(job_id) : claim → Gemini 1회 → record_min_criteria_verdict
                                  → (미달이면 유예 부여) → settle_solo_challenge
  → 응답 { judged: 'finished' | 'active' | 'retry_scheduled' | 'skipped' | 'voided', battle_status, ... }
```

- 판정 코드는 **`_shared/dispute_judge.ts`를 그대로 import**한다 — 질문·프롬프트·응답 검증·기록 함수가 사람 대결 재판정과 글자 그대로 같다(spec 합격선 "판정 질문이 같다").
- 그 자리에서 실패하면 `record_ai_judgment_failure` → 기존 재시도(2·5·10분)를 cron(`ai-judge-tick`, 1분)이 잇는다. 4회 실패면 `void_battle` → 무효. **"자동 재시도까지 실패하면 무효"가 새 코드 없이 성립한다.** 그 재시도가 길어져 미달이 늦게 도착하는 경우가 §1.7의 유예다.
- 같은 순간 cron의 `dispatch_ai_judgments`가 같은 잡을 부르면 `claim`의 `skip locked` + 임대가 한쪽만 통과시킨다. 진 쪽(Edge 인라인)은 `skipped`를 돌려주고 앱은 폴링으로 결과를 받는다.

### 1.4 결론은 순수 함수 하나 — `solo_outcome`

결과를 정하는 시점이 다섯 군데(마무리 판정 기록, 시작 창 만료, 마감·유예 만료, 포기 전 정산, 화면의 깨우기)라, 그 판단을 **데이터를 읽지 않는 순수 함수 하나**로 모으고 다섯 자리는 그 함수를 부르기만 한다. 앱의 표시용 단계 함수(§5.4 `soloPhaseOf`)도 같은 표를 따른다(테스트로 두 표를 맞춘다).

```
solo_outcome(p_now, p_start_window_until, p_deadline_at, p_retry_deadline_at /* null = 유예 없음 */,
             p_start_proved boolean, p_has_finish boolean,
             p_finish_meets boolean /* null = 판정 전 */, p_finish_count integer)
  returns text  -- 'wait' | 'kept' | 'not_started' | 'below_criteria' | 'deadline_passed'

if not p_start_proved:
    return p_now >= p_start_window_until ? 'not_started' : 'wait'
if p_has_finish:
    if p_finish_meets is true  → 'kept'            -- 판정이 마감 뒤에 끝나도 인정(제출 시각은 받은 창 안)
    if p_finish_meets is null  → 'wait'            -- AI 판정 중. 마감·유예가 지나도 기다린다
    -- 미달
    if p_finish_count >= solo_finish_attempt_limit() → 'below_criteria'
    -- 재도전 마감 = 마감과 유예 마감 중 늦은 쪽(유예는 늘리기만 한다)
    return p_now >= greatest(p_deadline_at, coalesce(p_retry_deadline_at, p_deadline_at))
           ? 'below_criteria' : 'wait'
else:
    return p_now >= p_deadline_at ? 'deadline_passed' : 'wait'
```

`포기`는 이 함수의 결과가 아니라 사용자 행동이다(`forfeit_battle`이 먼저 이 함수로 정산해 보고, `wait`일 때만 포기로 끝낸다 — §4.5).

### 1.5 시작 증명은 `solo_challenges`에 적는다

- 시작 사진은 판정 대상이 아니므로 `battle_submissions`(판정 원장, 참가자당 한 행 unique)에 넣지 않는다. 넣으면 마무리 제출과 unique가 부딪치고, "제출 행이 있는가"로 읽는 기존 코드(N6 대상 판정 등)가 시작 사진을 마무리로 오해한다.
- `solo_challenges.start_proved_at`(서버 수신 시각)과 `start_proof`(`'photo'` | `'finish'`)가 "무엇으로 증명했는가"를 말한다. 창 안에 마무리 제출이 확정되면 **그 제출 트랜잭션에서** `start_proof='finish'`로 채운다(spec "창 안 마무리 제출도 시작 증명").

### 1.6 결과는 `solo_challenges.result`, 점수·연속 지킴은 `player_stats`

- `battles.status`는 `finished`(지킴·못 지킴 모두) / `voided` / `cancelled`. **`winner_id`는 언제나 null**, `battle_participants.outcome`도 null로 둔다(승/패 어휘에 억지로 맞추지 않는다 — spec "결과는 지킴/못 지킴으로 말한다").
- `solo_challenges.result` ∈ `kept`·`not_started`·`below_criteria`·`deadline_passed`·`forfeit`(`voided`·`cancelled`면 null).
- 점수는 `player_stats.score`에 섞이고(하한 0), 실제 반영값은 `battle_participants.score_delta_applied`에 남는다(기존 칸, 화면이 그대로 읽는다). `wins/losses/draws`는 건드리지 않는다.
- 연속 지킴은 **`player_stats.solo_streak`**(새 칸). 그 테이블은 RLS가 **본인 행만** 내주고, 남에게 보이는 유일한 경로 `get_player_card`는 키를 골라 담으므로(`score·wins·losses·draws`) 새 칸이 새지 않는다 — spec "나만 본다"가 기존 구조로 지켜진다. 탈퇴 때 `player_stats` 행이 지워지므로 "계정과 함께 사라진다"도 그대로다.

### 1.7 재도전 유예 — 판정이 늦어 첫 미달이 늦게 도착한 경우 (2026-12-01 오너 결정)

**무엇을 막나.** 사용자는 마감 전에 냈는데, 우리 쪽 AI 판정(인라인 실패 → 2·5·10분 재시도)이 늦어 첫 미달이 마감 직전이나 마감 뒤에 도착하면 R4의 "한 번 더"가 사라진다. 결과를 가른 것이 사용자의 행동이 아니라 **판정이 끝난 시각**이 된다 — "마감은 판정을 대신하지 않는다"가 막으려는 바로 그 모양이다. 유예는 그 조항을 재도전에 적용한 것이다.

| 항목 | 규칙 | 근거 |
|---|---|---|
| **조건** | 첫 마무리 판정(`finish_count = 1`)이 **미달**로 기록되는 순간(`record_min_criteria_verdict`의 트랜잭션 `now()` = 판정 기록 시각 T)에 **`deadline_at - T < 유예 길이`**(마감이 이미 지난 경우 포함) | 오너가 준 두 조건("마감 뒤에 기록" / "남은 시간이 재촬영에 부족")이 이 부등식 하나로 합쳐진다. 남은 시간이 유예 길이 이상이면 사용자는 원래 마감 안에서 같은 시간을 이미 갖는다 |
| **길이** | **5분 고정**(`solo_retry_grace()`, 상수 함수가 유일한 출처) | ① 시작 증명 창과 **같은 길이** — "그 자리에 가서 사진 한 장 찍기에 충분하고, 미룰 틈은 작다"는 R9의 근거가 재촬영에도 그대로 맞는다. 앱에 시간 규칙이 둘(5분·N분)이 되지 않는다 ② 증거 가드의 촬영–수신 10분 대조 안에 들어간다 ③ 유예는 **우리 지연의 보상**이지 마감 연장이 아니므로 마감 길이에 비례시키지 않는다(긴 마감을 고른 사람에게 더 긴 유예를 줄 이유가 없다) |
| **유예 마감** | `solo_challenges.retry_deadline_at = T + 5분`(서버 시각). 조건이 성립하지 않으면 null | 클라이언트 시간을 믿지 않는다. 조건상 언제나 `retry_deadline_at > deadline_at`이다(T + 5분 > 마감) |
| **재도전 횟수** | **유예 안에서도 1회뿐**(R4 그대로, `finish_count ≤ 2`). 유예는 두 번째 사진을 받는 **시간**을 늘릴 뿐 횟수를 늘리지 않는다 | R4 |
| **두 번째 판정** | 두 번째 판정에는 유예가 없다(두 번째가 최종). 두 번째 제출의 **판정**이 유예 뒤에 끝나는 것은 그대로 인정(마감 전 제출과 같은 규칙) | R4, "마감은 판정을 대신하지 않는다" |
| **시작 증명 창과의 관계** | 무관. 첫 마무리 제출이 있었다는 것은 시작이 이미 증명됐다는 뜻이다(§1.5). 유예가 시작 창을 다시 열지 않고, 유예 중 시작 사진(`kind=start`)은 받지 않는다 | — |
| **무엇을 받나** | 유예 중에는 **마지막 마무리 사진 하나만** 받는다. 증거 가드(경로·촬영 시각·10분 대조·시작 사진 재사용 금지·앱 카메라)는 전부 그대로 | 예외는 "마감 대신 유예 마감까지"라는 시각 하나뿐이다 |
| **어디서 서버가 보나** | ① `accept_solo_evidence`의 마감 검사 ② Storage 업로드 정책의 마감 검사 ③ `solo_outcome` — 세 곳이 같은 식 `greatest(deadline_at, coalesce(retry_deadline_at, deadline_at))`를 쓴다 | 업로드 정책을 넓히지 않으면 사진이 버킷에 올라가지 못해 유예가 이름뿐이 된다 |
| **정산** | cron·깨우기는 `deadline_at <= now()`인 행을 집고 `settle_solo_challenge` → `solo_outcome`이 유예 중이면 `wait`을 돌려 **건드리지 않는다**. 유예 마감이 지나면 다음 tick(최대 60초) 또는 화면의 깨우기가 `below_criteria`로 끝낸다 | 정산 함수를 새로 만들지 않는다. 선별 조건이 이미 유예 중인 행을 포함하므로(마감이 지났다) 놓치지 않는다 |
| **포기·철회·탈퇴** | 유예 중에도 진행 중(`wait`)이므로 포기 = 못 지킴(포기), 철회 = 포기, 탈퇴 = 취소. 기존 규칙 그대로 | — |
| **하루 2회·점수·연속 지킴** | **아무것도 바뀌지 않는다.** 유예는 새 도전이 아니고(행이 늘지 않는다), 결과표(§3.2)의 같은 줄로 끝난다(재제출 통과 = 2번 kept, 재제출 미달·유예 안 재제출 없음 = 5·6번 below) | — |
| **마감 임박 알림(N6)** | 유예에는 **보내지 않는다.** N6는 원래 마감 기준으로 한 번뿐이고(dedup), `claim_notifications`가 마감 뒤에 집힌 `deadline_soon`을 버린다. "마감까지 N분"을 유예 마감으로 바꿔 보내면 새 사실이라 새 kind가 필요하다(범위 밖) | spec "새 알림 종류 없음" |
| **결과 알림** | 유예가 생긴 순간에는 보내지 않는다(아직 결과가 없다). 끝나면 기존 `finished`(혼자 도전 문구) | — |
| **대가** | 판정이 늦을 때 사용자가 앱을 떠나 있으면 유예를 모른 채 지나간다(알림이 없다). 앱 안에서 기다리는 사람(인라인 판정 40초, 화면 폴링)에게는 그 자리에서 보인다 | 판정 지연 중 화면 문구가 "결과가 늦으면 다시 낼 시간을 5분 드려요"를 미리 말한다(§5.4) |

**부여하는 자리는 하나다.** `record_min_criteria_verdict`의 혼자 도전 분기:

```
if v_battle.is_solo then
  -- 유예 부여: 첫 판정이 미달이고, 기록 시각에 마감까지 유예 길이만큼 남지 않았다
  update solo_challenges
     set retry_deadline_at = now() + solo_retry_grace()
   where battle_id = v_job.battle_id
     and p_meets is false
     and finish_count = 1
     and retry_deadline_at is null
     and v_battle.deadline_at - now() < solo_retry_grace();
  return jsonb_build_object('result', settle_solo_challenge(v_job.battle_id));
end if;
```

- 같은 트랜잭션에서 정산하므로 "미달 기록 → 정산이 마감 경과를 보고 below로 끝냄"이 유예 부여보다 먼저 일어날 수 없다.
- `retry_deadline_at is null` 조건으로 **한 번만** 부여된다(같은 잡이 두 번 기록될 수는 없지만 이중 안전).
- 판정이 **무효**로 끝나는 경로(`fail_ai_judgment`)에는 유예가 없다 — 무효는 점수·횟수를 돌려받는 다른 결과다.

---

## 2. 데이터 모델

### 2.1 `battles`

```sql
alter table public.battles add column is_solo boolean not null default false;

alter table public.battles
  add constraint battles_solo_shape_check
    check (not is_solo or (type = 'speed' and opponent_id is null
                           and superiority_criteria is null and winner_id is null)),
  add constraint battles_solo_status_check
    check (not is_solo or status in ('active', 'finished', 'voided', 'cancelled'));

-- finished의 "승자 있음" 불변식에 혼자 도전 예외
alter table public.battles drop constraint battles_finished_has_winner;
alter table public.battles add constraint battles_finished_has_winner
  check (status <> 'finished' or winner_id is not null or is_solo);

create index battles_solo_creator_started_idx on public.battles (creator_id, started_at) where is_solo;
create index battles_solo_active_idx on public.battles (deadline_at) where is_solo and status = 'active';
```

- 봇 제약이 남는 경우(결정 필요 2의 B안)에는 `battles_solo_shape_check`에 `and not is_bot`을 더한다.
- `title`(1~60), `min_criteria`(`is_criteria_list`), `duration_minutes`(1~10080), `started_at`, `deadline_at`, `criteria_version`(1 고정)은 기존 칸·기존 제약 그대로. **마감 테두리가 사람 대결과 같은 제약 하나에서 나온다**(R3 "기간 규칙이 둘이 되지 않는다"). 유예는 `deadline_at`을 고치지 않는다(마감은 사용자가 정한 약속 그대로 남는다).
- RLS: 기존 "participants can view their battles"가 creator에게만 내준다(opponent null). "anyone can view open recruiting battles"는 `pending`만이라 혼자 도전이 걸리지 않는다. 쓰기 정책 없음(그대로).

### 2.2 `solo_challenges` (신규, 1:1)

```sql
create table public.solo_challenges (
  battle_id uuid primary key references public.battles (id) on delete cascade,
  user_id uuid not null references public.profiles (id),
  start_window_until timestamptz not null,           -- least(시작 + 5분, 마감)
  start_proved_at timestamptz,                        -- 서버 수신 시각
  start_proof text check (start_proof in ('photo', 'finish')),
  start_photo_path text,                              -- 'photo'일 때만. 탈퇴 시 null
  start_captured_at timestamptz,
  finish_count smallint not null default 0
    check (finish_count between 0 and 2),             -- 받아들인 마무리 제출 수 = 판정 요청 수
  retry_deadline_at timestamptz,                      -- 재도전 유예 마감(§1.7). 서버만 쓴다
  result text check (result in ('kept','not_started','below_criteria','deadline_passed','forfeit')),
  result_at timestamptz,
  replay_of uuid references public.battles (id),      -- 다시 걸기의 출처
  created_at timestamptz not null default now(),
  constraint solo_start_proof_pair check ((start_proved_at is null) = (start_proof is null)),
  constraint solo_start_photo_pair check ((start_proof = 'photo') = (start_captured_at is not null)),
  constraint solo_retry_grace_check check (retry_deadline_at is null or finish_count >= 1),
  constraint solo_result_pair check ((result is null) = (result_at is null))
);

alter table public.solo_challenges enable row level security;
create policy "users can view their own solo challenges"
  on public.solo_challenges for select to authenticated
  using (user_id = auth.uid());
revoke insert, update, delete on public.solo_challenges from anon, authenticated;
```

- `start_photo_path` 페어 검사를 CHECK에 넣지 않는 이유: 탈퇴가 경로만 null로 만든다(`battle_submissions.object_path`와 같은 규칙).
- `retry_deadline_at > battles.deadline_at`은 테이블을 넘는 조건이라 CHECK로 못 쓴다. 부여 식(§1.7)이 그것을 보장하고 스모크가 고정한다(§10.1 #11b).
- 상한 2와 5분은 아래 상수 함수가 **유일한 출처**다(CHECK의 2는 같은 값을 적은 이중 안전장치이고, 바꿀 때 함께 고친다는 주석을 단다).

### 2.3 상수 함수(내부 전용, EXECUTE 전부 회수)

| 함수 | 값 | 쓰는 자리 |
|---|---|---|
| `solo_daily_limit()` | `2` | 시작 RPC 둘, `get_solo_setup` |
| `solo_start_window()` | `interval '5 minutes'` | `start_solo_row`, `get_solo_setup` |
| `solo_retry_grace()` | `interval '5 minutes'` | `record_min_criteria_verdict` 혼자 도전 분기, `get_solo_setup` |
| `solo_finish_attempt_limit()` | `2` | `accept_solo_evidence`, `solo_outcome` |
| `solo_resubmit_until(p_deadline_at, p_retry_deadline_at)` | `greatest(p_deadline_at, coalesce(p_retry_deadline_at, p_deadline_at))` | `accept_solo_evidence`, `solo_outcome`, Storage 업로드 정책 — **세 자리가 같은 식을 쓰게 하는 함수**. Storage 정책 식에서 쓰므로 `authenticated`에 EXECUTE를 준다(`bot_user_id()` 선례와 같은 이유) |
| `solo_daily_used(p_user uuid)` | 오늘(KST) 시작한 혼자 도전 수, `status <> 'voided'` | 시작 RPC 둘, `get_solo_setup` |

`solo_daily_used`는 봇전의 계수 식을 그대로 옮긴다(원장 없이 `battles`를 센다, 경계 = KST 자정, `battles_solo_creator_started_idx`를 탄다). **포기·시작 증명 실패·지킴·못 지킴은 세고, 무효만 빼서 반환한다**(spec). 새 도전과 다시 걸기가 같은 행을 만드므로 **합산이 구조로 성립한다.**

### 2.4 `player_stats.solo_streak`

```sql
alter table public.player_stats
  add column solo_streak integer not null default 0 check (solo_streak >= 0);
```

기능이 켜지는 날 모두 0(기본값). 과거 봇전 기록은 세지 않는다(백필하지 않는다).

### 2.5 `battle_submissions` — 혼자 도전의 마무리 제출

- 사람 대결과 같은 행 모양(참가자당 한 행, 재도전은 덮어쓰기). `verdict_source`는 `'ai'`만 생긴다. `reason`·`ai_model`은 AI가 적는다(기존 `record_min_criteria_verdict`).
- 재도전으로 덮어쓰면 첫 사진·첫 사유는 남지 않는다(교체 경로와 같다. Edge가 밀려난 사진을 참조가 없을 때만 지운다).
- select 정책 "own submissions…"가 본인 행을 내주므로 무변경.

### 2.6 봇 예외 걷어내기 — `captured_at`

| 사전 확인(§9 Q3) | 조치 |
|---|---|
| `select count(*) from battle_submissions where captured_at is null` = **0** | `drop constraint battle_submissions_captured_at_check` + `alter column captured_at set not null`. **예외가 스키마에서 사라진다**(봇 이전 상태로 복귀) |
| > 0 (과거 봇 제출 행이 있다) | 결정 필요 2의 B안 — CHECK를 남기되 새 행을 만드는 경로가 없음을 주석으로 못 박는다 |

어느 쪽이든 **사람·혼자 도전의 제출 경로(`accept_submission`·`accept_solo_evidence`)가 `p_captured_at is null`을 첫 줄에서 거부**하므로 "사진 없는 제출이 어떤 경로로도 허용되지 않는다"는 성립한다.

### 2.7 과거 봇전 행

2026-11-27 리뷰 실측은 원격 봇전 행 **0개**다. 그 사이 2차 B가 적용돼 누군가 시작했을 수 있으므로 적용 전에 다시 센다(§9 Q2).

| Q2 결과 | 조치 |
|---|---|
| 0 | **A안(권고)**: `is_bot`·봇 제약·봇 인덱스·봇 `profiles` 행·`bot_user_id()`·관련 가드까지 전부 걷어낸다. 앱의 봇 기록 표시 코드도 없다 |
| > 0, 전부 종결 | B안: `is_bot`·봇 프로필·`bot_user_id()`·`battles_bot_opponent_check`·`get_player_card`의 `BOT_NO_STATS`·`captured_at` CHECK를 **과거 행 해석용으로 남긴다**. 앱은 기록 목록에 `연습` 태그 + "vs 연습 봇"으로, 상세는 결과·내 사진·점수만 읽기 전용으로 보여 준다. 다시 걸기 입구 없음. 점수는 되돌리지 않는다 |
| 진행 중(`active`/`judging`) 봇전이 있다 | 두 안 모두 **M2 첫머리에서 `cancelled`로 닫는다**(점수 0, 알림 없음 — `cancelled` 알림 문구는 "상대가 탈퇴해서"라 사실과 다르다). 정산 cron을 지우기 전에 닫아야 영원히 `active`로 남지 않는다 |

---

## 3. 상태 전이·결과·점수

### 3.1 전이

```
(시작) ──> active ─┬─ solo_outcome = kept ............................> finished (result=kept)
                   ├─ not_started / below_criteria / deadline_passed ─> finished (result=…)
                   ├─ 포기(동의 철회 포함) ...........................> finished (result=forfeit, forfeited_by=나)
                   ├─ AI 판정 4회 실패(void_battle) ..................> voided
                   └─ 탈퇴(delete_account) ...........................> cancelled
```

`pending`·`judging`·`draw`·`disputed`는 제약(`battles_solo_status_check`)으로 도달 불가. 재도전 유예는 상태가 아니라 `active` 안의 시각 하나(`retry_deadline_at`)다.

### 3.2 spec "승리의 의미와 점수" 표 → 서버 값

| # | 끝난 모양 | `solo_outcome` 입력(결정 시점) | status / result | 점수 | `solo_streak` | 판정 잡 |
|---|---|---|---|---|---|---|
| 1 | 시작 증명 → 마무리 통과(마감 전 제출) | proved, finish, meets=true | finished / kept | +1 | +1 | 1 |
| 2 | 시작 증명 → 미달 → 재제출 통과(유예 안 재제출 포함) | proved, finish, meets=true, count=2 | finished / kept | +1 | +1 | 2 |
| 3 | 창 안 마무리 통과(시작 사진 없음) | proved(`finish`), meets=true | finished / kept | +1 | +1 | 1 |
| 4 | 창 안에 아무것도 없음 | not proved, now ≥ window | finished / not_started | -1 | 0 | 0 |
| 5 | 미달 → 재제출도 미달 | finish, meets=false, count=2 | finished / below_criteria | -1 | 0 | 2 |
| 6 | 미달 → 재제출 기한(마감, 유예가 있으면 유예 마감)까지 재제출 없음 | finish, meets=false, count=1, now ≥ `solo_resubmit_until` | finished / below_criteria | -1 | 0 | 1 |
| 7 | 시작 증명 뒤 마감까지 마무리 없음 | proved, no finish, now ≥ deadline | finished / deadline_passed | -1 | 0 | 0 |
| 8 | 포기(철회 포함, 유예 중 포함) | (`wait`일 때만) | finished / forfeit | -1 | 0 | 0~1(진행 중 잡 삭제) |
| 9 | AI 판정이 재시도까지 실패 | — | voided / null | 0, 하루 횟수 반환(계수에서 빠짐) | 그대로 | 1~2 + 재시도 |
| 10 | 탈퇴 | — | cancelled / null | 0 | 행 삭제 | — |
| 11 | 걸지 않음 | — | — | — | **그대로**(어떤 코드도 건드리지 않는다) | — |

- "마감 전(서버 시각)에 확정된 제출" — `accept_solo_evidence`가 재제출 기한(`solo_resubmit_until`)이 지나면 거부하므로, `kept`의 제출은 언제나 마감 안 또는 **우리 판정 지연으로 생긴 유예 안**이다. 판정 자체가 그 뒤에 끝나는 것은 그대로 인정한다.
- 늦은 첫 미달은 §1.7의 유예로 2번 또는 6번이 된다(재도전 기회가 판정 시각 때문에 사라지지 않는다).

### 3.3 `finalize_solo_challenge(p_battle_id, p_result)` (내부 전용)

한 트랜잭션에서:
1. `battles` 행 잠금, `is_solo and status = 'active'`가 아니면 예외(호출자 실수 방어).
2. `battles.status = 'finished'`, `finished_at = now()`, 포기면 `forfeited_by = creator_id`.
3. `solo_challenges.result = p_result`, `result_at = now()`.
4. `player_stats` 행 보장(`insert … on conflict do nothing`) → **`for update` 잠금** → `score = greatest(score + delta, 0)`, `solo_streak = case kept then solo_streak + 1 else 0`.
   - **같은 사용자의 결과는 이 잠금으로 직렬화되어 "확정된 서버 시각 순서"로 반영된다**(R10 "순서"). 동시 진행 도전이 여럿이어도 뒤섞이지 않는다.
5. `battle_participants.score_delta_applied = new - old`(outcome은 null).
6. `delete from ai_judgment_jobs where battle_id = …`(남은 잡 정리 — `resolve_battle`과 같은 이유).
7. 포기가 아니면 `enqueue_notification(creator, 'finished', …, payload {title, battle_type, is_solo: true, solo_result, score_delta})`(2026-12-01 오너 확정).

`kept` 외의 모든 결과가 -1이고 `solo_streak`를 0으로 만든다 — **동의 철회로 인한 포기도 예외 없이 끊는다**(R10).

---

## 4. API 계약

### 4.1 공통 규칙

- 앱 RPC: `security definer set search_path = public`, **첫 문장** `if auth.uid() is null then raise exception '로그인이 필요합니다.'`(2차 리뷰 제안 3 — 가드 앞에 다른 함수 호출을 두지 않는다), `revoke execute … from public, anon` + `grant … to authenticated`.
- Edge 전용: 로그인 가드 없음(주석에 예외 이유), `revoke … from public, anon, authenticated` + `grant … to service_role`. 사용자 id는 Edge가 JWT로 검증해 넘긴다.
- cron·내부 전용: 가드 없음(주석), EXECUTE 전부 회수. 예외: `solo_resubmit_until`은 Storage 정책 식에 들어가므로 `authenticated`에 EXECUTE를 주고(`public, anon`은 회수) 주석에 이유를 적는다.
- 참가자 검사는 `is distinct from`. 오류는 `raise exception using message = '<한국어>', hint = '<CODE>'`.
- 드롭·재생성한 함수는 같은 파일에서 GRANT를 다시 쓴다.

### 4.2 새 함수

| 함수 | 인자 | 반환 | 호출자 | 권한 |
|---|---|---|---|---|
| `get_solo_setup()` | — | `jsonb {daily_limit, daily_left, streak, start_window_seconds, retry_grace_seconds, finish_attempt_limit}` | 앱(입구·시작·다시 걸기) | authenticated |
| `start_solo_challenge(p_check_id uuid, p_duration_minutes integer)` | 기준 증서, 마감(분) | `uuid` | 앱(새 도전) | authenticated |
| `start_solo_replay(p_source_battle_id uuid, p_duration_minutes integer)` | 지난 혼자 도전, 마감(분) | `uuid` | 앱(다시 걸기) | authenticated |
| `settle_my_solo_challenges()` | — | `integer`(이번에 끝난 수) | 앱(깨우기) | authenticated |
| `accept_solo_evidence(p_user_id uuid, p_battle_id uuid, p_object_path text, p_captured_at timestamptz, p_kind text)` | `p_kind` ∈ `start`/`finish` | `jsonb` | Edge `submit-solo-evidence` | service_role |
| `start_solo_row(p_user, p_title, p_min_criteria, p_duration_minutes, p_replay_of)` | — | `uuid` | 시작 RPC 둘 | 내부(invoker, 전부 회수) |
| `solo_outcome(…)` | §1.4 | `text` | 아래 정산 | 내부(immutable 순수, 전부 회수) |
| `settle_solo_challenge(p_battle_id uuid)` | — | `text`(정산 뒤 status) | 아래 넷 + `record_min_criteria_verdict` | 내부(전부 회수) |
| `finalize_solo_challenge(p_battle_id uuid, p_result text)` | — | `void` | 정산·포기 | 내부(invoker, 전부 회수) |
| `settle_due_solo_challenges()` | — | `integer` | cron | 내부(전부 회수) |
| 상수 함수(§2.3) | — | — | 위 | 내부(`solo_resubmit_until`만 authenticated) |

### 4.3 시작 RPC 본문

**공통 몸통 `start_solo_row`**
1. `pg_advisory_xact_lock(hashtext('solo_challenge:' || p_user))` — 새 도전과 다시 걸기가 **같은 키**(합산 2회).
2. `solo_daily_used(p_user) >= solo_daily_limit()` → `SOLO_DAILY_LIMIT`.
3. `p_duration_minutes between 1 and 10080` 아니면 `SOLO_DURATION_INVALID`(DB 제약도 막지만 코드로 먼저 말한다).
4. `insert into battles (type, status, title, creator_id, opponent_id, started_at, deadline_at, duration_minutes, min_criteria, superiority_criteria, is_solo) values ('speed','active', p_title, p_user, null, now(), now() + p_duration, p_duration, p_min_criteria, null, true)` — 참가자 행은 기존 트리거가 creator 하나를 만든다.
5. `insert into solo_challenges (battle_id, user_id, start_window_until, replay_of) values (…, least(now() + solo_start_window(), deadline_at), p_replay_of)`.
6. id 반환. **알림·캐시·AI 접촉 없음.** 마감과 시작 창은 **이 문장의 `now()`부터** 흐른다(기준 생성·확인 시간은 들어가지 않는다 — spec 합격선).

**`start_solo_challenge(p_check_id, p_duration_minutes)`** — 새 도전
- 가드 → **동의 검사**(`ai_consents` 없으면 `CONSENT_REQUIRED`) → 증서 조회(`criteria_checks where id = p_check_id and user_id = auth.uid() for update`) → `create_battle`과 같은 거부(없음/`not provable`/소비됨/24시간 경과/`battle_id is not null`) + `type <> 'speed'` → `CHECK_INVALID` → `start_solo_row(…, check.title, check.min_criteria, p_duration, null)` → 증서 `consumed_at = now()`.
- **하루 2회 검사(몸통 2번)가 증서 소비보다 앞**이다(한도에 걸리면 증서가 살아 있다).
- 이 함수는 AI를 부르지 않는다. 기준 생성(임베딩·생성 각 최대 1회, 10회 한도)은 앞 단계의 `battle-criteria`가 이미 했다. **증명 불가로 차단되면 증서가 `provable=false`라 이 함수에 도달하지 못하므로 하루 횟수를 쓰지 않는다.**

**`start_solo_replay(p_source_battle_id, p_duration_minutes)`** — 다시 걸기
- 가드 → **동의 검사** → 출처 조회: `battles b join solo_challenges s` where `b.id = p_source_battle_id and b.is_solo and b.creator_id = auth.uid() and b.status in ('finished','voided')`. 없으면 `SOLO_REPLAY_INVALID`(진행 중·남의 것·사람 대결·봇전·취소 전부 여기서 걸린다 — 봇전·사람 대결은 `is_solo`가 false).
- `start_solo_row(…, b.title, b.min_criteria, p_duration, b.id)`.
- **본문에 `criteria_checks`·`begin_criteria_call`·`lookup_criteria_cache`·`put_criteria_cache`·임베딩이 하나도 없다** — "기준 생성·임베딩 0회, 10회 미소비, 캐시 미접촉"의 코드상 근거. 제목·기준은 `battles` 행의 값을 **그대로** 복사하므로 글자가 같다(재검사도 정리도 하지 않는다).

### 4.4 `accept_solo_evidence` — 시작 사진과 마무리 사진

순서(앞에서 걸리면 행을 남기지 않는다):

1. `p_user_id`·경로·촬영 시각 null 거부(기존 `accept_submission` 첫 세 줄과 같다 — **사진 없는 제출 불가**).
2. `battles` 행 `for update`. 없으면 예외. `not is_solo` → `SOLO_WRONG_PATH`. `p_user_id is distinct from creator_id` → 예외.
3. `p_kind not in ('start','finish')` → `BAD_REQUEST` 계열 예외.
4. `status <> 'active'` → `SUBMISSION_LOCKED`.
5. `solo_challenges` 행 `for update`.
6. **마감 검사**: `start`는 `deadline_at <= now()` → `DEADLINE_PASSED`. `finish`는 **`solo_resubmit_until(deadline_at, retry_deadline_at) <= now()`** → `DEADLINE_PASSED`(유예는 `finish_count = 1`인 미달 뒤에만 non-null이므로, 첫 마무리 제출은 사실상 원래 마감으로 검사된다).
7. 경로 위조(`battle_id/user_id/%`), `p_captured_at < started_at` → `CAPTURED_BEFORE_START`, `|now - captured| ≥ 600초` → `CAPTURE_TIME_MISMATCH`. **사람 대결과 같은 문장·같은 힌트**.
8. **start**
   - `start_proved_at is not null` → `START_ALREADY_PROVEN`(받아들여진 시작 사진은 한 장).
   - `now() >= start_window_until` → `START_WINDOW_CLOSED`.
   - `start_proved_at = now(), start_proof = 'photo', start_photo_path, start_captured_at` 기록.
   - **동의 검사 없음, 잡 없음, AI 0회.** 반환 `{kind:'start', battle_status:'active'}`.
9. **finish**
   - **동의 검사**(사진이 Google로 나간다 — 철회 뒤 남은 판이 있더라도 여기서 막는다).
   - `start_proved_at is null and now() >= start_window_until` → `START_WINDOW_CLOSED`.
   - `p_object_path = start_photo_path` → `SOLO_START_PHOTO_REUSED`(시작 사진을 마무리로 돌려 쓰지 못한다).
   - 내 제출 행이 있고 `meets_criteria is null` → `SOLO_JUDGING`(판정 중에는 못 낸다).
   - `finish_count >= solo_finish_attempt_limit()` → `SOLO_NO_ATTEMPTS_LEFT`(유예 안에서도 1회뿐).
   - 제출 행 insert 또는 덮어쓰기(`object_path, captured_at, submitted_at = now(), meets_criteria = null, verdict_source = null, reason = null, ai_model = null`), 참가자 `has_submitted = true`.
   - `finish_count = finish_count + 1`. 시작 미증명이면 `start_proved_at = now(), start_proof = 'finish'`.
   - `ensure_ai_judgment_job(p_battle_id, 'min_criteria', p_user_id)` → 그 잡 id를 읽어 반환(이전 잡은 판정 기록 때 지워졌으므로 unique에 걸리지 않는다).
   - 반환 `{kind:'finish', job_id, replaced_object_path, battle_status:'active'}`.

**만료된 창·기한에서의 거부가 정산을 되돌리는 문제**: `START_WINDOW_CLOSED`·`DEADLINE_PASSED`는 예외라 같은 트랜잭션의 어떤 정산도 남기지 않는다. 그래서 이 함수는 정산하지 않는다 — 결과는 입력이 같으면 누가 쓰든 같고, 앱이 `settle_my_solo_challenges()`를 불러 바로 쓰거나 cron이 1분 안에 쓴다(`forfeit_battle` 봇 분기와 같은 판단).

### 4.5 정산과 포기

**`settle_solo_challenge(p_battle_id)`** — 멱등
- 행 잠금 → `is_solo and status = 'active'`가 아니면 현재 status 반환.
- `solo_challenges`와 내 제출 행을 읽어 `solo_outcome(now(), …, retry_deadline_at, …)`.
- `wait`이 아니면 `finalize_solo_challenge(p_battle_id, result)`. status 반환.
- 몇 번, 언제 불려도 결과가 같다(입력이 서버가 과거에 찍은 시각과 AI 결론뿐이다).

**`settle_due_solo_challenges()`** — cron
- `battles b join solo_challenges s` where `b.is_solo and b.status = 'active' and ((s.start_proved_at is null and s.start_window_until <= now()) or b.deadline_at <= now())` → `for update of b skip locked` → 행마다 `settle_solo_challenge`, 예외는 행마다 흡수(`raise warning`).
- **유예 중인 행도 이 선별에 들어온다**(마감이 지났으므로). `solo_outcome`이 `wait`을 돌려 건드리지 않고, 유예 마감이 지난 첫 tick에 `below_criteria`로 끝난다. 판정 중(`meets is null`)인 행도 같은 방식으로 기다린다. 이런 행은 사용자당 하루 최대 두 개라 매 분 다시 집혀도 비용이 작다.

**`settle_my_solo_challenges()`** — 앱 깨우기
- 가드 → 위와 같은 선별에 `b.creator_id = auth.uid()` → 행마다 정산, **예외 흡수**(내 대결 탭이 목록을 읽기 전에 부르므로 한 판의 예외가 탭 전체를 오류로 만들지 않게 — 봇 선례 그대로). 인자 없음, 시각 판단 전부 서버.

**`record_min_criteria_verdict` 혼자 도전 분기**: §1.7의 유예 부여 후 `settle_solo_challenge` 결과를 `result`로 돌려준다(`finished` 또는 `active`). 사람 대결은 지금처럼 `resolve_battle`.

**`forfeit_battle` 혼자 도전 분기** (기존 사람 대결 경로 앞에)
```
if v_battle.is_solo then
  if auth.uid() is distinct from v_battle.creator_id then raise …; end if;
  perform settle_solo_challenge(p_battle_id);
  re-read status;
  if status <> 'active' then raise … hint 'SOLO_ALREADY_SETTLED'; end if;   -- 확정된 결과를 포기로 덮지 않는다
  perform finalize_solo_challenge(p_battle_id, 'forfeit');                  -- 잡 삭제 포함
  return;
end if;
```
- AI 판정 중·유예 중(`wait`)의 포기는 받는다(결과가 아직 없다). 늦게 온 판정은 `record_min_criteria_verdict`가 잡이 없거나 종결을 보고 버린다.
- 거부 예외가 정산까지 되돌리는 것은 맞다(결과는 cron·깨우기가 같은 값으로 쓴다).

**`withdraw_ai_consent`**: 기존 사람 대결 포기 루프에 `and not is_solo`(봇 이전 정의에는 봇 조건이 없었다), 그 뒤에 **혼자 도전 루프**: 진행 중 혼자 도전마다 `settle_solo_challenge` → 아직 `active`면 `finalize_solo_challenge(id, 'forfeit')`. **예외를 던지는 `forfeit_battle`을 부르지 않는다**(한 판이 그 사이 끝나 있으면 철회 전체가 실패하므로). 반환 `{forfeited, cancelled, solo_forfeited}`.

**`get_consent_withdrawal_impact`**: 반환을 넓힌다(키 기준 파싱이라 기존 앱도 깨지지 않는다).

```json
{
  "active_count": 1,          // 진행 중 사람 대결(-3점 포기). 뜻 불변
  "pending_count": 0,         // 모집 중(취소). 뜻 불변
  "solo_count": 2,            // 진행 중 혼자 도전(못 지킴, 각 -1)
  "solo_streak": 4,           // 지금 연속 지킴(혼자 도전이 1개 이상이면 0이 된다)
  "targets": [ {"title": "설거지", "kind": "solo"}, {"title": "책상 정리", "kind": "battle"} ]  // 오래된 순 최대 5
}
```

### 4.6 되돌리고 분기를 더하는 기존 자리 — 기준 파일

봇 분기가 들어간 정의(20261120·20261127)는 **기준으로 쓰지 않는다.** 아래 "봇 이전 마지막 정의"를 그대로 복사한 뒤 표의 변경만 더한다. 함수는 전부 `create or replace`(시그니처 유지)이고 `accept_submission`만 드롭·재생성이다.

| 자리 | 기준 파일(봇 이전 마지막 정의) | 더하는 것 |
|---|---|---|
| `enqueue_notification` | `20260920120000_push_tokens_and_outbox.sql` | 없음(봇 가드 제거만) |
| `open_judging_window` | `20261103120000_notification_events.sql` | 없음 |
| `accept_submission` | `20261103120000_notification_events.sql` | `is_solo`면 `SOLO_WRONG_PATH`(참가자 검사 뒤). **4인자**로 재생성 — `drop function if exists`를 5인자·4인자 둘 다 |
| `finalize_battle` | `20261103120000_notification_events.sql` | 없음(혼자 도전은 이 함수를 부르지 않는다 — `opponent_id is null`이라 부르면 기존 검사가 막는다) |
| `forfeit_battle` | `20261029120000_ai_rejudgment.sql` | §4.5 분기 |
| `resolve_battle` | `20261029120000_ai_rejudgment.sql` | 없음(혼자 도전은 `judging`이 아니라 첫 검사에서 돌아간다) |
| `submit_judgment` | `20260922120000_judging_window.sql` | 없음(혼자 도전은 `judging`이 될 수 없어 `JUDGING_NOT_OPEN`) |
| `get_player_card` | `20260917120000_join_and_player_cards.sql` | 없음(A안). B안이면 `BOT_NO_STATS` 블록 유지 |
| `withdraw_ai_consent`·`get_consent_withdrawal_impact` | `20260916120000_ai_consent.sql` | §4.5 |
| `enqueue_deadline_reminders` | `20261124120000_deadline_reminders.sql` | §4.9 |
| `delete_account` | `20261124140000_nickname.sql` | 3번 단계 뒤 `update solo_challenges set start_photo_path = null where user_id = v_user_id;` |
| `claim_ai_judgment`·`fail_ai_judgment` | `20261029120000_ai_rejudgment.sql` | 상태 검사에 `or (is_solo and status = 'active')` |
| `record_min_criteria_verdict` | `20261029120000_ai_rejudgment.sql` | 상태 검사 같은 갈래 + 끝의 혼자 도전 분기(§1.7 유예 부여 → `settle_solo_challenge`) |
| Storage 정책 `participants can upload evidence to own folder` | `20260922120000_judging_window.sql`(`drop policy` → `create policy`) | `and b.deadline_at > now()`를 `and (b.deadline_at > now() or (b.is_solo and exists (select 1 from public.solo_challenges s where s.battle_id = b.id and public.solo_resubmit_until(b.deadline_at, s.retry_deadline_at) > now())))`로. 사람 대결 행은 `b.is_solo`가 false라 앞 갈래만 남는다 |

**사람 대결 회귀의 근거**: 위 표의 기준 파일은 각 자리의 "봇이 들어오기 직전" 정의이고, 2026-11-20 이후 사람 대결 쪽 변경은 봇 마이그레이션 안에서 **봇 분기를 더한 것뿐**이었다(1차·2차 design이 "사람 대결 경로는 한 글자도 바뀌지 않았다"고 기록, 2차 리뷰가 대조). 단 `accept_submission`의 반환 `battle_status`를 "창을 연 뒤 다시 읽는다"로 바꾼 1차의 변경(④)은 사람 대결에서 값이 같으므로 **어느 쪽을 써도 된다** — 1차 정의의 그 줄을 남기는 쪽을 권한다(재조회가 더 정직하다).

### 4.7 Edge Function

| 함수 | 조치 |
|---|---|
| **`submit-solo-evidence`(신규)** | JWT로 사용자 확인 → `parseSubmitSoloEvidenceRequest`(`battle_id`, `object_path`, `captured_at`, `kind` ∈ `start`/`finish`) → `evidenceExists`(올라가 있지 않으면 `BAD_REQUEST`) → `accept_solo_evidence` → 거부면 `removeIfUnreferenced` + 힌트 코드 응답 → `finish`면 밀려난 사진 정리 후 **`runDisputeJudgment(service, job_id)`를 그 자리에서 한 번** → 응답 `{kind, battle_status, judged}`(`judged`: `finished`/`active`/`retry_scheduled`/`voided`/`skipped`, start면 null). verify_jwt 기본(true) |
| `submit-evidence` | **되돌린다**: `p_self_verdict`를 보내지 않고 `parseSubmitEvidenceRequest`의 `self_verdict` 파싱을 지운다. 혼자 도전 id로 부르면 `accept_submission`이 `SOLO_WRONG_PATH`로 거부 → `BAD_REQUEST`로 응답 |
| `_shared/evidence_storage.ts` | `isReferenced`가 `battle_submissions.object_path` **또는 `solo_challenges.start_photo_path`**를 본다(거부된 마무리 요청에 시작 사진 경로를 넣어 그 사진을 지우게 하는 길을 막는다). `removeUserEvidence`는 무변경(시작 사진도 `battleId/userId/` 폴더에 있고 creator 참가자 행이 있어 `delete-account`가 그 폴더를 이미 훑는다) |
| `_shared/errors.ts` | 코드 추가: `SOLO_DAILY_LIMIT`(429), `SOLO_DURATION_INVALID`(400), `SOLO_REPLAY_INVALID`(409), `START_WINDOW_CLOSED`(422), `START_ALREADY_PROVEN`(422), `SOLO_JUDGING`(409), `SOLO_NO_ATTEMPTS_LEFT`(422), `SOLO_START_PHOTO_REUSED`(400), `SOLO_WRONG_PATH`(400), `SOLO_ALREADY_SETTLED`(409) |
| `_shared/notification_text.ts` | `finishedText`에 `is_solo` 갈래(§4.9). 다른 kind 무변경 |
| `battle-criteria`, `judge-dispute`, `send-notifications`, `dispute_judge.ts`, `prompts.ts` | **무변경** |

### 4.8 cron

| 작업 | 조치 |
|---|---|
| `settle-bot-battles` | `select cron.unschedule('settle-bot-battles');` |
| **`settle-solo-challenges`**(신규, `* * * * *`) | `select public.settle_due_solo_challenges();` — 다른 작업과 트랜잭션을 공유하지 않는다(한 작업의 예외가 다른 정산을 되돌리지 않게, mutual-judge 선례) |
| `ai-judge-tick`(1분) | 무변경 — 혼자 도전의 재시도도 이 작업이 보낸다 |
| `notify-tick`(1분) | 명령 무변경(함수 본문만 §4.9) |

작업 수는 5개 그대로. **시작 창 만료·유예 만료의 최대 지연은 60초**이고, 화면이 카운트다운 0에서 `settle_my_solo_challenges()`를 불러 그 구간을 당긴다(spec "그 자리에서").

### 4.9 알림 — 새 kind 없음

| 사건 | kind | 조건·문구 |
|---|---|---|
| 마감 임박(P0-6) | **`deadline_soon` 그대로** | `enqueue_deadline_reminders`의 대상 조건에 혼자 도전 갈래를 더한다: `b.is_solo and s.start_proved_at is not null and not exists (내 제출 where meets_criteria is distinct from false)` — 즉 **시작은 했고, 판정 중이거나 통과한 마무리가 없을 때**(첫 미달 뒤 재도전 가능 상태 포함). 시작 증명 전에는 보내지 않는다(spec "시작 창 5분에는 적용하지 않는다"). 바깥 조건 `b.deadline_at > now()`가 그대로라 **유예 중(마감 뒤)에는 보내지 않는다**(§1.7). 문턱 `min(6시간, 기간의 절반)`·dedup `deadline:<id>`·마감 뒤 집히면 버림(`claim_notifications`)은 그대로. 사람 대결 조건("내 제출 행이 없다")은 `not b.is_solo` 갈래로 그대로. 문구는 혼자 도전에도 참이라 **두 자리 모두 무변경** |
| 결과(지킴·못 지킴) | `finished` | payload `{title, battle_type, is_solo: true, solo_result, score_delta}`(`outcome` 없음). **서버** `finishedText`: `is_solo`면 제목 `지켰어요!`/`못 지켰어요`, 본문 `「제목」 · +1점`(점수 0이면 기존 하한 문장). **앱** `_finishedLine`: `is_solo`면 `notificationSoloKept`/`notificationSoloMissed` + 같은 점수 조각, 아이콘 trophy/lose. 두 자리가 같은 사실을 읽는다. 포기는 보내지 않는다(기존 규칙). **2026-12-01 오너 확정** |
| 유예 시작 | — | 보내지 않는다(결과가 아니고, 알맞은 기존 kind가 없다 — §1.7 "대가") |
| 무효 | `voided`(기존 `void_battle`) | 문구 "판정이 무효가 됐어요 · 점수와 전적에 반영되지 않아요"가 혼자 도전에도 참 → 무변경 |
| 탈퇴 취소 | — | 상대가 없어 적재되지 않는다(`enqueue_notification`이 null 수신자를 지나친다) |
| `matched`·`submitted`·`judge_turn`·`cancelled` | — | 혼자 도전에서 생기지 않는다 |

알림 탭(푸시·알림함)은 기존대로 `BattleDetailScreen(battleId)`를 연다 → 그 화면이 혼자 도전을 갈라 그린다(§5.1).

### 4.10 오류 코드 → 앱 문구

| 코드 | 나는 자리 | 앱 문구 |
|---|---|---|
| `SOLO_DAILY_LIMIT` | 시작 RPC 둘 | `soloErrorDailyLimit` |
| `CONSENT_REQUIRED` | 시작 RPC 둘, `battle-criteria`, finish 제출 | `aiConsentRequired`(확정 문안) + 동의 화면으로 |
| `CHECK_INVALID` | 새 도전 | `battleErrorCheckInvalid`(기존) |
| `SOLO_REPLAY_INVALID` | 다시 걸기 | `soloErrorReplayInvalid` |
| `SOLO_DURATION_INVALID` | 시작 RPC 둘 | `battleDurationOutOfRange`(기존) |
| `START_WINDOW_CLOSED` | 제출 | `soloErrorStartWindowClosed` → 깨우기 + 재조회 |
| `START_ALREADY_PROVEN` | start 제출 | 재조회만(정상 흐름에서 버튼이 없다) + `debugPrint` |
| `SOLO_JUDGING` | finish 제출 | `soloErrorJudging` |
| `SOLO_NO_ATTEMPTS_LEFT` | finish 제출 | `soloErrorNoAttempts` |
| `DEADLINE_PASSED` | 제출 | 기존 문구. 유예 중이었다면 `soloErrorGracePassed`(앱이 직전 상세의 `retry_deadline_at`을 보고 고른다) → 깨우기 + 재조회 |
| `CAPTURED_BEFORE_START`·`CAPTURE_TIME_MISMATCH`·`SUBMISSION_LOCKED` | 제출 | 기존 문구(사람 대결과 같다) |
| `SOLO_ALREADY_SETTLED` | 포기 | `soloAlreadySettled` |
| `SOLO_START_PHOTO_REUSED`·`SOLO_WRONG_PATH`·`BAD_REQUEST` | — | 일반 제출 실패 + `debugPrint`(정상 흐름에서 나지 않는다) |

---

## 5. 화면

재사용하는 조각: `StatusMessage`, `AppPanel`, `AppTag`, `KeepWordsText`, `CriteriaListBlock`·`CriteriaEditor`·`CriteriaChecklistBox`·`CriteriaLeaveGuard`(`criteria_views.dart`), `BattleCriteriaRepository`(generate/check 그대로), `ensureAiConsent`·`AiConsentScreen`, `evidenceCameraProvider`(앱 카메라 전용), `BattleRepository.uploadEvidencePhoto`, `evidencePhotoUrlProvider`, `EvidencePhotoFrame`, `battleDurationLabel`, `durationMinutesOf`·`validateDurationMinutes`·`DurationUnit`, 주기 재조회 위젯 패턴(`_BotSettlePoll`을 혼자 도전용으로 옮긴다).

**`create_battle_screen.dart`는 고치지 않는다**(사람 대결 합격선). 그 화면의 기간 입력은 private 메서드라, 혼자 도전 시작 화면은 **같은 순수 함수**로 자기 입력 조각을 만든다(빠른 선택 값만 다르다).

### 5.1 진입점 하나 — `BattleDetailScreen`이 갈라 그린다

알림·기록·내 대결 카드가 전부 `BattleDetailScreen(battleId)`로 들어온다. 그 화면은 `battles` 행을 먼저 읽고 **`isSolo`면 `SoloChallengeView`를 그리고**, 아니면 지금 그대로다(`battleDetailProvider`는 상대 참가자를 찾으므로 혼자 도전에 부르지 않는다). VS 인트로·상대 카드·판정 섹션은 혼자 도전에 없다.

### 5.2 입구 — "혼자 도전" 카드

| 자리 | 조치 |
|---|---|
| 찾기 탭 맨 위(`_BotBattleEntryCard` 자리) | `SoloEntryCard`로 교체 |
| 내 대결 빈 상태의 보조 버튼 | 같은 대상(시작 화면)으로 |

```
┌ 혼자 도전                                       [연속 지킴 3번]
│ 할 일 하나를 걸고 5분 안에 시작해요. 마감은 내가 정하고, 끝은 AI가 확인해요.
│ 오늘 2번 남았어요
└ (탭 → 시작 화면)
```

- `get_solo_setup`(남은 횟수·연속 지킴)을 읽는다. 실패하면 숫자 두 줄을 빼고 카드는 그대로 둔다(`debugPrint` — 시작 화면이 다시 읽고 거기서 오류를 보여 준다).
- 연속 지킴 칩은 0이어도 보인다(`연속 지킴 0번`). **"일"이라는 글자를 쓰지 않는다.**

### 5.3 시작 화면 (`SoloStartScreen`) — 새 도전

단계는 `create_battle_screen`의 A·B·C와 같은 모양(`input` → `generating` → `criteria`)이고 **화면은 따로** 둔다(`bot-battle-judged` §5.3과 같은 근거).

```
[input]
 ─ 오늘 남은 혼자 도전 2/2번 · 연속 지킴 3번
 ─ (동의 안 함) 안내 블록 "AI가 마무리 사진을 확인하는 기능이라 동의가 필요해요." + [동의하기] → 아래 전부 비활성
 ─ (0회) "오늘 혼자 도전 2번을 다 썼어요. 자정이 지나면 다시 걸 수 있어요." + 아래 전부 비활성
 ─ 무엇을 할까요?  [제목 TextField, maxLength 60]  hint "예: 설거지, 빨래 개기"
 ─ 마감          [10분][30분][1시간][3시간][1일]  + 직접 입력(분·시간·일)
                 "시작을 누른 순간부터 흘러요" (보조 문장)
 ─ [AI 기준 만들기]  + 오늘 남은 기준 생성 N/10회
[generating]  StatusMessage.loading(battleCriteriaGenerating, …Detail) — 사람 대결과 같은 문구
[criteria]    CriteriaListBlock / 고치기(CriteriaEditor) / 다시 검사하기 / 원래 기준으로 / 기준 다시 만들기 /
              차단 블록(battleCriteriaBlocked + 사유) / 제목·마감 고치기
              [이 기준으로 시작] → 시작 확인 시트(§5.5)
```

- 빠른 선택 `soloDurationQuickPicks = [10, 30, 60, 180, 1440]`(짧은 값이 앞), **기본값 30분**. 직접 입력 범위는 기존 `validateDurationMinutes`(1~10080)를 그대로 쓴다.
- 기준 생성은 `battleCriteriaRepository.generate(title, type: 'speed')`를 그대로 부른다(`battle-criteria` 무변경 → 동의 관문·캐시·10회·AI 원본만 캐시 적재가 전부 사람 대결과 같다).
- 하루 0회면 `AI 기준 만들기`도 막는다(기준을 만들어도 시작할 수 없으면 10회를 헛되게 쓴다).
- 떠나기 가드: `CriteriaLeaveGuard`(기준을 들고 있을 때) 그대로.
- 상태: 로딩(`StatusMessage.loading`) / setup 실패(`soloLoadSetupFailed` + `다시 시도`) / 동의 없음 / 0회 / 전송 중(버튼 자리 로더).

### 5.4 진행 중 (`SoloChallengeView`, status = `active`)

단계는 **순수 함수 `soloPhaseOf`**가 서버 값에서 고른다(표시용이며 판단은 서버가 다시 한다):

```dart
enum SoloPhase { startWindow, working, judging, retryAvailable, retryGrace, settling, kept, missed, voided, cancelled }

SoloPhase soloPhaseOf({
  required String status, required String? result, required DateTime now,
  required DateTime startWindowUntil, required DateTime? startProvedAt,
  required DateTime deadlineAt, required DateTime? retryDeadlineAt,
  required bool hasFinish, required bool? finishMeets, required int finishCount, required int attemptLimit,
});
// active: 미증명 → now < 창 ? startWindow : settling
//         finish 있음 → meets null ? judging
//                     : meets false ? (count < limit && now < 재제출 기한
//                                       ? (now < 마감 ? retryAvailable : retryGrace) : settling)
//                     : settling
//         finish 없음 → now < 마감 ? working : settling
// 재제출 기한 = max(마감, retryDeadlineAt ?? 마감)  — 서버 solo_resubmit_until과 같은 식
```

공통 머리(모든 단계): 제목, `혼자 도전` 태그, **연속 지킴 줄**(§5.8), 기준 전문(`CriteriaChecklistBox`), 오른쪽 위 메뉴 `포기하기`.

| 단계 | 가장 먼저 보이는 것 | 버튼 |
|---|---|---|
| `startWindow` | **큰 카운트다운** `시작 사진까지 4:12` + "시작했다는 사진을 찍어 주세요. 무엇을 찍든 괜찮아요(내용은 판정하지 않아요). 갈 곳이 멀면 운동화를 신은 발처럼 **시작하는 모습**을 찍으세요." + 마감 줄(작게) | 주 버튼 `시작 사진 찍기` / 보조 버튼 `바로 마무리 사진 내기`(설명: "금방 끝나는 일이면 마무리 사진 하나로 시작도 증명돼요") |
| `working` | 마감 줄(§5.9) + 시작 사진 썸네일 `시작 확인됨 · 오후 2:03` | 주 버튼 `마무리 사진 내기` |
| `judging` | `AppPanel.tone(info, icon: aiReview)` "AI가 마무리 사진을 보고 있어요." + 내 사진. 응답이 `retry_scheduled`면 "판정이 늦어지고 있어요. 결과가 나오면 여기에 보여요(알림도 가요). **판정이 늦어 마감이 빠듯해지면 마지막 사진을 낼 시간을 5분 더 드려요.**" | 없음 |
| `retryAvailable` | `AppPanel.tone(warning)` "기준을 통과하지 못했어요." + **AI 사유** + "마감 전에 **한 번 더** 낼 수 있어요. 이번이 마지막이에요." + 재제출 기한 줄(유예가 붙었으면 그 시각까지 — 아래 `retryGrace`와 같은 문장) | 주 버튼 `다시 찍기` |
| `retryGrace` | `AppPanel.tone(warning)` "기준을 통과하지 못했어요." + **AI 사유** + "**판정이 늦어져 마지막 사진을 낼 시간을 5분 더 드려요.**" + **큰 카운트다운** `마지막 사진까지 3:41`(`retry_deadline_at` 기준) | 주 버튼 `다시 찍기` |
| `settling` | "결과를 정리하고 있어요." | 없음(아래 재조회) |

- `retryGrace`는 마감이 지난 유예 구간, `retryAvailable`은 마감 전이다. 유예가 마감 전에 부여됐을 때(마감까지 5분 미만에 미달 도착) `retryAvailable` 화면의 기한 줄이 원래 마감이 아니라 **`retry_deadline_at`**을 보이고, 마감이 지나는 순간 `retryGrace`로 넘어간다. 두 단계 모두 기한은 서버가 준 시각 하나다.
- 촬영 → 업로드 → `submit-solo-evidence` 흐름은 기존 증거 섹션과 같은 순서(촬영 시각은 셔터 시각, 업로드 → 접수). 업로드 중 `battleEvidenceUploading`, 접수 중 start면 `soloStartSubmitting`, finish면 **판정까지 한 요청**이므로 `soloFinishJudging`("AI가 마무리 사진을 보고 있어요. 최대 40초쯤 걸려요.").
- 응답 뒤에는 결과를 응답에서 고르지 않고 **상세를 다시 읽는다**(서버 값만 표시).
- 거부 응답은 §4.10 문구 토스트 + 재조회. 사진이 거부되면 "제출로 치지 않는다" — 창·기한이 남았으면 같은 버튼이 그대로 있다(다시 찍기).
- **주기 재조회**: `startWindow`·`retryGrace`(1초 표시 갱신은 로컬, 서버 재조회는 카운트다운 0에서 한 번), `judging`(5초), `settling`(`settle_my_solo_challenges()` 호출 후 3초 간격 재조회, 30초 뒤 15초 간격). 화면이 보일 때만 돈다.
- 카운트다운이 0이 되면 **바로** `settle_my_solo_challenges()`를 부르고 재조회한다(결과 `not_started`·`below_criteria`가 그 자리에서 보인다). 깨우기 실패는 `debugPrint`만(§5.10).
- 포기 확인: "포기하면 못 지킴으로 끝나요. 1점이 깎이고 연속 지킴 N번이 0이 돼요." → `forfeit_battle`. `SOLO_ALREADY_SETTLED`면 `soloAlreadySettled` + 재조회.

### 5.5 시작 확인 시트 (`showSoloStartSheet`) — 새 도전·다시 걸기 공통

| 담는 것 | 새 도전 | 다시 걸기 |
|---|---|---|
| 제목 | 보인다 | 보인다(고칠 수 없다) |
| 기준 전문 | 생략(바로 앞 화면이 기준이다) | **보인다, 읽기만**(`CriteriaChecklistBox`) + "기준을 바꾸려면 새로 걸어 주세요" |
| 마감 | 보인다(앞 화면 값) | **입력 조각**, 지난 값이 기본, 1~10080분 |
| 5분 규칙(필수) | **"시작하면 5분 안에 시작 사진을 내야 해요. 못 내면 바로 못 지킴이에요."** | 같음 |
| 점수 | "지키면 +1점, 못 지키면 -1점이에요(사람과의 대결은 +3점). 하루 2번까지 걸 수 있어요." | 같음 |
| 남은 횟수 | `오늘 N번 남았어요` | 같음 |
| 연속 지킴 | `지금 연속 지킴 N번 · 못 지키면 0으로 돌아가요`(0이면 `지키면 연속 지킴 1번이 돼요`) | 같음 |
| 시작 동작 안내 | "할 곳이 멀면 출발하는 모습을 찍어도 돼요." | 같음 |
| 버튼 | `지금 시작하기` → `start_solo_challenge` | `지금 시작하기` → `start_solo_replay` |

- 유예 규칙은 시트에 적지 않는다(우리 쪽 지연이 있을 때만 생기는 일이라 시작 판단의 재료가 아니다. 그 순간의 화면이 말한다).
- 성공하면 시트를 닫고 `soloSetupProvider`·`myBattlesProvider`(새 도전은 `myLimitsProvider`도)를 무효화한 뒤 상세로 `pushReplacement`(돌아갈 자리가 아니다).
- 동의가 없거나 0회면 버튼 대신 사유 한 줄(다시 걸기 입구에서 시트를 열 때도 같다).

### 5.6 결과 (status = `finished`/`voided`/`cancelled`)

```
┌ [결과 배너]  지켰어요 / 못 지켰어요 / 무효예요
│   부제(사유)  ← soloResultSubtitle(result, status)
│   점수 조각   +1점 / -1점 / "점수 변화 없음 · 점수는 0점 아래로 내려가지 않아요"(score_delta_applied 그대로)
│ [연속 지킴 줄]  §5.8의 결과용 문장
│ [시작 증명]    시작 사진(있으면) + 시각 / "마무리 사진으로 시작이 확인됐어요"
│ [마무리 사진]   사진 + "AI가 판정했어요" + AI 사유(기존 자리·기존 위젯)
│ [다시 걸기]    주 버튼(§5.7) — status가 finished/voided일 때만
└
```

| result / status | 제목 | 부제 |
|---|---|---|
| `kept` | `지켰어요` | `마감 안에 AI 확인을 통과했어요.` |
| `not_started` | `못 지켰어요` | `5분 안에 시작 사진을 내지 않았어요.` |
| `below_criteria` | `못 지켰어요` | `마무리 사진이 기준을 통과하지 못했어요.` |
| `deadline_passed` | `못 지켰어요` | `마감까지 마무리 사진을 내지 않았어요.` |
| `forfeit` | `못 지켰어요` | `포기했어요.` |
| `voided` | `무효예요` | `AI 판정이 끝내 실패했어요. 점수는 그대로이고 오늘 횟수는 돌아왔어요.` |
| `cancelled` | (탈퇴 뒤에는 볼 사람이 없다 — 분기만 둔다) | — |

`kept`의 부제는 유예 안 재제출로 지킨 경우에도 같다("마감 안에"가 거짓이 되지 않게 유예는 판정 지연의 보상이고 약속은 지킨 것으로 친다 — 별도 문구를 만들지 않는다). `ResultLabel`은 승/패/무 어휘라 쓰지 않고 같은 모양의 `SoloResultLabel`(지킴/못 지킴/무효)을 둔다.

### 5.7 다시 걸기 입구

| 자리 | 모양 |
|---|---|
| 결과 화면(§5.6) | 주 버튼 `다시 걸기` → 시작 확인 시트(다시 걸기 모드) |
| 내 기록 목록의 혼자 도전 카드 | 카드 오른쪽 결과 라벨 아래 `다시 걸기` 텍스트 버튼 → 같은 시트 |

- **보이는 조건**(표시용 `canReplay`): `isSolo && creator == 나 && status ∈ {finished, voided}`. 진행 중·봇전·사람 대결에는 입구 자체가 없다. 판단은 서버(`SOLO_REPLAY_INVALID`)가 다시 한다.
- 동의가 없으면 버튼은 보이고, 누르면 `ensureAiConsent`가 동의 화면을 띄운다(돌아와 동의했으면 시트를 연다). 철회 뒤에도 기록은 그대로 보인다.

### 5.8 연속 지킴 표시 — 네 자리

| 자리 | 문장(`soloStreakLine`) |
|---|---|
| 입구 칩 | `연속 지킴 N번` |
| 시작 확인 시트 | N>0 `지금 연속 지킴 N번 · 못 지키면 0으로 돌아가요` / N=0 `지키면 연속 지킴 1번이 돼요` |
| 진행 중 | 시트와 같은 문장 |
| 결과 | kept `연속 지킴 N번이 됐어요` / 못 지킴 `연속 지킴이 0으로 돌아갔어요` / voided `연속 지킴은 그대로예요` (N = 지금 서버 값) |

값은 `get_solo_setup.streak`(또는 `player_stats.solo_streak` 본인 행)만 읽는다. **"N일"·"매일"·"오늘까지"를 쓰지 않는다**(테스트로 고정, §10.2). 다른 사용자에게 보이는 자리는 없다.

### 5.9 마감·남은 시간 표시

- 진행 중 마감 줄: 남은 시간 < 24시간 → `마감까지 1시간 12분`, ≥ 24시간 → `12월 3일 (수) 오후 3:00까지 · 2일 4시간 남음`(긴 마감은 날짜·시각으로도 읽힌다 — spec P0-3).
- 시작 창 카운트다운 `m:ss`. 시작 창이 마감과 같으면(5분 이하 도전) 두 줄을 하나로 합쳐 `시작·마무리 모두 4:12 안에`.
- 재도전 기한: 유예가 없으면 마감 줄 그대로, 유예가 있으면 `마지막 사진까지 m:ss`(§5.4).
- 표시는 기기 시계로 하고, 끝났는지는 서버가 정한다(0이 돼도 결과는 재조회로 안다).

### 5.10 내 대결 탭과 기록 목록

- **내 대결 목록**: `fetchMyBattles`가 혼자 도전도 돌려준다(creator = 나, active). `myBattlesProvider`는 `opponentId!`를 쓰므로 **혼자 도전을 먼저 떼어** `SoloSummaryCard`로 그린다: 제목 + `혼자 도전` 태그 + 단계 한 줄(`시작 사진까지 3:12` / `마감까지 25분` / `AI 확인 중` / `한 번 더 낼 수 있어요` / `마지막 사진까지 3:41`). 이를 위해 그 id들의 `solo_challenges`와 내 제출 행을 한 번에 읽는다.
- 목록을 읽기 전에 `settle_my_solo_challenges()`를 부른다(봇 깨우기 자리). **실패는 `debugPrint`만**(CLAUDE.md 예외 11번으로 이름을 바꿔 유지 — 관문이 아니고, cron이 같은 일을 하며, 삼키지 않으면 탭 전체가 오류가 된다).
- **기록 목록**(`battleRecordsProvider`): `opponentId`를 쓰는 자리에서 혼자 도전을 갈라 `SoloRecordTile`(제목 + `혼자 도전` 태그 + `SoloResultLabel.small` + 사유 한 줄 + `다시 걸기`)로 그린다. 사람 대결 줄은 그대로. 정렬은 기존(`created_at` 내림차순).
- 과거 봇전 기록: A안이면 없다. B안이면 `연습` 태그 + `vs 연습 봇` + `ResultLabel`(읽기 전용, 다시 걸기 없음).

### 5.11 동의 철회 확인 (`ai_consent_settings_screen.dart`)

```
동의를 철회할까요?
 ─ 진행 중인 사람과의 대결 1개는 포기(패배, -3점) 처리돼요.
 ─ 진행 중인 혼자 도전 2개는 못 지킴(각 -1점)으로 끝나요.
 ─ 연속 지킴 4번이 0으로 돌아가요.                       ← solo_count > 0 && solo_streak > 0
 ─ 모집 중인 대결 0개는 취소돼요.                          ← pending_count > 0일 때만
 ─ 끝나는 것: 「설거지」, 「책상 정리」 …(+1개)            ← targets 최대 5, 넘으면 개수
 ─ 지난 기록은 그대로 남아요. 다시 동의하면 다시 걸 수 있어요.
[취소] [철회하기]
```

0인 줄은 그리지 않는다. 문장은 `aiConsentWithdrawLines(impact)` 순수 함수가 만든다(점수 숫자가 대상 종류와 어긋나지 않게 테스트, §10.2).

### 5.12 상태·오류 표

| 화면 | 로딩 | 빈 상태 | 오류 |
|---|---|---|---|
| 입구 카드 | 숫자 자리 비움 | — | 숫자 줄 생략 + `debugPrint` |
| 시작 화면 | `StatusMessage.loading` | — | `soloLoadSetupFailed` + `다시 시도` / 기준 오류는 `criteriaErrorMessage`(기존) |
| 시작 확인 시트 | 버튼 자리 로더 | — | §4.10 토스트 |
| 진행 중 | 기존 상세 로딩 | — | 상세 로딩 실패는 기존 화면 오류 + `다시 시도`, 제출 실패 토스트 |
| 결과 | 같음 | — | 사진 URL 실패는 기존 사진 프레임 오류 표시 |
| 기록 목록 | 기존 | 기존 `profileRecordEmpty` | 기존 |
| 철회 확인 | 기존 | — | `aiConsentWithdrawImpactFailed`(기존) |

---

## 6. 데이터 흐름

**새 도전**
```
입구 ─ get_solo_setup
시작 ─ get_my_limits(동의·10회) ─ battle-criteria(generate, type=speed)
       [동의 관문 → 캐시 조회(임베딩 ≤1) → 미적중이면 10회 예약 + Gemini ≤1] ─ 증서
     ─ 확인/수정(재검사 = check, 10회 1회 별도) ─ 시트 ─ start_solo_challenge(증서, 분)
       ─> battles(active, is_solo) + 참가자 1행 + solo_challenges(창 = least(+5분, 마감))
진행 ─ 촬영 ─ 업로드(Storage) ─ submit-solo-evidence(kind=start) ─ accept_solo_evidence ─ start_proved_at
     ─ 촬영 ─ 업로드 ─ submit-solo-evidence(kind=finish)
         ─ accept_solo_evidence ─ 제출 행 + finish_count+1 (+시작 증명) + 잡
         ─ runDisputeJudgment ─ claim ─ Gemini(사람 재판정과 같은 질문) ─ record_min_criteria_verdict
             ─ (첫 미달 + 마감까지 5분 미만이면 retry_deadline_at = 지금 + 5분)
             ─ settle_solo_challenge ─ solo_outcome ─ finalize_solo_challenge(점수·연속·N2) | wait
         ─ (실패) record_ai_judgment_failure ─ 2·5·10분 cron 재시도 ─ 4회면 void_battle
     ─ (미달 뒤) 업로드(Storage 정책: 재제출 기한 안) ─ submit-solo-evidence(kind=finish) ─ 두 번째 판정
cron 1분 ─ settle_due_solo_challenges(창 만료·마감·유예 만료) ─ settle_solo_challenge
cron 1분 ─ enqueue_deadline_reminders(N6, 마감 전만) ─ dispatch_notifications
화면 ─ 재조회(battles + solo_challenges + 내 제출 + player_stats.solo_streak)
```

**다시 걸기**: 결과/기록 ─ 시트(get_solo_setup) ─ `start_solo_replay(출처, 분)` ─ 같은 진행. **`battle-criteria`·캐시·증서를 거치지 않는다.**

**철회**: 프로필 → `get_consent_withdrawal_impact` → 확인 → `withdraw_ai_consent`(사람 대결 포기 + 모집 취소 + 혼자 도전 정산/포기) → `aiConsentWithdrawAfter`(확정 문안).

**탈퇴**: `delete-account` Edge(참가 대결 폴더 = 혼자 도전 폴더 포함) → `delete_account`(진행 중 혼자 도전 `cancelled`, 잡 삭제, 시작 사진 경로 null, `player_stats` 삭제 = 연속 지킴 소멸).

---

## 7. 문구 (전부 `lib/core/strings.dart`, 초안)

| 이름 | 문안 |
|---|---|
| `soloEntryTitle` | `혼자 도전` |
| `soloEntryHint` | `할 일 하나를 걸고 5분 안에 시작해요. 마감은 내가 정하고, 끝은 AI가 확인해요.` |
| `soloTag` | `혼자 도전` |
| `soloDailyLeft(left, limit)` | `오늘 $left번 남았어요 (하루 $limit번)` |
| `soloDailyNone(limit)` | `오늘 혼자 도전 $limit번을 다 썼어요. 자정이 지나면 다시 걸 수 있어요.` |
| `soloStartTitle` | `혼자 도전 걸기` |
| `soloTitleLabel` / `soloTitleHint` | `무엇을 할까요?` / `예: 설거지, 빨래 개기` |
| `soloDeadlineLabel` / `soloDeadlineHint` | `마감` / `시작을 누른 순간부터 흘러요` |
| `soloConsentNeeded` | `AI가 마무리 사진을 확인하는 기능이라 동의가 필요해요.` |
| `soloStartRuleWindow` | `시작하면 5분 안에 시작 사진을 내야 해요. 못 내면 바로 못 지킴이에요.` |
| `soloStartRuleScore` | `지키면 +1점, 못 지키면 -1점이에요(사람과의 대결은 +3점). 하루 2번까지 걸 수 있어요.` |
| `soloStartRuleMove` | `할 곳이 멀면 출발하는 모습을 찍어도 돼요.` |
| `soloReplayCriteriaNote` | `기준을 바꾸려면 새로 걸어 주세요.` |
| `soloStartNow` | `지금 시작하기` |
| `soloStartWindowCountdown(time)` | `시작 사진까지 $time` |
| `soloStartPhotoGuide` | `시작했다는 사진을 찍어 주세요. 무엇을 찍든 괜찮아요(내용은 판정하지 않아요). 갈 곳이 멀면 운동화를 신은 발처럼 시작하는 모습을 찍으세요.` |
| `soloShootStart` / `soloShootFinish` / `soloShootFinishNow` / `soloShootAgain` | `시작 사진 찍기` / `마무리 사진 내기` / `바로 마무리 사진 내기` / `다시 찍기` |
| `soloFinishNowHint` | `금방 끝나는 일이면 마무리 사진 하나로 시작도 증명돼요.` |
| `soloStartProvedAt(time)` / `soloStartProvedByFinish` | `시작 확인됨 · $time` / `마무리 사진으로 시작이 확인됐어요.` |
| `soloStartSubmitting` / `soloFinishJudging` | `시작 사진을 보내고 있어요.` / `AI가 마무리 사진을 보고 있어요. 최대 40초쯤 걸려요.` |
| `soloJudging` | `AI가 마무리 사진을 보고 있어요.` |
| `soloJudgingDelayed` | `판정이 늦어지고 있어요. 결과가 나오면 여기에 보여요(알림도 가요). 판정이 늦어 마감이 빠듯해지면 마지막 사진을 낼 시간을 5분 더 드려요.` |
| `soloRetryTitle` / `soloRetryBody` | `기준을 통과하지 못했어요.` / `마감 전에 한 번 더 낼 수 있어요. 이번이 마지막이에요.` |
| `soloRetryGraceBody` | `판정이 늦어져 마지막 사진을 낼 시간을 5분 더 드려요.` |
| `soloRetryGraceCountdown(time)` | `마지막 사진까지 $time` |
| `soloSettling` | `결과를 정리하고 있어요.` |
| `soloResultKept` / `soloResultMissed` / `soloResultVoided` | `지켰어요` / `못 지켰어요` / `무효예요` |
| `soloReasonKept` 외 다섯 | §5.6 표 |
| `soloLabelKept` / `soloLabelMissed` / `soloLabelVoided` | `지킴` / `못 지킴` / `무효` |
| `soloStreakChip(n)` | `연속 지킴 $n번` |
| `soloStreakAtRisk(n)` / `soloStreakFirst` | `지금 연속 지킴 $n번 · 못 지키면 0으로 돌아가요` / `지키면 연속 지킴 1번이 돼요` |
| `soloStreakAfterKept(n)` / `soloStreakReset` / `soloStreakUnchanged` | `연속 지킴 $n번이 됐어요` / `연속 지킴이 0으로 돌아갔어요` / `연속 지킴은 그대로예요` |
| `soloReplay` | `다시 걸기` |
| `soloForfeitConfirm(n)` | `포기하면 못 지킴으로 끝나요. 1점이 깎이고 연속 지킴 $n번이 0이 돼요.`(n=0이면 뒤 문장 생략) |
| `soloAlreadySettled` | `이미 결과가 정해져 포기할 수 없어요. 곧 결과가 보여요.` |
| `soloErrorDailyLimit` | `오늘 혼자 도전 횟수를 다 썼어요.` |
| `soloErrorReplayInvalid` | `이 기록은 다시 걸 수 없어요.` |
| `soloErrorStartWindowClosed` | `5분이 지나 시작 사진을 받을 수 없어요.` |
| `soloErrorJudging` | `AI가 앞 사진을 보고 있어요. 결과가 나온 뒤에 다시 낼 수 있어요.` |
| `soloErrorNoAttempts` | `마무리 사진은 두 번까지 낼 수 있어요.` |
| `soloErrorGracePassed` | `더 드린 5분이 지나 사진을 받을 수 없어요.` |
| `soloLoadSetupFailed` / `soloStartFailed` | `혼자 도전을 준비하지 못했어요.` / `혼자 도전을 시작하지 못했어요. 다시 시도해주세요.` |
| `notificationSoloKept` / `notificationSoloMissed` | `지켰어요` / `못 지켰어요`(알림함 줄, 점수 조각은 기존 규칙) |
| 철회 줄 넷 | §5.11 |

"5분"이 들어간 문장(시작 창·유예)은 숫자를 `get_solo_setup`의 `start_window_seconds`·`retry_grace_seconds`에서 받아 끼운다(서버 상수가 유일한 출처 — 앱이 5를 하드코딩하지 않는다).

서버 푸시(`notification_text.ts`): `finished` + `is_solo` → 제목 `지켰어요!` / `못 지켰어요`, 본문 `「제목」 · +1점`.

**삭제**: `botBattle*` 전부(59곳), `aiConsent*` 중 봇을 말하는 문장(§8에서 교체).

---

## 8. 동의 고지

### 8.1 앱 문구(이 저장소) — **확정 문안(2026-12-01 오너 승인)**

| 상수 | 지금 | 확정 문장 |
|---|---|---|
| `aiConsentIntro` | 대결 결과는 먼저 참가자끼리 판정하고, 결론이 나지 않으면 AI가 판정해요. 이를 위해… | `대결 결과는 먼저 참가자끼리 판정하고, 결론이 나지 않으면 AI가 판정해요. 혼자 도전의 마무리 사진은 AI가 바로 확인해요. 이를 위해 아래 정보를 해외 AI 사업자에게 제공해요.` |
| `aiConsentItems` | 대결 제목, 판정 기준(품질전은 우열 기준 포함), 증거 사진 | `대결·혼자 도전의 제목, 판정 기준(품질전은 우열 기준 포함), 증거 사진(혼자 도전의 시작 사진은 보내지 않아요)` — 항목의 종류(제목·기준·사진)와 받는 자는 그대로다 |
| `aiConsentRefusal` | …사람과의 대결(…)을 할 수 없고, 연습 봇과의 대결과 할 일 기능은 그대로… | `동의하지 않을 수 있어요. 동의하지 않으면 AI를 쓰는 기능(사람과의 대결, 혼자 도전)을 쓸 수 없고, 개인 할 일 기능은 그대로 쓸 수 있어요.` |
| `aiConsentRequired` | 사람과 대결하려면 동의가 필요해요. 연습 봇과의 대결은… | `AI 판정을 쓰는 기능이라 동의가 필요해요. 개인 할 일은 동의 없이 쓸 수 있어요.` |
| `aiConsentWithdrawImpact` | 진행 중인 대결 N개는 모두 포기(패배, -3점)… | §5.11 줄 묶음(`aiConsentWithdrawLines`)으로 대체 |
| `aiConsentWithdrawAfter` | 다시 동의하기 전까지 사람과 대결할 수 없어요. 진행 중인 연습 대결은 그대로 이어져요. | `다시 동의하기 전까지 사람과의 대결과 혼자 도전을 할 수 없어요. 지난 기록은 그대로 남아요.` |

그대로: `aiConsentRecipient`(Google LLC 미국), `aiConsentPurpose`, `aiConsentRetention`. 적용 자리: `ai_consent_screen.dart`, `ai_consent_settings_screen.dart`, `criteria_rules.dart`의 `CONSENT_REQUIRED` 매핑(같은 상수라 자동). 유예(§1.7)는 제공 항목·대상을 바꾸지 않는다(두 번째 마무리 사진이 나가는 것은 원래 R4 범위다).

### 8.2 앱 밖(오너 몫)

- `C:\workspaces\todododo-legal`의 `privacy.html`: "거부 시 불이익"을 "개인 할 일만 남는다"로, 제공 항목 서술에 혼자 도전 제목·기준·마무리 사진을 같은 축으로. **앱 문구와 같은 시행일.**
- **수집 항목 확인(메인 세션)**: 시작 사진은 Google로 가지 않지만 **우리 Storage에 저장된다.** 방침의 수집 항목 "증거 사진"이 이를 덮는지, 보관·삭제 서술(탈퇴 시 삭제)이 맞는지 본다.
- `DEPLOY.md`의 고지 묶음(닉네임·봇전 시행일 묶음)에 이번 수정을 넣는다(메인 세션).

---

## 9. 마이그레이션 경로 — 2차가 원격에 "적용됨 / 미적용" 모두에서 안전하게

### 9.1 사전 확인(오너, 읽기 전용)

```sql
-- Q1. 2차(bot-battle-judged) 세 파일 중 원격에 들어간 것
select version from supabase_migrations.schema_migrations where version like '20261127%' order by 1;
-- Q2. 봇전 행(상태별)
select status, count(*) from public.battles where is_bot group by 1;
-- Q3. 사진 없는 제출 행
select count(*) from public.battle_submissions where captured_at is null;
-- Q4. 2차 전용 값(2차 A가 적용됐을 때만 의미가 있다)
select count(*) from public.battle_submissions where verdict_source = 'self';
select count(*) from public.battle_judgments where min_verdict = 'deferred';
-- Q5. 배포된 submit-evidence가 p_self_verdict를 보내는가 = 2차 B 뒤에 Edge를 배포했는가(오너 기억/배포 이력)
```

기대값(2026-11-27 리뷰 실측 기준): Q1 없음, Q2 0행, Q3 0, Q4 0/0.

### 9.2 2차 파일 셋의 처리

| Q1 | 저장소의 `20261127120000/100/200` | 근거 |
|---|---|---|
| 하나도 없음 | **세 파일을 지운다**(권고) | 원격 이력에 없으니 지워도 이력이 어긋나지 않는다. 남기면 `db push`가 한 번도 실행된 적 없는 SQL(B)을 돌린 뒤 바로 되돌리는 셈이다 |
| 일부(예: A만) | **적용된 파일만 남기고** 나머지를 지운다 | 같은 이유 |
| 셋 다 | 그대로 둔다 | 이력과 일치해야 한다 |

**새 마이그레이션은 위 어느 상태(없음 / A / A+B / A+B+C)에서 시작해도 같은 끝 상태에 닿게 쓴다**: 봇 객체는 전부 `drop … if exists`(함수는 시그니처별로), `accept_submission`은 4인자·5인자를 둘 다 `if exists`로 지운 뒤 4인자 하나를 만든다, CHECK는 `drop constraint if exists` 뒤 다시 만든다, `bot_topic_id`·`bot_judge`·`bot_battle_topics`는 `if exists`. 이렇게 하면 9.2의 파일 정리를 잘못해도(예: 적용 안 된 B를 남겨 같이 적용돼도) 끝 상태가 같다.

### 9.3 단계

| 단계 | 파일(이름 예) | 되돌릴 수 있나 | 내용 |
|---|---|---|---|
| **E0** | (Edge) `submit-evidence` 되돌림 배포 | 예 | `p_self_verdict`를 보내지 않는 판. **4인자 함수에도, 5인자(기본값) 함수에도 맞는다** → 어느 상태에서든 먼저 배포해도 사람 대결 제출이 끊기지 않는다(2차 리뷰 제안 5의 반대 방향 문제를 미리 없앤다) |
| **M1** | `2026120xxxxxx_solo_challenge_schema.sql` | 예(추가만) | `battles.is_solo` + 제약 둘 + `battles_finished_has_winner` 완화 + 인덱스 둘, `solo_challenges`(유예 컬럼·제약 포함) + RLS, `player_stats.solo_streak`, 상수 함수(§2.3), `solo_outcome`(순수). **사람 대결·봇 행에서 모든 새 제약이 참**(is_solo=false) |
| **M2** | `…_solo_challenge_rpc.sql` | 아니오(함수 교체) | ① 진행 중 봇전 `cancelled`(§2.7) ② 봇 함수 전부 `drop if exists` + cron `settle-bot-battles` 해제 ③ §4.6 재정의(봇 이전 정의 + 혼자 도전 분기, `accept_submission` 4인자 재생성 + GRANT, **Storage 업로드 정책 교체**) ④ 새 함수(§4.2) + GRANT ⑤ cron `settle-solo-challenges` |
| **E1** | (Edge) `submit-solo-evidence` 배포 | 예 | M2 뒤(`accept_solo_evidence`가 있어야 한다) |
| **M3** | `…_bot_removal.sql` | **아니오(파괴적)** | 머리에서 **단언**: Q2 행 0(A안일 때)·Q3 0·Q4 0/0이 아니면 `raise exception`(조용히 지우지 않는다). 그 뒤: `bot_battle_topics`·`bot_topic_id`·`bot_judge`·그 제약들 `if exists` 드롭, `verdict_source`·`min_verdict` CHECK 봇 이전 값으로, `captured_at` `not null` 복구 + CHECK 드롭, (A안) 봇 제약 둘·봇 인덱스 둘·`is_bot`·봇 `profiles` 행·`bot_user_id()` 드롭, `battles.status` 주석 갱신 |
| **D** | 앱 | — | §0.1 삭제 + §5 화면, `flutter analyze`·`flutter test`·**릴리스 빌드**(`EXIT=$?` 확인) |
| **L** | 고지 | — | §8 확정 앱 문구 + `privacy.html` 같은 시행일 |

**적용 절차**: 로컬 Docker가 없어 원격 `db push`로 하고 단계마다 오너 확인을 받는다. 뒤 단계 파일을 `migrations/` 밖에 잠시 두고 `--dry-run`으로 그 단계 하나만 나오는지 본 뒤 적용한다(2차 design §9와 같은 절차). 2차 리뷰 "아직 아무도 보지 못한 자리 1"을 따라 **M1 → M2 → E1은 한 작업 세션에서 이어 하고, 흐름 스모크는 E1 뒤에 한 번** 돌린다.

**쪼갠 구간의 안전성**
- E0만: 사람 대결 정상, 봇전 정상(2차 B가 적용돼 있었다면 ⓑ 제출만 `BOT_SELF_VERDICT_REQUIRED`로 실패 — 배포 전이라 감수).
- M1까지: 아무 동작도 바뀌지 않는다(추가만).
- M2까지: 봇전 시작 경로가 사라진다(옛 앱 빌드의 봇 화면은 오류를 보여 준다, 데이터 안전). 혼자 도전은 RPC로 시작되지만 E1 전에는 사진을 낼 수 없다 → E1을 바로 잇는다. Storage 업로드 정책은 사람 대결 행에서 이전과 같은 결과를 낸다(스모크 #26).
- M3: 단언이 실패하면 아무것도 지우지 않고 멈춘다 → 결정 필요 2의 B안 파일로 바꾼다.

---

## 10. 테스트 계획

### 10.1 SQL (`supabase db query --linked -f …`, 끝에서 롤백)

**`supabase/tests/solo_challenge_rules.sql`**(M1 뒤, 순수 함수·제약)
1. `solo_outcome` 전수 표: §3.2의 1~7번 + 경계 — 창 `now = window - 1초`(wait) / `= window`(not_started), 마감 `now = deadline - 1초`(wait) / `= deadline`(deadline_passed·below), meets null + 마감 지남(wait), meets false + count 1 + 마감 전(wait), count 2(below), meets true + 마감 지남(kept), 창이 마감과 같은 5분 이하 도전.
   **유예 칸**: meets false + count 1 + 마감 지남 + `retry = 마감 + 3분`·`now = retry - 1초`(wait) / `now = retry`(below), `retry`가 마감보다 앞인 값을 줘도 마감이 쓰인다(`greatest`), count 2 + 유예 남음(below — 유예는 횟수를 늘리지 않는다), meets null + 유예 지남(wait).
2. 상수: `solo_daily_limit()=2`, `solo_start_window()=5분`, `solo_retry_grace()=5분`, `solo_finish_attempt_limit()=2`, `solo_resubmit_until`의 null·앞·뒤 세 경우.
3. 제약 거부: 혼자 도전에 `opponent_id`·`quality`·`winner_id`·`status in (pending, judging, draw)` 넣기, `finish_count=3`, `start_proof='x'`, 증명 짝 어긋남, **`finish_count=0`인데 `retry_deadline_at` 있음**. **사람 대결 `finished` + `winner_id null`은 여전히 거부.**
4. 권한: 상수·`solo_outcome`·`start_solo_row`·`settle_solo_challenge`·`finalize_solo_challenge`·`settle_due_solo_challenges`·`accept_solo_evidence`를 anon/authenticated가 못 부름(`solo_resubmit_until`만 authenticated 허용, anon 거부), 앱 RPC 넷은 authenticated만.

**`supabase/tests/solo_challenge_flow_smoke.sql`**(E1 뒤) — 2차 리뷰가 적은 함정을 피한다: 거부 단언은 **힌트 코드로만** 판정하고 "행이 남지 않았다"는 서브트랜잭션 롤백 때문에 독립 증거로 쓰지 않는다 / `concat_ws`에는 인자마다 `::text` / stable 함수를 미참조 서브질의에 넣지 않는다 / 전역 정산 함수를 부르므로 오너가 다른 기기로 대결 중일 때 돌리지 않는다. 시각은 행의 `deadline_at`·`start_window_until`·`retry_deadline_at`을 과거로 당겨 만든다(트랜잭션 안 `now()`는 고정이므로).

| # | 키 | 확인 |
|---|---|---|
| 1 | `start_new_*` | 증서로 시작 → `is_solo`·`active`·`opponent null`·제목·기준이 증서 값·`deadline = started + 분`·`window = least(+5분, 마감)`·참가자 1행·증서 소비. **`notification_outbox`·`criteria_cache`·`ai_judgment_jobs` 행 수 불변** |
| 2 | `start_consent_*` | 동의 0행 사용자 → 새 도전·다시 걸기 둘 다 `CONSENT_REQUIRED` |
| 3 | `limit_*` | 새 도전 1 + 다시 걸기 1 → 3번째는 두 RPC 모두 `SOLO_DAILY_LIMIT`. 포기·시작 실패는 반환 안 함, **voided는 반환**, KST 경계, 한도에 걸린 새 도전은 **증서를 소비하지 않음** |
| 4 | `duration_*` | 0·10081 → `SOLO_DURATION_INVALID`, 1·10080 통과 |
| 5 | `start_photo_*` | 창 안 start → `start_proof='photo'`, 잡 0. 두 번째 start → `START_ALREADY_PROVEN`. 창 뒤 start → `START_WINDOW_CLOSED`. 촬영 시각 시작 전 → `CAPTURED_BEFORE_START`, 10분 차 → `CAPTURE_TIME_MISMATCH`, `captured_at null` → 거부 |
| 6 | `finish_in_window_*` | 시작 사진 없이 창 안 finish → `start_proof='finish'`, `finish_count=1`, 잡 1(`min_criteria`, target=나) |
| 7 | `kept_*`(표 1·3) | claim → `record_min_criteria_verdict(true)` → `finished`·`result=kept`·`score +1`·`solo_streak +1`·`wins/losses/draws 불변`·잡 0·`finished` 알림 1행(`is_solo=true`) |
| 8 | `retry_kept_*`(표 2) | 마감까지 넉넉할 때 false → `active` 유지·**`retry_deadline_at` null** → 두 번째 finish(`finish_count=2`, 제출 시각 갱신) → true → kept |
| 9 | `below_*`(표 5·6) | false + false → below. false 1회(유예 없음) + 마감 경과 + `settle_due_solo_challenges()` → below. 세 번째 finish → `SOLO_NO_ATTEMPTS_LEFT` |
| 10 | `judging_lock_*` | 판정 전 두 번째 finish → `SOLO_JUDGING` |
| 11 | `late_verdict_*` | 마감 전 제출, 마감을 지난 뒤 true 기록 → **kept**(마감은 판정을 대신하지 않는다). 같은 상황에서 cron이 먼저 돌아도 `wait`로 건드리지 않음 |
| 11b | `grace_*` | **(a)** 마감을 지난 뒤 첫 false 기록 → `retry_deadline_at = 기록 시각 + 5분`, `retry_deadline_at > deadline_at`, 상태 `active`, cron 실행해도 `active`. 유예 안 두 번째 finish **받아들여짐**(`DEADLINE_PASSED` 아님) → true → **kept +1·streak +1**. **(b)** 같은 유예에서 재제출 없이 유예 마감 경과 → `settle_due_solo_challenges()` → below -1·streak 0. **(c)** 마감 3분 전 첫 false → 유예 부여(기록 + 5분, 마감 뒤). **(d)** 마감 6분 전 첫 false → 유예 없음(null). **(e)** 유예 안에서 두 번째 false → 유예 재부여 없음(값 불변)·below 즉시. **(f)** 유예 중 `kind=start` → `DEADLINE_PASSED`. **(g)** 유예 마감 뒤 finish → `DEADLINE_PASSED`. **(h)** 유예 중 포기 → forfeit. **(i)** 유예 중 하루 계수 불변(행이 늘지 않는다) |
| 12 | `not_started_*`(표 4) | 창 경과 → `settle_my_solo_challenges()` → `not_started -1`, 잡 0, AI 0 |
| 13 | `deadline_passed_*`(표 7) | 시작 증명 + 마감 경과 → `deadline_passed -1` |
| 14 | `void_*`(표 9) | claim + `record_ai_judgment_failure` 4회(시도 사이 `next_attempt_at` 당기기) → `voided`·점수 불변·`solo_streak` 불변·`retry_deadline_at` null·`voided` 알림 1행·하루 계수에서 빠짐 |
| 15 | `forfeit_*`(표 8) | 진행 중 포기 → `forfeit -1`·streak 0·`forfeited_by`·알림 0. 판정 중 포기 → 잡 삭제. 창 경과 뒤 포기 → `SOLO_ALREADY_SETTLED` |
| 16 | `streak_*` | 순서 kept, kept, below, voided, kept → 1, 2, 0, 0, 1. **도전 없이 `settle_due_solo_challenges()` 실행 → 값 불변**(안 한 날) |
| 17 | `floor_*` | 점수 0에서 못 지킴 → 0, `score_delta_applied = 0` |
| 18 | `replay_*` | 끝난 kept/below/voided 출처 → 제목·기준이 **글자 그대로 같음**, `replay_of` 기록, `criteria_checks`·`ai_criteria_calls`·`criteria_cache` 행 수 불변. 진행 중·남의 것·사람 대결·(B안이면) 봇전 출처 → `SOLO_REPLAY_INVALID` |
| 19 | `withdraw_*` | 진행 중 혼자 도전 2 + 사람 대결 1 → 영향 값(`solo_count`·`solo_streak`·`targets`) 확인 → 철회 → 셋 다 종결, 혼자 도전 `forfeit`·streak 0. 그 뒤 다시 걸기 `CONSENT_REQUIRED`, 재동의 후 통과. 끝난 기록은 그대로 |
| 20 | `delete_*` | 탈퇴 → 진행 중 혼자 도전 `cancelled`, 잡 0, `start_photo_path null`, `player_stats` 행 없음 |
| 21 | `reminder_*` | 시작 증명 전 → N6 없음. 증명 후 문턱 지남 → `deadline_soon` 1행. 판정 중 → 없음. 첫 미달 뒤(마감 전) → 1행. **유예 중(마감 뒤) → 새로 쌓이지 않음.** 두 번 돌려도 1행 |
| 22 | `wrong_path_*` | 혼자 도전 id로 `accept_submission` → `SOLO_WRONG_PATH`. 시작 사진 경로로 finish → `SOLO_START_PHOTO_REUSED` |
| 23 | `rls_*` | 다른 사용자 세션에서 `solo_challenges`·혼자 도전 `battles` 0행, `get_player_card(나)`에 `solo_streak` 키 없음 |
| 24 | `bot_gone_*`(M3 뒤) | `to_regclass('public.bot_battle_topics')` null, 봇 함수 `to_regprocedure` 전부 null, `captured_at` `is_nullable='NO'`, cron에 `settle-bot-battles` 없음·`settle-solo-challenges` 있음, (A안) `is_bot` 컬럼 없음 |
| 25 | `human_*` | 사람 대결 속도전·품질전 한 판씩(제출 → 상호 판정 → 불복 → AI 재판정 → 종결) 점수 +3/-1/-3·카운터·`verdict_source`가 봇 이전과 같음 |
| 26 | `storage_policy_*` | 사용자 세션으로 `storage.objects` insert 정책 식을 평가: 사람 대결 마감 전 허용·**마감 뒤 거부(변경 전과 같음)**, 혼자 도전 마감 뒤 유예 없음 거부, 유예 안 허용, 유예 뒤 거부, 남의 혼자 도전 폴더 거부 |

**기존 스모크 회귀**(재정의 함수의 사정권): `mutual_judge_rules.sql`, `mutual_judge_flow_smoke.sql`, `resolve_battle_smoke.sql`, `ai_rejudgment_smoke.sql`, `settle_expired_battles_smoke.sql`, `forfeit_battle_smoke.sql`, `ai_consent_smoke.sql`, `delete_account_smoke.sql`, `notification_events_smoke.sql`, `deadline_reminder_smoke.sql`, `criteria_smoke.sql`, `criteria_cache_smoke.sql`, `join_battle_smoke.sql`. 봇을 기대값에 담은 키가 있으면 그 키만 고친다.

### 10.2 Dart 유닛 (`flutter test`)

| 대상 | 확인 |
|---|---|
| `soloPhaseOf` | §5.4 전 분기(유예 전 `retryAvailable` / 마감 뒤 `retryGrace` / 유예 지남 `settling` 포함) + **SQL `solo_outcome` 표와 같은 입력 표**(같은 칸에서 `wait`↔진행 단계, 결과↔`settling`이 맞는지) |
| `soloResubmitUntil` | 서버 `solo_resubmit_until`과 같은 세 경우 |
| `soloResultTitle`/`soloResultSubtitle` | result 5종 + voided + cancelled |
| `soloStreakLine` | 네 자리 × N=0/1/큰 값. **어떤 문장도 "일"·"매일"을 담지 않는다** |
| `soloDurationQuickPicks` | 오름차순, 1~10080 안, 기본값이 목록에 있다 |
| `canReplay` | finished/voided 혼자 도전만 true, active·사람 대결·남의 것 false |
| 오류 매핑 | `soloStartErrorMessage`·`soloEvidenceErrorMessage`(§4.10 전부, 유예 중 `DEADLINE_PASSED` → `soloErrorGracePassed`, 모르는 코드는 일반 문구) |
| `aiConsentWithdrawLines` | 사람만·혼자만·둘 다·연속 0·대상 5개 초과, 점수 숫자가 종류와 맞음 |
| `notificationLine('finished', {is_solo…})` | 지켰어요/못 지켰어요 + 점수 조각, `is_solo` 없는 행은 기존 그대로 |
| 모델 파싱 | `Battle.isSolo`, `SoloChallenge.fromMap`(`retryDeadlineAt` 포함), `SoloSetup.fromMap`(`retryGraceSeconds` 포함), `PlayerStats.soloStreak`(키 없으면 0) |

### 10.3 Dart 위젯(선택이지만 셋은 넣는다)

- 시작 확인 시트에 **5분 규칙 문장**이 있다(spec 합격선 "시작 전에 보인다"를 테스트로 고정). 다시 걸기 모드에서 제목·기준이 편집 위젯이 아니다.
- 진행 중 `startWindow`에서 `시작 사진 찍기`가 첫 주 버튼이고 갤러리 진입점이 없다.
- `retryGrace`에서 유예 카운트다운과 `다시 찍기`가 보이고, `시작 사진 찍기`는 없다.

### 10.4 Deno (`deno test supabase/functions/_shared/`)

- `schemas_test.ts`: `parseSubmitSoloEvidenceRequest`(kind 누락·잘못된 값 거부), `parseSubmitEvidenceRequest`에 `self_verdict`가 와도 무시/거부(되돌림 확인).
- `evidence_storage_test.ts`: 시작 사진 경로가 참조로 인정되어 거부 시 지워지지 않는다.
- `notification_text_test.ts`: `finished` + `is_solo` 두 갈래, 기존 갈래 불변.
- `errors` 새 코드가 `codeFromHint`를 통과.

### 10.5 자동 테스트가 닿지 않는 자리

실제 카메라·업로드 시간과 5분 창·5분 유예의 체감, Gemini 응답 시간(인라인 판정 40초 안), cron 지연 60초의 체감, 고지 세 자리 문장 일치. **오너 실기기 체크리스트**: 새 도전 한 판(시작 사진 → 마무리 통과), 창 놓치기, 미달 → 재도전, 다시 걸기(마감 바꿔서), 포기, 동의 철회 화면, 하루 2회 소진, 마감 임박 알림 한 통. 유예는 Gemini 실패를 일부러 만들기 어려워 실기기 대신 스모크 11b로 본다.

---

## 11. 합격선 대조

| spec 합격선 | 지켜지는 자리 |
|---|---|
| 상대·봇·`t_bot`·"봇이 제출했어요"가 없다 | 봇 함수·cron·화면·문구 전부 삭제(§0.1), 혼자 도전 화면에 상대 칸이 없다(§5.1) |
| 사진 없는 제출이 없다 | `accept_*` 첫 줄 거부 + `captured_at not null` 복구(§2.6). 스모크 5 |
| 자기 판정 경로가 없다 | 판정 입력은 AI 잡뿐, `p_self_verdict` 제거, `submit_judgment`는 `judging`만(혼자 도전 도달 불가) |
| 결과는 지킴/못 지킴/무효/취소, 서버가 정한다 | `solo_outcome` + `finalize_solo_challenge` + `void_battle` + `delete_account` |
| 한 판 단위 | 행 하나 = 한 판, 묶음 구조 없음. 유예도 같은 판 안의 시각 하나 |
| 사람 대결 불변 | §4.6 봇 이전 정의 기준, 업로드 정책의 혼자 도전 갈래는 `is_solo` 행에만. 스모크 25·26 + 기존 회귀 |
| 마감 1~10080분, 빠른 선택 짧은 값 앞, 시작 순간부터 | 기존 제약, `soloDurationQuickPicks`, `start_solo_row`의 `now()` |
| 시작 창 = least(5분, 마감), 시작 사진 또는 창 안 마무리 | `start_window_until`, `accept_solo_evidence` 8·9. 스모크 5·6 |
| 시작 사진 AI 0회, 마무리로 못 씀 | start 갈래에 잡 없음, `SOLO_START_PHOTO_REUSED`, 별도 저장(§1.5) |
| 창 놓치면 즉시 못 지킴 | cron 1분 + 화면 깨우기. 스모크 12 |
| 마무리 즉시 판정, 같은 질문, 최대 2회 | §1.3 인라인 `runDisputeJudgment`, `finish_count ≤ 2`(유예 안에서도). 스모크 7~10·11b(e) |
| 새 도전 최대 4요청, 다시 걸기 최대 2요청 | 기준 생성 경로 무변경 + 잡 ≤ 2, 다시 걸기 본문에 AI·캐시 없음(§4.3) |
| 무효 = 0점·횟수 반환·연속 그대로 | `void_battle` 무변경 + 계수 `status <> 'voided'` + streak는 finalize에서만. 스모크 14 |
| 다시 걸기: 대상 제한·글자 그대로·캐시 미접촉·합산·동의 | §4.3, 스모크 18·19 |
| 점수 ±1 하한 0, 전적 미혼입 | §3.3, `wins/losses/draws` 미접촉. 스모크 7·17 |
| 연속 지킴: +1, 못 지킴 0, 안 한 날 불변, 무효 불변, 순서, 나만 | §3.3 + `player_stats` RLS. 스모크 16·23 |
| 동의 없이 시작 불가, 철회 = 포기, 확인 화면 | §4.3, §4.5, §5.11. 스모크 2·19 |
| 마감 임박 한 번, 새 kind 없음 | §4.9. 스모크 21 |
| 과거 봇전 기록 보존·점수 불변 | §2.7(0행이면 해당 없음, 아니면 B안) |
| (오너 결정 5) 판정 지연이 재도전 기회를 빼앗지 않는다 | §1.7 유예 — 서버 시각 `retry_deadline_at`, 세 자리 같은 식, 1회 그대로. 스모크 11b·26 |

---

## 결정 필요

**2026-12-01 반영**: 3(이름 "혼자 도전"), 4(동의 고지 §8.1 확정), 6(결과 알림을 문구만 갈라 보냄)은 확정되어 본문에 녹였다. 5(늦은 첫 미달)는 오너가 **유예를 준다**로 정했고 §1.7에 설계했다. 남은 것은 아래 셋이다.

### 1. 2차(`bot-battle-judged`) 마이그레이션 파일 셋의 처리 — Q1 결과 대기

- 원격 이력(§9.1 Q1)에 **없는 파일은 저장소에서 지운다**(권고). 있는 파일은 남긴다.
- 근거: 새 마이그레이션은 어느 상태(없음/A/A+B/A+B+C)에서 시작해도 같은 끝에 닿게 썼으므로(§9.2) 이 결정이 틀려도 끝 상태는 같다. 지우는 이유는 한 번도 실행된 적 없는 B(리뷰 "SQL은 한 줄도 실행되지 않았다")를 돌리자마자 되돌리는 위험을 피하는 것이다.
- 함께 확인: Q5(배포된 `submit-evidence`가 `p_self_verdict`를 보내는가). 어느 쪽이든 **E0(되돌린 Edge를 먼저 배포)**가 안전하므로 순서는 바뀌지 않는다.

### 2. 과거 봇전 행이 0이 아닐 때 — A안(완전 제거) / B안(과거 행 해석용 최소 보존) — Q2~Q4 결과 대기

- **기본 설계는 A안**(Q2·Q3·Q4가 모두 0일 때 — 2026-11-27 실측과 같다): `is_bot`·봇 프로필·`bot_user_id()`·봇 제약·`captured_at` 예외까지 전부 걷어낸다. M3 머리의 단언이 0이 아니면 멈춘다.
- 0이 아니면 **B안**: 종결된 봇전 행과 그 봇 제출 행을 지우지 않고, `is_bot`·봇 프로필·`bot_user_id()`·`battles_bot_opponent_check`·`captured_at` CHECK(새 행 경로 없음)·`get_player_card`의 `BOT_NO_STATS`를 남기며, 앱은 기록 목록에서 읽기 전용으로 보여 준다(§2.7·§5.10). 2차 값(`'self'`/`'deferred'`)이 있으면 그 CHECK도 넓은 채로 남긴다.
- **권고: Q2가 0이면 A안.** 0이 아니면 B안(점수 되돌리지 않음).
- 진행 중 봇전이 있으면 두 안 모두 `cancelled`(0점, 알림 없음)로 닫는다 — 오너 확인이 필요한 데이터 변경이다.

### 7. 재도전 유예 길이 — **5분**으로 설계했다(확인만 받으면 된다)

- 설계는 5분 기준으로 완성돼 있다(§1.7). 상수 함수 `solo_retry_grace()` 한 곳과 화면 숫자(서버 값을 받아 끼운다)만 바꾸면 다른 값으로 갈 수 있다.
- 선택지: **(가) 5분**(시작 증명 창과 같다) / (나) 10분(촬영–수신 대조 10분과 같다, 더 너그럽다) / (다) 마감 길이에 비례(예: 기간의 10%, 최소 5분).
- **권고: (가) 5분.** ① 앱 안의 시간 규칙이 "5분" 하나로 남는다(시작 창과 같은 말) ② R9의 근거("그 자리에 가서 사진 한 장 찍기에 충분하고 미룰 틈은 작다")가 재촬영에도 그대로 맞는다 ③ 유예는 우리 판정 지연의 보상이지 마감 연장이 아니므로 마감 길이에 비례시킬 이유가 없다((다)는 7일 도전에 17시간 유예를 준다). (나)는 촬영–수신 대조 상한과 같아 경계에서 거부가 섞일 수 있다.
- 함께 알고 고를 대가(§1.7 "대가"): 유예가 생겨도 **알림이 가지 않는다**(새 kind가 필요해 범위 밖). 판정이 늦을 때 앱을 떠나 있던 사용자는 유예를 모른 채 지나갈 수 있다 — 판정 지연 화면이 "늦으면 5분을 더 드려요"를 미리 말하는 것으로 덮는다.
