# bot-battle-judged 1단계 리뷰 (reviewer, 2026-11-27)

- 대상: 커밋되지 않은 작업 트리 전체(`TODO_BACKLOG.md`·`docs/specs/nickname/` 제외)
- 기준: `spec.md`(T1~T19, 전제) / `design.md` §0·§3·§4·§9·§10·§12 / `plan.md` / `CLAUDE.md` / dev-standards
- 돌려 본 것: `flutter analyze`(0) / `flutter test`(1065 통과) / `deno test supabase/functions/_shared/`(72 통과)
- 원격은 **읽기 전용 SELECT만** 했다(`supabase db query --linked`). 쓰기·DDL·`db push`는 하지 않았다.

## 결론: 차단 2건

**가장 위험한 하나 — 차단 1.** A단계가 옛 `battles_bot_topic_pair_check`를 **지우지 않는데** 새
`start_bot_battle_row`는 `bot_topic_id`를 쓰지 않는다. 그래서 **B까지만 적용된 구간에서 연습 대결
시작이 두 길 모두 100% 실패**하고, 그 구간의 유일한 검증 수단인 `bot_battle_flow_smoke.sql`이
**첫 호출에서 check_violation으로 죽는다**(`SMOKE RESULT`를 못 본다). design §9가 적은
"B까지 적용된 상태: 연습 두 길이 RPC 직접 호출로 끝까지 돈다(스모크가 그 상태에서 전부 통과한다)"가
사실이 아니다.

---

## 차단 (고치지 않으면 적용 불가)

### 차단 1. `battles_bot_topic_pair_check`를 아무도 제때 지우지 않는다 — B 구간이 통째로 깨진다

| 자리 | 내용 |
|---|---|
| `supabase/migrations/20261127120000_bot_judge_schema.sql:48-52` | `battles_bot_judge_check`·`battles_bot_judge_pair_check`를 **더하기만** 한다 |
| `supabase/migrations/20261127120200_bot_topics_drop.sql:48` | `alter table public.battles drop constraint battles_bot_topic_pair_check;` ← **C에만 있다** |
| `supabase/migrations/20261127120100_bot_judge_rpc.sql:151-160` | insert 열 목록에 `bot_topic_id`가 없다(의도대로) |

원격의 현재 제약(읽기 전용 확인):

```
battles_bot_topic_pair_check | CHECK (((bot_topic_id IS NOT NULL) = is_bot))
```

A+B만 적용된 상태에서 `start_bot_battle_row`의 insert는 `is_bot = true`, `bot_topic_id = null`이므로
`(null is not null) = true` → **false → 제약 위반**. 즉 `start_bot_battle_self`·`start_bot_battle_ai`가
어느 경로로도 성공할 수 없다.

파급:

1. `plan.md` "적용 순서" 2번(**B 적용 → `functions deploy submit-evidence` → `db query -f
   bot_battle_flow_smoke.sql`**)이 성립하지 않는다. 스모크는 `supabase/tests/bot_battle_flow_smoke.sql:207`
   (`v_b_win := public.start_bot_battle_self(v_title, v_crit);`)에서 예외로 죽어 `do` 블록 전체가
   중단된다 — 실패 목록도, ok=false도 나오지 않는다.
2. design §9 "쪼개도 안전한 이유"의 B 구간 서술과 `plan.md` "적용 후 확인 필요" 1번(옛 Edge로 사람 대결
   제출이 되는지 확인)은 사람 대결에는 맞지만, **연습 대결이 B 구간에서 돈다는 전제는 거짓**이다.

수정 예 — 제약 하나를 지우는 것은 파괴적이지 않으므로(C가 지우는 테이블·컬럼과 성질이 다르다)
**A로 옮긴다.** A단계 뒤 옛 `start_bot_battle(uuid)`는 `bot_judge` 때문에 이미 깨지므로 잃는 것이 없다.

```sql
-- 20261127120000_bot_judge_schema.sql: 새 pair_check를 더하기 **전에**
alter table public.battles drop constraint battles_bot_topic_pair_check;
```

그리고 `20261127120200_bot_topics_drop.sql:48`의 같은 줄을 지운다(컬럼 drop만 남는다 — FK는 컬럼과
함께 사라지므로 `drop table`은 그대로 막히지 않는다).

### 차단 2. `resolve_battle`의 ⓐ 분기(판정 로직)가 회귀 테스트 0건으로 원격에 적용된다

바뀐 자리: `supabase/migrations/20261127120100_bot_judge_rpc.sql:537-541`

```sql
    if v_a_sub.id is not null
       and v_a_sub.meets_criteria is null
       and (v_opponent_judgment.min_verdict = 'reject'
            or (v_opponent_judgment.min_verdict = 'deferred' and v_battle.bot_judge = 'ai')) then
      perform public.ensure_ai_judgment_job(p_battle_id, 'min_criteria', v_battle.creator_id);
```

