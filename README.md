# Auto Commit

GitHub Action that creates and pushes a commit. Use it to keep a repository active with scheduled empty commits.

## Usage

```yaml
- uses: robanstha/auto-commit@v1
  with:
    github_token: ${{ secrets.GITHUB_TOKEN }}
```

Pin to a tag such as `@v1`, or to `@main` if you want the latest commit on the default branch.

The action checks out the repository when needed, creates the commit, and pushes it. If a previous step already checked out the repo, that checkout is reused so earlier file changes are kept.

### Inputs

| Input | Default | Description |
| --- | --- | --- |
| `github_token` | `${{ github.token }}` | Token used to check out and push. Use a personal access token if commits should be attributed to your GitHub account. |
| `message` | `Auto Commit` | Commit message. |
| `author_name` | `${{ github.actor }}` | Git author and committer name. |
| `author_email` | `${{ github.actor }}@users.noreply.github.com` | Git author and committer email. |
| `branch` | repository default branch | Branch to commit and push to. |
| `empty` | `true` | Create a commit even when there are no file changes. Existing file changes are still included. |
| `checkout` | `true` | Check out the repository when it is not already present. |

### Outputs

| Output | Description |
| --- | --- |
| `committed` | `true` if a commit was created and pushed. |
| `commit_sha` | SHA of the commit that was created, if any. |

### Example

This workflow uses the same settings as this repository: a manual trigger, a run every 6 hours, an empty commit on `main`, and a personal access token stored as `GH_TOKEN_AUTO`.

```yaml
name: "Run"

on:
  workflow_dispatch:
  schedule:
    - cron: "5 */6 * * *"

permissions:
  contents: write

concurrency:
  group: auto-commit
  cancel-in-progress: false

jobs:
  run:
    runs-on: ubuntu-latest
    steps:
      - name: Commit & Push changes
        uses: robanstha/auto-commit@v1
        with:
          github_token: ${{ secrets.GH_TOKEN_AUTO }}
          empty: true
          message: "Auto Commit"
          author_email: "robanstha@gmail.com"
          author_name: "robanstha"
          branch: "main"
```

Create a repository secret named `GH_TOKEN_AUTO` with a personal access token that can push to the target repository.

Use a personal access token when:

- commits should appear on your contribution graph
- the push should trigger other workflows

`GITHUB_TOKEN` can push if the workflow has `permissions: contents: write`, but those commits are attributed to `github-actions[bot]` and do not start another workflow run.

Set `author_name` and `author_email` to the Git identity on your GitHub account if you want the commits linked to you.

## Publishing

After this action is on the default branch, tag a release so other repositories can pin to it:

```bash
git tag -a v1 -m "Release v1"
git push origin v1
```
