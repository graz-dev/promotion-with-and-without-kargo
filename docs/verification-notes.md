# Verification notes

Everything Kargo-related in this repo was checked against **Kargo v1.12.8** (latest stable on
2026-12-11): the docs for that release (`docs/` in the `v1.12.8` tag of `akuity/kargo`, published at
docs.kargo.io), and, where the docs were not explicit, the source code at the same tag. All Kargo
manifests pass `kubectl apply --dry-run=server` against the CRDs installed by the Kargo 1.12.8 chart.
Every promotion step `config` was also checked against that step's JSON schema in the same release,
because the CRDs accept any `config`.

Other versions are pinned in [`versions.env`](../versions.env).

## Kargo features and steps used

All of them are in Kargo OSS. None is on the Enterprise or beta list (`docs/enterprise-features.json`
in the same tag).

| What | Where in this repo | Checked against (docs.kargo.io) |
| --- | --- | --- |
| Install on kind (cert-manager, Argo CD, Argo Rollouts, Kargo; NodePorts 31080/31081; admin password hashes) | `scripts/setup.sh`, `cluster/kind.yaml` | `/quickstart` and `hack/quickstart/kind.sh` |
| Argo Rollouts as a prerequisite for verification | `scripts/setup.sh` | `/operator-guide/basic-installation`, `/operator-guide/advanced-installation/common-configurations#argo-rollouts-configuration` |
| `Project`, `ProjectConfig.spec.promotionPolicies` (`stageSelector.name`, `autoPromotionEnabled`) | `kargo/project.yaml` | `/user-guide/how-to-guides/working-with-projects` |
| Git credential Secret (`kargo.akuity.io/cred-type: git`, `repoURL`, `username`, `password`) | `kargo/credentials.example.yaml`, `scripts/setup.sh` | `/user-guide/security/managing-secrets` |
| `Warehouse` image subscription: `imageSelectionStrategy: SemVer`, `constraint`, `discoveryLimit` | `kargo/warehouse.yaml` | `/user-guide/how-to-guides/working-with-warehouses` |
| `Warehouse` Git subscription: `branch`, `includePaths` | `kargo/warehouse.yaml` | same page, "Git Subscription Path Filtering" |
| `Warehouse` `interval` left at the default (system minimum is 5m) | `kargo/warehouse.yaml` | same page; chart value `controller.reconcilers.warehouses.minReconciliationInterval` |
| `Stage.spec.requestedFreight` with `sources.direct` / `sources.stages` | `kargo/stages.yaml` | `/user-guide/how-to-guides/working-with-stages` |
| `Stage.spec.verification` with `analysisTemplates` and `args` (value `${{ ctx.stage }}`) | `kargo/stages.yaml` | `/user-guide/how-to-guides/verification`, `/user-guide/reference-docs/expressions#verification-variables` |
| `AnalysisTemplate` with a Job metric and `{{ args.stage }}` | `kargo/smoke-test.yaml` | `/user-guide/how-to-guides/verification` (`{{ }}` vs `${{ }}` caution) |
| `PromotionTask`, `task.outputs`, `steps[].task.name` | `kargo/promotion-task.yaml`, `kargo/stages.yaml` | `/user-guide/reference-docs/promotion-tasks` |
| `promotionTemplate.spec.vars`, step `if:` | `kargo/stages.yaml` | `/user-guide/reference-docs/promotion-templates` |
| Expressions `commitFrom(repoURL).ID`, `imageFrom(repoURL).Tag`, `ctx.stage`, `vars`, `outputs`, `status('open-pr')` | task and stages | `/user-guide/reference-docs/expressions` |
| `git-clone` (two `checkout` entries: `commit` and `branch`) | task, prod | `/user-guide/reference-docs/promotion-steps/git-clone` |
| `copy` (`inPath`, `outPath`) | task, prod | `.../promotion-steps/copy` |
| `kustomize-set-image` (`images[].image`, `newName`, `tag`) | task, prod | `.../promotion-steps/kustomize-set-image` |
| `git-commit` (`path`, `message`) | task, prod | `.../promotion-steps/git-commit` |
| `git-push` (`path`; prod: `generateTargetBranch: true`) | task, prod | `.../promotion-steps/git-push` |
| `git-open-pr` (`repoURL`, `sourceBranch`, `targetBranch`, `title`) | prod | `.../promotion-steps/git-open-pr` |
| `git-wait-for-pr` (`repoURL`, `prNumber`), guarded by `status('open-pr') != 'Skipped'` | prod | `.../promotion-steps/git-wait-for-pr`, `git-open-pr` "Skipped" example |
| `argocd-update` (`apps[].name` only) | task, prod | `.../promotion-steps/argocd-update` |
| `kargo.akuity.io/authorized-stage` annotation | `argocd/kargo-apps.yaml` | same page |
| Auto-promotion holds (the 14:00 rollback in dev) | story, `scripts/reset-kargo.sh` | `/user-guide/how-to-guides/working-with-stages#auto-promotion`, v1.11.0 release notes |
| CLI: `login`, `promote --freight / --warehouse`, `refresh warehouse/stage`, `delete freight` | scripts | CLI source `pkg/cli/cmd/*` at v1.12.8 |

