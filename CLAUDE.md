# One Release, Two Ways — demo repo

This repo backs the Akuity webinar **"One Release, Two Ways: Promoting with and without Kargo"**
(live, Tuesday 15 December 2026, 45 minutes). The same app goes through the same working day
twice: first with Argo CD plus CI glue (the "DIY" pass), then with Kargo. Your job is to build
everything the demo needs: app, CI, GitOps manifests, Kargo config, cluster setup and reset scripts.

## Ground rules

1. **Realistic, not staged.** Everything the audience sees must be what a competent team actually
   does. No workarounds, no antipatterns, no features that don't exist. If you are unsure whether
   something is common practice or documented, stop and flag it in `docs/verification-notes.md`
   instead of improvising.
2. **Simple beats clever.** The audience knows Argo CD but not Kargo. Every file shown on screen
   must be readable in under a minute. No Helm charts, no ApplicationSets, no multi-cluster, no
   Argo Rollouts `Rollout` objects, no service mesh. Plain Kubernetes manifests + Kustomize overlays.
3. **Only current, documented Kargo.** Use the latest stable Kargo OSS and Argo CD releases and check
   every Kargo field, promotion step and expression against docs.kargo.io for the installed version
   before writing it. Pin the versions you used in `versions.env`.
4. **Kargo OSS only.** Do not use Enterprise-only promotion steps (`wait-for-approval`,
   `send-message`, `get-user-input`, `record-audit-event`, the `gh-*`, `gha-*`, `jira`, `snow-*`,
   `tf-*` steps) or Kargo Enterprise features. Prod approval is a PR review, which works in OSS.
5. **The DIY pass must be fair.** It is the glue a competent team would actually write. Every
   workflow does exactly what it was written to do. It loses because the cases it has to handle keep
   growing (a config value, a newer tag, a rollback), not because it is badly written.
6. **Avoid deprecated things:** no `allowTags` / `ignoreTags` in Warehouses (use a semver
   `constraint`), no SSH Git URLs (HTTPS only), no Argo CD v2-only settings.
7. **Everything resets.** Each pass must go back to its 09:00 starting state with one script, so the
   demo can be rehearsed many times and run live without surprises.

## The story

Five moments in one working day. Each pass shows all five. Each moment teaches one Kargo concept.

### The two problems the day is built on

- **A release is more than an image tag.** `v1.1.0` needs a new config value,
  `PAYMENT_PROVIDER`. Without it `/api/checkout` returns 500. The image and the config value must
  travel together. → teaches **Freight**.
- **Kubernetes health is not release health.** `/healthz` stays 200 in every version, so Argo CD
  always reports Healthy and Synced, even when `/api/checkout` is broken. → teaches **verification**.

### Timeline

| Time | DIY pass | Kargo pass | Concept |
| --- | --- | --- | --- |
| 09:00 | A developer adds `PAYMENT_PROVIDER` to `deploy/diy/dev/app.env` and releases `v1.1.0`; CI builds it and bumps dev. Dev works | The developer adds `PAYMENT_PROVIDER` once, to `config/app.env`. `v1.1.0` is pushed. The Warehouse creates one Freight = image `v1.1.0` + the config commit. Dev auto-promotes and passes verification | Warehouse, Freight |
| 11:00 | `promote.yaml` copies the image tag dev → staging. It was never written to copy config, so staging checkout returns 500 while Argo CD says Healthy. Someone adds the line to `deploy/diy/staging/app.env` by hand | Promote the Freight to staging. Image and config arrive together. Verification passes | Freight, Stage |
| 13:55 → 14:00 | `v1.2.0` is released at 13:55 and CI bumps dev automatically. At 14:00 a teammate promotes dev → staging "because dev looked fine this morning". The workflow copies what is in dev *now*: untested `v1.2.0`. Staging breaks. Rollback: `git log` on `deploy/diy/staging`, find the tag commit among the hand-made config commit and the bot commits, `git revert` it | `v1.2.0` is pushed. Dev auto-promotes, verification fails in dev. The `v1.2.0` Freight is never offered to staging, so the teammate cannot promote it. Roll dev back by promoting the `v1.1.0` Freight to dev again | Verification, upstream Freight, rollback as promotion |
| 16:00 | `promote.yaml` staging → prod opens a PR. It again carries only the tag: the presenter adds the config line to the PR branch by hand ("this time I remembered, because it broke this morning"), then approves and merges | Promoting the Freight to prod opens a PR with both the image and the config change in one diff. The presenter approves and merges, Kargo finishes the promotion. Only Freight verified in staging could be selected | Manual promotion, PR-based promotion |
| 17:30 | "What is running in prod, and was it tested?" Argo CD shows an image tag; the answer needs Argo CD + git history + Actions runs | Freight timeline: which Freight is in each Stage, where it was verified, who promoted it and when | Provenance |

