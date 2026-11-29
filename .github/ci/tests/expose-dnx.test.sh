#!/usr/bin/env bash
# Tests for .github/ci/expose-dnx.sh, which prepare.sh runs so the AppHost's build can set up the Aspire CLI bundle.
# Each case runs the script with a PATH holding only fake tools, so the runner's own dotnet, dnx and aspire never count.
# Usage: .github/ci/tests/expose-dnx.test.sh
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/expose-dnx.sh"
# Resolved, since the script writes resolved folders to GITHUB_PATH (mktemp's folder is behind a symlink on macOS).
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

PASSED=0
FAILED=0

# tool <dir> <name>: an executable stub called <name> in <dir>.
tool() {
  mkdir -p "$1"
  printf '#!/bin/sh\nexit 0\n' > "$1/$2"
  chmod +x "$1/$2"
}

# check <description> <expected exit> <expected GITHUB_PATH contents> <expected output fragment> -- <env assignments...>
check() {
  local description="$1" want_status="$2" want_path="$3" want_output="$4"
  shift 5
  local github_path="$WORK/github_path" output status got_path
  : > "$github_path"
  # From $WORK (or $CHECK_CWD), so a relative DOTNET_ROOT such as "sdk" names a real folder there.
  output="$(cd "${CHECK_CWD:-$WORK}" && env -i GITHUB_PATH="$github_path" GITHUB_WORKSPACE="$WORK/checkout" "$@" /bin/bash "$SCRIPT" 2>&1)"
  status=$?
  got_path="$(cat "$github_path")"
  if [[ $status -eq $want_status && "$got_path" == "$want_path" && "$output" == *"$want_output"* ]]; then
    PASSED=$((PASSED + 1))
    echo "ok   - $description"
  else
    FAILED=$((FAILED + 1))
    echo "FAIL - $description: exit $status (want $want_status), GITHUB_PATH '$got_path' (want '$want_path')"
    while IFS= read -r line; do echo "       | $line"; done <<< "$output"
  fi
}

mkdir -p "$WORK/checkout"
base="$WORK/base"
mkdir -p "$base"
for t in dirname readlink cat; do ln -s "$(command -v "$t")" "$base/$t"; done

tool "$WORK/cli" aspire
check "an aspire CLI on PATH is used as it is" 0 "" "" -- PATH="$WORK/cli:$base"

tool "$WORK/sdk-on-path" dotnet
tool "$WORK/sdk-on-path" dnx
check "a dnx on PATH is used as it is" 0 "" "" -- PATH="$WORK/sdk-on-path:$base"

tool "$WORK/sdk" dotnet
tool "$WORK/sdk" dnx
check "DOTNET_ROOT's dnx goes on PATH for the later steps" 0 "$WORK/sdk" "" \
  -- PATH="$base" DOTNET_ROOT="$WORK/sdk"

mkdir -p "$WORK/bin"
ln -s "$WORK/sdk/dotnet" "$WORK/bin/dotnet"
check "the folder of a symlinked dotnet goes on PATH when DOTNET_ROOT is unset" 0 "$WORK/sdk" "" \
  -- PATH="$WORK/bin:$base"

tool "$WORK/runtime-only" dotnet
check "the folder of the dotnet on PATH is used even when DOTNET_ROOT names a runtime-only install" 0 "$WORK/sdk" "" \
  -- PATH="$WORK/bin:$base" DOTNET_ROOT="$WORK/runtime-only"

tool "$WORK/other-sdk" dotnet
tool "$WORK/other-sdk" dnx
check "the folder of the dotnet on PATH wins over a DOTNET_ROOT that also has dnx" 0 "$WORK/sdk" "" \
  -- PATH="$WORK/bin:$base" DOTNET_ROOT="$WORK/other-sdk"

tool "$WORK/no-dnx-on-path" dotnet
check "DOTNET_ROOT is used when the folder of the dotnet on PATH has no dnx" 0 "$WORK/sdk" "" \
  -- PATH="$WORK/no-dnx-on-path:$base" DOTNET_ROOT="$WORK/sdk"

