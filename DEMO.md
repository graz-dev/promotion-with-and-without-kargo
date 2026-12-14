# Demo runbook

Step by step, both passes, every moment of the day. Each step says **what you do**, **what the
audience sees** and **what to say**. Times in brackets are rough wall-clock durations.

- [Setup (once)](#setup-once): from an empty laptop to the 09:00 state.
- [0. Before going live](#0-before-going-live-about-15-minutes-before): every time you present or
  rehearse.
- [Part 1: the DIY pass](#part-1-the-diy-pass-argo-cd--ci-glue) and
  [Part 2: the Kargo pass](#part-2-the-kargo-pass).

## Setup (once)

You do this once per laptop. After a `./scripts/teardown.sh`, just run `./scripts/setup.sh` again: the token, the images and the public packages are still there, so it goes straight to the cluster.

### S1. Tools (~10 min)

You need Docker running (Docker Desktop, OrbStack or Docker Engine, with about 4 GB of RAM for it),
and these tools:

```shell
brew install kind kubectl helm gh yq
```

Then the Kargo CLI, same version as `KARGO_VERSION` in [versions.env](versions.env):

```shell
# macOS on Apple silicon; for Intel use kargo-darwin-amd64, for Linux kargo-linux-<arch>
curl -fL -o kargo https://github.com/akuity/kargo/releases/download/v1.12.8/kargo-darwin-arm64
chmod +x kargo && sudo mv kargo /usr/local/bin/
kargo version --client
```

Log in to GitHub with `gh` (the default `repo` and `workflow` scopes are enough):

```shell
gh auth login
gh auth status
```

### S2. The repo (~5 min)

If you are **not** the repo owner, work on your own copy:

1. Fork the repo on GitHub, then open the fork's *Actions* tab and enable workflows.
2. Clone it and point the manifests at your account:
   ```shell
   gh repo clone <you>/promotion-with-and-without-kargo
   cd promotion-with-and-without-kargo
   GH_USER=$(gh api user --jq .login)
   grep -rl graz-dev argocd kargo deploy scripts | xargs perl -pi -e "s/graz-dev/$GH_USER/g"
   git commit -am "Point the demo at $GH_USER" && git push
   ```

If you are the owner, just `cd` into your clone and `git pull`.

### S3. Kargo's GitHub token (~3 min)

Kargo commits, pushes and opens the prod PR with its own token.

1. Open https://github.com/settings/personal-access-tokens/new (a *fine-grained* token).
2. **Token name** `kargo-one-release`, **Expiration** after your webinar date, **Resource owner** your
   account.
3. **Repository access** → *Only select repositories* → `promotion-with-and-without-kargo`.
4. **Repository permissions** → **Contents: Read and write**, **Pull requests: Read and write**.
5. *Generate token* and copy it.

### S4. Save the token in `.env` (~1 min)

At the repo root, create a file named `.env` with one line (no spaces, no quotes):

```
GITHUB_PAT=github_pat_...
```

`.env` is git-ignored: it never leaves your laptop. `setup.sh` reads it every time.

### S5. First run of `setup.sh` (~10 min)

```shell
./scripts/setup.sh
```

It:
1. lets GitHub Actions open PRs in the repo (needed by `promote.yaml`);
2. runs the `release` workflow for `1.1.0`, `1.2.0` and `1.0.0` (the DIY images) and the
   `land-image` workflow for `1.0.0` (the Kargo image). Each run prints its link;
3. **stops** with `ERROR: make https://github.com/users/<you>/packages/container/package/one-release-diy public ...`.

That error is expected the first time: GitHub creates new packages as private, and only you can change
that.

### S6. Make both image packages public (~2 min)

For `one-release-diy` and then `one-release-kargo`:

1. Open `https://github.com/users/<you>/packages/container/package/<package>`.
2. Right column → **Package settings**.
3. Bottom of the page, *Danger Zone* → **Change visibility** → **Public** → type the package name →
   confirm.

### S7. Second run of `setup.sh` (~10 min)

```shell
./scripts/setup.sh
```

This time it goes all the way:
1. creates the kind cluster `one-release` and pre-loads the smoke-test image;
2. installs cert-manager, Argo CD, Argo Rollouts and Kargo;
3. applies the six Argo CD Applications and the Kargo Project, Git credential, Warehouse,
   PromotionTask, AnalysisTemplate and Stages;
4. resets the DIY world (`reset-diy.sh`) and the Kargo world (`reset-kargo.sh`). Along the way it
   promotes the baseline Freight through dev, staging and prod, and merges the prod PR by itself.

It ends with `Ready` and the list of URLs.

### S8. Check the 09:00 state

- All six app tabs (http://localhost:30081–30083 and http://localhost:30091–30093) are **blue
  `v1.0.0`**, `PAYMENT_PROVIDER: not set`, checkout ✅.
- Argo CD (http://localhost:31080, `admin` / `admin`): six Applications, all *Synced* and *Healthy*.
- Kargo (http://localhost:31081, password `admin`) → project `one-release`: one Freight, in dev,
  staging and prod, verified in dev and staging.

`setup.sh` is safe to run again at any time: it skips what is already there.

## 0. Before going live (about 15 minutes before)

### 0.1 Reset both worlds

```shell
cd promotion-with-and-without-kargo
git pull
./scripts/reset-diy.sh
./scripts/reset-kargo.sh
```

Expected: both scripts end with "... is at 09:00". All six app tabs are **blue `v1.0.0`**,
`PAYMENT_PROVIDER: not set`, checkout ✅.

### 0.2 Open the tabs

| Tab | URL |
| --- | --- |
| Argo CD (`admin` / `admin`) | http://localhost:31080 |
| Kargo (password `admin`) | http://localhost:31081 → project `one-release` |
| DIY dev / staging / prod | http://localhost:30091, :30092, :30093 |
| Kargo dev / staging / prod | http://localhost:30081, :30082, :30083 |
| GitHub repo | `https://github.com/<you>/promotion-with-and-without-kargo` |
| GitHub Actions | the repo's *Actions* tab |
| Terminal | at the repo root, clean working tree (`git status`) |

The app pages refresh every 5 seconds by themselves. Argo CD looks at Git every 30 seconds: click
**Refresh** on an Application if you don't want to wait.

### 0.3 Prepare the 09:00 DIY state

This is the "morning" that already happened before the webinar starts.

1. On GitHub, open `deploy/diy/dev/app.env`, click ✏️ (edit), add a line:
   ```
   PAYMENT_PROVIDER=acme-pay
   ```
   Commit directly to `main` with the message `Add PAYMENT_PROVIDER for v1.1.0`.
2. *Actions* → **release** → *Run workflow* → version `1.1.0` → *Run workflow*. (~2 min)
3. Wait for the run to finish. It commits `diy: dev -> v1.1.0`. Keep the run open in a tab.

Expected: DIY dev is **green `v1.1.0`**, `PAYMENT_PROVIDER: acme-pay`, checkout ✅. DIY staging and
prod are still blue.

---

## Part 1: the DIY pass (Argo CD + CI glue)

### 09:00 · The release (~2 min)

**Show:**
- The commit `Add PAYMENT_PROVIDER for v1.1.0` (only `deploy/diy/dev/app.env`).
- The `release v1.1.0` run: build, push `one-release-diy:v1.1.0`, `kustomize edit set image`, commit.
- `.github/workflows/release.yaml`: short and reasonable. This is what a good team writes.
- DIY dev tab: green, checkout ✅.

**Say:** "v1.1.0 is more than an image: it needs a new config value. A developer added it to dev and
released. Dev works."

### 11:00 · Promote to staging (~3 min)

**Do:** *Actions* → **promote** → *Run workflow* → from `dev`, to `staging`. (~30 s)

**Show:**
- The commit `diy: staging -> v1.1.0`. Only the image tag changed.
- `.github/workflows/promote.yaml`: it reads the tag in dev and sets it in staging. That is all it was
  written to do.
- DIY staging tab: **green `v1.1.0`, `PAYMENT_PROVIDER: not set`, checkout ❌ 500**.
- Terminal, to make it concrete:
  ```shell
  curl -s localhost:30092/api/checkout
  # {"error":"payment provider not configured"}
  ```
- Argo CD → `diy-staging`: **Healthy, Synced**.

**Say:** "The workflow did exactly what it was written to do: copy a tag. Nobody wrote it to copy
config. And Argo CD says everything is fine, because `/healthz` is fine. Kubernetes health is not
release health."

**Fix it by hand:** on GitHub, edit `deploy/diy/staging/app.env`, add `PAYMENT_PROVIDER=acme-pay`,
commit to `main` as `Add PAYMENT_PROVIDER to staging`. After ~30 s (or *Refresh* on `diy-staging`)
the pod rolls and staging shows checkout ✅.

### 13:55 → 14:00 · A newer release sneaks in (~5 min)

**Do (13:55):** *Actions* → **release** → version `1.2.0`. (~2 min, talk while it builds)

**Show:** DIY dev turns **red `v1.2.0`**, checkout ❌ (`checkout failed`). Nobody is looking at dev
right now.

**Do (14:00):** *Actions* → **promote** → from `dev`, to `staging`.

**Say:** "A teammate promotes dev to staging, because dev looked fine this morning. The workflow
copies what is in dev *now*."

**Show:** DIY staging turns **red `v1.2.0`**, checkout ❌. Argo CD still says Healthy.

**Roll back** in the terminal:
```shell
git pull
git log --oneline -- deploy/diy/staging
```
You'll see something like:
```
1a2b3c4 diy: staging -> v1.2.0
5d6e7f8 Add PAYMENT_PROVIDER to staging
9a8b7c6 diy: staging -> v1.1.0
0f1e2d3 reset: DIY back to the 09:00 baseline
```
**Say:** "Which one do I revert? The tag commit, not the config commit I made by hand."
```shell
git revert --no-edit 1a2b3c4
git push
```
After ~30 s DIY staging is back to **green `v1.1.0`**, checkout ✅.

### 16:00 · Production, through a PR (~4 min)

**Do:** *Actions* → **promote** → from `staging`, to `prod`. (~30 s)

**Show:** a new PR `diy: promote v1.1.0 to prod`. *Files changed*: only `newTag` in
`deploy/diy/prod/kustomization.yaml`.

**Say:** "Again, only the tag. This time I remember, because it broke this morning."

**Fix the PR by hand:**
1. In the PR header, click the branch name `diy/promote-prod-v1.1.0`. On that branch open
   `deploy/diy/prod/app.env`, ✏️, add `PAYMENT_PROVIDER=acme-pay`, and choose *Commit directly to
   the `diy/promote-prod-v1.1.0` branch*.
2. Back on the PR: *Files changed* now shows both files. *Review changes* → **Approve** → *Submit*.
   (You can approve: the PR was opened by `github-actions[bot]`.)
3. **Merge pull request**.

**Show:** after ~30 s DIY prod is **green `v1.1.0`**, checkout ✅.

### 17:30 · "What's running in prod, and was it tested?" (~2 min)

**Show:**
- Argo CD → `diy-prod`: image `one-release-diy:v1.1.0` and a Git revision. That's all it knows.
- Terminal:
  ```shell
  git pull && git log --oneline -- deploy/diy/prod deploy/diy/staging
  ```
- *Actions*: the `release` and `promote` runs.

**Say:** "To answer, I join three systems by hand: Argo CD for the tag, Git for the config and who
changed it, Actions for which run moved what. Nothing tells me v1.1.0 *passed* anything in
staging, and nothing stops the 14:00 mistake from happening again."

---

## Part 2: the Kargo pass

**Show first (1 min):** Kargo UI → project `one-release`. The pipeline: Warehouse → `dev` →
`staging` → `prod`. All three Stages hold the same Freight (`v1.0.0` + the baseline config).
Optionally show `kargo/warehouse.yaml` and `kargo/stages.yaml`.

### 09:00 · Warehouse and Freight (~4 min)

**Do:**
1. On GitHub, edit **`config/app.env`** (the one file for all environments), add
   `PAYMENT_PROVIDER=acme-pay`, commit to `main` as `Add PAYMENT_PROVIDER for v1.1.0`.
2. Right after, in the terminal:
   ```shell
   ./scripts/land-image.sh 1.1.0
   ```
   (~1 min: it runs the `land-image` workflow, standing in for "CI pushed v1.1.0")
3. Kargo UI → click the **Warehouse** → **Refresh**.

**Show:**
- A new Freight appears. Open it: **image `one-release-kargo:v1.1.0` + Git commit `Add
  PAYMENT_PROVIDER for v1.1.0`**. One unit.
- Dev auto-promotes it. Open the Promotion: `git-clone` → `copy` (the config) →
  `kustomize-set-image` (the image) → `git-commit` → `git-push` → `argocd-update`.
- Dev goes to *Verifying*, then verified ✅ (the `smoke-test` AnalysisRun called `/api/checkout`).
- Kargo dev tab: **green `v1.1.0`**, `acme-pay`, checkout ✅.

**Say:** "The config change was made once, and it travels with the image. That's Freight."

> If the Warehouse happened to poll between your commit and the image landing, you'll also see a
> Freight with `v1.0.0` + the new config, promoted to dev before `v1.1.0`. It's harmless (`v1.0.0`
> ignores the value). Say so: "even a config change alone becomes Freight."

### 11:00 · Promote to staging (~3 min)

**Do:** Kargo UI → **staging** → *Promote* → pick the `v1.1.0` Freight (it is offered because it
passed verification in dev) → *Promote*.

CLI alternative:
```shell
kargo promote --project one-release --stage staging --freight-alias <alias shown in the UI>
```

**Show:**
- The Promotion steps, then verification ✅ in staging.
- On GitHub, the commit `kargo: staging -> v1.1.0`: **both** `deploy/kargo/staging/app.env` and the
  image tag in one commit.
- Kargo staging tab: **green `v1.1.0`**, checkout ✅.

**Say:** "Same promotion process as dev (one PromotionTask). Image and config arrive together, and
the smoke test checks release health, not pod health."

### 13:55 → 14:00 · Verification stops v1.2.0 (~5 min)

**Do (13:55):**
```shell
./scripts/land-image.sh 1.2.0
```
then **Refresh** the Warehouse.

**Show:**
- New Freight: `v1.2.0` + the same config commit. Dev auto-promotes it.
- Kargo dev tab: **red `v1.2.0`**, checkout ❌.
- Dev verification **fails** ❌. Open the AnalysisRun / Job logs: `{"error":"checkout failed"}`.

**Do (14:00):** Kargo UI → **staging** → *Promote*.

**Show:** the list offers **only `v1.1.0`**. `v1.2.0` never passed dev, so the teammate *cannot*
promote it. Cancel.

**Say:** "The 14:00 mistake from the DIY pass is not possible here. Staging only accepts Freight
verified in dev."

**Roll dev back:** Kargo UI → **dev** → *Promote* → pick the **`v1.1.0`** Freight → *Promote*.

**Show:**
- Dev back to **green `v1.1.0`**, verification ✅.
- Dev shows **auto-promotion paused** (a *Resume* button): Kargo won't push `v1.2.0` back.

**Say:** "A rollback is just a promotion of an older Freight. No `git log`, no `git revert`, no
guessing which commit was the tag."

### 16:00 · Production, through a PR (~4 min)

**Do:** Kargo UI → **prod** → *Promote* → pick `v1.1.0` (only Freight verified in staging is
offered) → *Promote*.

**Show:**
- The Promotion runs and **waits** at `git-wait-for-pr`.
- Open the PR (link in the `git-open-pr` step output, or the repo's *Pull requests* tab):
  `kargo: promote v1.1.0 to prod`. *Files changed*: **`deploy/kargo/prod/app.env` (+
  `PAYMENT_PROVIDER`) and the image tag, in one diff.**
- Show `kargo/stages.yaml` → `prod`: same steps as the task, plus `git-push` to a new branch,
  `git-open-pr`, `git-wait-for-pr`.

**Do:** review the diff, then **Merge pull request**. (GitHub won't let you *approve* it: Kargo opened
it with your own token. With a GitHub App or a bot account as Kargo's credential, a teammate would
approve it. Say this in one sentence.)

**Show:** back in Kargo, the Promotion finishes (up to 30 s; click *Refresh* on the Promotion to
speed it up), `argocd-update` syncs prod. Kargo prod tab: **green `v1.1.0`**, checkout ✅.

**Say:** "Nothing to remember this time: the PR is generated from the Freight, so the config is
already in it."

### 17:30 · Provenance (~2 min)

**Show** in the Kargo UI:
- The **Freight timeline** at the top: `v1.0.0`, `v1.1.0`, `v1.2.0`, and which Stage each sits in.
- Click the `v1.1.0` Freight: image + config commit, **verified in dev and staging**, currently in
  dev, staging and prod.
- Click `v1.2.0`: failed verification in dev, never left it.
- A Stage's promotion history: who promoted what, and when.

**Say:** "Same question as before: what runs in prod, and was it tested? One screen."

---

## After the demo

```shell
./scripts/reset-diy.sh
./scripts/reset-kargo.sh
```

Both passes are back at 09:00, ready for the next rehearsal. `reset-kargo.sh` merges a prod PR
along the way: that's expected.

## If something goes wrong on stage

| Symptom | What to do |
| --- | --- |
| An app tab hasn't changed after a commit | Argo CD → the Application → **Refresh** |
| No new Freight after `land-image.sh` | Check the `land-image` run succeeded, then Warehouse → **Refresh** again |
| `land-image.sh` fails | `one-release-diy` is missing that version: run the `release` workflow for it first |
| Prod Promotion still waiting after the merge | Promotion → **Refresh**, or `kargo refresh stage --project one-release prod` |
| Promotion to staging not offered | The Freight is still verifying in dev: wait for ✅ |
| `promote` (DIY) to prod fails on push | A `diy/promote-prod-*` branch is left from a rehearsal: run `./scripts/reset-diy.sh` |
| Anything else mid-pass | Finish the story on slides, then run the reset script for that pass |
