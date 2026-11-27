# bot-battle-judged 설계 — 판정하는 사람을 고르는 연습 대결

## 참고

- spec: `docs/specs/bot-battle-judged/spec.md` (2026-11-26 4차 확정본, `## 결정 필요`가 비어 있다. T1~T19는 전제다)
- 모체: `docs/specs/bot-battle/{spec,design}.md` — `t_bot`, `start_bot_battle`, 정산 경로, 점수·상한, 전적 분리
- 되살아난 절반: `docs/specs/bot-custom-topic/spec.md`(ⓑ의 기준 규칙·증명 불가 허용)
- 판정 입력 구조: `docs/specs/mutual-judge/spec.md`, 캐시의 보안 성질: `docs/specs/criteria-cache/design.md`
- 코드: `supabase/migrations/20261120120000_bot_battle_schema.sql`, `20261120120100_bot_battle_rpc.sql`,
  `20260922120000_judging_window.sql`(판정 순수 함수 4개·`submit_judgment`·`close_expired_judging_windows`),
  `20261029120000_ai_rejudgment.sql`(`resolve_battle`·`ensure_ai_judgment_job`·`void_battle`),
  `supabase/functions/{battle-criteria,submit-evidence,judge-dispute}/index.ts`,
  `lib/features/battle/**`, `lib/core/strings.dart`

> **이 문서가 다루는 것**: spec에 있는 요구의 화면·계약·데이터 흐름과, **이미 원격에 적용·배포된
> `bot-battle`을 고치는 일**의 범위(지우는 것 / 바꾸는 것 / 그대로 두는 것). 구현 순서·커밋 계획은
> plan.md(developer) 몫이다.

---

## 설계 원칙 (전체를 관통하는 7가지)

1. **새 판정 기계를 만들지 않는다.** 두 길의 결론은 전부 기존 사슬
   (`judging_gate` → `min_verdict_effect` → `mutual_speed_outcome` → `finalize_battle`)이 낸다.
   이 변경이 더하는 것은 **판정 입력이 들어오는 자리 두 개**뿐이다.
2. **ⓑ의 판정은 제출의 일부다.** 제출과 판정이 한 트랜잭션이라 **"판정되지 않은 제출"이라는 상태가
   데이터에 존재할 수 없다.** 이것이 T16을 문구가 아니라 구조로 지키는 방법이다(§1.2·§1.5).
3. **봇은 의견을 가진 척하지 않는다.** ⓐ에서 "봇이 불복했다"로 모델링하지 않는다. 봇의 판정 행은
   `min_verdict = 'deferred'`("나는 판정하지 않는다 — 이 제출의 결론은 다른 자리가 정한다") 하나다(§1.3·§1.4).
4. **누가 판정했는지는 데이터가 스스로 말한다.** `battles.bot_judge`(ⓐ/ⓑ)와
   `battle_submissions.verdict_source`(`self`/`ai`/`auto`)가 화면 문구의 유일한 근거다. 앱은 추론하지 않는다.
5. **사람 대결은 한 줄도 달라지지 않는다.** 고치는 모든 함수는 분기를 **더하는** 모양이고, 새 값
   (`'self'`·`'deferred'`·`bot_judge`)은 사람 대결 경로에서 **생길 수 없다.**
6. **ⓑ는 서버 코드에서도 AI를 부를 자리가 없다.** ⓑ 경로에는 `battle-criteria` 호출도,
   `ensure_ai_judgment_job`에 도달하는 식도 없다(§1.4의 조건식이 그것을 증명한다).
7. **쓰이지 않게 된 구조는 남기지 않는다**(T9). 테이블·RPC·컬럼·제약·모델·화면·문구·테스트를
   같은 단계에서 함께 걷어낸다.

---

## CLAUDE.md 도메인 규칙 대조

| 규칙 | 이 설계에서 |
|---|---|
| 대결 유형은 `speed`/`quality` 둘 | 연습은 **`speed` 전용**(유형 선택 없음). 두 길 모두 |
| 판정은 두 단계(1차 상호 판정 → 2차 AI 재판정) | **ⓑ = 1차에 판정자가 나 하나인 갈래**, **ⓐ = 1차가 구조적으로 없고 2차만 있는 갈래**. 새 단계·새 경로를 만들지 않는다(§1) |
| 판정 선택지는 정해진 버튼뿐 | ⓑ는 **통과 / 미달** 둘. 자유 텍스트·점수·부분 승인 없음. T18 확인은 세 번째 선택지가 아니라 같은 선택의 재확인 |
| 판정 창은 제출이 더 바뀔 수 없게 된 뒤 열린다 | 그대로. 연습에서 그 시점은 `t_bot` 또는 마감(모체 §1.5) |
| 판정 기한 24시간, 미판정은 승인으로 간주 | **연습에 적용되지 않는다**(spec "깨뜨리는 것" 2). 기한이 걸리는 경로가 없고, 미판정이 승인이 되는 식이 없다(§1.5) |
| 증거는 앱 카메라 사진만 / 사진 없는 제출은 봇만 | 한 글자도 바뀌지 않는다. ⓑ의 미달도 **사진을 낸 제출**이다 |
| 기준은 AI가 만들고 생성자가 확정, 증명 불가는 차단 | **ⓐ에 그대로**. ⓑ는 사용자가 쓰고 차단이 없다(근거는 "판정자가 나") |
| 속도전 판정·교체 규칙 | 그대로. ⓑ는 **교체할 때마다 다시 묻는다**(교체 = 새 제출 + 새 판정) |
| 상태 전이 7개 | 새 상태 없음. ⓑ는 `judging`을 지나가고 머물지 않으며, ⓐ만 AI를 기다리며 머문다 |
| `draw`/`voided`/`disputed`를 합치지 않는다 | `draw` 두 길 모두 미도달, `voided` **ⓐ만**(T13), `disputed` 미도달 |
| 점수 승 +1 / 그 밖 -1 / 하한 0, 전적 분리 | `bot_outcome_score_delta` **그대로 쓴다**(한 줄도 고치지 않는다) |
| 한도는 기준 생성 10회 하나, 서버가 판단 | ⓐ가 그 한도를 쓴다(T12). 연습 하루 2회는 별개이고 둘 다 서버가 센다 |
| 동의 전에는 기준 생성·대결 생성·참가 차단 | **ⓐ가 그 목록에 들어간다.** ⓑ는 들어가지 않는다 |
| 판정 로직은 DB/Edge, 화면은 표시만 | ⓑ에서 사용자가 누르는 것은 **판정 입력**이고 승패는 `resolve_battle`이 정한다 |
| 이름은 별명(`display_name`) | 봇 이름 `연습 봇` 그대로. `set_nickname`과 무관 |
| 탈퇴는 묘비, 미종결 대결은 `cancelled` | 그대로(ⓑ6·ⓐ8) |

---

## 0. 지우는 것 / 바꾸는 것 / 그대로 두는 것 (전수표)

**이 기능은 이미 원격에 적용되고 배포돼 있다.** 그래서 설계의 첫 장은 신규 설계가 아니라 **차이표**다.

### 0.1 지우는 것 (T9 — 되돌릴 수 없는 단계로 따로 뗀다)

| 자리 | 조치 |
|---|---|
| `public.bot_battle_topics` 테이블 + 8행 + RLS | **drop table** |
| `public.list_bot_battle_topics()` | **drop function** |
| `public.start_bot_battle(uuid)` | **drop function**(새 두 함수가 대신한다) |
| `battles.bot_topic_id` 컬럼 + FK | **drop column**(FK가 함께 사라진다) |
| `battles_bot_topic_pair_check` 제약 | **drop constraint**(→ `battles_bot_judge_pair_check`로 대체) |
| `battles_bot_active_idx` / `battles_bot_creator_started_idx` | **그대로 둔다**(둘 다 `bot_topic_id`를 쓰지 않고 새 정산·계수가 그대로 탄다) |
| `lib/features/battle/data/bot_battle_topic.dart` | **파일 삭제**(모델 2개) |
| `lib/features/battle/presentation/bot_battle_topics_screen.dart` | **파일 삭제**(§5.2의 새 화면이 대신한다) |
| `botBattleTopicsProvider` | **삭제**(→ `botBattleSetupProvider`) |
| `BattleRepository.listBotBattleTopics` / `startBotBattle(topicId)` | **삭제**(→ §4.2의 셋) |
| `Battle.botTopicId` 필드와 파싱 | **삭제** |
| 문구 `botBattleTopicsTitle`·`botBattleTopicsIntro`·`botBattleTopicsEmpty`·`botBattleLoadTopicsFailed`·`botBattleStart`·`botBattleErrorTopicInvalid` | **삭제**(§7) |
| 문구 `botBattleNoJudgment`·`botBattleAutoApproved` | **삭제**(T1·자동 승인 폐기로 거짓이 된다) |
| `BattleDetail.wasMySubmissionAutoApproved` | **삭제**(→ `myVerdictSource` 기반 줄, §5.8) |
| 테스트: `bot_battle_flow_smoke.sql`의 주제·`start_bot_battle(topic)`·자동 승인(`judgment_*`) 섹션 | **고쳐 쓴다**(§10) |

### 0.2 바꾸는 것

| 자리 | 지금 → 이 변경 뒤 | 절 |
|---|---|---|
| `battles` 스키마 | `bot_topic_id` → **`bot_judge`**(`'ai'`/`'self'`/`'auto'`) | §2.2 |
| `battle_submissions.verdict_source` 허용값 | `opponent/auto/ai` → **+`self`** | §2.3 |
| `battle_judgments.min_verdict` 허용값 | `approve/reject` → **+`deferred`** | §2.4 |
| `bot_daily_battles_used` | 3회 기준·상태 무시 → **2회 상한 함수 분리 + `voided` 제외** | §2.5 |
| `accept_submission` | 4인자 → **5인자**(`p_self_verdict boolean default null`) | §4.4 |
| `open_judging_window`의 봇 분기 | 자동 승인 2행 → **승인 1행 + `deferred` 1행, 사용자 제출 결론은 건드리지 않는다** | §4.5 |
| `resolve_battle` | 잡 생성 조건에 **ⓐ의 촉발 사건 한 줄** 추가 | §1.4 |
| `submit_judgment` | **연습 대결 거부 한 블록** 추가(벽을 두 겹으로) | §4.5 |
| `withdraw_ai_consent` / `get_consent_withdrawal_impact` | `and not is_bot` → **`and (not is_bot or bot_judge = 'ai')`** + 대상 제목 반환 | §4.5·§8 |
| `submit-evidence` Edge | 본문에 `self_verdict` 통과 + 5번째 인자 전달 → **재배포 1회** | §4.7 |
| 화면 | 주제 카드 목록 → **제목 입력 + 판정자 선택**, 제출 자리에 **ⓑ 판정 + 통과 확인** | §5 |
| 문구 | "하루 3번" 세 자리 + 동의 고지 네 자리 + 결과 문구 | §7·§8 |

### 0.3 그대로 두는 것 (한 줄도 고치지 않는다)

`judging_gate`, `min_verdict_effect`, `mutual_speed_outcome`, `mutual_quality_outcome`,
`outcome_score_delta`, **`bot_outcome_score_delta`**, `finalize_battle`, `enqueue_notification`,
`get_player_card`, `settle_bot_battle`, `settle_due_bot_battles`, `settle_my_bot_battles`,
`settle_expired_battles`, `close_expired_judging_windows`, `void_battle`, `forfeit_battle`,
`delete_account`, `create_battle`, `join_battle`, `begin_criteria_call`·`finish_criteria_call`·
`fail_criteria_call`·`issue_cached_criteria_check`·`lookup_criteria_cache`·`put_criteria_cache`,
`claim_ai_judgment`·`record_min_criteria_verdict`·`fail_ai_judgment`·`dispatch_ai_judgments`,
cron 5개(주기·명령 모두), Edge `battle-criteria`·`judge-dispute`·`send-notifications`,
`_shared/prompts.ts`·`notification_text.ts`, 개인 투두·홈 위젯·알림함·별명.

> **알림이 하나도 늘지 않는 이유**: ⓐ7의 무효는 `void_battle`이 이미 보내는 `voided` kind를 쓰고,
> 종결은 `finished`를 쓴다. 봇 수신분은 `enqueue_notification`의 봇 가드가 조용히 버린다.
> **N4'(`judge_turn`)는 두 길 모두 적재되지 않는다** — ⓑ는 묻는 자리가 제출 화면이고, ⓐ는
> `open_judging_window`의 봇 분기가 그 적재 앞에서 `return`한다(지금 코드 그대로).

---

## 1. 핵심 설계 결정 — 판정 입력을 어디에 담는가

### 1.1 기존 사슬의 어디에 두 길이 들어가는가

속도전 결론은 **제출 하나당 `min_verdict_effect(제출했는가, 그 제출을 판정하는 사람의 min_verdict, meets_criteria)`**
한 번으로 환원된다. 연습 대결에서 `creator = 사용자`, `opponent = 봇`은 제약
(`battles_bot_opponent_check`)이 보장하므로, 판정 입력이 필요한 칸은 **두 개**다.

| 칸 | 누가 판정하나 | 어떻게 채우나 |
|---|---|---|
| **봇의 제출**(사진 없음) | 아무도. 봇의 완료는 판정 대상이 아니다(spec "깨뜨리는 것" 4) | `open_judging_window`가 **사용자 이름으로 자동 승인 1행**(`approve`, `auto=true`) — 모체 그대로 |
| **사용자의 제출** | **ⓑ 나 / ⓐ AI** | 봇 이름으로 **`deferred` 1행**(`auto=true`) + **결론은 제출 행에**(`meets_criteria`, `verdict_source`) |