- `CLAUDE.md` "하지 말 것": **테스트 없이 판정 로직 수정.** 이 조건은 재판정 잡을 만드는 유일한 지점이고,
  `ensure_ai_judgment_job`을 부르는 자리가 코드 전체에서 `resolve_battle` 하나임을 확인했다.
- design §10.1-13(`ai_pending_*`)이 바로 이 한 줄의 회귀인데 **스모크에서 빠졌다**
  (`supabase/tests/bot_battle_flow_smoke.sql:62-66` "이 파일이 다루지 않는 것").
- **빠진 이유가 13번에는 해당되지 않는다.** 그 주석은 "`record_min_criteria_verdict`가 임대 토큰을
  요구하므로 `claim_ai_judgment`까지 끌고 와야 한다"고 적었는데, 13번은 토큰이 필요 없다 —
  **제출 → `settle_bot_battle` → `judging` 유지 + 봇 판정 행 `deferred` + `ai_judgment_jobs` 1행 +
  내 제출 `meets_criteria is null` + `resolve_battle` 재호출 멱등**이 전부다. 17번(`ai_none_*`:
  미제출 → 마감 → `loss -1`, 잡 0행)도 토큰이 필요 없다. 토큰이 필요한 것은 14~16번이다.
- 지금 스모크가 덮는 것은 "ⓑ·사람 대결에 이 조건이 번지지 않는다"(8번 `self_fail_jobs`, 27번
  `human_reject_jobs`)뿐이고, **새 조건식 자체가 맞는지는 아무도 보지 않는다.** 틀려서 잡이 생기지
  않으면 ⓐ는 `judging`에 영구히 갇힌다(그 상태를 꺼내 줄 장치가 `resolve_battle` 하나이고,
  `close_expired_judging_windows`도 그 함수만 부른다).

수정 예 — 스모크에 두 절을 지금 더한다. ⓐ 대결은 이미 `v_b_ai`로 만들어져 있고, 필요한 것은
"제출 → 봇 시각 당기기 → `settle_bot_battle` → 네 키 읽기"다.

```sql
  -- 13. ai_pending_*: ⓐ는 판정 창에 머물고 잡이 딱 1건 생긴다
  perform public.accept_submission(v_a, v_b_ai, v_b_ai::text || '/' || v_a::text || '/p.jpg', now());
  update public.battle_submissions set submitted_at = now() - interval '1 minute'
  where battle_id = v_b_ai and user_id = v_bot;
  v_settle_one := public.settle_bot_battle(v_b_ai);
  perform public.resolve_battle(v_b_ai);          -- 멱등: 두 번 불러도 1건
  v_actual := v_actual || jsonb_build_object(
    'ai_pending_status', v_settle_one,                                          -- 'judging'
    'ai_pending_bot_verdict', (select min_verdict from public.battle_judgments
                               where battle_id = v_b_ai and judge_id = v_bot),  -- 'deferred'
    'ai_pending_my_row', (select coalesce(meets_criteria::text, 'null')
                          from public.battle_submissions
                          where battle_id = v_b_ai and user_id = v_a),          -- 'null'
    'ai_pending_jobs', (select concat_ws('/', count(*)::text, max(kind),
                                         (max(target_id::text) = v_a::text)::text)
                        from public.ai_judgment_jobs where battle_id = v_b_ai)  -- '1/min_criteria/true'
  );
```

(이 절을 더하면 `gate_jobs_bot`·`gate_jobs_delta` 기대값이 함께 바뀐다 — 경고 5 참고.
11번의 `self_forbidden_ai`가 `v_b_ai`를 쓰므로 **그 뒤에** 놓아야 한다.)

---

## 경고

### 경고 1. 스모크 기대값 둘이 C 적용 전에는 반드시 실패한다 — "B 직후 스모크"가 성립하지 않는다

- `supabase/tests/bot_battle_flow_smoke.sql:1232` — `'perm_topics_table', 'null'`
- `supabase/tests/bot_battle_flow_smoke.sql:1153` — `'reveal_battle_bot_cols', 'bot_judge'`
  (C 전에는 `bot_judge,bot_topic_id`가 나온다)

차단 1을 고쳐도 이 두 키 때문에 B 직후 실행은 `ok=false`로 끝난다. 운영자가 "원래 실패하는 둘"을
기억해야 하는 상태는 다음번에 **진짜 실패를 섞어 넘기게** 만든다. 수정 예: 파일 머리에
"**B 직후 실행에서는 `perm_topics_table`·`reveal_battle_bot_cols` 두 키가 실패한다(C가 지우는 것을
본다). 그 둘만 실패하면 통과로 읽는다**"를 명시하거나, 두 키를 C 뒤에만 돌리는 절로 떼어 낸다.

### 경고 2. `start_bot_battle_ai`의 새 거부 조건 `type <> 'speed'`가 테스트되지 않는다