mkdir -p "$WORK/not-executable"
printf '#!/bin/sh\nexit 0\n' > "$WORK/not-executable/dnx"
check "a DOTNET_ROOT whose dnx isn't executable is never put on PATH" 1 "" "install the Aspire CLI" \
  -- PATH="$base" DOTNET_ROOT="$WORK/not-executable"

check "a relative DOTNET_ROOT is never put on PATH" 1 "" "install the Aspire CLI" \
  -- PATH="$base" DOTNET_ROOT="sdk"

newline_root="$WORK/nl"$'\n'"dir"
tool "$newline_root" dnx
check "a DOTNET_ROOT holding a newline is never put on PATH" 1 "" "install the Aspire CLI" \
  -- PATH="$base" DOTNET_ROOT="$newline_root"

return_root="$WORK/cr"$'\r'"dir"
tool "$return_root" dnx
check "a DOTNET_ROOT holding a carriage return is never put on PATH" 1 "" "install the Aspire CLI" \
  -- PATH="$base" DOTNET_ROOT="$return_root"

mkdir -p "$WORK/checkout"
tool "$WORK/checkout/tools" dnx
check "a DOTNET_ROOT inside the checkout is never put on PATH" 1 "" "install the Aspire CLI" \
  -- PATH="$base" DOTNET_ROOT="$WORK/checkout/tools" GITHUB_WORKSPACE="$WORK/checkout"

colon_root="$WORK/colon:dir"
tool "$colon_root" dnx
check "a DOTNET_ROOT holding a colon is never put on PATH" 1 "" "install the Aspire CLI" \
  -- PATH="$base" DOTNET_ROOT="$colon_root"

ln -s "$WORK/checkout/tools" "$WORK/link-into-checkout"
check "a DOTNET_ROOT that links into the checkout is never put on PATH" 1 "" "install the Aspire CLI" \
  -- PATH="$base" DOTNET_ROOT="$WORK/link-into-checkout"

tool "$WORK/checkout" dnx
check "a DOTNET_ROOT that is the checkout itself is never put on PATH" 1 "" "install the Aspire CLI" \
  -- PATH="$base" DOTNET_ROOT="$WORK/checkout"

tool "$WORK/checkout-other/tools" dnx
check "a folder beside the checkout whose name starts with the checkout's is put on PATH" 0 "$WORK/checkout-other/tools" "" \
  -- PATH="$base" DOTNET_ROOT="$WORK/checkout-other/tools"

check "a GITHUB_WORKSPACE that doesn't exist still lets a folder outside it on PATH" 0 "$WORK/sdk" "" \
  -- PATH="$base" DOTNET_ROOT="$WORK/sdk" GITHUB_WORKSPACE="$WORK/missing"

CHECK_CWD="$WORK/sdk" check "without GITHUB_WORKSPACE, a DOTNET_ROOT inside the current folder is never put on PATH" \
  1 "" "install the Aspire CLI" -- PATH="$base" DOTNET_ROOT="$WORK/sdk" GITHUB_WORKSPACE=

CHECK_CWD="$WORK/checkout" check "without GITHUB_WORKSPACE, a DOTNET_ROOT outside the current folder is put on PATH" \
  0 "$WORK/sdk" "" -- PATH="$base" DOTNET_ROOT="$WORK/sdk" GITHUB_WORKSPACE=

check "without GITHUB_PATH it says PATH is unchanged" 0 "" "GITHUB_PATH is unset" \
  -- PATH="$base" DOTNET_ROOT="$WORK/sdk" GITHUB_PATH=

tool "$WORK/no-dnx" dotnet
check "no aspire and no dnx fails, naming the Aspire CLI" 1 "" "install the Aspire CLI" \
  -- PATH="$WORK/no-dnx:$base"

check "no dotnet at all fails, naming the Aspire CLI" 1 "" "install the Aspire CLI" -- PATH="$base"

echo
echo "$PASSED passed, $FAILED failed"
[[ $FAILED -eq 0 ]]