`min_verdict_effect`는 `approve`가 아닌 **모든 non-null 값에서 `meets_criteria`를 본다.** 그래서
`'deferred'`는 그 순수 함수를 **한 줄도 고치지 않고** 다음을 얻는다.

| 상황 | `min_verdict` | `meets_criteria` | effect | 결과 |
|---|---|---|---|---|
| ⓑ 통과 | `deferred` | `true`(`self`) | `pass` | 유효한 완료 |
| ⓑ 미달 | `deferred` | `false`(`self`) | `fail` | 유효한 완료 없음 |
| ⓐ 판정 전 | `deferred` | `null` | `pending` | `judging` 유지 + 재판정 잡 |
| ⓐ 통과 | `deferred` | `true`(`ai`) | `pass` | 유효한 완료 |
| ⓐ 미달 | `deferred` | `false`(`ai`) | `fail` | 유효한 완료 없음 |
| 미제출 | 행 없음 | — | `none` | 유효한 완료 없음 |

### 1.2 ⓑ: 판정은 제출의 **인자**다 (T16이 구조로 지켜지는 방식)

**선택지는 둘이었다.**

| 안 | 내용 | 판단 |
|---|---|---|
| **(1) 제출 RPC가 판정을 함께 받는다** | `accept_submission(..., p_self_verdict)` 한 트랜잭션 | **고른다.** "판정되지 않은 제출"이 **데이터에 존재할 수 없다** → spec이 (i)을 고른 근거("미판정 구멍이 구조적으로 생기지 않는다")가 문구가 아니라 제약이 된다 |
| (2) 제출 뒤 별도 RPC로 판정을 보낸다 | `submit_bot_self_verdict(battle_id, passed)` | 기각. 두 호출 사이에 **미판정 제출이 실제로 존재**하고, 그 상태의 처리를 새로 정해야 한다(= spec이 닫은 (ii)의 문제가 작게 돌아온다) |

**(1)이 흐름에 주는 모양**(§5.5와 짝):

```
카메라 촬영(사진은 아직 기기 안)
  → 판정 자리: [내 사진 + 기준 전문] "이 사진이 기준을 통과했나요?" → 통과 / 미달
      · 미달 → 그대로 업로드·제출(판정 = 미달)         ← 확인 없음(T18)
      · 통과 → 확인 한 겹(기준 + 사진 다시 보며)        ← T18
                 · 물러나기 → 판정 자리로. 아직 아무것도 올라가지 않았다
                 · 확인     → 업로드 → 제출(판정 = 통과)
```

- **사진은 판정을 마친 뒤에 올라간다.** 그래서 물러나면 서버에도 Storage에도 아무 흔적이 없고,
  spec이 말한 "판정하지 않고 떠나면 유효한 완료가 아니다(ⓑ1과 같다)"가 **글자 그대로 참**이 된다
  (제출 자체가 없다).
- **미달도 제출이다.** T17의 "교체하면 제출 시각이 갱신된다"와 ⓑ4("미달 그대로 끝")가 성립하려면
  미달 사진이 제출 행으로 남아야 한다. 그래서 미달도 업로드·접수하고 `meets_criteria = false`로 적는다.
- **제출 시각은 판정을 끝낸 순간의 서버 시각이다.** 고민한 시간은 내 시간에서 나간다 — 승부 기준
  시각이 언제나 서버 시각이라는 규칙 그대로이고, "빨리 찍어 시각을 선점하고 나중에 판정한다"가
  성립하지 않는다.
- 부수 효과 하나: 10분 대결에서는 **촬영–수신 10분 대조(`CAPTURE_TIME_MISMATCH`)가 사실상 걸리지
  않는다.** 10분을 넘기면 그 전에 마감(`DEADLINE_PASSED`)이 온다. 두 가드는 **그대로 두고**(사람
  대결과 공유), 화면 문구는 마감 쪽을 먼저 말한다.

### 1.3 ⓐ: 2차의 입구가 하나 더 — 봇을 "불복"으로 모델링하지 않는 방법

지금 코드에서 AI 재판정 잡을 만드는 유일한 지점은 `resolve_battle`이고 조건은
`상대의 min_verdict = 'reject' and 내 meets_criteria is null`이다. 여기에 **봇 이름으로 `reject`를
적으면** 잡이 공짜로 생긴다 — 그러나 spec이 그 모델링을 금지했다("봇은 의견을 가진 척하지 않는다",
"거짓 불복은 이득이 되지 않게"라는 장치의 뜻과 섞인다).

그래서 **촉발 사건을 조항 그대로 적는다**: *"판정 창이 열렸고, 판정할 상대가 없고, 판정자가 AI다."*

```
-- resolve_battle (a = creator = 연습에서는 사용자)
if v_a_sub.id is not null and v_a_sub.meets_criteria is null
   and (v_opponent_judgment.min_verdict = 'reject'                                  -- 사람 대결: 상대의 불복
        or (v_opponent_judgment.min_verdict = 'deferred' and v_battle.bot_judge = 'ai'))  -- ⓐ: 판정자가 AI
then
  perform public.ensure_ai_judgment_job(p_battle_id, 'min_criteria', v_battle.creator_id);
end if;
```

- **b쪽(상대) 조건은 고치지 않는다.** 연습에서 b는 언제나 봇이고 봇의 제출은 사용자의 자동 승인
  (`approve`)으로 결론이 나므로 `deferred`가 b쪽에 올 수 없다(제약이 보장).
- **잡을 만드는 지점이 여전히 하나다.** `open_judging_window`에서 직접 `ensure_ai_judgment_job`을
  부르는 안은 기각했다 — 그러면 잡이 어떤 이유로든 사라졌을 때 **다시 만들 사람이 없어** ⓐ가
  `judging`에 영구히 갇힌다(`close_expired_judging_windows`도 `resolve_battle`만 부른다).
- **ⓑ에서는 이 식이 거짓이다**(`bot_judge = 'self'`). 즉 **ⓑ 경로에 잡이 생길 식이 코드에 없다** —
  이것이 "ⓑ의 Gemini 요청 0회"를 서버 코드 한 줄로 증명하는 자리다.
- `judge-dispute`·`claim_ai_judgment`·`record_min_criteria_verdict`·프롬프트는 **손대지 않는다.**
  묻는 질문과 실패 처리, 최종성이 사람 대결과 글자 그대로 같다(합격선).

### 1.4 `'deferred'`가 사람 대결에 번지지 않는 보증

1. `submit_judgment`는 `p_min_verdict not in ('approve','reject')`를 지금도 거부한다 — 사용자가
   `deferred`를 넣을 수 없다.
2. `close_expired_judging_windows`는 `approve`만 쓴다.
3. `deferred` 행을 쓰는 자리는 **`open_judging_window`의 `is_bot` 분기 한 곳**이다.
4. `resolve_battle`의 새 조건은 `bot_judge = 'ai'`를 함께 요구하고, `bot_judge`는 `is_bot`일 때만
   non-null이다(제약).

### 1.5 "판정하지 않은 제출"이 존재할 수 없다는 증명 + 방어선

- **증명**: ⓑ 대결의 사용자 제출 행이 생기는 경로는 `accept_submission` 하나이고, 그 함수는
  `bot_judge = 'self'`일 때 `p_self_verdict is null`을 **예외로 막는다**(§4.4). 같은 문장에서
  `meets_criteria`를 함께 쓰므로 null인 ⓑ 사용자 제출 행은 만들어질 수 없다.
- **방어선**(도달 불가인 줄 알지만 둔다): `open_judging_window`의 봇 분기에서 `bot_judge = 'self'`인데
  사용자 제출의 `meets_criteria`가 null이면 **`false`로 적고 종결로 보낸다.** 근거는 조항 자신이다 —
  "판정하지 않은 사진은 유효한 완료가 아니다". 이 한 블록이 없으면 그 행은 영원히 `pending`이라
  대결이 `judging`에 갇힌다(ⓑ에는 AI도 24시간 기한도 없으므로 꺼내 줄 장치가 없다).
- **"미판정은 승인으로 간주"는 연습에 적용될 자리가 없다.** 그 조항을 구현한 코드는
  `close_expired_judging_windows`뿐이고, 그 함수는 **이미 있는 판정 행을 건드리지 않는다**
  (`on conflict do nothing` → `if found`). 연습 대결은 `open_judging_window`가 같은 트랜잭션에서
  두 행을 모두 채우므로 그 함수가 바꿀 것이 없다. 사람 대결 동작은 그대로다.

### 1.6 T18(통과 확인)이 보장하는 것과 보장하지 못하는 것

- **서버는 확인을 검증할 수 없다.** 확인은 앱 안의 한 겹이고, 서버에 도착하는 것은
  `self_verdict = true` 한 값이다. 그래서 "확인 없이 통과가 기록되지 않는다"는 **앱의 구조로만**
  지켜진다 — 제출을 부르는 코드 경로가 **확인 단계 하나**뿐이게 만든다(§5.6).
- 그 구조를 테스트가 고정할 수 있게, ⓑ의 단계 전이를 **순수 함수/enum으로 꺼낸다**
  (`BotSelfJudgeStep`, §5.5). 위젯 테스트는 "통과를 눌러도 제출이 일어나지 않고 확인에서 물러나면
  단계가 되돌아간다"를 그 enum으로 검사한다.
- **확인 자리의 내용이 이 장치의 수명이다**(spec 트레이드오프). 그래서 §5.6은 기준 문장과 내 사진을
  **그 자리에 함께** 두고, "정말요?"류 문장을 금지한다.

---

## 2. 데이터 모델

### 2.1 사용자가 쓴 제목·기준이 들어가는 자리 — **새 테이블은 없다**

| 값 | 어디에 | 근거 |
|---|---|---|
| 제목 | `battles.title` | 사람 대결과 **같은 칸**. 과거 연습 기록도 이미 여기에 제목을 복사해 두었다(T9) |
| 기준(ⓑ 사용자 글 / ⓐ AI 원본·수정본) | `battles.min_criteria` | 같은 칸. `is_criteria_list`(1~5줄·줄당 100자)가 양쪽을 함께 검사한다 |
| 우열 기준 | 없음(`null`) | `speed` 전용. `battles_superiority_by_type`이 강제한다 |
| ⓑ 기준을 비웠을 때의 한 줄 | `bot_self_criteria_default()`가 돌려주는 jsonb를 **`min_criteria`에 복사** | 기준이 **언제나 1줄 이상**이라 화면에 "기준 없음" 분기가 생기지 않는다(spec) |

**ⓑ의 제목·기준은 `criteria_checks`·`ai_criteria_calls`·`criteria_cache`에 행을 남기지 않는다.**
그 세 테이블에 쓰는 함수는 Edge `battle-criteria`만 부르고, ⓑ 경로는 그 함수를 호출하지 않는다.

### 2.2 `battles.bot_judge` — ⓐ/ⓑ를 가르는 값

```sql
alter table public.battles drop constraint battles_bot_topic_pair_check;
alter table public.battles drop column bot_topic_id;          -- FK가 함께 사라진다
alter table public.battles add column bot_judge text;
update public.battles set bot_judge = 'auto' where is_bot and bot_judge is null;   -- 과거 기록(§2.7)
alter table public.battles
  add constraint battles_bot_judge_check
    check (bot_judge is null or bot_judge in ('ai', 'self', 'auto')),
  add constraint battles_bot_judge_pair_check
    check ((bot_judge is not null) = is_bot);
```

- **`t_bot`처럼 숨길 값이 아니다.** 사용자가 **직접 고른 값**이고, spec은 오히려 "시작 뒤 화면에서
  누가 판정했는지가 보인다"를 요구한다. 그래서 `battles` 행에 두고 참가자가 읽게 한다
  (`t_bot`은 반대 이유로 봇의 제출 행에 있다 — 모체 §1.4).
- **`pair_check`가 옛 `bot_topic_pair_check`의 일을 그대로 한다**: 판정자 없는 연습도, 판정자가
  붙은 사람 대결도 없다. `battles_bot_speed_only_check`·`battles_bot_opponent_check`는 그대로 둔다.
- **시작 뒤에 바꿀 수 없다**: 이 컬럼을 update하는 함수를 만들지 않는다(쓰는 자리는 두 start RPC의
  insert뿐이다).

### 2.3 `battle_submissions.verdict_source = 'self'`

```sql
alter table public.battle_submissions drop constraint battle_submissions_verdict_source_check;
alter table public.battle_submissions
  add constraint battle_submissions_verdict_source_check
    check (verdict_source in ('opponent', 'auto', 'ai', 'self'));
```

| 값 | 뜻 | 쓰는 자리 |
|---|---|---|
| `opponent` | 상대가 승인 | `submit_judgment` |
| `auto` | 판정 기한 경과 자동 승인 + **봇의 제출이 판정 없이 유효한 완료임** | `close_expired_judging_windows`, `open_judging_window`(봇 행만) |
| `ai` | AI 재판정 | `record_min_criteria_verdict` (ⓐ가 그대로 쓴다) |
| **`self`** | **내가 내 증거를 판정했다**(ⓑ) | `accept_submission`(+§1.5의 방어선) |

`reason`은 ⓑ에서 **언제나 null**이다(자유 텍스트 사유를 만들지 않는다). ⓐ는 AI 사유가 들어가
기존 자리에 그대로 보인다.

### 2.4 `battle_judgments.min_verdict = 'deferred'`

```sql
alter table public.battle_judgments drop constraint battle_judgments_min_verdict_check;
alter table public.battle_judgments
  add constraint battle_judgments_min_verdict_check
    check (min_verdict in ('approve', 'reject', 'deferred'));
```

