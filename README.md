# One Release, Two Ways

The demo repo for the Akuity webinar **"One Release, Two Ways: Promoting with and without Kargo"**.

One small app goes through the same working day twice:

1. **DIY pass**: Argo CD plus the CI glue a competent team writes (two GitHub Actions workflows).
2. **Kargo pass**: Argo CD plus Kargo.

The day is built on two problems:

- **A release is more than an image tag.** `v1.1.0` needs a new config value, `PAYMENT_PROVIDER`.
  Without it, `/api/checkout` returns 500. The image and the config must travel together.
- **Kubernetes health is not release health.** `/healthz` is always 200, so Argo CD says *Healthy*
  even when checkout is broken.

| Time | DIY pass | Kargo pass | Kargo concept |
| --- | --- | --- | --- |
| 09:00 | `PAYMENT_PROVIDER` added to `deploy/diy/dev/app.env`, `v1.1.0` released, CI bumps dev | `PAYMENT_PROVIDER` added once to `config/app.env`, `v1.1.0` pushed: one Freight = image + config. Dev auto-promotes and passes verification | Warehouse, Freight |
| 11:00 | `promote.yaml` dev → staging copies the tag only: staging checkout is 500, Argo CD says Healthy. Config fixed by hand | Freight promoted to staging: image and config arrive together | Freight, Stage |
| 13:55 → 14:00 | `v1.2.0` released into dev; a teammate promotes dev → staging and ships untested `v1.2.0`. Rollback with `git log` + `git revert` | `v1.2.0` fails verification in dev and is never offered to staging. Dev rolled back by promoting `v1.1.0` again | Verification, rollback as promotion |
| 16:00 | Prod PR carries only the tag; the config line is added to the PR by hand | Prod PR contains image + config in one diff | PR-based promotion |
| 17:30 | "What runs in prod, and was it tested?" Argo CD + git log + Actions runs | The Freight timeline answers it | Provenance |

## What's in here

```
app/                   the demo app (Go, standard library only) and its Dockerfile
config/app.env         Kargo world: app config, promoted together with the image as Freight
deploy/base/           Deployment + Service
deploy/diy/<env>/      DIY overlays: kustomization.yaml + app.env, edited per environment
deploy/kargo/<env>/    Kargo overlays: written only by Kargo
.github/workflows/     DIY: release.yaml (build, bump dev), promote.yaml (copy the tag)
                       demo plumbing: land-image.yaml, delete-image.yaml (see below)
argocd/                the six Argo CD Applications
kargo/                 Project, Warehouse, PromotionTask, Stages, smoke-test AnalysisTemplate
cluster/kind.yaml      the local cluster
scripts/               setup, reset, land-image, teardown
versions.env           pinned versions
docs/verification-notes.md   what was checked against which docs, and where the demo is not production
```

The app shows its version in very large text on a background in the release colour: `v1.0.0` blue,
`v1.1.0` green, `v1.2.0` red (`v1.2.0` has a simulated checkout bug). The page also says whether
`PAYMENT_PROVIDER` is set and whether checkout works. It refreshes every 5 seconds.

| | dev | staging | prod |
| --- | --- | --- | --- |
| DIY | http://localhost:30091 | http://localhost:30092 | http://localhost:30093 |
| Kargo | http://localhost:30081 | http://localhost:30082 | http://localhost:30083 |

Argo CD: http://localhost:31080 (`admin` / `admin`). Kargo: http://localhost:31081 (password `admin`).

## Run it yourself

### You need

- Docker (Docker Desktop, OrbStack or Docker Engine), about 4 GB of RAM for the cluster
- `kind`, `kubectl`, `helm`, `gh` (logged in, with the default `repo` and `workflow` scopes), `yq`
  (mikefarah, v4.45+), `kargo` (the CLI, same version as in `versions.env`), `git`, `curl`. On macOS:
  `brew install kind kubectl helm gh yq`, and the Kargo CLI from
  https://github.com/akuity/kargo/releases.
- A GitHub account.

### One-time setup

1. **Fork this repo**, then enable GitHub Actions on the fork (*Actions* tab).
2. **Point the manifests at your fork.** The manifests name the owner `graz-dev` directly, so they stay
   readable on screen. Replace it with your user, commit and push:
   ```shell
   GH_USER=$(gh api user --jq .login)
   grep -rl graz-dev argocd kargo deploy scripts | xargs perl -pi -e "s/graz-dev/$GH_USER/g"
   git commit -am "Point the demo at $GH_USER" && git push
   ```
3. **Create Kargo's token**: a *fine-grained* personal access token, *Only select repositories*:
   your fork, with *Contents: Read and write* and *Pull requests: Read and write*. Kargo uses it to
   commit, push and open the prod PR. It is stored only in the cluster, never in Git.
4. **Run setup:**
   Save the token in a `.env` file at the repo root. It is git-ignored and `setup.sh` reads it every
   time, so it survives `teardown.sh`:
   ```shell
   read -rs GITHUB_PAT && printf 'GITHUB_PAT=%s\n' "$GITHUB_PAT" > .env && chmod 600 .env
   ./scripts/setup.sh
   ```
   The first run builds the three DIY images with the `release` workflow, copies `v1.0.0` into the
   Kargo package with the `land-image` workflow, and stops with a message: GitHub creates new
   packages as private, and only you can change that (there is no API for it).