- 구현: `supabase/migrations/20261127120100_bot_judge_rpc.sql:296-303`
- 스모크 4번(`supabase/tests/bot_battle_flow_smoke.sql:339-345`)은 **재사용 한 건만** 본다.
  design §10.1-4는 "같은 증서 재사용·차단된 증서·24시간 지난 증서·**`quality` 증서** → `CHECK_INVALID`"
  네 가지를 요구했다.
- `type <> 'speed'`는 `create_battle`에 없는 **이 함수만의 새 조건**이고, 뚫리면 다른 제약이 잡아 주지
  않는다. `start_bot_battle_row`가 `type`에 `'speed'`를 박고 `superiority_criteria`를 null로 넣으므로
  `battles_superiority_by_type`·`battles_bot_speed_only_check` 둘 다 통과한다 — 결과는
  **품질전용 최소 기준이 속도전 연습에 들어가고 우열 기준은 조용히 버려지는 것**이다.
- 수정 예(스모크 4번에 한 블록):

```sql
  insert into public.criteria_checks (user_id, action, title, type, min_criteria, superiority_criteria, provable)
  values (v_a, 'generate', '품질 증서', 'quality', '["보인다"]'::jsonb, '["더 깔끔하다"]'::jsonb, true)
  returning id into v_check_q;
  begin
    perform public.start_bot_battle_ai(v_check_q);
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    v_err_quality := coalesce(v_hint, '(힌트 없음)');
  end;
  -- 기대: 'CHECK_INVALID'   (gate_checks 기대값 '4' → '5'로 함께 고친다)
```

### 경고 3. `lib/core/strings.dart:406`의 주석이 B 적용 뒤 서버 코드와 어긋난다

```dart
  // 철회는 봇전을 포기 처리하지 않는다(서버 `withdraw_ai_consent`가 `and not is_bot`으로 좁힌다).
  static const aiConsentWithdrawAfter = '다시 동의하기 전까지 사람과 대결할 수 없어요. 진행 중인 연습 대결은 그대로 이어져요.';
```

새 조건은 `and (not is_bot or bot_judge = 'ai')`
(`supabase/migrations/20261127120100_bot_judge_rpc.sql:778-780`·`837-839`).
**문구 자체는 아직 참이다**(ⓐ를 앱이 시작할 수 없어 `bot_judge='ai'` 행이 생기지 않는다) — 그래서
문장을 덩어리 4로 미룬 판단은 맞다. 그러나 **주석이 가리키는 코드가 이미 바뀌었으므로** 주석은
지금 고쳐야 한다. 이 저장소에서 주석은 결정 기록이고, 다음 사람이 `and not is_bot`을 찾다가 못 찾는다.

수정 예:

```dart
  // 철회는 **AI가 판정하는** 대결만 포기 처리한다(서버 `withdraw_ai_consent`가
  // `and (not is_bot or bot_judge = 'ai')`로 좁힌다). 내가 판정하는 연습은 그대로 이어진다.
  // 이 문장은 ⓐ를 앱에서 시작할 수 있게 되는 단계(덩어리 4)에서 함께 고친다.
```

### 경고 4. "거부가 행을 남기지 않았다" 단언 셋이 공허하다 — 이 파일이 스스로 적은 함정 2에 걸렸다

| 키 | 줄 |
|---|---|
| `start_self_invalid_no_rows` | `supabase/tests/bot_battle_flow_smoke.sql:316-318`(값), `1118`(기대) |
| `self_required_rows` / `self_required_flag` | `supabase/tests/bot_battle_flow_smoke.sql:586-589` |
| `self_forbidden_no_rows` | `supabase/tests/bot_battle_flow_smoke.sql:625-627` |

세 키 모두 **`begin ... exception when others` 블록 안에서** 호출한 뒤 블록 **밖에서** 센다. 그 블록은
서브트랜잭션이라 예외가 나면 그 안의 쓰기가 전부 되돌아간다 — 이 사실을 파일 머리 "함정 2"
(`:17-19`)가 직접 적어 두었다. 즉 **구현이 거부 전에 행을 남기더라도 이 단언은 통과한다.**
짝이 되는 `*_hint` 키가 실패하므로 전체가 통과하지는 않지만, 세 키는 독립 증거를 주지 않으면서
"행이 남지 않는지 확인했다"고 읽힌다(design §10.1-3·10·11이 요구한 것이 바로 그 독립 증거다).

수정 예: 키를 지우거나, 주석을 "힌트 키의 중복 확인 — 서브트랜잭션 롤백 때문에 독립 증거가 아니다"로
바꾼다. 같은 성질인 `limit_check_alive`(`:391-393`)는 이미 "약한 증거"라고 적어 두었다.

### 경고 5. `gate_jobs_bot` 기대값이 ⓐ에서 거짓이 될 규칙을 "합격선"으로 적었다