## Repo layout (one repo for everything)

```
one-release-two-ways/
  CLAUDE.md
  README.md                  # attendee-facing: what this is, how to run it, presenter notes
  versions.env               # pinned versions of kind, Argo CD, Argo Rollouts, cert-manager, Kargo
  app/
    main.go                  # the demo app (Go stdlib only)
    Dockerfile
  config/
    app.env                  # Kargo world: app config, the single source of truth, promoted as Freight
  .github/workflows/
    release.yaml             # DIY: build + push image, bump deploy/diy/dev
    promote.yaml             # DIY: copy image tag between envs; commit for staging, PR for prod
  deploy/
    base/                    # Deployment + Service + configMapGenerator from app.env
    diy/{dev,staging,prod}/  # kustomization.yaml + app.env, each env edited separately
    kargo/{dev,staging,prod}/# kustomization.yaml + app.env written only by Kargo
  argocd/
    diy-apps.yaml            # 3 Applications
    kargo-apps.yaml          # 3 Applications, with kargo.akuity.io/authorized-stage annotations
  kargo/
    project.yaml             # Project + ProjectConfig
    credentials.example.yaml # shape of the Git credential Secret, no real token
    warehouse.yaml
    promotion-task.yaml      # one PromotionTask used by dev and staging
    stages.yaml              # dev, staging, prod
    smoke-test.yaml          # AnalysisTemplate
  cluster/
    kind.yaml
  scripts/
    setup.sh  land-image.sh  reset-diy.sh  reset-kargo.sh  teardown.sh
  docs/
    verification-notes.md
```

Rules that keep one repo safe:

- **No workflow runs on push to `main`.** Both workflows are `workflow_dispatch` only. Kargo and the
  DIY bot both commit to `main`, so a push trigger would create loops.
- The DIY pass only writes under `deploy/diy/`. Kargo only writes under `deploy/kargo/`.
  Humans edit `config/` (Kargo world) and `deploy/diy/*/app.env` (DIY world).
- The Kargo Warehouse Git subscription uses `includePaths: [config]`, so Kargo's own commits to
  `deploy/kargo/` never create new Freight.
- Dev and staging promotions commit straight to `main` in both worlds; prod goes through a PR in both
  worlds. This is a deliberate, symmetric choice that keeps Argo CD Applications on one branch.
  Mention in `docs/verification-notes.md` that Kargo also supports stage-specific branches and that
  the demo uses directories on `main` for readability.
- The DIY workflows use the built-in `GITHUB_TOKEN` (same repo, no PAT). The repo setting
  "Allow GitHub Actions to create and approve pull requests" must be on: list it in the README.
- Kargo gets its own fine-grained GitHub PAT (Contents: read/write, Pull requests: read/write on
  this repo only), stored as a Kargo Git credential in the Project namespace. Never commit it.

## The app

A single Go binary, standard library only.

- `GET /` — an HTML page that fills the screen with the release colour and shows the version in very
  large text, the environment name (`ENV_NAME`) and whether `PAYMENT_PROVIDER` is set. It must be
  readable in a small webinar window.
- `GET /healthz` — always 200. Used by the readiness and liveness probes.
- `GET /api/checkout` — `{"status":"ok","provider":"<value>"}` with 200, except:
  - from `1.1.0` on, if `PAYMENT_PROVIDER` is empty: 500 `{"error":"payment provider not configured"}`;
  - in `1.2.0`: always 500 `{"error":"checkout failed"}` (the code bug).

| Version | Colour | Needs `PAYMENT_PROVIDER` | Code bug |
| --- | --- | --- | --- |
| `1.0.0` | blue | no | no |
| `1.1.0` | green | yes | no |
| `1.2.0` | red | yes | yes |

Version, colour and the simulated bug are build-time values (`-ldflags -X`) driven by the version the
workflow receives. `PAYMENT_PROVIDER` and `ENV_NAME` are runtime env vars from a ConfigMap. Keep
`main.go` under ~120 lines, with a short comment saying the bug is simulated on purpose.

## Config, the realistic way in each world

- **DIY:** each env has its own `deploy/diy/<env>/app.env`, consumed by a Kustomize
  `configMapGenerator`. This is the common per-environment overlay pattern. A config change is made
  in dev first and has to reach the other envs some other way: that is the gap the demo shows.
