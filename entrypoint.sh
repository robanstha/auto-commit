#!/usr/bin/env bash
set -euo pipefail

export GIT_TERMINAL_PROMPT=0

if [[ -n "${INPUT_GITHUB_TOKEN}" ]]; then
  echo "::add-mask::${INPUT_GITHUB_TOKEN}"
fi

if [[ -z "${INPUT_GITHUB_TOKEN}" ]]; then
  echo "::error::github_token is required to push the commit." >&2
  exit 1
fi

if [[ -z "${INPUT_AUTHOR_NAME}" || -z "${INPUT_AUTHOR_EMAIL}" ]]; then
  echo "::error::author_name and author_email are required." >&2
  exit 1
fi

if [[ -z "${INPUT_MESSAGE}" ]]; then
  echo "::error::message is required." >&2
  exit 1
fi

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "::error::No git repository found. Check out the repository before running this action, or leave checkout enabled." >&2
  exit 1
fi

if [[ -z "${INPUT_BRANCH}" ]]; then
  INPUT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
  if [[ "${INPUT_BRANCH}" == "HEAD" ]]; then
    echo "::error::branch is required when the repository is in a detached HEAD state." >&2
    exit 1
  fi
fi

empty="$(printf '%s' "${INPUT_EMPTY}" | tr '[:upper:]' '[:lower:]')"
if [[ "${empty}" != "true" && "${empty}" != "false" ]]; then
  echo "::error::empty must be true or false." >&2
  exit 1
fi

git config user.name "${INPUT_AUTHOR_NAME}"
git config user.email "${INPUT_AUTHOR_EMAIL}"

export GIT_AUTHOR_NAME="${INPUT_AUTHOR_NAME}"
export GIT_AUTHOR_EMAIL="${INPUT_AUTHOR_EMAIL}"
export GIT_COMMITTER_NAME="${INPUT_AUTHOR_NAME}"
export GIT_COMMITTER_EMAIL="${INPUT_AUTHOR_EMAIL}"

is_dirty() {
  ! git diff --quiet || ! git diff --cached --quiet || [[ -n "$(git status --porcelain)" ]]
}

sync_branch() {
  git fetch origin "${INPUT_BRANCH}"

  local current_branch
  current_branch="$(git rev-parse --abbrev-ref HEAD)"

  if [[ "${current_branch}" != "${INPUT_BRANCH}" ]]; then
    if is_dirty; then
      echo "::error::Working tree has changes and is not on ${INPUT_BRANCH}." >&2
      exit 1
    fi
    git checkout -B "${INPUT_BRANCH}" FETCH_HEAD
    return
  fi

  if is_dirty; then
    return
  fi

  git merge --ff-only FETCH_HEAD
}

sync_branch
git add -A

if git diff --cached --quiet; then
  if [[ "${empty}" != "true" ]]; then
    echo "No changes to commit."
    echo "committed=false" >> "${GITHUB_OUTPUT}"
    echo "commit_sha=" >> "${GITHUB_OUTPUT}"
    exit 0
  fi
  git commit --allow-empty -m "${INPUT_MESSAGE}"
else
  git commit -m "${INPUT_MESSAGE}"
fi

push_with_retry() {
  local attempt
  for attempt in 1 2 3; do
    git fetch origin "${INPUT_BRANCH}"
    if ! git merge-base --is-ancestor FETCH_HEAD HEAD; then
      git rebase FETCH_HEAD
    fi

    if git -c "http.extraHeader=AUTHORIZATION: bearer ${INPUT_GITHUB_TOKEN}" \
      push origin "HEAD:refs/heads/${INPUT_BRANCH}"; then
      return 0
    fi

    if [[ "${attempt}" -eq 3 ]]; then
      echo "::error::Failed to push to ${INPUT_BRANCH} after ${attempt} attempts." >&2
      return 1
    fi

    echo "Push failed, retrying..."
  done
}

push_with_retry

commit_sha="$(git rev-parse HEAD)"

echo "committed=true" >> "${GITHUB_OUTPUT}"
echo "commit_sha=${commit_sha}" >> "${GITHUB_OUTPUT}"
echo "Pushed ${commit_sha} to ${INPUT_BRANCH}."
