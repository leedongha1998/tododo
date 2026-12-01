#!/usr/bin/env bash
# proof-action 롤백 드라이런. 마이그레이션을 커밋(db push)하기 ** 전에 ** 실제 원격 상태에서 마이그레이션 본문과
# 캐시 스모크를 한 트랜잭션으로 돌리고, 스모크 끝의 예외로 ** 전부 되돌린다. **
#
#   supabase/tests/dry_run_proof_action.sh           # 실행
#   supabase/tests/dry_run_proof_action.sh --print   # 실행하지 않고 이어 붙인 파일 경로만 보여 준다
#
# begin; + 20261201130000_proof_action_cached_block_reason.sql + criteria_cache_smoke.sql
#   -> 마지막 줄이 `SMOKE RESULT ok=true`인 예외면 통과. 마이그레이션은 커밋되지 않는다.
#
# 주의
#  - 스모크가 delete_account()를 부른다(가짜 사용자 둘, 롤백된다).
#  - `db query`가 첫 오류에서 멈추면 연결이 닫히고 트랜잭션은 커밋되지 않는다(명시적 begin;이 있다).
#  - 이어 붙인 파일은 저장소 밖 임시 폴더에 만든다(커밋하지 않는다).
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
mig="$root/supabase/migrations/20261201130000_proof_action_cached_block_reason.sql"
smoke="$root/supabase/tests/criteria_cache_smoke.sql"
out="$(mktemp -d)"

{ echo 'begin;'; cat "$mig" "$smoke"; } > "$out/dry_proof_action.sql"

if [ "${1:-}" = "--print" ]; then
  echo "$out/dry_proof_action.sql"
  exit 0
fi

cd "$root"
# 의도된 예외(SMOKE RESULT)로 끝나므로 종료 코드는 0이 아니다. 출력의 결과 줄로 판단한다.
echo "== proof-action 마이그레이션 + 캐시 스모크(롤백)"
supabase db query --linked -f "$out/dry_proof_action.sql" || true
echo "== 이어 붙인 파일: $out"
