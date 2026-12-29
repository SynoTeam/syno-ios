#!/usr/bin/env bash
# CI 실행에서 러너를 받지 못해 취소된 작업만 다시 돌립니다.
# 테스트가 실제로 실패한 작업은 다시 돌리지 않습니다. 재시도로 통과하면 실패가 가려지기 때문입니다.
#
# 사용법: rerun-unacquired-jobs.sh <owner/repo> <run_id> [--dry-run]
# GH_TOKEN에 actions: write 권한이 있어야 합니다.
set -euo pipefail

repo="$1"
run_id="$2"
dry_run="${3:-}"
not_acquired_message="was not acquired by Runner"

# 같은 실행을 여러 번 다시 돌렸으면 마지막 시도의 작업만 본다.
jobs_json=$(gh api --paginate "repos/$repo/actions/runs/$run_id/jobs?filter=latest" --jq '.jobs[]' | jq -s '.')

unacquired_ids=()
# 단계가 하나도 실행되지 않고 취소된 작업 중, 주석이 러너 미할당인 것만 고른다.
# 새 푸시로 대기 중에 취소된 작업도 단계가 0개일 수 있어 주석으로 한 번 더 가린다.
for job_id in $(echo "$jobs_json" | jq -r '.[] | select(.conclusion == "cancelled" and (.steps | length) == 0) | .id'); do
  # 조회 실패를 "미할당 아님"으로 보지 않도록 따로 실행한다. 실패하면 set -e로 0이 아닌 코드로 끝난다.
  annotations=$(gh api "repos/$repo/check-runs/$job_id/annotations" --jq '.[].message')
  if grep -q "$not_acquired_message" <<< "$annotations"; then
    unacquired_ids+=("$job_id")
  fi
done

if [ "${#unacquired_ids[@]}" -eq 0 ]; then
  echo "러너를 받지 못한 작업이 없어 다시 돌리지 않습니다."
  exit 0
fi

# 러너 미할당이 아닌 이유로 실패하거나 취소된 작업
other_failed_count=$(echo "$jobs_json" | jq --argjson ids "$(printf '%s\n' "${unacquired_ids[@]}" | jq -R 'tonumber' | jq -s '.')" \
  '[.[] | select((.conclusion == "failure" or .conclusion == "timed_out" or .conclusion == "cancelled") and ((.id as $id | $ids | index($id)) == null))] | length')

echo "러너를 받지 못한 작업: ${unacquired_ids[*]}"
echo "그 밖에 실패한 작업 수: $other_failed_count"

if [ "$other_failed_count" -eq 0 ]; then
  command=(gh run rerun "$run_id" --repo "$repo" --failed)
else
  # 실제 실패는 그대로 두고, 미할당 작업 하나만 다시 돌린다. 실행 중에는 다른 작업을 더 돌릴 수 없다.
  command=(gh run rerun --repo "$repo" --job "${unacquired_ids[0]}")
fi

echo "실행: ${command[*]}"
if [ "$dry_run" = "--dry-run" ]; then
  exit 0
fi
"${command[@]}"
