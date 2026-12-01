#!/usr/bin/env bash
# bot-redefine 롤백 드라이런 (리뷰 경고 1·2). M2·M3를 커밋(db push)하기 ** 전에 ** 실제 원격 상태에서
# 마이그레이션 본문과 스모크를 한 트랜잭션으로 돌리고, 스모크 끝의 예외로 ** 전부 되돌린다. **
#
#   supabase/tests/dry_run_solo_migrations.sh           # 두 번 실행(아래 1·2)
#   supabase/tests/dry_run_solo_migrations.sh --print   # 실행하지 않고 이어 붙인 파일 경로만 보여 준다
#
# 1) begin; + M1 + M2 + 규칙 스모크(solo_challenge_rules.sql)
#    -> 마지막 줄이 `SMOKE RESULT ok=true`인 예외면 통과. M1·M2는 커밋되지 않는다.
# 2) begin; + M1 + M2 + 가짜 봇전 한 판 + M3 + M3 확인 + 흐름 스모크(solo_challenge_flow_smoke.sql)
#    -> NOTICE `DRYRUN M3 CHECK ok=true` 와 마지막 `SMOKE RESULT ok=true` 둘 다 보면 통과.
#       M3의 삭제 경로(봇전 행이 0이 아닐 때)가 여기서 실제로 돈다.
#
# 원격의 2차(bot-battle-judged) 적용 상태(없음/A/A+B/A+B+C)는 그대로 둔 채 돈다 — 가짜 봇전은 그 상태의
# 봇 열(bot_topic_id 또는 bot_judge)에 맞춰 넣고, 봇 구조가 이미 없으면 건너뛴다.
#
# 주의
#  - 도는 동안 battles 등에 ACCESS EXCLUSIVE 잠금이 잡힌다. 오너가 다른 기기로 앱을 쓰는 중에는 돌리지 않는다.
#  - 전역 정산 함수를 부른다(흐름 스모크). 롤백되지만 그 사이 잠금을 잡는다.
#  - `db query`가 첫 오류에서 멈추면 연결이 닫히고 트랜잭션은 커밋되지 않는다(명시적 begin;이 있다).
#  - 이어 붙인 파일은 저장소 밖 임시 폴더에 만든다(커밋하지 않는다).
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
mig="$root/supabase/migrations"
tests="$root/supabase/tests"
out="$(mktemp -d)"

m1="$mig/20261201120000_solo_challenge_schema.sql"
m2="$mig/20261201120100_solo_challenge_rpc.sql"
m3="$mig/20261201120200_bot_removal.sql"

{ echo 'begin;'; cat "$m1" "$m2" "$tests/solo_challenge_rules.sql"; } > "$out/dry_m1m2_rules.sql"
{ echo 'begin;'; cat "$m1" "$m2" \
    "$tests/dry_run_fake_bot_battle.sql" \
    "$m3" \
    "$tests/dry_run_m3_check.sql" \
    "$tests/solo_challenge_flow_smoke.sql"; } > "$out/dry_m1m2m3_flow.sql"

if [ "${1:-}" = "--print" ]; then
  echo "$out/dry_m1m2_rules.sql"
  echo "$out/dry_m1m2m3_flow.sql"
  exit 0
fi

cd "$root"
# 두 실행 모두 마지막에 의도된 예외(SMOKE RESULT)로 끝나므로 종료 코드는 0이 아니다. 출력의 결과 줄로 판단한다.
echo "== 1) M1 + M2 + 규칙 스모크"
supabase db query --linked -f "$out/dry_m1m2_rules.sql" || true
echo "== 2) M1 + M2 + 가짜 봇전 + M3 + 흐름 스모크"
supabase db query --linked -f "$out/dry_m1m2m3_flow.sql" || true
echo "== 이어 붙인 파일: $out"