- **Kargo:** `config/app.env` is the single source. The Warehouse subscribes to it, so a config
  change becomes part of the next Freight, together with the image. Promotion copies the file from
  the Freight's commit into `deploy/kargo/<stage>/app.env`. `ENV_NAME` stays per env, set in each
  stage overlay, because it really is environment-specific.

Use `configMapGenerator` hash suffixes (the Kustomize default) so a config change rolls the pods.

## Images

Two public GHCR packages, built from the same source:

- `ghcr.io/<owner>/one-release-diy` — pushed by `release.yaml`.
- `ghcr.io/<owner>/one-release-kargo` — the only one the Kargo Warehouse watches.

This split exists only so the two passes can run on one cluster without the Kargo Warehouse picking
up images released during the DIY pass. It is demo plumbing: say so in the README, and never present
it as a practice. `scripts/land-image.sh <version>` runs the `land-image.yaml` workflow, which copies
an already built, immutable image from `one-release-diy:v<version>` to `one-release-kargo:v<version>`
(`docker buildx imagetools create`), standing in for "CI pushed a new image". `reset-kargo.sh` removes
tags with the `delete-image.yaml` workflow. All image pushes and deletes run in GitHub Actions with
`GITHUB_TOKEN`, so the laptop needs no registry credentials and `gh` only its default scopes. Both
packages must be public (one-time manual step after the first push: list it in the README).

## DIY pass: GitHub Actions

### `release.yaml`
`workflow_dispatch` with input `version` (e.g. `1.1.0`). Checkout, build and push
`one-release-diy:v<version>` with `docker/build-push-action`, then `kustomize edit set image` in
`deploy/diy/dev`, commit as `github-actions[bot]` ("diy: dev -> v<version>"), push to `main`.

### `promote.yaml`
`workflow_dispatch` with inputs `from` (dev|staging) and `to` (staging|prod). Reads the image tag
currently in `deploy/diy/<from>/kustomization.yaml` with `yq`, sets it in `deploy/diy/<to>`.
Staging: commit and push to `main`. Prod: push a branch and open a PR with `gh pr create`
("diy: promote v<tag> to prod"). It copies the image tag only, which is what this kind of workflow
typically does: do not make it copy `app.env`.

Together the two workflows should be about 70–90 lines of YAML, with clear step names and no clever
shell. Do not add a smoke test to them.

## Kargo pass

Check every field below against the docs for the installed version.

- **Project** `one-release`.
- **ProjectConfig** `one-release` with `promotionPolicies`: `stageSelector: {name: dev}`,
  `autoPromotionEnabled: true`. No other Stage auto-promotes.
- **Warehouse** `one-release`, two subscriptions:
  - `image`: `repoURL: ghcr.io/<owner>/one-release-kargo`, `imageSelectionStrategy: SemVer`,
    `constraint: ^1.0.0`, small `discoveryLimit`.
  - `git`: this repo over HTTPS, `branch: main`, `includePaths: [config]`.
  Keep `interval` at the default or the system minimum; the presenter can refresh from the UI.
- **PromotionTask** `promote` (used by `dev` and `staging`):
  1. `git-clone` with two checkouts: `commit: ${{ commitFrom(vars.repoURL).ID }}` at `./src`, and
     `branch: main` at `./out`.
  2. `copy` `./src/config/app.env` → `./out/deploy/kargo/${{ ctx.stage }}/app.env`.
  3. `kustomize-set-image` in `./out/deploy/kargo/${{ ctx.stage }}` for the Kargo image, tag from
     `imageFrom(...)`.
  4. `git-commit` ("kargo: <stage> -> v<tag>"), `git-push` to `main`.
  5. `argocd-update` for Application `kargo-${{ ctx.stage }}`.
  Inside the task, reference earlier step outputs with `task.outputs`, not `outputs`.
- **Stages:**
  - `dev`: `requestedFreight` from the Warehouse with `sources.direct: true`; verification
    `smoke-test`; promotion uses the `promote` task.
  - `staging`: Freight from `sources.stages: [dev]`; verification `smoke-test`; `promote` task.
  - `prod`: Freight from `sources.stages: [staging]`; no verification. Its own promotion template:
    the same clone, copy and set-image steps, then `git-commit`, `git-push` with
    `generateTargetBranch: true`, `git-open-pr` into `main`, `git-wait-for-pr` guarded by
    `status('open-pr') != 'Skipped'`, then `argocd-update` for `kargo-prod`.
  Keep the prod template as close to the task as possible so the diff between "auto" and "reviewed"
  promotion is easy to explain.
