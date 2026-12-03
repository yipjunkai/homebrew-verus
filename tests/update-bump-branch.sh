#!/usr/bin/env bash
set -euo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/scripts/update-bump-branch.sh"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/verus-bump-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
version="0.2026.11.29.f823b28"
branch="bump-${version}"
remote="$tmp/remote.git"
seed="$tmp/seed"
work="$tmp/work"
formula="$tmp/verus.rb"

git init --quiet --bare --initial-branch=main "$remote"
git init --quiet --initial-branch=main "$seed"
git -C "$seed" config user.name "Test"
git -C "$seed" config user.email "test@example.com"
mkdir -p "$seed/Formula"
echo "old formula" > "$seed/Formula/verus.rb"
git -C "$seed" add Formula/verus.rb
git -C "$seed" commit --quiet -m "initial"
git -C "$seed" remote add origin "$remote"
git -C "$seed" push --quiet -u origin main
git clone --quiet "$remote" "$work"
git -C "$work" config user.name "Test"
git -C "$work" config user.email "test@example.com"
echo "new formula" > "$formula"

run_update() {
  (cd "$work" && bash "$script" "$version" "$1" "$formula")
}

reset_work() {
  git -C "$work" switch --quiet --detach "$1"
  git -C "$work" branch --quiet -D "$branch"
}

base="$(git -C "$work" rev-parse HEAD)"
run_update "$base"
first="$(git --git-dir="$remote" rev-parse "refs/heads/$branch")"
test "$(git --git-dir="$remote" show "$first:Formula/verus.rb")" = "new formula"

reset_work "$base"
run_update "$base"
test "$(git --git-dir="$remote" rev-parse "refs/heads/$branch")" = "$first"

git -C "$seed" fetch --quiet origin "$branch"
git -C "$seed" switch --quiet --create "$branch" FETCH_HEAD
echo "preserve me" > "$seed/notes"
git -C "$seed" add notes
git -C "$seed" commit --quiet -m "manual branch change"
git -C "$seed" push --quiet origin "HEAD:refs/heads/$branch"
git -C "$seed" switch --quiet main
echo "new base" > "$seed/base"
git -C "$seed" add base
git -C "$seed" commit --quiet -m "advance main"
git -C "$seed" push --quiet origin main
git -C "$work" fetch --quiet origin main
base="$(git -C "$work" rev-parse origin/main)"

reset_work "$base"
run_update "$base"
updated="$(git --git-dir="$remote" rev-parse "refs/heads/$branch")"
git --git-dir="$remote" merge-base --is-ancestor "$base" "$updated"
test "$(git --git-dir="$remote" show "$updated:notes")" = "preserve me"
test "$(git --git-dir="$remote" show "$updated:Formula/verus.rb")" = "new formula"

echo "revised formula" > "$formula"
reset_work "$base"
run_update "$base"
updated="$(git --git-dir="$remote" rev-parse "refs/heads/$branch")"
test "$(git --git-dir="$remote" show "$updated:Formula/verus.rb")" = "revised formula"
test "$(git --git-dir="$remote" show "$updated:notes")" = "preserve me"

git -C "$seed" fetch --quiet origin "$branch"
git -C "$seed" switch --quiet "$branch"
git -C "$seed" merge --quiet --ff-only FETCH_HEAD
echo "concurrent change" > "$seed/race"
git -C "$seed" add race
git -C "$seed" commit --quiet -m "concurrent branch change"
git -C "$seed" push --quiet origin HEAD:refs/heads/race-source
export TEST_REMOTE="$remote" TEST_BRANCH="$branch"
TEST_RACE_HEAD="$(git -C "$seed" rev-parse HEAD)"
export TEST_RACE_HEAD
cat > "$work/.git/hooks/pre-push" <<'HOOK'
#!/usr/bin/env bash
git --git-dir="$TEST_REMOTE" update-ref "refs/heads/$TEST_BRANCH" "$TEST_RACE_HEAD"
HOOK
chmod +x "$work/.git/hooks/pre-push"
echo "another formula" > "$formula"
reset_work "$base"
if run_update "$base"; then
  echo "Expected a concurrent update to reject the push." >&2
  exit 1
fi
test "$(git --git-dir="$remote" rev-parse "refs/heads/$branch")" = "$TEST_RACE_HEAD"

rm "$work/.git/hooks/pre-push"
git -C "$seed" switch --quiet main
echo "different main formula" > "$seed/Formula/verus.rb"
git -C "$seed" add Formula/verus.rb
git -C "$seed" commit --quiet -m "change formula on main"
git -C "$seed" push --quiet origin main
git -C "$work" fetch --quiet origin main
base="$(git -C "$work" rev-parse origin/main)"
reset_work "$base"
if run_update "$base"; then
  echo "Expected conflicting formula changes to stop the update." >&2
  exit 1
fi
test "$(git --git-dir="$remote" rev-parse "refs/heads/$branch")" = "$TEST_RACE_HEAD"

echo "All bump branch tests passed."
