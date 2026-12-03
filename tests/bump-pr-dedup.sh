#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/verus-pr-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"

awk '
  /^      - name: Open bump PR$/ { step = 1 }
  step && /^        run: \|$/ { script = 1; next }
  script && /^          / { sub(/^          /, ""); print; next }
  script { exit }
' "$root/.github/workflows/bump-formula.yml" > "$tmp/step.sh"
test -s "$tmp/step.sh"

cat > "$tmp/bin/gh" <<'MOCK'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$MOCK_LOG"
case "$1 $2" in
  "pr list") printf '%s\n' "$MOCK_EXISTING" ;;
  "pr create") printf '%s\n' "https://github.com/example/tap/pull/99" ;;
  "pr merge") ;;
  "api /users/test-bot[bot]") printf '%s\n' "123" ;;
  *) exit 1 ;;
esac
MOCK
cat > "$tmp/bin/git" <<'MOCK'
#!/bin/sh
printf 'git %s\n' "$*" >> "$MOCK_LOG"
MOCK
cat > "$tmp/bin/bash" <<'MOCK'
#!/bin/sh
printf 'bash %s\n' "$*" >> "$MOCK_LOG"
MOCK
chmod +x "$tmp/bin/gh" "$tmp/bin/git" "$tmp/bin/bash"

run_case() {
  : > "$tmp/log"
  env PATH="$tmp/bin:$PATH" MOCK_LOG="$tmp/log" MOCK_EXISTING="$1" \
    VERSION="0.2026.11.29.f823b28" APP_SLUG="test-bot" BASE_BRANCH="main" \
    GITHUB_SHA="base" RUNNER_TEMP="$tmp" /bin/bash "$tmp/step.sh"
}

assert_absent() {
  if grep -q "$1" "$tmp/log"; then
    echo "Unexpected command matching: $1" >&2
    return 1
  fi
}

run_case "29 OPEN"
grep -q '^bash scripts/update-bump-branch.sh ' "$tmp/log"
grep -q '^gh pr merge --auto --squash 29$' "$tmp/log"
assert_absent '^gh pr create '

for state in CLOSED MERGED; do
  run_case "29 $state"
  assert_absent '^bash scripts/update-bump-branch.sh '
  assert_absent '^gh pr create '
  assert_absent '^gh pr merge '
done

run_case ""
test "$(grep -c '^gh pr create ' "$tmp/log")" -eq 1
grep -q '^gh pr merge --auto --squash 99$' "$tmp/log"

echo "All bump PR deduplication tests passed."
