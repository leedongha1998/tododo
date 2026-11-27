---
name: staged-constraint-swap-review
description: 제약·컬럼을 여러 마이그레이션에 걸쳐 갈아 끼울 때 "중간 단계만 적용된 구간"에서 새 쓰기 경로가 옛 제약에 걸리는지 반드시 손으로 검산한다 — 그리고 그 구간용 스모크의 기대값이 마지막 단계를 전제하는지 본다
metadata:
  type: feedback
---

여러 마이그레이션(A→B→C)으로 **옛 제약을 새 제약으로 갈아 끼우는** 변경은, 각 파일이 따로 보면 맞는데
**중간 단계만 적용된 구간에서 새 쓰기 경로가 옛 제약에 걸려 전부 실패**할 수 있다. 리뷰 순서를 고정한다.

1. 새 INSERT/UPDATE가 쓰는 **열 목록**을 적고, 그 테이블의 **지금 원격 제약 전부**를
   `select conname, pg_get_constraintdef(oid) from pg_constraint where conrelid = '...'::regclass`로 뽑아
   **단계마다 교집합**을 본다. 특히 `(옛 컬럼 is not null) = 플래그` 꼴의 짝 제약은 새 경로가 옛 컬럼을
   비워 두므로 100% 위반이다.
2. 제약 **드롭이 어느 파일에 있는지**가 핵심이다. 파괴적(테이블·컬럼 drop)이라 뒤로 민 파일에 제약 드롭이
   함께 실려 있으면, 그 제약만 앞 단계로 옮기라고 권한다 — **제약 하나 드롭은 되돌릴 수 있어** 파괴적
   단계에 묶일 이유가 없다.
3. 그 구간의 **스모크 기대값**이 마지막 단계를 전제하는지 본다(`to_regclass(...)` = null,
   `information_schema.columns`로 센 열 목록 등). 전제하면 "중간 단계 직후에 스모크를 돌려라"는 절차가
   거짓이고, 운영자는 `ok=false`에 익숙해진다.

**Why:** 2026-11-27 bot-battle-judged 리뷰에서 A가 `battles_bot_judge_pair_check`를 더하기만 하고
옛 `battles_bot_topic_pair_check`는 C에서 지웠는데, B의 새 `start_bot_battle_row`가 `bot_topic_id`를
쓰지 않아 **B 구간에서 두 start RPC가 전부 깨졌다.** design·plan 둘 다 "B까지 적용되면 RPC 직접 호출로
끝까지 돈다"고 적어 두었고 스모크를 B 직후에 돌리라고 했다 — 그 스모크는 첫 호출에서 죽는다.

**How to apply:** `supabase/migrations/`에 같은 날짜의 파일이 둘 이상 들어오고 그중 하나가
"파괴적/되돌릴 수 없음"으로 표시돼 있으면 이 검산을 먼저 한다. 또 **적용 전에 원격 데이터 크기를 읽어라** —
그날 `select count(*) ... where is_bot`이 0이어서 백필·과거 기록 갈래·"제목을 잃지 않는지"라는 가장 큰
위험이 모두 공집합이었다(위험 평가가 통째로 달라진다). 관련:
[[feedback_deferred_migration_write_path]], [[feedback_sql_smoke_false_results]],
[[feedback_sql_trigger_check_verification]]