- `supabase/tests/bot_battle_flow_smoke.sql:1083-1084`(값) / `:1266`(기대 `'0'`)
- 주석: `-- 잡은 사람 대결의 불복 한 건뿐이다(연습 대결 어디에서도 생기지 않았다).`

연습 대결에 잡이 생기지 않는 것은 **ⓑ의 합격선**이고 ⓐ는 반대로 **1건 생겨야 한다**. 지금 0인 것은
이 스모크에 `judging`까지 간 ⓐ가 없기 때문이고, 차단 2의 13번을 더하면 이 키가 깨진다.

수정 예:

```sql
    'gate_jobs_self', (select count(*)::text from public.ai_judgment_jobs j
                       join public.battles b on b.id = j.battle_id
                       where b.is_bot and b.bot_judge = 'self'),   -- ⓑ의 합격선
```

### 경고 6. ⓑ 방어선이 쓰는 `verdict_source = 'self'`는 사용자가 하지 않은 일을 했다고 말한다

`supabase/migrations/20261127120100_bot_judge_rpc.sql:412-420`

```sql
    if v_battle.bot_judge = 'self' then
      update public.battle_submissions
      set meets_criteria = false, verdict_source = 'self'
```

앱은 이 값을 `botVerdictLine('self', false)`로 읽어 **"내가 기준에 못 미친다고 판정했어요"**를 그린다
(`lib/features/battle/domain/bot_battle_rules.dart:156-163`,
`lib/features/battle/presentation/evidence_section.dart:460-468`). 그런데 이 블록이 도는 순간은
**정의상 "그 행이 어떻게 생겼는지 모르는" 상황**(도달 불가인데 생겼다)이므로, 사용자가 판정했다고
말할 근거가 없다. design §1.5는 "`false`로 적고 종결로 보낸다"까지만 요구했고 `verdict_source`를
지정하지 않았다.

수정 예: `verdict_source`를 건드리지 않는다(원격 제약이 `CHECK (verdict_source in (...))`라 null은
통과한다 — 읽기 전용 확인). `min_verdict_effect`가 `deferred` + `false`에서 `fail`을 내므로 결론은
똑같고, 앱은 `botVerdictLine(null, false)` → null이라 **아무 줄도 그리지 않는다.**
스모크 `defense_row` 기대값은 `'false'`로 함께 고친다(`concat_ws`가 null 인자를 건너뛴다).

### 경고 7. `submit_judgment`의 벽 위치가 design §10.1-19와 어긋나는데 plan에 기록이 없다

- `supabase/migrations/20261127120100_bot_judge_rpc.sql:669-674`: `is_bot` 벽이 **상태 검사보다 앞**이다.
- design §4.5는 "참가자 검사 뒤에"라고만 적었으므로 위치 자체는 어긋나지 않지만, design §10.1-19가
  적은 **"종결된 연습에 `submit_judgment` → `JUDGING_NOT_OPEN`"이 더 이상 참이 아니다**
  (`BOT_NO_JUDGMENT`가 먼저 난다).
- 스모크는 코드와 맞게 `wall_finished = 'BOT_NO_JUDGMENT'`를 기대한다(`:1196`) — 즉 **구현과 테스트는
  일치하고 design만 낡았다.** 동작상 더 나은 선택(벽이 상태가 아니라 `is_bot`)이므로 고치라는 뜻이
  아니라, `plan.md` "설계와 다르게 한 자리"에 6번째 항목으로 **기록**을 남기라는 뜻이다.

### 경고 8. 멈춤 지점의 ⓐ 칸 때문에 `botBattleEntryHint`가 절반만 참이다

- `lib/core/strings.dart:285` — `'제목을 쓰고 판정자를 골라 바로 시작해요. 하루 2번까지.'`
- `lib/features/battle/presentation/bot_battle_start_screen.dart:178-187` — ⓐ를 고르면
  `botBattleJudgeAiNotReady`만 보이고 **시작 버튼이 없다.**

입구에서 "판정자를 골라 바로 시작해요"를 읽고 들어와 ⓐ를 누른 사용자는 시작할 수 없다.
`plan.md` "임시로 둔 것"이 이 상태를 오너 판단 재료로 남긴 것은 이해하지만, **입구 문구는 그 결정에
맞춰 임시로 함께 좁히는 쪽이 거짓이 없다.**

수정 예(둘 중 하나):
- 입구 문구를 `'제목을 쓰고 바로 시작해요. 하루 2번까지.'`로 두고, ⓐ를 켤 때 지금 문장으로 바꾼다.
- 또는 `JudgmentChoicePair`에서 ⓐ 칸을 숨긴다(plan이 "한 줄 바꿀 수 있다"고 적은 쪽).

---

## 제안

### 제안 1. 원격에 연습 대결 행이 **0개다** — 백필·`'auto'` 갈래의 근거가 지금은 비어 있다

읽기 전용 확인 결과:

```
bot_battles       = 0     (select count(*) from public.battles where is_bot)
bot_unfinished    = 0     (pending/active/judging)
nonbot_with_topic = 0
topics            = 8     (bot_battle_topics)
```

따라서

- A의 백필(`20261127120000_bot_judge_schema.sql:42`)은 **0행**을 고친다.
- `open_judging_window`의 `bot_judge = 'auto'` 갈래(`20261127120100_bot_judge_rpc.sql:421-427`,
  plan "설계와 다르게 한 자리" 5)는 **처음부터 도달하지 않는 코드**다. 그 주석의
  "적용 직후의 짧은 구간에만 쓰이는 분기다"는 사실이 아니다 — 들어올 과거 기록이 없다.
- C의 가장 큰 위험으로 지목된 **"과거 연습 기록이 제목을 잃지 않는지"는 잃을 기록이 없어 자동으로
  참이다.** C 파일 머리의 적용 전 확인 질의 둘도 지금 이미 0/0이다(한 번 더 보는 것은 그대로 두는 게 좋다).

갈래를 지울지는 오너 판단(다른 환경·향후 데이터를 위한 보험)이지만, 최소한 주석은
"원격에 과거 기록이 0건이라 지금은 도달하지 않는다 — 다른 환경을 위한 보험이다"로 고치는 쪽이 정확하다.

### 제안 2. 복사·재정의한 함수에서 원본 설명 주석이 몇 줄 사라졌다

원본과 대조해 확인한 자리(동작 차이는 없다):

- `resolve_battle`: "claim·fail도 종결 상태를 보고 버리지만, **Vault 값이 없어 발송이 멈춘 동안에는
  아무도 그 잡을 집지 않아 고아로 남는다** - 그래서 여기서 지운다"
  (`20261029120000_ai_rejudgment.sql` → `20261127120100:573`에서 한 줄로 줄었다)
- `resolve_battle`: "status='active'로 불렸을 때는 판정이 있을 수 없다…" / "creator_judgment =
  creator_id가 낸 판정(= 상대 제출에 대한 판정 + 자기 우열 선택)"
- `submit_judgment`: "승인 경로는 결론 계산에 쓰이지 않지만… verdict_source" (`:723` 앞)
- `open_judging_window`: "봇전에서 이 컬럼의 뜻은 '제출 행이 있는가'가 아니라 '그 제출이 공개됐는가'다"

이 저장소는 주석이 결정 기록이라, 함수를 다시 쓸 때 **원본 주석을 함께 옮기는 쪽**이 낫다.

### 제안 3. `get_bot_battle_setup`의 로그인 가드가 첫 줄이 아니다

`supabase/migrations/20261127120100_bot_judge_rpc.sql:57-66` — `declare`에서 `auth.uid()`와
`public.bot_daily_battle_limit()`을 먼저 부른 뒤 가드가 온다. 둘 다 부작용이 없어 위험은 없지만,
`CLAUDE.md`는 "첫 줄에 가드"로 적었다. `v_user := auth.uid()`를 declare에 두는 것은 기존 함수들의
패턴이지만(`withdraw_ai_consent` 등) **다른 함수 호출을 가드 앞에 두는 것은 새로 생긴 모양**이다.

```sql
declare
  v_user uuid := auth.uid();
  v_limit integer;
  v_used integer;
begin
  if auth.uid() is null then
    raise exception '로그인이 필요합니다.';
  end if;
  v_limit := public.bot_daily_battle_limit();
```

### 제안 4. `botBattleSelfFailedNotice`가 교체가 닫힌 뒤에도 보인다

`lib/features/battle/presentation/evidence_section.dart:271-279` — 그 분기에는 `다시 찍기`가 없고
마감 안내 패널이 이미 붙는다. 문장이 "봇이 완료하기 **전이면** 다시 찍어…"라는 조건절이라 거짓은
아니지만(코드 주석도 그 점을 적었다) 두 줄이 겹쳐 읽힌다. 교체가 닫힌 쪽에서는
"기준에 못 미친다고 판정했어요."까지만 보여 주는 쪽이 깔끔하다.

### 제안 5. `submit-evidence`를 B보다 먼저 배포하면 **사람 대결 제출까지 죽는다** — 그 한 줄을 코드 옆에 남기자

새 Edge는 `p_self_verdict`를 **언제나** 보낸다(`supabase/functions/submit-evidence/index.ts:62-66`).
4인자 함수만 있는 동안에는 PostgREST가 그 인자 집합을 가진 함수를 찾지 못해 **모든 제출이 실패**한다.
`plan.md` "적용 순서" 2번이 순서를 맞게 적었으므로 지금 문제는 아니지만, 커밋 4번과 `index.ts`에
"**B(20261127120100) 적용 뒤에 배포한다**" 한 줄을 남기면 사고가 줄어든다.

반대 방향(B만 적용, Edge는 옛 것)은 안전하다. 확인한 것 둘:

