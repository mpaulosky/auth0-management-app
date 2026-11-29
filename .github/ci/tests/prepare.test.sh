#!/usr/bin/env bash
# Tests that .github/ci/prepare.sh runs expose-dnx.sh in both of its CI jobs, so every job that builds the AppHost can
# set up the Aspire CLI bundle. Each case runs a copy of prepare.sh beside a stub expose-dnx.sh, with a stub pnpm.
# Usage: .github/ci/tests/prepare.test.sh
set -uo pipefail

PREPARE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/prepare.sh"
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

PASSED=0
FAILED=0

mkdir -p "$WORK/ci" "$WORK/bin"
cp "$PREPARE" "$WORK/ci/prepare.sh"
printf '#!/bin/sh\necho ran >> "%s/expose-dnx.ran"\n' "$WORK" > "$WORK/ci/expose-dnx.sh"
printf '#!/bin/sh\nexit 0\n' > "$WORK/bin/pnpm"
chmod +x "$WORK/bin/pnpm"

# check <description> <expected exit> <expected expose-dnx.sh runs> -- <prepare.sh arguments...>
check() {
  local description="$1" want_status="$2" want_runs="$3" status runs
  shift 4
  rm -f "$WORK/expose-dnx.ran"
  (cd "$WORK" && env -i PATH="$WORK/bin:/usr/bin:/bin" /bin/bash "$WORK/ci/prepare.sh" "$@") >/dev/null 2>&1
  status=$?
  runs=0
  [[ -f "$WORK/expose-dnx.ran" ]] && runs="$(wc -l < "$WORK/expose-dnx.ran" | tr -d ' ')"
  if [[ $status -eq $want_status && "$runs" == "$want_runs" ]]; then
    PASSED=$((PASSED + 1))
    echo "ok   - $description"
  else
    FAILED=$((FAILED + 1))
    echo "FAIL - $description: exit $status (want $want_status), expose-dnx.sh ran $runs time(s) (want $want_runs)"
  fi
}

check "the build job runs expose-dnx.sh" 0 1 -- build
check "a test job runs expose-dnx.sh" 0 1 -- test UI.Tests.Unit
check "an unknown job fails without running expose-dnx.sh" 2 0 -- deploy

echo
echo "$PASSED passed, $FAILED failed"
[[ $FAILED -eq 0 ]]