주석에 적을 뜻: **"이 판정자는 판정하지 않는다 — 이 제출의 결론은 다른 자리(AI 또는 제출자 본인)가
정한다. 연습 대결의 봇 행에만 쓰이고, `submit_judgment`는 이 값을 받지 않는다."**
`auto = true`로 쓴다(서버가 채운 행이다). `battle_participants.has_judged`도 함께 true로 둔다 —
"봇의 판정 입력이 끝났다(넘겼다)"가 사실이고, false로 두면 진행 표시가 "상대 판정 기다리는 중"
이라는 **거짓**을 말한다.

### 2.5 하루 2회 — 원장을 만들지 않고 `battles`를 센다

```sql
create function public.bot_daily_battle_limit() returns integer
language sql immutable as $$ select 2 $$;        -- 상한의 유일한 출처

create or replace function public.bot_daily_battles_used(p_user_id uuid) returns integer
language sql stable set search_path = public as $$
  select count(*)::integer from public.battles
  where is_bot and creator_id = p_user_id
    and status <> 'voided'                       -- T13: 무효는 그날의 횟수를 돌려준다
    and started_at >= (((now() at time zone 'Asia/Seoul')::date)::timestamp at time zone 'Asia/Seoul')
$$;
```

| 항목 | 값 | 근거 |
|---|---|---|
| 상한 | **2**(두 길 **합쳐서**) | T11. 리터럴 3이 박혀 있던 두 자리(`start_bot_battle`·`list_bot_battle_topics`)가 사라지고 **상한의 출처가 함수 하나**가 된다 |
| 경계 | KST 자정(기준 생성 10회와 같은 식) | 사용자에게 자정이 두 개면 안 된다 |
| 포기 | **돌려주지 않는다** | 모체 그대로("마음에 안 들면 포기하고 다시"가 무한이 된다) |
| `voided`(ⓐ7) | **돌려준다** | T13. 사용자 잘못이 아니다. `status <> 'voided'` 한 조건이 전부다(원장이 없어 "반환" 코드가 따로 없다) |
| `cancelled`(탈퇴) | 논의 대상 아님 | 돌려받을 사용자가 없다 |
| 동시 호출 | `pg_advisory_xact_lock(hashtext('bot_battle:' || uid))` 그대로 | 두 start RPC가 **같은 키**를 쓴다(합쳐서 2회이므로 같은 키여야 한다) |

### 2.6 과거 기록 (2026-11-20 ~ 이 변경 전)

| 무엇 | 어떻게 |
|---|---|
| 제목 | **안전하다.** `battles.title`에 복사돼 있다(T9, 메인 세션 확인) |
| 승/패·점수 | **그대로 둔다.** 점수표가 안 바뀌므로 기록의 뜻도 안 바뀐다 |
| `bot_judge` | **`'auto'`로 백필**한다 — 그 판들은 실제로 "판정 없이 자동 승인"됐다. 거짓 값(`self`/`ai`)을 넣지 않는다 |
| 판정자 줄(§5.8) | `'auto'`에는 **아무 줄도 그리지 않는다**(폐기된 `botBattleAutoApproved`를 되살리지 않는다). 사진·시각·결과는 그대로 보인다 |
| 코드가 `'auto'`를 쓰는 자리 | **없다.** 두 start RPC는 `'ai'`/`'self'`만 쓴다. 앱은 표시에서만 분기한다 |

> 대안으로 `pair_check`를 `not valid`로 걸어 과거 행을 검사에서 빼는 길이 있다. **고르지 않았다** —
> 검증되지 않은 제약이 남고, 과거 행이 "판정자를 말할 수 없는 행"으로 영구히 남는다.

### 2.7 건드리지 않는 것

`player_stats`(칸을 더하지 않는다 — 전적 분리는 `finalize_battle`의 세 줄이 이미 한다),
`criteria_checks`·`ai_criteria_calls`·`criteria_cache`(ⓐ는 사람 대결과 **같은 모양으로** 쓰고
ⓑ는 닿지 않는다), `ai_judgment_jobs`(ⓐ가 그대로 쓴다), `notification_outbox`(kind 불변),
`battle_participants`(컬럼 불변), Storage 정책 4개, `battles_status_check`.

---

## 3. 상태 전이와 승부 — spec의 두 표를 서버 값으로 환원

### 3.1 전이

```
                     ┌─ ⓑ: 같은 트랜잭션에서 resolve → finished
active ──(t_bot 또는 마감)──> judging ─┤
  │                                   └─ ⓐ: 잡 생성 → (AI 1회) → finished | voided
  ├─ 포기 ──> finished(봇 승, forfeited_by=나)
  └─ 탈퇴 ──> cancelled
```

- `pending`은 두 길 모두 **거치지 않는다**(`cancel_battle`이 적용될 자리가 없다).
- **`judging`에 머무는 유일한 경우가 ⓐ의 AI 대기**다. 기간이 10분이고 cron이 1분이므로 체감 대기는
  수십 초~수 분이다. `judge_deadline_at`(24시간)은 두 길 모두 **한 번도 걸리지 않는다**(§1.5).
- `draw`: 두 길 모두 미도달(`t_bot < deadline_at` 불변식 + 봇의 완료는 언제나 유효).
- `voided`: **ⓐ만**(`fail_ai_judgment`의 4회 소진 → `void_battle`). `voided` 알림 kind는 이미 있다.
- `disputed`: 미도달(불복·재심 버튼이 없다).

### 3.2 ⓑ 승부표 → 서버 값

| # | 입력 | 봇 판정 행 | 내 제출 행 | effect(a/b) | status·winner | outcome | delta | AI |
|---|---|---|---|---|---|---|---|---|
| ⓑ1 | 미제출 | 없음 | 없음 | none/pass | finished·봇 | `loss` | -1 | 0 |
| ⓑ2 | 통과 + `t_bot` 전 | `deferred` | `true`/`self` | pass/pass, 내 시각이 이르다 | finished·나 | `win` | +1 | 0 |
| ⓑ3 | 통과 + `t_bot` 뒤 | `deferred` | `true`/`self` | pass/pass, 봇이 이르다 | finished·봇 | `completed_loss` | -1 | 0 |
| ⓑ4 | 미달 | `deferred` | `false`/`self` | fail/pass | finished·봇 | `loss` | -1 | 0 |
| ⓑ5 | 포기 | — | 있을 수도 | — | finished·봇 | `forfeit` | -1 | 0 |
| ⓑ6 | 탈퇴 | — | — | — | cancelled | null | 0 | 0 |

**ⓑ1과 ⓑ4는 `outcome`이 같다**(`loss`, -1). 둘을 가르는 것은 **내 제출 행의 존재와
`meets_criteria`**이고, 그것으로 화면 문구가 갈린다(§5.8) — "사진을 내지 않아 졌다"와
"기준을 통과하지 못해 졌다"는 다른 사실이다.

### 3.3 ⓐ 승부표 → 서버 값

| # | 입력 | AI | 내 제출 행 | status·winner | outcome | delta | 판정 호출 |
|---|---|---|---|---|---|---|---|
| ⓐ1 | 미제출 | 안 부른다 | 없음 | finished·봇 | `loss` | -1 | 0 |
| ⓐ2 | 통과 + `t_bot` 전 | 1회 | `true`/`ai` | finished·나 | `win` | +1 | 1 |
| ⓐ3 | 미달 + `t_bot` 전 | 1회 | `false`/`ai` | finished·봇 | `loss` | -1 | 1 |
| ⓐ4 | 통과 + `t_bot` 뒤 | 1회 | `true`/`ai` | finished·봇 | `completed_loss` | -1 | 1 |
| ⓐ5 | 미달 + `t_bot` 뒤 | 1회 | `false`/`ai` | finished·봇 | `loss` | -1 | 1 |
| ⓐ6 | 포기 | 안 부른다 | 있을 수도 | finished·봇 | `forfeit` | -1 | 0 |
| ⓐ7 | 재시도까지 실패 | 1+재시도 | `null` | **voided** | null | 0 | 1+ |
| ⓐ8 | 탈퇴 | — | — | cancelled | null | 0 | 0 |

- **판정 호출이 1판 1회를 넘지 않는 이유**: 잡은 `ensure_ai_judgment_job`(멱등, `on conflict do
  nothing`)으로 하나만 생기고, 그 시점에 교체는 이미 잠겨 있다(`t_bot` 경과 또는 마감). 사진을 몇 번
  교체해도 판정 전이므로 호출이 늘지 않는다.
- **ⓐ 판정 대기 중 포기를 막지 않는다.** 모체의 `forfeit_battle` 봇 분기(먼저 정산 →
  `BOT_ALREADY_SETTLED`)는 `status = 'active'`인 어긋남 구간을 겨냥한 것이고, `judging`에서는 **결과가
  아직 정해지지 않았으므로** 포기가 확정된 승리를 덮는 일이 없다(그때 비교는 +1 대 -1이 아니라
  "아직 모름" 대 -1이다). `forfeit_battle`은 그대로 두고, 포기 시 `delete from ai_judgment_jobs`가
  이미 진행 중 잡을 지운다.

---

## 4. API 계약

### 4.1 공통 규칙 (CLAUDE.md 코딩 규칙 그대로)

- 앱이 부르는 RPC: `security definer set search_path = public`, 첫 줄
  `if auth.uid() is null then raise exception '로그인이 필요합니다.'`,
  `revoke execute … from public, anon` + `grant execute … to authenticated`.
- Edge 전용 함수: 로그인 가드를 두지 **않고**(service 롤에 uid가 없다) 주석에 그 예외의 이유를 적고
  `revoke … from public, anon, authenticated` + `grant … to service_role`.
- 내부 전용: `security invoker` + EXECUTE 전부 회수.
- 참가자 검사는 `is distinct from` 두 개.
- 오류는 `raise exception using message = '<한국어>', hint = '<CODE>'`.
- **드롭·재생성한 함수는 GRANT가 함께 사라진다** → 같은 파일에서 revoke/grant를 다시 쓴다
  (§4.4의 `accept_submission`이 그 경우다).

### 4.2 새 함수

| 함수 | 파라미터 | 반환 | 호출자 | 권한 |
|---|---|---|---|---|
| `bot_daily_battle_limit()` | — | `integer`(2) | 아래 셋 | 전부 회수 |
| `bot_self_criteria_default()` | — | `jsonb`(1줄 배열) | `start_bot_battle_self`, `get_bot_battle_setup` | 전부 회수 |
| `get_bot_battle_setup()` | — | `jsonb` `{daily_limit, daily_left, default_criteria}` | 앱(시작 화면) | authenticated |
| `start_bot_battle_self(p_title text, p_min_criteria jsonb)` | 제목 필수, 기준은 `null`/`[]` 허용 | `uuid` | 앱 | authenticated |
| `start_bot_battle_ai(p_check_id uuid)` | 기준 증서 | `uuid` | 앱 | authenticated |
| `start_bot_battle_row(p_user uuid, p_title text, p_min_criteria jsonb, p_judge text)` | — | `uuid` | 위 두 RPC **만** | 전부 회수(내부 전용, `security invoker`) |

**드롭**: `list_bot_battle_topics()`, `start_bot_battle(uuid)`.

> `get_bot_battle_setup`이 기본 기준 문장을 함께 내주는 이유: 그 문장은 **서버 규칙**이고
> (판정 기준으로 쓰인다), 앱이 같은 문장을 또 들고 있으면 두 자리가 어긋난다. 화면은 받은 값을
> 입력 칸 아래에 그대로 보여 준다. `get_my_limits`는 **고치지 않는다**(동의 여부와 기준 생성 한도의
> 자리이고, 시작 화면은 두 RPC를 함께 읽는다 — §5.2).

### 4.3 두 start RPC의 본문

**공통 몸통 `start_bot_battle_row`**
1. `pg_advisory_xact_lock(hashtext('bot_battle:' || p_user::text))`.
2. `bot_daily_battles_used(p_user) >= bot_daily_battle_limit()` → `BOT_DAILY_LIMIT`.
3. 제목 검사: `length(btrim(p_title)) between 1 and 60` 아니면 `BOT_TITLE_INVALID`.
4. 기준 검사: `is_criteria_list(p_min_criteria)` 아니면 `BOT_CRITERIA_INVALID`.
5. `insert into battles (type, status, title, creator_id, opponent_id, started_at, deadline_at,
   duration_minutes, min_criteria, superiority_criteria, is_bot, bot_judge)
   values ('speed','active', btrim(p_title), p_user, bot_user_id(), now(), now() + interval '10 minutes',
   10, p_min_criteria, null, true, p_judge)`.
6. 봇 참가자 행 insert.
7. `t_bot` 계산 — **모체 §4의 식 그대로**(기간의 50~85% 균등, 초 단위 내림,
   `least(…, deadline - 1s)`). 10분 고정이므로 실제 구간은 **300~510초**다.
8. 봇 제출 행 insert(`object_path`·`captured_at` null, `submitted_at = t_bot`).
9. battle id 반환. **알림 없음(N1 없음), 캐시 접촉 없음.**

**`start_bot_battle_self(p_title, p_min_criteria)`**
- 로그인 가드 → **동의 검사 없음**(T10-b) → 기준 정리: `null`/빈 배열/공백만 있는 줄을 걸러
  비면 `bot_self_criteria_default()`로 대체 → `start_bot_battle_row(…, 'self')`.
- **AI 호출·10회 한도·캐시 접촉이 없다.** 이 함수 본문에 그 세 계열 함수 이름이 하나도 없다는 것이
  합격선의 코드상 근거다.