5. **Make both packages public**, once: on GitHub, *Packages* → `one-release-diy` and
   `one-release-kargo` → *Package settings* → *Change visibility* → *Public*. Then run
   `./scripts/setup.sh` again. It creates the kind cluster, installs cert-manager, Argo CD,
   Argo Rollouts and Kargo, and brings both worlds to 09:00: `v1.0.0` everywhere, no
   `PAYMENT_PROVIDER`.

`setup.sh` also turns on *Settings → Actions → General → "Allow GitHub Actions to create and approve
pull requests"*, which `promote.yaml` needs to open the prod PR. It is safe to run again at any time.

### Reset and teardown

```shell
./scripts/reset-diy.sh     # DIY back to 09:00
./scripts/reset-kargo.sh   # Kargo back to 09:00 (merges a prod PR along the way)
./scripts/teardown.sh      # delete the cluster
```

## Presenter notes

### Before going live

1. `./scripts/reset-diy.sh` and `./scripts/reset-kargo.sh`.
2. Make sure `one-release-diy` has `v1.1.0` and `v1.2.0` (`setup.sh` builds them; otherwise run the
   `release` workflow once for each, then `reset-diy.sh` again).
3. 09:00 DIY state, fresh: commit `PAYMENT_PROVIDER=acme-pay` to `deploy/diy/dev/app.env`, then run
   the `release` workflow with version `1.1.0`. Keep that run open in a tab.
4. Open the six app tabs, Argo CD and Kargo.

### DIY pass, live

- **09:00**: show the release run and its commit `diy: dev -> v1.1.0`. Dev is green and checkout works.
- **11:00**: run `promote` with *from* `dev`, *to* `staging`. Staging turns green, checkout is ❌ 500,
  and Argo CD shows `diy-staging` *Healthy* and *Synced*. Fix it by hand: add `PAYMENT_PROVIDER=acme-pay`
  to `deploy/diy/staging/app.env` on `main`.
- **13:55 → 14:00**: run `release` for `1.2.0` (or show a run you started earlier), dev turns red. Then
  run `promote` dev → staging "because dev looked fine this morning": staging is now red. Roll back:
  `git pull && git log --oneline -- deploy/diy/staging`, find `diy: staging -> v1.2.0` among the bot
  commits and the hand-made config commit, `git revert <sha> && git push`.
- **16:00**: run `promote` staging → prod. It opens the PR `diy: promote v1.1.0 to prod` with only
  the tag. "This time I remembered, because it broke this morning": edit `deploy/diy/prod/app.env`
  on the PR branch and add the line. Approve, merge.
- **17:30**: "What runs in prod, and was it tested?" The answer is spread over Argo CD (an image tag),
  `git log` and the Actions runs.

### Kargo pass, live

- **09:00**: commit `PAYMENT_PROVIDER=acme-pay` to `config/app.env` and right away run
  `./scripts/land-image.sh 1.1.0`. Click *Refresh* on the Warehouse. One new Freight holds both the
  image `v1.1.0` and the config commit. Dev auto-promotes it and the smoke test passes.
- **11:00**: promote that Freight to staging. Image and config arrive together, and verification
  passes.
- **14:00**: `./scripts/land-image.sh 1.2.0`, *Refresh*. Dev auto-promotes `v1.2.0` and the smoke test
  fails (open the verification to show the 500). Staging's Freight list does not offer `v1.2.0`.
  Roll dev back by promoting the `v1.1.0` Freight to dev. Kargo pauses dev auto-promotion, so
  `v1.2.0` does not come back.
- **16:00**: promote the `v1.1.0` Freight to prod (only Freight verified in staging can be picked).
  Kargo opens `kargo: promote v1.1.0 to prod`: one diff with the image tag and `PAYMENT_PROVIDER`.
  Review it and merge. Kargo then syncs prod. GitHub doesn't let you approve a PR opened with your
  own token. With a GitHub App or bot credential, a reviewer can approve it.
- **17:30**: the Freight timeline shows which Freight is in each Stage, where it was verified, and who
  promoted it and when.

## Demo plumbing (not a practice to copy)

- **Two image packages from the same source.** `one-release-diy` is pushed by the `release` workflow.
  `one-release-kargo` is the only one the Kargo Warehouse watches. `land-image.sh` runs the
  `land-image` workflow, which copies an already built image into it, standing in for "CI pushed a
  new image". `reset-kargo.sh` runs the `delete-image` workflow to remove `v1.1.0` and `v1.2.0` again.
  This split exists only so both passes can share one cluster without the Warehouse seeing DIY
  releases. All image pushes and deletes run in GitHub Actions with the workflow's own
  `GITHUB_TOKEN`: your laptop never needs registry credentials.
- One kind cluster with a namespace per environment, environments as directories on `main`, Argo CD
  polling every 30 seconds, and fixed `admin` passwords. See
  [docs/verification-notes.md](docs/verification-notes.md) for the full list and why.
- No workflow runs on push: Kargo and the DIY bot both commit to `main`, so a push trigger would loop.