- **AnalysisTemplate** `smoke-test`: a Job (`curlimages/curl`) that calls
  `http://one-release.kargo-<stage>.svc.cluster.local/api/checkout` with `--fail` a few times, a few
  seconds apart. Pass the URL or Stage name as an argument from the Stage's verification config if
  the installed Kargo supports it; otherwise one template per Stage. AnalysisTemplates use `{{ }}`
  expressions, not `${{ }}`.
- **Argo CD Applications** `kargo-{dev,staging,prod}` with the annotation
  `kargo.akuity.io/authorized-stage: one-release:<stage>`, auto-sync and prune on.
  `diy-{dev,staging,prod}` are identical minus the annotation.

## Cluster

- kind, single node. Map host ports so the six app instances open in browser tabs:
  DIY dev/staging/prod on 30091–30093, Kargo dev/staging/prod on 30081–30083 (NodePort Services
  set per overlay). Expose the Argo CD and Kargo UIs the way the Kargo quickstart does for kind.
- Components, in order: cert-manager, Argo CD, Argo Rollouts, Kargo. Follow the current Kargo
  install docs. Kargo verification reuses Argo Rollouts' AnalysisTemplate/AnalysisRun CRDs: confirm
  what the installed Kargo version needs and install only that.
- Pre-load `curlimages/curl` into kind so the first verification isn't slow.

## Scripts

- `setup.sh` — from nothing to the 09:00 state: create cluster, install components, create the Kargo
  Git credential from `$GITHUB_PAT`, apply Argo CD apps and Kargo manifests, then bring both worlds
  to `v1.0.0` everywhere with no `PAYMENT_PROVIDER` set (for Kargo: land `1.0.0`, promote it
  through all three Stages and merge the prod PR via `gh`). Idempotent.
- `reset-diy.sh` — DIY overlays back to `v1.0.0` and `app.env` without `PAYMENT_PROVIDER`, commit,
  push, close open DIY PRs and delete their branches, wait for sync.
- `reset-kargo.sh` — remove `PAYMENT_PROVIDER` from `config/app.env`, delete `v1.1.0` and `v1.2.0`
  from `one-release-kargo` (`delete-image.yaml` workflow), delete the Freight created after the
  `v1.0.0` baseline, close open Kargo PRs and branches, reset `deploy/kargo/*` to the baseline, wait
  for sync. Ends with all three Stages on the baseline Freight.
- `land-image.sh <version>` — runs `land-image.yaml` (see above), then prints the new tag.
- `teardown.sh` — delete the cluster.

All scripts: `set -euo pipefail`, check required tools (`kind`, `kubectl`, `helm`, `gh`, `yq`,
`kargo`, `curl`) up front, print one clear line per step, no interactive prompts.

## Presenter notes (put these in the README)

Before going live:
1. `reset-diy.sh`, `reset-kargo.sh`.
2. Make sure `one-release-diy` has `v1.1.0` and `v1.2.0` (run `release.yaml` once for each if not,
   then `reset-diy.sh` again).
3. 09:00 DIY state, fresh: commit `PAYMENT_PROVIDER` to `deploy/diy/dev/app.env`, run
   `release.yaml` for `1.1.0`. Keep that run open in a tab.

DIY pass, live: show the 09:00 run and commit; run `promote.yaml` dev → staging (11:00), show the
500 in staging and the Healthy app in Argo CD, fix `deploy/diy/staging/app.env` by hand; run
`release.yaml` for `1.2.0` (or show a pre-run), then promote dev → staging (14:00), show the break,
`git log -- deploy/diy/staging`, `git revert`; promote staging → prod, add the config line to the PR
branch, merge (16:00); look for provenance (17:30).

Kargo pass, live: commit `PAYMENT_PROVIDER` to `config/app.env` and `land-image.sh 1.1.0` (09:00),
show the single Freight with both artifacts; promote to staging (11:00); `land-image.sh 1.2.0`, watch
dev verification fail, show `v1.2.0` is not offered to staging, promote `v1.1.0` back to dev (14:00);
promote to prod, show the PR diff with image + config, merge (16:00); Freight timeline (17:30).

## Definition of done

- `setup.sh` on a clean laptop reaches the 09:00 state with no manual steps besides the PAT and
  making the packages public.
- Both passes run end to end three times in a row, with a reset in between, without errors, and
  every failure in the story happens exactly where the timeline says.
- Every Kargo manifest validates against the installed CRDs (`kubectl apply --dry-run=server`).
- The README lets an attendee reproduce the Kargo pass alone on their laptop.
- `docs/verification-notes.md` lists each Kargo feature and step used, the docs page it was checked
  against and the Kargo version, plus every place where the demo deviates from a typical production
  setup and why (two image packages, single cluster, directories on `main`).