**`start_bot_battle_ai(p_check_id)`**
- 로그인 가드 → **동의 검사**(`perform 1 from ai_consents …` 없으면 `CONSENT_REQUIRED`) →
  증서 조회(`criteria_checks where id = p_check_id and user_id = auth.uid() for update`) →
  `create_battle`과 **같은 거부 조건**(없음/`not provable`/`consumed_at is not null`/24시간 경과/
  `battle_id is not null`) + **`type <> 'speed'`**면 `CHECK_INVALID` →
  `start_bot_battle_row(v_check.title, v_check.min_criteria, 'ai')` →
  `update criteria_checks set consumed_at = now()`.
- **순서가 중요하다**: 하루 2회 검사(공통 몸통 2번)가 증서 소비보다 **앞**이다. 한도에 걸리면 증서가
  살아 있어 자정 뒤에 쓸 수 있다(24시간 유효).

### 4.4 `accept_submission` — 다섯 번째 인자

```sql
drop function public.accept_submission(uuid, uuid, text, timestamptz);
create function public.accept_submission(
  p_user_id uuid, p_battle_id uuid, p_object_path text, p_captured_at timestamptz,
  p_self_verdict boolean default null                      -- ⓑ의 판정 입력
) returns jsonb …
revoke execute on function public.accept_submission(uuid, uuid, text, timestamptz, boolean)
  from public, anon, authenticated;
grant  execute on function public.accept_submission(uuid, uuid, text, timestamptz, boolean)
  to service_role;
```

- **배포된 옛 `submit-evidence`가 깨지지 않는다**: 4인자 함수를 지우고 5인자(기본값)만 남기면
  PostgREST가 이름 있는 네 인자 호출을 그대로 받아 다섯째에 기본값을 채운다. 그래도 §9의 순서대로
  **적용 직후 재배포**한다(ⓑ 제출은 새 Edge가 있어야 가능하다).
- 더하는 검사 두 줄이 이 계약의 핵심이다.

| 조건 | 조치 | 왜 |
|---|---|---|
| `v_battle.bot_judge = 'self'` and `p_self_verdict is null` | `BOT_SELF_VERDICT_REQUIRED` | 판정 없는 제출이 생기지 않는다(§1.5) |
| `v_battle.bot_judge is distinct from 'self'` and `p_self_verdict is not null` | `BOT_SELF_VERDICT_FORBIDDEN` | 사람 대결·ⓐ에 자기 판정이 끼어들 길을 닫는다(가장 위험한 전파) |

- 제출 행을 쓸 때(신규·교체 모두) ⓑ면 `meets_criteria = p_self_verdict, verdict_source = 'self'`를
  **같은 문장에서** 쓴다. 그 밖(사람 대결·ⓐ)은 지금처럼 `meets_criteria = null, verdict_source = null`
  로 초기화한다.
- **나머지는 한 글자도 바뀌지 않는다**: 봇전 동의 건너뛰기, `t_bot` 기준 교체 잠금
  (`SUBMISSION_LOCKED`), 경로 위조·시작 전 촬영·10분 대조 세 가드, 반환 `battle_status` 재조회.
- 반환 jsonb에 **`self_verdict`를 담지 않는다**(화면은 상세를 다시 읽어 서버 값을 쓴다).

### 4.5 고치는 기존 함수 (다섯 개)

| 함수 | 시그니처 | 변경 | 왜 |
|---|---|---|---|
| `open_judging_window(uuid)` | 유지 | 봇 분기를 **(1) 사용자 자동 승인 행(그대로) (2) 봇 행을 `approve`→`deferred` (3) 봇 `has_submitted` 공개(그대로) (4) 결론 쓰기를 `user_id = bot_user_id()`로 좁힘 (4-b) ⓑ 방어선 (5) `resolve_battle`(그대로)** 로 | (2)가 ⓐ·ⓑ의 입구다. (4)를 좁히지 않으면 **사용자 제출이 자동 통과로 돌아간다** — 지금 코드가 `meets_criteria is null`인 행 전체를 `true`로 만든다(자동 통과의 뒷문) |
| `resolve_battle(uuid)` | 유지 | a쪽 잡 조건에 `or (deferred and bot_judge='ai')` 한 줄(§1.3) | ⓐ의 촉발 사건. 잡 생성 지점을 하나로 유지한다 |
| `submit_judgment(uuid,text,uuid)` | 유지 | 참가자 검사 뒤에 **`if v_battle.is_bot then raise … hint='BOT_NO_JUDGMENT'`** | 모체 reviewer W3가 "벽이 두 겹(`JUDGING_NOT_OPEN`·`ALREADY_JUDGED`)뿐"이라고 적었고, **ⓐ가 `judging`에 머물기 시작하므로 그중 한 겹이 얇아진다.** 세 줄로 `reject`가 연습에 들어올 자리를 영구히 닫는다 |
| `get_consent_withdrawal_impact()` | 유지 | 진행 중 조회를 `and (not is_bot or bot_judge = 'ai')`로, 반환에 **`active_titles jsonb`**(최대 3개) 추가 | 철회가 ⓐ만 포기 처리하므로 개수의 뜻이 바뀐다. 대상(제목)을 보여 주지 않으면 진행 중 ⓑ가 있는 사용자가 "왜 0개지?"로 읽는다(§8) |
| `withdraw_ai_consent()` | 유지 | 포기 루프 조건을 `and (not is_bot or bot_judge = 'ai')`로 | "철회는 Google로 나갈 예정이던 것만 멈춘다" |

**고치지 않는 것**: §0.3 목록. 특히 `finalize_battle`·`bot_outcome_score_delta`(점수표 불변),
`settle_bot_battle`·`settle_due_bot_battles`·`settle_my_bot_battles`(정산 경로 불변),
`close_expired_judging_windows`(§1.5), `void_battle`(ⓐ7이 그대로 쓴다), `forfeit_battle`(§3.3).

### 4.6 오류 코드

| 코드 | 발생 | 앱 문구(§7) |
|---|---|---|
| `BOT_DAILY_LIMIT` | 두 start RPC | `botBattleErrorDailyLimit`("오늘 연습 대결 2번을 다 썼어요.") |
| `BOT_TITLE_INVALID` | `start_bot_battle_row` | `botBattleErrorTitleInvalid` |
| `BOT_CRITERIA_INVALID` | `start_bot_battle_row` | `botBattleErrorCriteriaInvalid` |
| `CONSENT_REQUIRED` | `start_bot_battle_ai`, `battle-criteria` | `aiConsentRequired`(새 문안, §8) |
| `CHECK_INVALID` | `start_bot_battle_ai` | `battleErrorCheckInvalid`(기존) |
| `CRITERIA_CALL_LIMIT` | `battle-criteria` | `battleErrorCriteriaCallLimit` + `botBattleCriteriaLimitFallback` |
| `BOT_SELF_VERDICT_REQUIRED` / `BOT_SELF_VERDICT_FORBIDDEN` | `accept_submission` | 일반 제출 실패 문구 + `debugPrint`(정상 흐름에서 발생하지 않는다) |
| `BOT_NO_JUDGMENT` | `submit_judgment` | 화면이 부르지 않는다(발생하면 로그만) |
| `SUBMISSION_LOCKED`·`DEADLINE_PASSED`·`CAPTURED_BEFORE_START`·`CAPTURE_TIME_MISMATCH` | `accept_submission` | 기존 그대로 |
| ~~`BOT_TOPIC_INVALID`~~ | — | **삭제** |

### 4.7 Edge Function

| 함수 | 조치 |
|---|---|
| `submit-evidence` | `parseSubmitEvidenceRequest`에 **`self_verdict?: boolean`**(없으면 `null`) → `accept_submission`에 `p_self_verdict`로 전달. 그 밖(업로드 존재 확인·거부 시 삭제·교체 사진 정리)은 그대로. **재배포 1회 필요** |
| `battle-criteria` | **변경 없음.** ⓐ가 `type:'speed'`, `durationMinutes:10`으로 지금 그대로 부른다. 동의 관문·캐시 조회·10회 예약·적재 순서가 전부 그대로 적용된다 |
| `judge-dispute` | **변경 없음.** ⓐ는 기존 `min_criteria` 잡을 그대로 쓴다(같은 질문·같은 프롬프트·같은 실패 처리) |
| `send-notifications` / `_shared/notification_text.ts` | **변경 없음.** kind가 늘지 않고, `completed_loss`의 감면 꼬리를 봇전에서 빼는 기존 분기가 그대로 참이다 |

> **ⓐ와 캐시**: 제목이 `criteria_cache`에 들어가고 적중도 받는다(T14). 캐시 키에 기간이 없으므로
> 긴 기간의 사람 대결이 만든 기준이 10분 연습에 적중할 수 있다 — `criteria-cache`가 이미 받아들인
> 성질이고 이 설계가 바꾸지 않는다. **사용자가 고친 기준은 캐시에 들어가지 않는다**(적재 호출이
> `generate` 경로에만 있다 — 그 구조도 그대로다).

### 4.8 cron

변경 없음. `settle-bot-battles`(1분)가 `t_bot` 경과를 집고, `ai-judge-tick`(1분)이 ⓐ의 잡을 돌리고,
`settle-expired-battles`(1분)가 마감을 집는다. **새 작업을 만들지 않는다.**

---

## 5. 화면

### 5.1 입구 (두 자리 — 그대로)

| 자리 | 지금 | 조치 |
|---|---|---|
| 찾기 탭 맨 위 `_BotBattleEntryCard`(`battle_recruits_screen.dart`) | `BotBattleTopicsScreen`으로 push | **대상 화면만 바꾼다**(`BotBattleStartScreen`) + 힌트 문구 |
| 내 대결 빈 상태의 보조 버튼(`my_battles_screen.dart`) | 같음 | 같음 |

### 5.2 시작 화면 (신규 `lib/features/battle/presentation/bot_battle_start_screen.dart`)

**한 화면에 제목·판정자·(ⓑ)기준이 있다**(spec: 두 길을 다른 화면으로 쪼개지 않는다).
단계는 셋이고 **`_Stage { input, generating, criteria }`**다 — `create_battle_screen`의 A·B·C와 같은
모양이지만 **그 화면을 고치지 않는다**(§5.3의 근거).

```
[input]
 ─ 오늘 남은 연습 2/2회                        ← get_bot_battle_setup. 한 자리뿐이다
 ─ (0회면) 다 썼다는 안내 블록 + 아래 버튼 전부 비활성
 ─ 제목 [TextField maxLength 60]  hint "10분 안에 할 수 있는 일을 쓰세요"
 ─ 판정자                                       ← JudgmentChoicePair<String> ('ai' | 'self')
     [AI가 판정]        [내가 판정]
 ─ 고른 길의 사실 블록(AppPanel.tone)           ← 바뀌는 자리. §7의 judgeFactsAi/judgeFactsSelf
 ─ (ⓑ) 기준 CriteriaEditor(1~5줄, 비워 둬도 된다)
        + "이 기준으로 내가 직접 판정해요"
        + "비워 두면 「<서버가 준 기본 문장>」으로 판정해요"
 ─ (ⓐ) [AI 기준 만들기]  + 오늘 남은 기준 생성 N/10회 + (0이면) 소진 안내(막지 않는다)
 ─ (ⓑ) [시작하기]  → 시작 확인 시트
```

- **판정자 두 칸은 대등하다**: 같은 위젯·같은 크기·같은 글꼴. 어느 쪽도 "권장"으로 보이지 않게
  배지·강조색을 쓰지 않는다. 기존 "정해진 선택지 두 칸" 어휘(`JudgmentChoicePair`)를 그대로 써서
  새 위젯을 만들지 않는다.
- **기본값(T10-d)**: `myLimitsProvider`(동의 여부)가 도착하면 동의한 사용자 `'ai'`, 아니면 `'self'`.
  **도착 전에는 아무 쪽도 고르지 않은 상태**로 둔다(눈앞에서 선택이 바뀌면 "내가 고른 것"이
  뒤집힌다). 조회가 실패하면 `'self'`로 두고 `debugPrint`만 남긴다 — ⓐ를 고르면
  `ensureAiConsent`가 다시 읽어 그 자리에서 알린다(기존 `aiConsentLoadFailed` 토스트).
- **하루 2회를 다 쓰면 `AI 기준 만들기`도 막는다.** 한도를 쓰고도 시작할 수 없으면 10회를 헛되게
  태운다. (기준 생성 10회 소진은 반대로 **막지 않는다** — 캐시 적중이면 호출 없이 나올 수 있다.)
- 상태: 로딩(`StatusMessage.loading`) / 실패(`botBattleLoadSetupFailed` + `다시 시도`) /
  0회(안내 블록 + 비활성) / 전송 중(버튼 자리 `AppLoader.small`).

### 5.3 ⓐ 기준 생성·확정·차단

`[generating]`은 `StatusMessage.loading(battleCriteriaGenerating, …Detail)` — 사람 대결과 **같은 화면**이다.
`[criteria]`는 `create_battle_screen`의 결과 단계와 같은 조각을 쓴다: `CriteriaListBlock` /
`CriteriaEditor` / `다시 검사하기` / `원래 기준으로 되돌리기` / `기준 다시 만들기(1회 차감)` /
차단 블록(`battleCriteriaBlocked` + `blockReason`) / `제목 고치기`.

**왜 `create_battle_screen`에 모드를 더하지 않는가**: 그 화면에는 유형(speed/quality)·기간(빠른
선택·직접 입력 7개 분기)·`createBattle(checkId, duration)`·모집 탭 이동이 있고, 575줄의 분기마다
`isBot`을 꿰면 **"사람 대결 흐름이 한 줄도 바뀌지 않는다"**는 합격선이 리뷰로만 지켜진다.
**조각(위젯·repository·`CriteriaLeaveGuard`)은 전부 재사용하고 화면만 따로 둔다.**

