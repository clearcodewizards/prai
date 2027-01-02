# PRai

PRai reviews pull and merge requests with Claude, Gemini, or OpenAI. It posts
inline comments with suggested fixes and puts findings it can't place in a summary.
On later pushes, PRai rechecks its threads, acknowledges verified fixes and
resolves them when permitted. It leaves resolved threads and conversations with
replies alone.

Set one CI secret — `ANTHROPIC_API_KEY`, `GEMINI_API_KEY`, or `OPENAI_API_KEY`.
PRai sends the diff, its previous inline findings and any root `AGENTS.md` and
`STYLE.md` files to that provider. CI reads guidelines from the base branch.

For CI and staged reviews, PRai also lets the model search tracked code and
read related files from the reviewed commit or Git index. This can send
unchanged code to your provider. Lookups skip symlinks, binary files and
common credential paths. Piped diffs (`prai review -`) disable these lookups.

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

PRai runs when you open a merge request (MR) within the same project or push
more commits to it. Create a [project access token](https://docs.gitlab.com/user/project/settings/project_access_tokens/)
with the **Reporter** role and `api` scope. Save it as a masked CI/CD variable
named `GITLAB_TOKEN`. Both this token and the provider key must be available to MR pipelines.

**Already running MR pipelines?** Add the component to `.gitlab-ci.yml`.

```yaml
include:
  - component: gitlab.com/clear-code-wizards/prai/review@main
```

**Only running branch pipelines?** Also add this rule directly below the
include in `.gitlab-ci.yml` to [enable MR pipelines](https://docs.gitlab.com/ci/pipelines/merge_request_pipelines/).
If you use `workflow: rules`, make sure they allow `merge_request_event`.

```yaml
prai_review:
  rules:
    - if: '$CI_PIPELINE_SOURCE == "merge_request_event" && $CI_MERGE_REQUEST_SOURCE_PROJECT_ID == $CI_MERGE_REQUEST_PROJECT_ID'
```

A push can now start both branch and MR pipelines. With **Pipelines must succeed**,
[GitLab checks the MR pipeline](https://docs.gitlab.com/ci/pipelines/mr_pipeline_troubleshooting/).
Run required tests there too, or a failing branch test may still allow a merge.