- 원격의 `accept_submission`은 지금 **4인자 하나뿐**이라 드롭·재생성에 과부하 모호성이 없다.
- SQL 안에서 `accept_submission`을 참조하는 함수가 **자기 자신뿐**이다 → `drop function`이
  `cascade` 없이 지워진다(plan "적용 후 확인 필요" 2번 해소).

### 제안 6. `battles.status` 주석 한 문장이 사람 대결을 설명하지 못한다

`supabase/migrations/20261127120200_bot_topics_drop.sql:70`:
`'** judging에 머무는 경우는 AI 판정을 기다리는 연습 대결(bot_judge=ai)뿐이고 **'`

앞뒤 문장이 연습 대결을 말하고 있어 맥락으로는 읽히지만, 문장만 떼면 **사람 대결의 24시간 판정 창이
사라진다.** `'연습 대결에서 judging에 머무는 경우는 …뿐이고'`로 한 단어만 넣으면 된다.

---

## 확인했고 문제가 없는 자리 (기획의 합격선 위주로 직접 따라간 것)

### T1 — 사용자 제출이 자동 통과될 경로가 남지 않았다 (통과)

`meets_criteria`를 쓰는 자리를 전수 확인했다(마이그레이션 grep + 원격 함수 목록).

| 쓰는 자리 | 연습 대결에서 |
|---|---|
| `accept_submission` | ⓑ는 `p_self_verdict`(필수), ⓐ·사람은 null. `BOT_SELF_VERDICT_REQUIRED`/`FORBIDDEN` 두 벽 |
| `open_judging_window` | **봇 행으로 좁혔다**(`user_id = public.bot_user_id()`). 사용자 행은 (4-b)의 `self`→false / `auto`→true 둘만 |
| `close_expired_judging_windows` | 아래 별도 검산 |
| `record_min_criteria_verdict` | AI(ⓐ 전용) |
| `submit_judgment` | 연습 대결 거부(`BOT_NO_JUDGMENT`) |
| `record_speed_verdict`·`record_quality_verdict` | **원격에 존재하지 않는다**(옛 AI 판정기 잔재, 이미 드롭됨 — 읽기 전용 확인) |

덧붙여 `battles`·`battle_submissions`·`battle_judgments`에 **authenticated용 INSERT/UPDATE 정책이
하나도 없다**(원격 `pg_policies` 확인: SELECT 정책 5개뿐). 사용자가 `bot_judge`를 `'auto'`로 바꿔
자동 통과를 얻는 길도 없다(그 컬럼을 update하는 함수도 없다).

### plan.md "설계와 다르게 한 자리" 1번의 "도달 불가" 논증 — 맞다, 다만 근거가 하나 더 있다

`close_expired_judging_windows`(`20260922120000_judging_window.sql:712-746`)는
`insert ... on conflict do nothing` 뒤의 `if found`로 결론을 쓴다. plpgsql의 `FOUND`는 영향 행이
0이면 false이므로, 판정 행이 이미 있으면 결론을 건드리지 않는다. 연습 대결에서 그 함수가 보는
상태를 전수 열거하면:

| 상태 | 판정 행 | 결과 |
|---|---|---|
| ⓐ, 내가 제출함 | 사용자 `approve` + 봇 `deferred`(둘 다 `open_judging_window`가 **같은 트랜잭션**에) | 두 insert 모두 충돌 → `found` false → **결론 안 건드림** (통과) |
| ⓑ, 내가 제출함 | 같음 | `open_judging_window`가 그 트랜잭션에서 종결하므로 `status='judging'` 필터에 애초에 걸리지 않는다 (통과) |
| 내가 제출 안 함 | 사용자 `approve` 1행(봇 행은 `if v_creator_submitted`로 안 만든다) | `resolve_battle`이 `none`/`pass` → **finish_b로 즉시 종결** → `judging`에 남지 않는다 (통과) |

세 번째 줄이 plan의 논증에 **빠져 있던 보강**이다: 봇 행이 없는 상태는 존재하지만 그 상태는
`judging`에 **머물지 않는다**(`judging_gate`가 속도전 한쪽 제출에서 `open`을 주고
`open_judging_window`가 사용자 자동 승인 1행을 **무조건** 넣기 때문이다). 그래서 "판정 행이 하나도
없는 `judging` 연습 대결"도, "봇 행만 없는 `judging` 연습 대결"도 도달 불가다. 결론: `close_expired`를
고치지 않은 판단은 옳다.

스모크 `safety_*`가 **도달 가능한 상태**(판정 두 행 + 기한 경과)를 보도록 바꾼 것도 맞고,
기대값(`safety_row = 'false/self'`, `safety_outcome = 'loss/-1'`)이 코드와 일치하는 것을 손으로
따라가 확인했다.

### ⓑ에 Gemini 호출이 생길 경로가 없다 (통과)

