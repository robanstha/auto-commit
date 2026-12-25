#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
entrypoint="${root}/entrypoint.sh"
failures=0

assert_eq() {
  local expected="$1"
  local actual="$2"
  local message="$3"
  if [[ "${expected}" != "${actual}" ]]; then
    echo "FAIL: ${message}"
    echo "  expected: ${expected}"
    echo "  actual:   ${actual}"
    failures=$((failures + 1))
  else
    echo "PASS: ${message}"
  fi
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local message="$3"
  if [[ "${haystack}" != *"${needle}"* ]]; then
    echo "FAIL: ${message}"
    echo "  missing: ${needle}"
    echo "  actual:  ${haystack}"
    failures=$((failures + 1))
  else
    echo "PASS: ${message}"
  fi
}

setup_repo() {
  local tmpdir="$1"
  local branch="${2:-main}"
  mkdir -p "${tmpdir}"
  git init --bare --initial-branch="${branch}" "${tmpdir}/origin.git" >/dev/null
  git clone --quiet "${tmpdir}/origin.git" "${tmpdir}/work"
  cd "${tmpdir}/work"
  git checkout -B "${branch}" >/dev/null
  echo "hello" > README.md
  git add README.md
  git -c user.name=test -c user.email=test@example.com commit -m "init" >/dev/null
  git push --quiet origin "${branch}"
  git --git-dir="${tmpdir}/origin.git" symbolic-ref HEAD "refs/heads/${branch}"
}

run_entrypoint() {
  INPUT_GITHUB_TOKEN="${INPUT_GITHUB_TOKEN-dummy}" \
  INPUT_MESSAGE="${INPUT_MESSAGE-Auto Commit}" \
  INPUT_AUTHOR_NAME="${INPUT_AUTHOR_NAME-robanstha}" \
  INPUT_AUTHOR_EMAIL="${INPUT_AUTHOR_EMAIL-robanstha@gmail.com}" \
  INPUT_BRANCH="${INPUT_BRANCH-main}" \
  INPUT_EMPTY="${INPUT_EMPTY-true}" \
  GITHUB_OUTPUT="${GITHUB_OUTPUT}" \
  bash "${entrypoint}"
}

tmpdir="$(mktemp -d "${TMPDIR:-/tmp}/auto-commit-test.XXXXXX")"
trap 'rm -rf "${tmpdir}"' EXIT

echo "== empty commit =="
setup_repo "${tmpdir}/empty"
export GITHUB_OUTPUT="${tmpdir}/empty/output.txt"
: > "${GITHUB_OUTPUT}"
run_entrypoint >/dev/null
assert_eq "robanstha" "$(git log -1 --format='%an')" "empty commit uses author name"
assert_eq "robanstha@gmail.com" "$(git log -1 --format='%ae')" "empty commit uses author email"
assert_eq "Auto Commit" "$(git log -1 --format='%s')" "empty commit uses message"
assert_contains "$(cat "${GITHUB_OUTPUT}")" "committed=true" "empty commit reports committed"
assert_eq "$(git rev-parse HEAD)" "$(git --git-dir="${tmpdir}/empty/origin.git" rev-parse main)" "empty commit is pushed"

echo "== includes file changes when empty is true =="
setup_repo "${tmpdir}/changes"
echo "updated" > README.md
export GITHUB_OUTPUT="${tmpdir}/changes/output.txt"
: > "${GITHUB_OUTPUT}"
run_entrypoint >/dev/null
assert_eq "updated" "$(git --git-dir="${tmpdir}/changes/origin.git" show main:README.md)" "file changes are committed and pushed"
assert_eq "2" "$(git rev-list --count HEAD)" "file change creates one new commit"

echo "== skips commit when empty is false and tree is clean =="
setup_repo "${tmpdir}/skip"
export GITHUB_OUTPUT="${tmpdir}/skip/output.txt"
: > "${GITHUB_OUTPUT}"
INPUT_EMPTY=false run_entrypoint >/dev/null
assert_contains "$(cat "${GITHUB_OUTPUT}")" "committed=false" "clean tree is skipped when empty is false"
assert_eq "1" "$(git --git-dir="${tmpdir}/skip/origin.git" rev-list --count main)" "no extra commit is pushed"

echo "== rejects missing token =="
setup_repo "${tmpdir}/token"
export GITHUB_OUTPUT="${tmpdir}/token/output.txt"
: > "${GITHUB_OUTPUT}"
if INPUT_GITHUB_TOKEN= run_entrypoint >"${tmpdir}/token/stdout.txt" 2>"${tmpdir}/token/stderr.txt"; then
  echo "FAIL: missing token should fail"
  failures=$((failures + 1))
else
  assert_contains "$(cat "${tmpdir}/token/stderr.txt")" "github_token is required" "missing token fails"
fi

echo "== fetches remote updates before committing =="
setup_repo "${tmpdir}/fetch"
git clone --quiet --branch main "${tmpdir}/fetch/origin.git" "${tmpdir}/fetch/other"
echo "remote" > "${tmpdir}/fetch/other/REMOTE.md"
git -C "${tmpdir}/fetch/other" add REMOTE.md
git -C "${tmpdir}/fetch/other" -c user.name=other -c user.email=other@example.com commit -m "remote change" >/dev/null
git -C "${tmpdir}/fetch/other" push --quiet origin main

cd "${tmpdir}/fetch/work"
export GITHUB_OUTPUT="${tmpdir}/fetch/output.txt"
: > "${GITHUB_OUTPUT}"
run_entrypoint >/dev/null
assert_eq "remote" "$(git --git-dir="${tmpdir}/fetch/origin.git" show main:REMOTE.md)" "remote change is preserved"
assert_eq "Auto Commit" "$(git --git-dir="${tmpdir}/fetch/origin.git" log -1 --format='%s' main)" "commit lands after fetching remote updates"
assert_eq "3" "$(git --git-dir="${tmpdir}/fetch/origin.git" rev-list --count main)" "history includes init, remote change, and auto commit"

if [[ "${failures}" -ne 0 ]]; then
  echo "${failures} test(s) failed."
  exit 1
fi

echo "All tests passed."