- **떠날 때**: `CriteriaLeaveGuard(title: battleCriteriaLeaveTitle, blocked: 기준을 들고 있을 때)`를
  그대로 쓴다. 본문이 이미 "만든 기준이 사라지고 쓴 횟수는 돌아오지 않는다"로 **같은 사실**을 말한다
  (하루 2회는 소비되지 않았으므로 그 문장이 참이다).
- **증명 불가 차단(T10-c)**: 차단 블록 아래에 **주 버튼이 아닌 자리**로
  `botBattleBlockedSelfHint`("내가 판정하기로 하면 이 주제도 할 수 있어요")와
  **`내가 판정으로 하기`** 버튼을 둔다. 누르면 `[input]`으로 돌아가며 **제목을 그대로 들고**
  판정자가 `'self'`로 바뀐다(쓴 것을 버리지 않는다). 차단 자체는 그대로 서버가 한다 —
  기준을 고쳐 ⓐ로 우회하는 길은 없다.
- ⓐ의 주 버튼은 `botBattleStartWithCriteria`("이 기준으로 시작") → 시작 확인 시트.

### 5.4 시작 확인 시트 (두 길 공통, `showBotBattleStartSheet`)

| 담는 것 | ⓑ | ⓐ |
|---|---|---|
| 제목 | 보여 준다 | 보여 준다 |
| 기준 전문 | **보여 준다**(앞 화면이 입력 칸이었다) | **생략**(바로 앞 화면이 기준 전문이다. 반복하지 않는다) |
| 공통 사실 | 상대가 봇이고 **봇은 사진을 내지 않는다** / **기준을 통과하지 못하면 시간 안에 내도 진다** / 기간 10분 / 승리 +1(사람 대결 +3) / 하루 2회 | 같다 |
| 길의 사실 | **내가 내 사진을 판정한다 / 사진을 내는 자리에서 바로 판정한다** | **AI가 내 사진을 판정한다 / 결과는 봇의 완료 시각에 나온다** |
| 버튼 | `지금 시작하기` → `start_bot_battle_self` | `지금 시작하기` → `start_bot_battle_ai` |

- **"시작을 누르면 10분이 흐른다"를 이 자리에서 말한다**(기준 생성에 쓴 시간은 기간 밖이다).
- `t_bot`은 비율도 숫자도 적지 않는다.
- 성공하면 시트를 닫고 `botBattleSetupProvider`·`myBattlesProvider`(ⓐ는 `myLimitsProvider`도)를
  무효화한 뒤 **상세로 `pushReplacement`**(모체와 같은 규칙 — 돌아갈 자리가 아니다).

### 5.5 진행 화면과 ⓑ 판정 자리

`battle_detail_screen.dart`의 진행 분기(`MyEvidenceSection` + `OpponentEvidenceSummary`)는 그대로 쓰고,
**ⓑ에서만 촬영 뒤 단계가 하나 늘어난다.** 새 파일 `presentation/bot_self_judgment.dart`가 그 단계와
확인을 갖고, `MyEvidenceSection`은 그것을 끼워 쓴다(기존 속도전 흐름을 건드리지 않는다).

```dart
enum BotSelfJudgeStep { shooting, judging, confirming, submitting }   // domain/bot_battle_rules.dart
```

| 단계 | 화면 | 다음 |
|---|---|---|
| `shooting` | 지금 그대로(촬영 버튼 / 교체 버튼 + 교체 안내) | 촬영 성공 → `judging` |
| `judging` | **내 사진(크게) + 기준 전문(`CriteriaChecklistBox`) + "이 사진이 기준을 통과했나요?" + [통과][미달]** + `다시 찍기` | 미달 → `submitting`(확인 없음) / 통과 → `confirming` |
| `confirming` | §5.6 | 물러나기 → **`judging`**(아직 아무 판정도 기록되지 않았다) / 확인 → `submitting` |
| `submitting` | 업로드·접수 로딩(기존 두 문구 재사용) | 성공 → 상세 재조회 / 실패 → `judging`으로 되돌리고 코드별 토스트 |

- **"확인 버튼으로 읽히지 않게" 만드는 장치 넷**(이 화면의 가장 중요한 과제):
  1. **질문이 먼저 온다.** 사진 아래 첫 글자가 질문이고, 버튼은 질문 카드 안에 있다
     (`JudgmentStepCard`와 같은 어휘 — 사람 대결 판정 창과 **같은 모양**이라 "이것은 판정이다"가
     형태로 전달된다).
  2. **기준 전문이 같은 카드 안에 있다**(접지 않는다, 1~5줄이라 그대로 들어간다).
  3. **두 버튼이 대등하다.** `통과했어요`(success 아이콘)·`통과하지 못했어요`(danger 아이콘),
     사람 대결과 같은 라벨·같은 색. 어느 쪽도 주 버튼처럼 크지 않다.
  4. **한쪽을 고르기 전에는 제출 버튼이 없다.** 제출은 선택의 결과로 일어난다(별도 `제출하기`가
     없어 "확인/취소" 짝으로 보이지 않는다).