- `ensure_ai_judgment_job`을 부르는 곳은 `resolve_battle` **하나**(전 마이그레이션 grep)이고, 그
  함수 안의 세 자리 전부 ⓑ에서 거짓이다.
  - a쪽: `bot_judge = 'ai'`를 함께 요구한다. 더해 ⓑ의 사용자 제출은 `meets_criteria`가 non-null이라
    `v_a_sub.meets_criteria is null`에서 이미 걸린다(이중 보호). 애초에 ⓑ에서는 `v_a_effect`가
    `pending`이 아니므로 **`if pending` 블록에 들어가지 않는다.**
  - b쪽: `v_creator_judgment.min_verdict = 'reject'`를 요구 — 연습에서 사용자 판정 행은 서버가 넣는
    `approve`뿐이고 `submit_judgment`가 거부되어 `reject`가 들어올 길이 없다.
  - 우열: `type = 'quality'`만. 연습은 `speed` 전용(`battles_bot_speed_only_check`).
- `start_bot_battle_self` 본문에 `begin_criteria_call`·`lookup_criteria_cache`·`put_criteria_cache`·
  `ensure_ai_judgment_job`이 하나도 없다.
- 앱 ⓑ 경로(`bot_battle_start_screen.dart`)가 `battleCriteriaRepository`를 부르지 않는다.

### T18 — 확인을 거치지 않고 통과가 기록될 길이 앱에 없다 (통과)

`lib/features/battle/presentation/evidence_section.dart`에서 `_submit`을 부르는 자리는 셋뿐이다.

| 줄 | 호출 | 연습(ⓑ)에서 |
|---|---|---|
| `:94` | `_submit(selfVerdict: passed)` | `_selfVerdict` 안. `passed == true`면 **확인 시트가 true를 돌려준 뒤에만** 이 줄에 도달한다(`:81-91`) |
| `:165` | `_submit()` | 품질전 확인 대화상자 경로 — 연습은 `speed` 전용이라 도달 불가 |
| `:216` | `onPressed: _submit` | `detail.isSelfJudged`면 `:201-210`에서 **먼저 return**하므로 ⓑ에서는 만들어지지 않는 위젯 |

`bot_self_judgment_test.dart`의 단언이 공허하지 않다: 통과 직후 `sentVerdicts`가 `isEmpty`,
물러난 뒤에도 `isEmpty`, 확인 뒤에 `[true]`. 세 단언이 같은 경로에서 서로 배타적이라 단계 기계가
틀리면 반드시 하나가 깨진다.

### 그 밖에 대조해 통과한 것

- **RPC 권한 두 겹**: 새 앱 RPC 셋(`get_bot_battle_setup`·`start_bot_battle_self`·`start_bot_battle_ai`)
  전부 `revoke ... from public, anon` + `grant ... to authenticated`. 내부 전용 셋
  (`bot_daily_battle_limit`·`bot_self_criteria_default`·`start_bot_battle_row`)은 `authenticated`까지
  회수. 드롭·재생성한 `accept_submission`만 revoke/grant를 **다시 썼다**(`:1095-1098`) — `create or
  replace`로 고친 다섯(`open_judging_window`·`resolve_battle`·`submit_judgment`·
  `withdraw_ai_consent`·`get_consent_withdrawal_impact`)은 GRANT가 보존되므로 생략이 맞다.
- **로그인 가드**: 앱 RPC 셋에 전부 있다(제안 3의 순서 문제만). `start_bot_battle_row`는 내부 전용 +
  주석에 예외 이유 명시.
- **`is distinct from`**: 참가자 검사 네 자리 모두(`:664-665`, `:705-706`, `:934-935`) 그렇게 쓴다.
  `auth.uid() not in (...)` 형태가 새 코드에 없다.
- **제약 이름**: 드롭 대상 셋이 원격에 정확히 그 이름으로 있다(읽기 전용 확인) —
  `battle_submissions_verdict_source_check`, `battle_judgments_min_verdict_check`(컬럼 인라인 CHECK의
  자동 이름), `battles_bot_topic_pair_check`.
- **`$$` 짝**: A 6개(함수 3), B 20개(함수 10), C 0개 — 전부 짝이 맞는다. 인접 문자열 리터럴 연결
  (`comment on ... is` 뒤 줄바꿈 + 다음 리터럴)은 줄바꿈이 있어 Postgres가 이어 붙인다(기존
  마이그레이션과 같은 패턴).
- **C의 의존 객체 정리**: `bot_topic`을 참조하는 함수가 `start_bot_battle` **하나**이고 C가 그것을
  먼저 드롭한다. FK는 `battles_bot_topic_id_fkey` 하나이고 컬럼과 함께 사라진다.
  `bot_battle_topics`의 RLS 정책은 **0개**라 C 주석의 "정책 0개" 서술이 맞다.
  남기는 두 인덱스(`battles_bot_active_idx`·`battles_bot_creator_started_idx`)는 `bot_topic_id`를
  쓰지 않는다(원격 정의 확인).