## Decisions that needed more than the docs

- **`argocd-update` without `sources[].desiredRevision`.** The docs' examples pass
  `desiredRevision: <commit>`. That works when each Stage has its own branch. Here all Applications
  track `main`, and both Kargo and the DIY bot keep committing to it. The Kargo health checker
  (`pkg/health/checker/builtin/argocd.go`) marks a Stage *Unhealthy* as soon as its Application is
  synced to a revision other than `desiredRevision`. So any later commit to `main` (another Stage's
  promotion, a DIY commit) would turn the Stage red. The `desiredRevision` field reference says: "if
  left undefined, Kargo will not require the source to be observably synced to any particular
  source". The step still hard-refreshes the Application, starts a sync of `main` and waits for it
  to finish (`pkg/promotion/runner/builtin/argocd_updater.go`).
- **Verification waits for health.** Verification starts only once the Stage is Healthy, so the
  smoke test runs after the Deployment has rolled out, not against the old pod
  (`pkg/controller/stages/regular_stages.go`).
- **Argo Rollouts: the controller, not only the CRDs.** Kargo creates the `AnalysisRun`s, but it
  does not embed the analysis controller. The Argo Rollouts controller runs them. So
  `setup.sh` installs the Argo Rollouts chart (controller and CRDs, no dashboard). No `Rollout`
  objects are used.
- **Rolling dev back at 14:00.** Since v1.11, promoting Freight other than the auto-promotion
  candidate (here: `v1.1.0` while `v1.2.0` is newer) puts a *hold* on dev auto-promotion. That stops
  Kargo from promoting `v1.2.0` again. The UI shows a "Resume" button. `reset-kargo.sh` lifts the
  hold by promoting the candidate (`kargo promote --warehouse`), as documented.
- **Freight in use cannot be deleted** (`pkg/webhook/kubernetes/freight/webhook.go`, only a Stage's
  *current* Freight counts). A Warehouse also recreates the Freight for its latest artifacts. So
  `reset-kargo.sh` does not hand-edit `deploy/kargo/*`. It makes the baseline the newest Freight
  (delete images `v1.1.0`/`v1.2.0`, revert `config/app.env`), promotes it to dev, staging and prod
  (merging the prod PR), then deletes every other Freight. Stage state in Kargo and the files in
  `deploy/kargo/*` stay consistent, and only Kargo writes `deploy/kargo/`.
- **`includePaths: [config]`** filters *commits*: the Warehouse picks the newest commit on `main`
  that touched `config/` (`pkg/controller/git/commit/newest_from_branch_selector.go`). So Kargo's
  own commits to `deploy/kargo/` never create Freight.
- **`kustomize-set-image` with `image: one-release` + `newName`.** The base Deployment uses the
  placeholder image `one-release`, shared by both worlds, and each overlay maps it to its own
  package. The step sets `newName` and `tag` on that entry, the same as
  `kustomize edit set image one-release=<repo>:<tag>` in the DIY workflows.

## Where the demo deviates from a typical production setup, and why