- **미달 뒤 다시 찍는 길이 보인다**(T17): 미달 제출이 끝나면 내 사진 아래에
  `botBattleSelfFailedNotice`("기준에 못 미친다고 판정했어요. 봇이 완료하기 전이면 다시 찍어 판정할
  수 있어요.") + `다시 찍기` 버튼(= 기존 교체 버튼). 교체가 잠겼으면 그 버튼이 없고 마감 안내가 온다.
- **상대 칸**: `botBattleNoEvidence` + `botBattleOpponentWaiting` 그대로 + **판정자 한 줄**
  (`botBattleJudgeNoticeSelf` / `…Ai`)을 더한다 — spec "봇은 상대가 아니라 시계예요. 판정받는 것은
  내 사진뿐이에요"를 그 자리에서 말한다.

### 5.6 통과 확인 (T18 — 기획이 조건을 걸어 둔 유일한 화면)

**모양**: `AlertDialog`가 아니라 **전체 폭 바텀 시트**(`showModalBottomSheet`, `isScrollControlled`).
근거: 기준 문장과 사진이 **함께** 들어가야 하고, `AlertDialog`의 좁은 본문에서는 사진이 썸네일로
줄거나 기준이 스크롤 뒤로 숨는다 — 그 순간 T18은 "예/아니오"가 되어 효과가 0이 된다.

```
┌ 이 사진이 기준을 통과했다고 판정할까요?            ← titleMedium
│ [내 사진 — EvidencePhotoFrame.large]
│ [기준 상자 — CriteriaChecklistBox(items: battle.minCriteria)]
│ 내 판정으로 기록돼요. 결과에 "내가 통과라고 판정했어요"가 남아요.
│ [통과로 판정하기]            ← 주 버튼
│ [아직 아닐게요]              ← 물러나기. "아직 판정하지 않은 상태로 돌아가요"
└
```

- **스크롤해야 사진·기준이 보이는 배치를 만들지 않는다.** 작은 화면(320dp·1.5배)에서 사진이 먼저
  줄고(`EvidencePhotoFrame`이 비율을 유지한다) 기준 상자는 끝까지 보인다 — 둘 중 하나가 화면 밖으로
  나가면 안 된다. 세로가 모자라면 시트가 스크롤되지만 **첫 화면에 사진 일부 + 기준 첫 줄이 함께
  보이는 높이**를 기준으로 잡는다.
- **금지**: "정말요?", "확인하시겠습니까?" 류. 문장은 **무엇을 통과라고 말하는지**와 **그 판정이 내
  것으로 기록된다**는 두 사실만 말한다.
- **미달에는 확인을 두지 않는다.**
- 물러나면 `judging`으로 돌아가고 **아무 네트워크 호출도 일어나지 않았다**(사진은 아직 기기 안).

### 5.7 ⓐ 판정 대기 (`judging`에 머무는 유일한 자리)

- `battle_detail_screen`의 기존 봇 분기(`detail.isJudging && detail.isBot`)에 있던
  `botBattleNoJudgment` 블록을 **갈아 끼운다**:
  - `bot_judge = 'ai'` → `AppPanel.tone(info, icon: AppIcons.aiReview)` +
    `botBattleJudgingAi`("AI가 내 사진을 보고 있어요. 결과가 나오면 여기에 보여요.")
    — 사람 대결의 AI 대기 문구(`battleJudgmentAi`)와 **같은 성격·같은 아이콘**을 쓴다.
  - `bot_judge = 'self'`/`'auto'` → `botBattleJudgingDone`("판정이 끝났어요. 곧 결과가 나와요.")
    — 사고로 창이 남은 드문 경우에만 보인다.
- **판정 기한 줄을 봇전에서 그리지 않는다.** `_judgeDeadlineText`는 `judge_deadline_at`(열린 시각
  +24시간)을 그대로 보여 주는데, 10분 연습에서 "판정 기한 23시간 59분 남음"은 **거짓에 가까운 사실**
  이다(그 기한이 걸리는 경로가 없다). `detail.isBot`이면 null을 돌려준다.
- **주기 재조회를 `judging`까지 늘린다**: `BattleDetail.needsBotSettlePolling`을
  `isBot && ((status=='active' && me.hasSubmitted) || (status=='judging' && botJudge==BotJudge.ai))`로.
  AI 결과는 `ai-judge-tick`(1분)이 쓰므로 다시 읽지 않으면 사용자가 손으로 당겨야 한다.
  (정산 깨우기 `settle_my_bot_battles`는 `active`만 보므로 그대로 둔다.)

### 5.8 결과와 판정자 출처

| 자리 | 지금 | 이 변경 뒤 |
|---|---|---|
| 상세 헤더 칩(`_BattleHeader`) | `연습` 태그 | `연습` + **판정자 태그**(`AI 판정` / `내 판정`). `'auto'`는 태그 없음 |
| 결과 배너 부제(`botResultSubtitle`) | outcome 3분기 | **outcome + 내 제출의 `meets_criteria`로 4분기**(아래) |
| 내 사진 아래(`RevealedEvidenceSection`) | `botBattleAutoApproved` | **판정 출처 줄**: `self`+통과 → "내가 통과라고 판정했어요" / `self`+미달 → "내가 기준에 못 미친다고 판정했어요" / `ai` → "AI가 판정했어요"(사유는 기존 자리에 그대로) / `auto`·null → 줄 없음 |
| 내 기록 목록 카드(`battle_records_screen`) | `연습` 태그 | `연습` + 판정자 태그(같은 위젯) |

**새 `botResultSubtitle(outcome, meetsCriteria, hasSubmission, judge)`**(순수 함수, 유닛 테스트 대상):

| 조건 | 문구 |
|---|---|
| `win` | `botBattleWon`("봇보다 먼저 완료했어요.") — 그대로 |
| `completed_loss` | `botBattleCompletedLoss`("기준은 통과했지만 봇이 먼저 완료했어요.") — **두 길에서 참이 됐다** |
| `loss` + 제출 있음 + `meetsCriteria == false` | **`botBattleFailedCriteria`**("기준을 통과하지 못해서 졌어요.") ← 새 문구 |
| `loss` + 제출 없음 | `botBattleLossNoSubmission`("사진을 내지 않아 봇이 이겼어요.") — 그대로 |
| `forfeit` | 기존 `battleLostByForfeit`(봇전 공통 분기 앞에서 걸린다) |
| `voided`(ⓐ7) | 기존 `battleVoidedMessage` + 횟수 반환 한 줄(`botBattleVoidedRefund`) |

### 5.9 상태·오류 표 (새·고친 화면)

| 화면 | 로딩 | 빈 상태 | 오류 |
|---|---|---|---|
| 시작 화면 | `StatusMessage.loading` | 없음(입력 화면이다) | `botBattleLoadSetupFailed` + `다시 시도` / 0회는 안내 블록 |
| ⓐ 기준 생성 | `battleCriteriaGenerating` + Detail | — | `criteriaErrorMessage`(기존 매핑) + `다시 시도`, 한도는 안내 |
| ⓑ 판정 자리 | `battleEvidenceUploading`/`…Submitting` | — | `submissionErrorMessage(error, isBot: true)` 토스트 + 상세 재조회 |
| 통과 확인 시트 | 없음(즉시) | — | 없음(네트워크를 쓰지 않는다) |
| ⓐ 판정 대기 | 패널 한 줄 | — | 없음(서버가 결과를 쓴다) |

---

## 6. 데이터 흐름

**ⓑ 한 바퀴**
```
시작 화면 ─ get_bot_battle_setup / get_my_limits(동의 여부)
  제목·기준·'self' ─ start_bot_battle_self(RPC) ─> battles(active, bot_judge='self', min_criteria)
                                                  + 봇 참가자 행 + 봇 제출 행(submitted_at=t_bot)
상세 ─ 촬영(기기) ─ 판정(통과/미달) ─ (통과면) 확인
      └ 업로드(Storage) ─ submit-evidence(self_verdict) ─ accept_submission
            └ 내 제출 행(meets_criteria=self_verdict, verdict_source='self')
            └ judging_gate: 봇 공개 전이면 wait(교체 열림) / 공개 뒤면 open
t_bot ─ cron settle_due_bot_battles(또는 화면의 settle_my_bot_battles) ─ settle_bot_battle
      └ open_judging_window: 승인 1행 + deferred 1행 + 봇 결론 + resolve_battle
            └ mutual_speed_outcome ─ finalize_battle(점수·outcome·N2) ─ finished
상세 재조회 ─ 결과 배너 + 판정 출처 줄
```

**ⓐ 한 바퀴** (다른 곳만)
```
제목 ─ battle-criteria(generate) ─ [동의 관문 → 캐시 조회 → (미적중) 10회 예약 + Gemini 1회] ─ 증서
     ─ 확인/수정(재검사는 10회 1회 더) ─ start_bot_battle_ai(증서) ─> battles(bot_judge='ai')
제출 ─ self_verdict 없이 그대로(판정은 나중에)
t_bot ─ open_judging_window(deferred) ─ resolve_battle ─ ensure_ai_judgment_job('min_criteria', 나)
     ─ cron ai-judge-tick ─ judge-dispute(Gemini 1회) ─ record_min_criteria_verdict
     ─ resolve_battle ─ finalize_battle ─ finished   |  4회 실패 ─ void_battle ─ voided(+횟수 반환)
```

**철회** `프로필 → 동의 철회` ─ `get_consent_withdrawal_impact`(사람 대결 + **ⓐ만**, 제목 3개) →
확인 → `withdraw_ai_consent`(같은 범위로 포기) → `aiConsentWithdrawAfter`(새 문안).

---

## 7. 문구 (전부 한국어, `lib/core/strings.dart`)

### 7.1 "하루 3번"이 박힌 자리 — 전수

| 자리 | 지금 | 조치 |
|---|---|---|
| `botBattleEntryHint` | "상대를 기다리지 않고 바로 시작해요. **하루 3번까지.**" | "제목을 쓰고 판정자를 골라 바로 시작해요. **하루 2번까지.**" |
| `botBattleStartNoticeScore` | "…**하루 3번까지** 할 수 있어요." | "이기면 +1점이에요(사람과의 대결은 +3점). **하루 2번까지** 할 수 있어요." |
| `botBattleErrorDailyLimit` | "오늘 연습 대결 **3번**을 다 썼어요." | "오늘 연습 대결 **2번**을 다 썼어요." |
| `botBattleDailyLeft(left, limit)` | 숫자를 **서버에서 받는다** | **그대로**(`get_bot_battle_setup`의 `daily_limit`이 2로 온다) |
| `botBattleDailyNone` | 숫자가 없다 | **그대로** |
| SQL `start_bot_battle`의 `>= 3` / `list_bot_battle_topics`의 `'daily_limit', 3` | 리터럴 두 자리 | **사라진다.** 상한의 출처가 `bot_daily_battle_limit()` 하나가 된다(§2.5) |

> spec은 "네 자리"로 적었다. 실제로 **숫자가 박힌 문구는 셋**이고(`EntryHint`·`StartNoticeScore`·
> `ErrorDailyLimit`) 나머지 둘은 서버 값을 받거나 숫자가 없다. **SQL 두 자리를 합쳐 다섯 자리**로
> 읽으면 빠지는 것이 없다.

### 7.2 삭제

`botBattleNoJudgment`, `botBattleAutoApproved`, `botBattleTopicsTitle`, `botBattleTopicsIntro`,
`botBattleTopicsEmpty`, `botBattleLoadTopicsFailed`, `botBattleStart`, `botBattleErrorTopicInvalid`.

### 7.3 그대로 두는 것

`botBattleEntryTitle`, `botBattleBadge`, `botBattleOpponentLabel`, `botBattleNoEvidence`,
`botBattleOpponentWaiting`, `botBattleDoneAtLabel`, `botBattleWon`, `botBattleCompletedLoss`,
`botBattleLossNoSubmission`, `botBattleErrorSubmissionLocked`, `botBattleForfeitConfirm`,
`botBattleAlreadySettled`, `botBattleStartNoticeBot`, `botBattleStartConfirmTitle`.

### 7.4 더하는 것 (문안 초안 — 확정은 developer가 아니라 이 문서다)

| 이름 | 문안 |
|---|---|
| `botBattleScreenTitle` | `연습 대결` |
| `botBattleTitleHint` | `10분 안에 할 수 있는 일을 쓰세요` |
| `botBattleTitleRequired` | `무엇을 걸고 연습할지 써 주세요.` |
| `botBattleJudgeSectionTitle` | `판정은 누가 하나요?` |
| `botBattleJudgeAi` | `AI가 판정` |
| `botBattleJudgeSelf` | `내가 판정` |
| `botBattleJudgeFactsAi` | `AI가 내 사진을 기준으로 판정해요. AI 데이터 제공 동의가 필요하고, 기준은 AI가 만들어 줘요(오늘 남은 기준 생성 횟수를 써요).` |
| `botBattleJudgeFactsSelf` | `내가 내 사진을 보고 직접 판정해요. 동의가 필요 없고, 기준도 내가 써요. 사진으로 증명하기 어려운 일도 할 수 있어요.` |
| `botBattleSelfCriteriaTitle` | `내 판정 기준` |
| `botBattleSelfCriteriaHint` | `이 기준으로 내가 직접 판정해요` |
| `botBattleSelfCriteriaDefaultHint(String line)` | `비워 두면 「$line」으로 판정해요.` |
| `botBattleCriteriaLimitFallback` | `지금은 '내가 판정'으로 연습할 수 있어요.` |
| `botBattleBlockedSelfHint` | `내가 판정하기로 하면 이 주제도 할 수 있어요. 사진으로 증명하지 못해도 내가 했는지는 내가 알기 때문이에요.` |
| `botBattleSwitchToSelf` | `내가 판정으로 하기` |
| `botBattleStartWithCriteria` | `이 기준으로 시작` |
| `botBattleStartNow` | `지금 시작하기` |
| `botBattleStartNoticeDuration` | `시작을 누르면 10분이 흘러요. 그 안에 사진을 내야 해요.` |
| `botBattleStartNoticeFail` | `기준을 통과하지 못하면 시간 안에 내도 져요.` |
| `botBattleStartNoticeJudgeAi` | `봇이 완료하는 시각에 AI가 내 사진을 한 번 판정해요.` |
| `botBattleStartNoticeJudgeSelf` | `사진을 내는 자리에서 바로 내가 판정해요.` |
| `botBattleJudgeNoticeSelf` | `봇은 상대가 아니라 시계예요. 판정받는 것은 내 사진이고, 판정하는 사람은 나예요.` |
| `botBattleJudgeNoticeAi` | `봇은 상대가 아니라 시계예요. 판정받는 것은 내 사진이고, 판정하는 것은 AI예요.` |
| `botBattleSelfJudgeQuestion` | `이 사진이 기준을 통과했나요?` |
| `botBattleSelfConfirmTitle` | `이 사진이 기준을 통과했다고 판정할까요?` |
| `botBattleSelfConfirmBody` | `내 판정으로 기록돼요. 결과에 "내가 통과라고 판정했어요"가 남아요.` |
| `botBattleSelfConfirmYes` | `통과로 판정하기` |
| `botBattleSelfConfirmNo` | `아직 아닐게요` |
| `botBattleSelfConfirmBack` | `아직 판정하지 않은 상태로 돌아가요.` |
| `botBattleSelfFailedNotice` | `기준에 못 미친다고 판정했어요. 봇이 완료하기 전이면 다시 찍어 판정할 수 있어요.` |
| `botBattleJudgingAi` | `AI가 내 사진을 보고 있어요. 결과가 나오면 여기에 보여요.` |
| `botBattleJudgingDone` | `판정이 끝났어요. 곧 결과가 나와요.` |
| `botBattleFailedCriteria` | `기준을 통과하지 못해서 졌어요.` |
| `botBattleVerdictSelfPass` | `내가 통과라고 판정했어요.` |
| `botBattleVerdictSelfFail` | `내가 기준에 못 미친다고 판정했어요.` |
| `botBattleVerdictAi` | `AI가 내 사진을 판정했어요.` |
| `botBattleVoidedRefund` | `오늘의 연습 횟수는 돌아왔어요.` |
| `botBattleLoadSetupFailed` | `연습 대결을 준비하지 못했어요.` |
| `botBattleErrorTitleInvalid` | `제목은 1~60자로 써 주세요.` |
| `botBattleErrorCriteriaInvalid` | `기준은 한 줄에 100자까지, 최대 5줄까지 쓸 수 있어요.` |
| `botBattleJudgeTagAi` | `AI 판정` |
| `botBattleJudgeTagSelf` | `내 판정` |

**서버가 가진 문장 하나**(앱에 복사하지 않는다): `bot_self_criteria_default()` →
**`사진에 내가 하기로 한 일을 끝낸 모습이 보인다`**. 판정 기준으로 쓰이는 문장이므로 "눈으로 확인할
수 있는 최종 상태"라는 기존 기준 작성 규칙과 같은 모양으로 적었다(결정 필요 4).

---

## 8. 동의 고지 네 자리 + 별도 저장소

**앱에서 고칠 자리(이 저장소)** — 문안은 spec "## 확정된 동의 고지 문안"(T19) 그대로이고, 띄어쓰기만
다듬었다.

| 상수 | 최종 문장 |
|---|---|
| `aiConsentRefusal` | `동의하지 않을 수 있어요. 동의하지 않으면 AI를 쓰는 기능(기준 만들기·대결 만들기·참가, AI가 판정하는 연습 대결)을 쓸 수 없어요. 내가 판정하는 연습 대결과 개인 할 일은 그대로 쓸 수 있어요.` |
| `aiConsentRequired` | `AI를 쓰는 기능이라 동의가 필요해요. 내가 판정하는 연습 대결은 동의 없이 할 수 있어요.` |
| `aiConsentWithdrawAfter` | `다시 동의하기 전까지 AI를 쓰는 기능을 쓸 수 없어요. 내가 판정하는 연습 대결은 그대로 할 수 있어요.` |
| `aiConsentWithdrawImpact(int active, int pending)` | `AI가 판정하는 대결 $active개는 모두 포기(패배, -3점) 처리되고 모집 중인 대결 $pending개는 취소돼요.` |
| **새** `aiConsentWithdrawTargets(List<String> titles, int more)` | `포기되는 대결: 「제목」, 「제목」 … (+ $more개)` — 제목 최대 3개, 넘으면 개수로 |

- `aiConsentIntro`·`aiConsentItems`·`aiConsentRecipient`·`aiConsentPurpose`·`aiConsentRetention`은
  **그대로**다. **제공 항목과 받는 자가 바뀌지 않는다**(대결 제목·판정 기준·증거 사진 / Google LLC).
  바뀌는 것은 "어떤 대결에서 나가는가" 하나뿐이다.
- **-3점 표기 주의**: 철회로 포기되는 것은 사람 대결과 ⓐ 연습인데 **점수 벌칙이 다르다**
  (사람 -3 / 연습 -1). 지금 문장은 "-3점"을 못 박고 있어 ⓐ만 있는 사용자에게 거짓이 된다.
  → **문장에서 점수를 뺀다**: `AI가 판정하는 대결 $active개는 모두 포기 처리되고(각 대결의 패배
  점수가 적용돼요) 모집 중인 대결 $pending개는 취소돼요.` ← **spec이 적지 않은 자리를 설계가 찾은
  것이므로 결정 필요 2에 올린다.**
- 적용 자리: `ai_consent_screen.dart`(거부할 권리 블록), `criteria_rules.dart`의
  `criteriaErrorMessage`/`createBattleBlockMessage`(`CONSENT_REQUIRED` → 같은 상수를 쓰므로 자동),
  `ai_consent_settings_screen.dart`(철회 확인 대화상자 — 대상 제목을 여기 보여 준다).

**앱 밖(오너 몫)**: `C:\workspaces\todododo-legal`의 `privacy.html` — "거부 시 불이익" 서술을 같은
축("AI를 쓰는가")으로 고치고 **앱 문구와 같은 시행일**로 게시한다. `DEPLOY.md`가 닉네임 관련 방침
수정(프로필 사진 주소 한 줄)을 "`bot-battle` 동의 고지와 같은 시행일"로 묶어 두었으므로 **이번
수정도 그 묶음에 함께 넣는다**(메인 세션이 `DEPLOY.md`에 한 줄 더한다).

---

## 9. 마이그레이션 단계와 적용 순서

로컬 Docker가 없어 **원격에 `supabase db push`로 적용하고 단계마다 오너 확인을 받는다.**
`db push`는 **대기 중인 마이그레이션을 전부** 적용하므로, 앞 단계만 적용하려면 **뒤 단계 파일을 잠시
`supabase/migrations/` 밖에 둔다**(`nickname/plan.md`의 선례와 같은 절차).

| 단계 | 파일 | 되돌릴 수 있나 | 내용 |
|---|---|---|---|
| **A** | `2026112xxxxxx_bot_judge_schema.sql` | **예**(추가만) | `bot_judge` 컬럼 + 두 CHECK + 과거 행 `'auto'` 백필, `verdict_source`에 `'self'`, `min_verdict`에 `'deferred'`, `bot_daily_battle_limit()`·`bot_self_criteria_default()` 신규, `bot_daily_battles_used` 재정의(`voided` 제외) |
| **B** | `…_bot_judge_rpc.sql` | 아니오(함수 교체) | `start_bot_battle_row`·`start_bot_battle_self`·`start_bot_battle_ai`·`get_bot_battle_setup` 신규, `accept_submission` 드롭+5인자 재생성(+revoke/grant), `open_judging_window`·`resolve_battle`·`submit_judgment`·`withdraw_ai_consent`·`get_consent_withdrawal_impact` 재정의 |
| **C** | `…_bot_topics_drop.sql` | **아니오(파괴적)** | `drop function list_bot_battle_topics()`, `drop function start_bot_battle(uuid)`, `battles_bot_topic_pair_check` 드롭, `battles.bot_topic_id` 드롭, `drop table bot_battle_topics` |
| **D** | 없음(앱·Edge) | — | Dart 전부 + `submit-evidence` 재배포 |

**적용 순서(오너가 손으로)**
1. **B·C 파일을 폴더 밖으로** 옮긴다 → `supabase db push --dry-run`에 **A 하나만** 나오는지 확인
   → `db push` → §10.1의 A 스모크.
2. **B만 폴더에 되돌린다**(C는 밖에) → `--dry-run`에 B 하나 → `db push` →
   **즉시 `supabase functions deploy submit-evidence`** → §10.1의 B 스모크.
3. C를 되돌린다 → `--dry-run`에 C 하나 → **적용 전 확인**:
   `select count(*) from public.battles where bot_topic_id is not null and bot_judge is null;` → 0,
   `select count(*) from public.battles where is_bot and bot_judge is null;` → 0
   → `db push` → §10.1의 C 스모크.
4. D(앱) 커밋·빌드. `flutter analyze` 0, `flutter test` 통과,
   **릴리스 빌드까지**(`flutter build apk --release --dart-define-from-file=env.json`, `EXIT=$?` 확인).
5. 고지: 앱 문구 + `todododo-legal/privacy.html`을 **같은 시행일**로.

**쪼개도 안전한 이유와 안전하지 않은 구간**
- **A만 적용된 상태**: 옛 `start_bot_battle(uuid)`가 `bot_judge`를 쓰지 않는다 →
  **`battles_bot_judge_pair_check`에 걸려 연습 시작이 실패한다.** 배포 전이고 스토어 빌드가 없어
  감수하되, **A와 B를 같은 작업 세션에서 이어 적용**해 구간을 분 단위로 묶는다. 사람 대결·제출·
  판정·정산은 A에서 아무 영향이 없다(추가만 했다).
- **B까지 적용된 상태**: 화면이 없어도 연습 두 길이 **RPC 직접 호출로 끝까지 돈다**(스모크가 그
  상태에서 전부 통과한다). 옛 앱 빌드는 사라진 `list_bot_battle_topics`를 불러 주제 화면이 오류를
  보여 준다(기능 하나가 멈추는 것이고 데이터는 안전하다).
- **C는 되돌릴 수 없다.** `bot_battle_topics` 8행과 `bot_topic_id` 값이 사라진다. **제목은 안전하다**
  (`battles.title`). C를 B보다 먼저 적용하면 옛 `start_bot_battle(uuid)`가 없는 테이블을 참조해
  깨지므로 **순서를 바꾸지 않는다.**

---

## 10. 테스트 계획

### 10.1 SQL 스모크 (`supabase db query --linked -f …`, 끝에서 롤백)

| 단계 | 파일 | 고정하는 것 |
|---|---|---|
| A | `supabase/tests/bot_battle_rules.sql`(**확장**) | `bot_outcome_score_delta`가 **한 값도 바뀌지 않음**(+1/-1/-1/-1/-1), `outcome_score_delta` 회귀, `bot_daily_battle_limit()=2`, `bot_self_criteria_default()`가 `is_criteria_list`를 통과, 세 CHECK가 잘못된 값을 거부(`bot_judge='x'`, `verdict_source='x'`, `min_verdict='x'`), `is_bot`인데 `bot_judge is null`인 insert 거부, 사람 대결에 `bot_judge` 넣기 거부 |
| B·C | `supabase/tests/bot_battle_flow_smoke.sql`(**다시 쓴다**) | 아래 목록 |

**`bot_battle_flow_smoke.sql` 필수 확인**(spec "빌드·테스트" 체크리스트와 1:1)

1. `start_self_*`: 제목·기준이 그대로 복사된 `active`·`speed`·`bot_judge='self'` 행, 마감 = 시작+10분,
   봇 제출 행(사진·촬영 시각 null, `t_bot`이 300~510초 구간·마감 전), 참가자 2행.
   **그리고 `criteria_checks`·`ai_criteria_calls`·`criteria_cache`·`ai_judgment_jobs`·
   `notification_outbox` 행 수가 변하지 않음**(ⓑ 합격선).
2. `start_self_default_*`: 기준을 `null`/`[]`/`['  ']`로 주면 `min_criteria`가
   `bot_self_criteria_default()`와 **같은 값**이고 길이가 1 이상.
3. `start_self_invalid_*`: 빈 제목·공백만·61자 → `BOT_TITLE_INVALID`. 6줄·101자 → `BOT_CRITERIA_INVALID`.
   거부가 행을 남기지 않음.
4. `start_ai_*`: 증서로 시작 → `bot_judge='ai'`, 제목·기준이 **증서 값**, `consumed_at`이 채워짐.
   같은 증서 재사용·차단된 증서·24시간 지난 증서·`quality` 증서 → `CHECK_INVALID`.
5. `limit_*`: **하루 2회**, 3번째는 두 함수 **모두** `BOT_DAILY_LIMIT`(두 길이 합쳐서 센다 — ⓑ 1판 +
   ⓐ 1판 뒤 양쪽 거부). KST 경계로 초기화. 포기해도 돌아오지 않음. **`voided`면 돌아옴**(T13).
   한도에 걸린 ⓐ 시도가 **증서를 소비하지 않음**.
6. `self_win_*`(ⓑ2): 통과 제출 + 봇 시각을 뒤로 → 정산 → `finished`·승자=사용자·`win`·`+1`,
   `wins` 카운터 **0 그대로**, 봇 `player_stats` 0행, **`ai_judgment_jobs` 0행**.
7. `self_cl_*`(ⓑ3): 통과 제출인데 봇이 더 이르다 → `completed_loss`·-1.
8. `self_fail_*`(ⓑ4): 미달 제출 → `loss`·-1, 내 제출 행이 `meets_criteria=false`·`verdict_source='self'`,
   **잡 0행**(이 줄이 "ⓑ에 AI가 끼어들지 않는다"의 핵심 회귀다).
9. `self_none_*`(ⓑ1): 미제출 + 마감 → `settle_expired_battles()` → `loss`·-1.
10. `self_required_*`: ⓑ에서 `p_self_verdict`를 빼고 `accept_submission` → **`BOT_SELF_VERDICT_REQUIRED`**,
    제출 행이 생기지 않음. **= "판정 없는 제출"이 만들어지지 않는다**(자동 통과 복귀 방지).
11. `self_forbidden_*`: 사람 대결과 ⓐ에 `p_self_verdict=true` → **`BOT_SELF_VERDICT_FORBIDDEN`**.
12. `replace_*`(T17): 미달 → 다시 제출(통과) → `submitted_at`이 **갱신**되고 `meets_criteria`가 true로
    바뀜. `t_bot` 뒤 교체 → `SUBMISSION_LOCKED`. 한 장도 안 낸 상태에서는 `t_bot` 뒤 **첫 제출이
    되고 그 트랜잭션에서 종결**(모체 추기 유지).
13. `ai_pending_*`(ⓐ): 제출 후 정산 → `judging` 유지, 봇 판정 행이 **`deferred`**,
    **`ai_judgment_jobs` 1행**(kind=`min_criteria`, target=사용자), 내 제출 `meets_criteria is null`.
    **`resolve_battle`을 여러 번 불러도 잡이 1행**(멱등).
14. `ai_pass_*`/`ai_fail_*`(ⓐ2·ⓐ3): `record_min_criteria_verdict`로 통과/미달을 기록 →
    `finished`·`win +1` / `loss -1`, `verdict_source='ai'`, 잡 0행.
15. `ai_once_*`: 교체를 여러 번 한 뒤 종결까지 가도 **그 대결에 만들어진 잡이 1건**(누적 생성 수를 센다).
16. `ai_void_*`(ⓐ7): `fail_ai_judgment`를 4회 → `voided`, 점수·전적 미반영, 그날 횟수 반환,
    `voided` 알림 1행(봇 수신 0행).
17. `ai_none_*`(ⓐ1): 미제출 → 마감 → `loss -1`, **잡 0행**(판정 호출 0회).
18. `forfeit_*`(ⓑ5·ⓐ6): 봇이 승자, `forfeit -1`, `forfeited_by`=사용자, 횟수 미반환, 잡 0행.
    `judging`(ⓐ 대기)에서의 포기도 받아들여지고 잡이 지워짐(§3.3).
19. `wall_*`: 종결된 연습에 `submit_judgment` → `JUDGING_NOT_OPEN`, `judging`인 ⓐ에 →
    **`BOT_NO_JUDGMENT`**(새 벽). 판정 행을 지우고 다시 불러도 `BOT_NO_JUDGMENT`로 막힘
    (= 모체 W3의 "양성 대조"가 이제 **막힌다**).
20. `safety_*`: 판정 행 없이 `judging`에 세우고 기한을 넘겨 `close_expired_judging_windows()` →
    **ⓑ는 자동 승인으로 통과되지 않는다**(내 제출의 결론을 그 함수가 쓰지 않는다). ⓐ도 결론이 없으면
    `judging` 유지 + 잡 재생성.
21. `defense_*`(§1.5 방어선): ⓑ에서 `meets_criteria`를 강제로 null로 만든 뒤 `open_judging_window` →
    `false`로 적히고 `loss`로 종결(`judging`에 갇히지 않음).
22. `reveal_*`: `t_bot` 전 사용자 세션에서 `battle_submissions` 1행(내 것만), 종결 후 2행.
    `battles`를 어떤 컬럼으로 읽어도 `t_bot`이 없다. **`bot_judge`는 보인다**(숨길 값이 아니다).
23. `consent_*`: 동의 0행 사용자가 **ⓑ 시작·제출·판정·종결 전부 통과**, **ⓐ 시작은
    `CONSENT_REQUIRED`**. 철회가 **ⓐ만** 포기 처리하고 ⓑ는 `active` 그대로.
    `get_consent_withdrawal_impact`의 개수가 ⓑ를 세지 않고 제목을 함께 돌려줌.
24. `delete_*`: 탈퇴 → 진행 중 두 길 모두 `cancelled`, 점수 변동 0.
25. `expose_*`: `get_player_card(봇)` 거부, `list_open_recruits()`에 연습·봇 0건.
26. `perm_*`: anon·authenticated로 내부 함수(`start_bot_battle_row`·`bot_daily_battle_limit`·
    `bot_self_criteria_default`·`accept_submission`) 거부, authenticated로 세 앱 RPC 허용.
    `to_regclass('public.bot_battle_topics')`가 **null**(C 단계).
27. `human_*` **사람 대결 회귀**: 속도전·품질전 각 한 판(제출 → 상호 판정 → 불복 → AI 재판정 →
    종결)에서 점수 +3/-1/-3, 전적 카운터 증가, `verdict_source`가 `opponent`/`ai`,
    잡 생성 조건이 그대로 동작. **`deferred`가 사람 대결에 들어갈 수 없음**(`submit_judgment` 거부).

**기존 스모크 회귀**(고친 함수가 전부 이들의 사정권이다): `mutual_judge_rules.sql`,
`mutual_judge_flow_smoke.sql`, `resolve_battle_smoke.sql`, `ai_rejudgment_smoke.sql`,
`settle_expired_battles_smoke.sql`, `forfeit_battle_smoke.sql`, `ai_consent_smoke.sql`,
`delete_account_smoke.sql`, `notification_events_smoke.sql`, `criteria_smoke.sql`,
`criteria_cache_smoke.sql`를 **그대로 다시 돌린다.**

### 10.2 Dart 유닛 테스트 (`flutter test` — 판정·전이는 필수다)

| 무엇 | 대상 |
|---|---|
| 결과 부제 4분기 | `botResultSubtitle(outcome, meetsCriteria, hasSubmission, judge)` — ⓑ표 6칸·ⓐ표 8칸을 입력으로 전수 |
| 판정 출처 줄 | `botVerdictLine(verdictSource, meetsCriteria)` — `self`/`ai`/`auto`/null |
| ⓑ 단계 전이(T18) | `BotSelfJudgeStep` 전이 함수: 통과 → `confirming`(제출 없음), 확인 물러나기 → `judging`, 확인 → `submitting`, 미달 → `submitting`(확인 없음) |
| 입력 규칙 | `validateBotTitle`(빈·공백·61자), `validateSelfCriteriaList`(0~5줄·101자·공백 줄 제거) |
| 오류 코드 → 문구 | `botBattleStartErrorMessage`(새 코드 셋), `submissionErrorMessage(isBot:true)` |
| 봇 분기 getter | `BattleDetail.botJudge`, `showsJudgmentQuestions`(두 길 모두 false), `needsBotSettlePolling`(ⓐ judging에서 true·ⓑ judging에서 false), 판정 기한 줄이 봇전에서 null |
| 모델 파싱 | `Battle.botJudge`(`'ai'`/`'self'`/`'auto'`/null), `BotBattleSetup` |
| 한도 표시 | `botBattleDailyLeft`가 **서버가 준 limit**을 그린다(2를 앱이 하드코딩하지 않는다) |

### 10.3 Dart 위젯 테스트 (선택이지만 **T18은 넣는다**)

- 시작 화면: 제목이 비면 시작 비활성, 판정자 두 칸이 **둘 다 보이고** 고르면 사실 블록이 바뀜,
  0회면 두 길이 함께 막히고 안내가 보임, ⓑ에서 기준을 비우고도 시작 가능.
- **통과 확인 시트에 기준 문장과 사진 위젯이 함께 있는지**(T18의 조건을 테스트로 고정한다).
- ⓑ 판정 자리에 `통과/미달` 두 버튼만 있고 자유 텍스트 입력이 없는지.
- 상세: 봇전에 **불복 버튼이 없음**, ⓐ `judging`에 AI 대기 한 줄, 결과에 판정자 태그.

### 10.4 Deno

`deno test supabase/functions/_shared/` — **새 케이스 없음**(문구·프롬프트·알림 텍스트가 바뀌지
않는다). `schemas_test.ts`에 `self_verdict` 파싱 케이스를 더한다(불린 아님 → 거부, 없으면 null).

### 10.5 자동 테스트가 닿지 않는 자리 (명시)

실제 카메라, Gemini 응답 품질, `t_bot` 어긋남 구간의 체감, **T18이 실제로 거짓 판정을 억제하는지**
(측정 수단이 없다 — spec 트레이드오프), 고지 세 자리의 문장 일치.
**오너 실기기 체크리스트**: ⓑ 한 판(통과·미달·재촬영·확인에서 물러나기), ⓐ 한 판(기준 생성 →
확정 → 제출 → AI 결과), ⓐ 차단 주제로 ⓑ 전환, 동의하지 않은 계정으로 ⓑ 한 판, 철회 화면의 대상 표시,
하루 2회 소진.

---

## 11. 작업량과 쪼갤 수 있는 선 (설계자 눈 — 메인 세션이 이것으로 오너에게 묻는다)

**범위가 모체보다 커졌다.** 모체는 "운영자 묶음 + 자동 승인"이라 서버 변경이 한 방향이었는데,
이번에는 **판정 입력이 두 개 생기고**(ⓑ 제출 인자 / ⓐ 재판정 잡) **지우는 일**(T9)과 **고지**가
함께 온다. 체감 비중은 대략 **SQL 4 : 앱 4 : 테스트·고지 2**다.

| 덩어리 | 내용 | 없으면 무엇이 거짓이 되나 | 판단 |
|---|---|---|---|
| **1. 스키마 + 지우기**(A·C) | `bot_judge`·세 CHECK·백필·T9 제거 | T9가 안 지켜지고 ⓐ/ⓑ를 가를 값이 없다 | **P0** |
| **2. ⓑ 한 길 전체**(B 일부 + 앱) | `start_bot_battle_self`, `accept_submission` 5인자, `open_judging_window` 분기, 시작 화면, 판정 자리, 확인, 결과 문구 | 연습에 자동 통과가 남는다(T1 위반) | **P0** |
| **3. ⓐ 한 길 전체**(B 나머지 + 앱) | `start_bot_battle_ai`, `resolve_battle` 한 줄, 기준 생성 단계, 동의 관문, AI 대기, `voided`·횟수 반환 | 판정자 선택(T10)이 성립하지 않는다 | **P0**(단 결정 필요 1) |
| **4. 고지 네 자리 + 방침** | §8 | 동의 없이 사진이 Google로 나가는 고지 불일치 | **P0(법적)** — 3이 들어가는 순간부터 |
| **5. "하루 3번" 세 자리 + SQL 상한** | §7.1 | 앱이 자기 동작과 반대로 말한다 | **P0**(한 시간짜리 일) |
| **6. 스모크 다시 쓰기** | §10.1 | 판정·전이 회귀가 없다(CLAUDE.md 위반) | **P0** |
| 7. 철회 확인의 **대상 제목** 표시 | `active_titles` + 새 문구 | 개수만 보면 ⓑ 사용자가 "왜 0개지?"로 읽는다 | **P1 후보**(결정 필요 2) |
| 8. ⓐ 차단에서 ⓑ로 **한 번에 넘어가는 버튼** | `botBattleSwitchToSelf` | 안내 문장만 남고 사용자가 손으로 되돌아간다 | **P1 후보**(문장은 P0, 버튼은 P1 — 다만 버튼이 20줄이라 빼는 이득이 작다) |
| 9. 판정자 태그를 **내 대결 목록 카드**에도 | — | 아무것도. spec은 상세·결과·기록 셋만 요구한다 | **하지 않는다** |
| 10. P1-1(글자 수·입력 다듬기)·P1-2(프로필 봇전 줄)·P1-3(친절한 결과)·P1-4(판정자 기억) | — | 없음 | **배포 후**(spec 그대로) |

**쪼갤 수 있는 가장 큰 선은 3번(ⓐ)이다.** 빼면 서버에서 `resolve_battle`·`submit_judgment` 변경,
증서 흐름, 동의 관문, AI 대기 화면, `voided`·횟수 반환, 스모크 13~17이 전부 빠진다(**전체의 약 40%**).
대신 **판정자 선택이라는 기능의 심장이 없어지고**(T10) 화면이 다시 한 길이 되며, 고지 수정(4번)도
"내가 판정하는 연습 대결"을 말할 필요가 없어진다(지금 문장이 그대로 참이다 — 연습에서 나가는
데이터가 없으므로).

**설계자 권고: 3번을 빼지 않는다.** 근거 셋.
① spec은 네 판에 걸쳐 "판정자를 고른다"로 수렴했고 T10을 전제로 못 박았다 — 빼는 것은 설계 축소가
아니라 **기획 되돌리기**다.
② ⓑ만 내면 **"내가 판정"이라는 선택지가 선택이 아니게 되고**, 트레이드오프에 적힌 ⓐ의 값
("스스로 엄격하기 어려운 사람에게 심판을 붙이는 것")이 사라져 **연습이 다시 자기 신고 한 종류**가 된다.
③ ⓐ의 서버 쪽 추가분은 생각보다 작다 — `resolve_battle` **한 줄**과 `start_bot_battle_ai`
(기존 `create_battle` 본문의 증서 검사 복사)뿐이고, 기준 생성 화면은 **이미 있는 조각을 다시 쓰는
일**이다. 큰 비용은 ⓐ 자체가 아니라 **두 길을 한 화면에 올리는 일**이고 그것은 ⓑ만 내도 절반은 든다.

**대신 순서를 1 → 2 → 3 → 4~6으로 두고 2번이 끝난 지점에서 한 번 멈춘다.** 그 시점에 ⓑ가 끝까지
동작하므로(스모크 1~12·18~27 통과) 오너가 **실기기로 ⓑ를 겪어 본 뒤** 3번의 범위를 다시 판단할 수
있다. 그때까지 **고지(4번)는 손대지 않는다** — ⓐ가 없는 상태에서 고지를 미리 고치면 그 문장이 거짓이다.

---

## 12. 합격선 대조

| spec 합격선 | 어디서 지켜지나 |
|---|---|
| 자동 통과 경로가 없다 | `open_judging_window`의 결론 쓰기를 **봇 행으로 좁힌 것**(§4.5)과 `accept_submission`의 `BOT_SELF_VERDICT_REQUIRED`(§4.4). 스모크 8·10·20 |
| "미판정은 승인으로 간주"가 연습에 적용되지 않는다 | 그 조항의 구현(`close_expired_judging_windows`)이 연습에서 바꿀 것이 없다(§1.5). 스모크 20 |
| 판정 선택지가 통과/미달 둘뿐 | `p_self_verdict boolean` 하나. 자유 텍스트 컬럼을 쓰지 않는다(`reason` null) |
| 하루 2회를 두 길이 합쳐서 | `bot_daily_battles_used` + `bot_daily_battle_limit()` + 같은 advisory 키(§2.5). 스모크 5 |
| 두 길의 점수가 같다 | `bot_outcome_score_delta`를 **고치지 않는다**. 스모크 6~9·13~18 |
| 두 길 모두 `speed` | `start_bot_battle_row`가 `'speed'`를 박고 `battles_bot_speed_only_check`가 막는다 |
| 새 상태·새 알림 kind 없음, N4' 꺼짐 | §3.1·§0.3. `open_judging_window`의 봇 분기가 N4' 적재 앞에서 `return` |
| 불복·재심 없음, `disputed` 미도달 | 판정 입력 자리가 두 개뿐이고 둘 다 "다시 다투기"가 아니다. `submit_judgment`는 연습을 거부한다 |
| 승패·점수·상태를 서버가 정한다 | ⓑ가 보내는 것은 불린 하나이고 결론은 `resolve_battle`→`finalize_battle`이 낸다 |
| 사람 대결에 판정자 선택이 생기지 않는다 | `BOT_SELF_VERDICT_FORBIDDEN`(§4.4) + `bot_judge`가 `is_bot`에만 붙는 제약. 스모크 11·27 |
| 증명 불가 차단이 사람 대결·ⓐ에서 그대로 | `battle-criteria`를 고치지 않는다. ⓑ의 허용 근거는 "판정자가 나"이고 코드로는 **그 길이 Edge를 부르지 않는 것**이 전부다 |
| 쓰이지 않는 묶음 구조가 남지 않는다 | C 단계(§9) + §0.1. 스모크 26의 `to_regclass` null |
| **ⓑ** Gemini 0회 / 캐시 접촉 0 / 10회 미소비 | `start_bot_battle_self`·`accept_submission`에 그 계열 함수 호출이 없고, 잡 생성 식이 `bot_judge='ai'`를 요구한다(§1.3). 스모크 1·2·8 |
| **ⓑ** 동의 없이 전 과정 / 철회에 안 걸림 | 동의 검사가 ⓐ 쪽에만 있고 철회 범위가 `bot_judge='ai'`로 좁다. 스모크 23 |
| **ⓑ** `voided` 미도달 | 실패할 AI 호출이 없다(잡이 생기지 않는다). 스모크 8 |
| **ⓐ** 1판 최대 3요청 / 판정 1회 | 기준 생성은 기존 흐름 그대로, 판정 잡은 멱등하게 1건(§3.3). 스모크 15 |
| **ⓐ** 같은 질문·프롬프트·실패 처리 | `judge-dispute`·`prompts.ts`를 고치지 않는다 |
| **ⓐ** 캐시에 AI 원본만 | 적재 호출이 `generate` 경로에만 있는 기존 구조 그대로 |
| 과거 기록이 제목을 잃지 않는다 | `battles.title` 복사(§2.6). C 단계 적용 전 확인 질의 |

---

## 결정 필요

### 1. ⓐ(AI 판정)를 배포 전에 함께 넣는가 — **범위가 커진 데 대한 확인**

- **설계 권고: 넣는다**(§11의 근거 셋). 다만 **2번 덩어리(ⓑ)가 끝난 지점에서 한 번 멈추고**
  오너가 실기기로 겪어 본 뒤 계속한다. 고지 수정은 ⓐ를 켤 때 함께 한다.
- 빼기로 하면 함께 따라오는 것(미리 적어 둔다): 시작 화면에 판정자 선택이 사라지고 ⓑ 고정이 된다 /
  동의 고지 네 자리를 **지금 고치지 않는다**(현행 문장이 그대로 참이다) /
  `TODO_BACKLOG.md`에 "연습 대결 AI 판정(ⓐ)"을 배포 후 항목으로 올린다 /
  `resolve_battle`·`submit_judgment`·증서 흐름 변경이 전부 빠진다.
- **이 질문은 T10을 다시 여는 것이 아니라 배포 순서를 묻는 것이다.** T10이 유지되면 ⓐ는 P0다.

### 2. 철회 확인 화면의 점수 문장 — 지금 문장이 ⓐ에서 거짓이 된다

- `aiConsentWithdrawImpact`가 "포기(패배, **-3점**) 처리"라고 말하는데, 철회로 포기되는 것에
  **ⓐ 연습(-1점)**이 섞인다. spec이 이 자리를 적지 않았다.
- **설계 권고: 문장에서 점수를 뺀다** — `AI가 판정하는 대결 N개는 모두 포기 처리되고(각 대결의 패배
  점수가 적용돼요) 모집 중인 대결 M개는 취소돼요.` 근거: 두 점수를 한 문장에 넣으면 길고
  ("사람 대결은 -3점, 연습은 -1점"), 점수는 결과 화면이 실제 값으로 다시 말한다.
- 함께 묻는 것: **대상 제목 표시(§11의 7번)를 P0로 둘지.** 권고는 **P0 유지**다 — 진행 중 ⓑ가 있는
  사용자가 "0개"를 버그로 읽는 것이 spec이 지적한 바로 그 문제이고, 비용은 RPC 반환 한 칸 +
  문구 하나다.

### 3. 과거 연습 기록의 `bot_judge` 백필 값 — `'auto'`

- 2026-11-20~이번 적용 전의 연습 기록은 **판정 없이 자동 승인**됐다. `'self'`/`'ai'`로 백필하면
  거짓이고, 비워 두면 새 제약(`pair_check`)에 걸린다.
- **설계 권고: `'auto'`로 백필하고 그 값에는 판정자 줄·태그를 그리지 않는다**(§2.6). 코드가 그 값을
  새로 쓰는 자리는 없다.
- 오너 확인이 필요한 이유: **원격 데이터에 손을 대는 update**이고, 그 판들의 승/패·점수는 그대로
  남는다는 것을 함께 확인해야 한다(지우지 않는다).

### 4. ⓑ 기본 기준 문장의 문안

- 비워 두고 시작하면 **그 문장으로 내가 판정한다.** 초안:
  **`사진에 내가 하기로 한 일을 끝낸 모습이 보인다`**
- 다른 안: `사진에 그 일을 끝낸 결과가 보인다`(짧다) / `내가 하기로 한 일을 끝냈다`(사진을 말하지
  않아 증거 규칙과 어긋나 보인다).
- **설계 권고: 초안대로.** 근거: "눈으로 확인할 수 있는 최종 상태"라는 기존 기준 작성 규칙과 같은
  모양이고, 판정할 때 읽으면 **무엇을 보라는 말인지**가 분명하다. 서버
  (`bot_self_criteria_default()`)가 유일한 출처이고 앱은 받아서 보여 준다.

### 5. `accept_submission` 드롭·재생성과 `submit-evidence` 재배포를 **한 세션에** 할 수 있는가

- B 단계는 함수를 드롭하고 5인자로 다시 만든다. 옛 Edge는 기본값으로 계속 동작하지만(§4.4),
  **ⓑ 제출은 새 Edge가 있어야** 가능하다.
- **설계 권고: B 적용 직후 같은 자리에서 `supabase functions deploy submit-evidence`를 실행한다**
  (mutual-judge 4단계의 선례와 같은 순서). 오너만 할 수 있는 명령이라 미리 확인이 필요하다.