- **봇 참가자 행**: `create_battle_participants` 트리거의 **현재 원격 정의가 생성자 행 하나만** 넣는다
  (읽기 전용 확인). 그래서 `start_bot_battle_row`의 봇 행 insert가 충돌하지 않고 참가자가 2행이 된다 —
  마이그레이션 주석(`:162`)이 정확하다.
- **`concat_ws`의 불리언 함정(2026-11-24 nickname 리뷰에서 찾은 패턴)**: 이번 두 파일에서는
  **인자마다 `::text`**를 붙였다(`bot_battle_rules.sql:171-184`, `bot_battle_flow_smoke.sql:929-939`).
  캐스트 없는 `concat_ws`는 전부 정수 열(`score,wins,losses,draws`)이거나 텍스트라 안전하다.
  stable 함수를 미참조 서브질의에 넣는 두 번째 함정도 없다(모두 최상위 `select`/`perform`).
- **`bot_battle_rules.sql`의 지금 검산 가능한 행**: 원격 probe로 1~12·20·21·22·23·46·52·53·60·61·62(앞)를
  실제 값과 대조해 전부 기대값과 일치함을 확인했다(`bot_outcome_score_delta('win')=1`,
  `'1/연습 봇'`, `captured_at`의 `is_nullable='YES'`, `authenticated`의 점수표 EXECUTE=false 등).
- **`t_bot` 구간**: `floor(600 * (0.50 + 0.35*random()))` → 300~509초, `least(..., deadline - 1s)`가
  600초에 닿지 않는다. 스모크 1번의 `300 <= x <= 510` 단언과 맞다.
- **`self_none_judgments = '1/true'`**: `judging_gate`가 속도전 한쪽 제출 + 마감에서 `open`을 주므로
  `open_judging_window`가 불리고 사용자 `approve` 1행만 생긴다 — 기대값이 맞다(직접 따라갔다).
- **Dart/서버 한도 일치**: `criteriaMaxCount=5`·`criterionMaxLength=100`·`battleTitleMaxLength=60`이
  `is_criteria_list`(1~5줄·100자)와 `start_bot_battle_row`의 1~60자와 같다.
- **`get_consent_withdrawal_impact`에 칸이 하나 늘어도 앱이 깨지지 않는다**:
  `lib/features/battle/data/ai_consent.dart:26-27`이 키 기준 파싱이라 `active_titles`를 무시한다.
  기존 두 칸의 이름·뜻은 그대로다(plan "적용 후 확인 필요" 3번 해소).
- **에러를 삼킨 자리 없음**: 새 화면·시트·판정 자리의 catch는 전부 `debugPrint` + 스낵바(또는
  화면의 `StatusMessage.error` + `다시 시도`). `CLAUDE.md`의 예외 목록을 새로 늘리지 않았다.
- **빌드·테스트**: `flutter analyze` 0 / `flutter test` 1065 통과 / `deno test` 72 통과.
  (`'self_verdict': ?selfVerdict`의 null-aware map entry 문법도 분석을 통과한다.)
- **원격은 이 세 파일만 pending이다**(`supabase_migrations.schema_migrations` 최신 = `20261124140100`).

## 아직 아무도 보지 못한 자리 (적용 전에 알고 들어가야 하는 것)

1. **SQL은 한 줄도 실행되지 않았다.** 위 "확인했고 문제가 없는 자리"는 전부 **눈과 원격 읽기**로 한
   검산이다. 차단 1을 고친 뒤 **A → B → C를 한 세션에서 이어 적용하고 스모크를 C 뒤에 한 번**
   돌리는 쪽이 지금 문서의 순서보다 안전하다.
2. **ⓐ의 판정 흐름(design §10.1-14·15·16)** 은 이번 범위 밖이다. `record_min_criteria_verdict`가
   임대 토큰을 요구하므로 `claim_ai_judgment`까지 끌고 와야 한다 — 그 셋은 덩어리 3에서 맞다.
   **13·17만 지금 당겨야 한다**(차단 2).
3. **`gate_jobs_delta`·`gate_cache_delta`는 전역 카운트의 차이**라 다른 사용자의 활동이 섞이면
   어긋난다. 원격 공유 DB에서 돌리는 한 이 성질은 남는다(앞 판도 같았다).
4. **`human_deferred` 키는 힌트가 없는 예외라 메시지 문자열로 비교한다**
   (`'판정 값이 올바르지 않습니다.'`). 그 문장을 고치면 이 키가 깨진다 — plan이 적어 둔 그대로다.
5. **스모크가 `settle_expired_battles()`·`close_expired_judging_windows()`를 전역으로 부른다.**
   끝에서 롤백하므로 데이터는 안전하지만, 실제 사용자의 대결까지 같은 트랜잭션에서 건드린다 —
   오너가 다른 기기로 대결을 돌리고 있는 동안에는 돌리지 않는 쪽이 좋다.
