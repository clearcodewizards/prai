# PRai

PRai reviews pull and merge requests with Claude, Gemini, or OpenAI. It posts
one comment with bugs, affected lines, and suggested fixes.

Set one CI secret — `ANTHROPIC_API_KEY`, `GEMINI_API_KEY`, or `OPENAI_API_KEY`.
PRai sends the diff and any root `AGENTS.md` and `STYLE.md` files to that
provider. CI reads these guidelines from the base branch.

## GitHub Actions

Add `.github/workflows/prai.yml`.

```yaml
"on": pull_request

jobs:
  prai:
    uses: clearcodewizards/prai/.github/workflows/review.yml@main
    permissions: { contents: read, pull-requests: write }
    secrets:
      OPENAI_API_KEY: ${{ secrets.OPENAI_API_KEY }}
      ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
      GEMINI_API_KEY: ${{ secrets.GEMINI_API_KEY }}
```

## GitLab CI

Set a masked `GITLAB_TOKEN` with `api` scope. Add this to your existing
[merge request pipeline](https://docs.gitlab.com/ci/pipelines/merge_request_pipelines/) in `.gitlab-ci.yml`.

```yaml
include:
  - component: gitlab.com/clear-code-wizards/prai/review@main
```