| Deviation | Why | What a real team would do |
| --- | --- | --- |
| **Two image packages** (`one-release-diy`, `one-release-kargo`) built from the same source; the `land-image` workflow copies tags (`docker buildx imagetools create`), the `delete-image` workflow removes them on reset | Both passes run on one cluster; the Kargo Warehouse must not see images released during the DIY pass | One package, pushed by CI |
| **Single cluster**, one namespace per environment | Runs on a laptop | Separate clusters (or at least separate nodes) per environment |
| **Directories on `main`** (`deploy/<world>/<env>`) instead of stage branches | Readability: one branch, three folders, the same in both worlds; Argo CD Applications all track `main` | Kargo also supports stage-specific branches (`git-clone` with `create: true`, `git-push` to `stage/<name>`), often combined with rendered manifests. Directories on one branch are also common |
| Dev and staging promotions commit **straight to `main`**; prod goes through a PR, in both worlds | Deliberate and symmetric, so the two passes are comparable | Same pattern is common; some teams PR every environment |
| Argo CD `timeout.reconciliation=30s` | The DIY pass relies on Argo CD polling Git; 3 minutes is too long on stage | A GitHub webhook to Argo CD (not reachable on kind) |
| Warehouse polls every 5 minutes (default minimum); presenter clicks *Refresh* | No webhook can reach a laptop | Kargo webhook receivers for GHCR/GitHub |
| Argo CD and Kargo UIs over plain HTTP, `admin`/`admin`, fixed signing key (copied from the Kargo quickstart) | Local, disposable cluster | TLS, SSO, generated secrets |
| Kargo opens prod PRs with the **presenter's own PAT** | Simplest OSS credential | A GitHub App or a bot account, so a human other than the PR author can approve. GitHub does not let you approve your own PR, so on stage the presenter reviews the diff and merges |
| Release colour and the 1.2.0 bug are chosen by a `case` in the Dockerfile; the 1.1.0 `PAYMENT_PROVIDER` requirement is a version check in `main.go` | One source tree must build three different "releases" | Each release is a different commit |
| `ENV_NAME` is a `configMapGenerator` literal in each overlay; the generator lives in the overlays, not in `deploy/base` | `app.env` is per environment in the DIY world and copied from `config/` in the Kargo world, so it cannot live in the base | Same |
| `deploy/<world>/<env>/app.env` starts with `LOG_LEVEL=info` (read by nobody) | A realistic env file needs at least one entry before `PAYMENT_PROVIDER` is added | n/a |
| `setup.sh` turns on "Allow GitHub Actions to create and approve pull requests" through the API | Keeps setup free of manual steps | Same setting, set once by a repo admin |

## Known limits and things to watch while rehearsing

- If the Warehouse polls between the `config/app.env` commit and `land-image.sh 1.1.0` (a window of
  a few seconds in a 5-minute cycle), it creates an extra Freight (`v1.0.0` + the new config). Dev
  auto-promotes it, `v1.0.0` ignores the value, and then the `v1.1.0` Freight follows. Nothing
  breaks, but the timeline shows one more Freight. Run `land-image.sh` right after the commit, then
  click *Refresh* on the Warehouse.
- `reset-kargo.sh` deletes `v1.1.0` and `v1.2.0` from `one-release-kargo` and `land-image.sh` pushes
  them again later (same digest). Deleted versions can also be restored from the package settings
  for 30 days. **To confirm on the first rehearsal:** the `delete-image` workflow deletes with its
  `GITHUB_TOKEN`. That needs the repository to have the *Admin* role on the `one-release-kargo`
  package. GitHub gives it to the repository whose workflow first published the package (here,
  `land-image`). If the delete fails with 403, add the repository with role *Admin* under *Package
  settings → Manage Actions access*.
- Image pushes and deletes run in GitHub Actions with the workflow's `GITHUB_TOKEN` (`packages:
  write`). The scripts only push to the repo and start workflows, so `gh` needs nothing beyond its
  default `repo` and `workflow` scopes, and no registry login happens on the laptop.
- The DIY `release.yaml` fails on `git commit` if dev already runs that exact version (nothing to
  commit). That is correct behaviour for a release workflow. `setup.sh` releases the missing images
  in the order 1.1.0, 1.2.0, 1.0.0, so every run changes dev.
- Not verified here: `actionlint` on the workflows (they were checked with `yq` and by reading). The
  end-to-end runs listed in the "Definition of done" need the GitHub side (pushed repo, PAT, public
  packages) and are tracked in the README checklist.
