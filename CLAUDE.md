# CLAUDE.md

This repository is the Auth0 Management App: a server-rendered Blazor Web App on .NET 10 and C# 14, with Tailwind CSS
v4 theming and Auth0 authentication, that lets an Admin manage the Users and Roles of one Auth0 Tenant. An Admin edits a
User's Profile Fields, adds and removes their Roles, and creates new Roles, all through the Management API. The app never
changes a User's password or username, never creates or deletes Users, and never deletes Roles. It isn't a template, so
don't write docs or code for "apps generated from it".

Today it holds the Shared Kernel (`src/Domain/`), the Blazor Web App (`src/UI/`, with a Home page, the Tailwind build,
the Auth0 sign-in and sign-out in the `Authentication` slice, a User's claims in the `Profile` slice, the Admin-only page
in the `Admin` slice, the Theme control in the `Themes` slice and the Palette menu in the `Palettes` slice), the Aspire
AppHost and ServiceDefaults, and their tests. User and Role management is being built: the `Users` slice lists and
searches the Tenant's Users at `/admin/users`, and the `Roles` slice lists the Roles and the Users who hold them at
`/admin/roles`. The slices call the Management API through one deep interface, `IManagementApi` in
`src/UI/ManagementApi/` (registered by `AddManagementApi()`, which `AddUsersFeature()` and `AddRolesFeature()` call), that
returns `Result` and our own records, with the SDK, the cached client-credentials token and settings under
`Auth0:Management:*` behind it, a token bucket that throttles every call to stay under Auth0's rate limits, and
`CachedManagementApi` in front, which caches successful reads for a short time and clears what each write makes stale
(see `docs/adr/0009-one-deep-management-api-seam.md`).
`mpaulosky/Articles` (`src/Web/Components/Features/UserManagement/`) is a reference for the SDK calls, not for that seam.

## Auth0 Management API

- The app signs Admins in with one Auth0 application (Regular Web Application, `Auth0:*` settings) and calls the
  Management API with a second (Machine to Machine, `Auth0:Management:Domain`, `:ClientId`, `:ClientSecret`). Never reuse
  the sign-in application's credentials for the Management API.
- Grant the Machine to Machine application only `read:users`, `update:users`, `read:roles`, `create:roles`,
  `read:role_members`, `create:role_members` and `delete:role_members`. A feature that needs another scope adds it to
  `README.md`'s table.
- Management API calls happen on the server, inside a slice's handler, behind an interface so tests substitute it. The
  Management API token never reaches the browser or the logs.
- Every page and endpoint that reads or changes Users or Roles requires the Admin policy (`[Authorize]` with it, not
  `<AuthorizeView>` alone): hiding a button isn't a security boundary.
- The Management API's failures (not found, rate limited, a field Auth0 won't change) come back as a failed `Result`
  with a stable error code, for example `"User.NotFound"` or `"Role.AlreadyExists"`.

## Domain language

@CONTEXT.md

## Coding standards

`docs/CODING_STANDARDS.md` wins when any rule file disagrees with it. Path-scoped rules in `.claude/rules/` add
guidance for Blazor, .NET, Markdown, blog posts, Sandcastle and the Baseline's CI files, and load when you work on
matching files.

@docs/CODING_STANDARDS.md

## Project layout

- `src/Domain/`: the Shared Kernel (`Result`/`Result<T>` and `ApplicationConstants`). It references no other project
  or package (see `docs/adr/0001-shared-kernel-in-domain-project.md`).
- `src/UI/`: the Blazor Web App. Each feature slice (components, request and response records, handler, validator,
  `Add<Feature>Feature()` registration) lives in its own folder under `Components/Features/<Feature>/`; the layout is in
  `Components/Layout/`, and the app-wide Error and NotFound pages are in `Components/Pages/`. `Security/` holds
  cross-cutting code that isn't a component, such as `LocalReturnUrl`, and depends on no slice (see
  `docs/adr/0007-cross-cutting-code-outside-the-slices.md`). `src/UI` references only
  `src/Domain` and `src/ServiceDefaults` (see `docs/adr/0005-feature-slices-live-in-the-ui-project.md` and its amendment,
  `docs/adr/0006-ui-references-servicedefaults.md`).
- `src/AppHost/`: the Aspire AppHost (entry file `AppHost.cs`). It runs the UI as the resource
  `ApplicationConstants.Website` (`WebApp`) with the UI launch profile of the same name as its own: `https` locally,
  `http` where there's no developer certificate. Tests that start the AppHost pass `--DOTNET_LAUNCH_PROFILE=http`,
  because the testing builder otherwise applies the AppHost's first profile, `https`.
- `src/ServiceDefaults/`: OpenTelemetry (logging, metrics, tracing) and health checks, added by `AddServiceDefaults()`.
  `MapDefaultEndpoints()` maps `/health` and `/alive` in Development only. It references no project, and has no HTTP
  resilience or service discovery package until something calls another service.
- `src/UI/Styles/app.tailwind.css`: the Tailwind CSS v4 source. The build runs the Tailwind CLI (a devDependency in
  `src/UI/package.json`, part of the pnpm workspace) to write `src/UI/wwwroot/css/app.css`, which git ignores.
- `tests/Architecture.Tests/`, `tests/Domain.Tests.Unit/`, `tests/UI.Tests.Unit/` (bUnit),
  `tests/UI.Tests.Integration/` (`WebApplicationFactory<Program>`), `tests/AppHost.Tests.Integration/`
  (`Aspire.Hosting.Testing`, starts the AppHost), `tests/UI.Tests.E2E/` (Playwright in headless Chromium, through the
  AppHost; its fixture installs Chromium itself): test projects, named `<Project>.Tests.<Kind>`.
- `aspire.config.json` (the Aspire CLI's shared settings) lives at the repo root and points at
  `src/AppHost/AppHost.csproj`. It's the only copy: delete any the CLI writes elsewhere, such as next to the AppHost.
- `.sandcastle/`: the unattended agent pipeline (TypeScript, run with Claude Code). `.sandcastle/lib/review-ledger.mts`
  also holds the local review's ledger, which `scripts/review.sh` and the gate's review check run on every push; it lives
  there for Sandcastle's type-check and tests.
- `.github/workflows/`, `.github/scripts/`, `.github/hooks/`: CI, release blog tooling and git hooks.
- `.claude/skills/code-review/`: the PR review checklist. GitHub's Copilot code review gets the same checklist through
  `.github/copilot-instructions.md`, which is generated: edit the skill, then run `scripts/sync-copilot-review.sh`.
- `docs/adr/`: architecture decision records. `docs/blogs/` is generated by the release workflow; don't edit it by hand.

## Commands

The repo uses pnpm (pinned by `packageManager` in `package.json`); npm is refused. The UI build runs the Tailwind CLI
from the pnpm packages: a local build runs `pnpm install --frozen-lockfile` itself when they're missing, and fails with
an error naming `corepack enable pnpm` when pnpm is missing or won't run. CI installs them in `.github/ci/prepare.sh`.
Run `pnpm install` after changing any `package.json`, and commit `pnpm-lock.yaml` with the change.
Building the AppHost needs the Aspire CLI's bundle: it uses the `aspire` on `PATH`, or sets up the matching CLI with
`dnx aspire.cli` when `dnx` (in the .NET SDK's folder) is on `PATH`, and fails with ASPIRE009 otherwise. CI puts the SDK
folder on `PATH` in `.github/ci/expose-dnx.sh`.

```bash
pnpm install                                          # the pnpm workspace: root tooling and src/UI's Tailwind CLI
scripts/gate.sh                                       # the full check; needs a fresh `git fetch origin main`
GATE_SKIP_REVIEW=1 scripts/gate.sh                    # the same without the local review check, while iterating
scripts/review.sh report                              # the local review of this branch's diff
scripts/review.sh accept R3 "<reason>"                # the person accepts a finding (never on their behalf)
dotnet build Auth0ManagementApp.slnx                  # quick build while iterating
dotnet test --project tests/<Project>/<Project>.csproj  # one test project while iterating
dotnet run --project src/UI                           # run the Blazor Web App
aspire run                                            # run the AppHost over HTTPS: WebApp plus the Aspire dashboard
dotnet run --project src/AppHost --launch-profile http  # the same without `aspire run` or a dev certificate
pnpm --dir src/UI run watch:css                       # rebuild the CSS live while editing markup
pnpm run check:sandcastle                             # type-check and test .sandcastle/
pnpm run sandcastle:status                            # why each open Sandcastle PR is held, and the workflow's runs (read-only)
SANDCASTLE_ISSUE=<n> pnpm run sandcastle              # build one issue (and its PR) locally
SANDCASTLE_LABEL=<label> pnpm run sandcastle          # work the issues labelled <label>, e.g. Sandcastle:dev
```

`scripts/gate.sh` is the definition of "ready to push": lint of the changed YAML, Markdown, workflows and shell
scripts, the `gh` repository check (`.github/scripts/check_gh_repo.py`, which refuses a `gh` command in `.claude/skills/` or
`scripts/` given neither `GH_REPO=mpaulosky/auth0-management-app` nor `--repo`), the local review check, the Copilot review
sync check, then this repo's own checks in `.github/ci/gate-checks.sh` (Sandcastle's check through `.sandcastle/check.sh`, the test of
`scripts/check-git-hooks.sh`, and the tests of `.github/ci/expose-dnx.sh` and `.github/ci/prepare.sh`, each when its files changed), then a Release build and each test
project under `tests/`, run one by one.
`scripts/gate.sh` is an Owned file of the CI Baseline (see `.claude/rules/baseline.md`), overwritten on every Apply,
so a new repo-only check goes in `gate-checks.sh`. Don't use `dotnet test --solution` as the check: under Microsoft
Testing Platform it can report zero tests while the project runs pass. The pre-push hook runs the gate after its own branch
checks (no pushes to `main`, `preview` or `dev`, the branch names in `docs/PROCESS.md`, and a clean tree at the pushed
commit). Sandcastle doesn't go through the hook: it pushes the commit its sandbox gated from the main checkout, with git
hooks off.

The hooks run only in a clone with `git config core.hooksPath .github/hooks` set; without it a push skips the gate
silently. Claude Code's `SessionStart` hook (`scripts/check-git-hooks.sh`, registered in `.claude/settings.json`) warns
at the start of a session when it isn't set. Don't report the pre-push gate as passed unless you saw the hook's
"All gates passed" line, or ran `scripts/gate.sh` by hand, without `GATE_SKIP_REVIEW`, and it passed.

Before every push, the first and every fix, run the `pre-push-review` skill (`/pre-push-review`). It reviews the
branch's whole diff against `origin/main` with a reviewer per lens in the code-review skill, grades each finding, fixes
the Critical ones behind a regression test and the Advisory ones as they're found, reviews the fixes again, and records
the outcome in `.git/review/`. A finding is **Critical** (a bug in code that runs: `src/`, `tests/`, the tooling and
build and dependency configuration, or new or changed behaviour with no test), **Warning** (a security weakness, in any
file) or **Advisory** (docs, comments, prompts, conventions). The gate refuses a diff it hasn't passed, and any open
Critical or Warning finding blocks the push until it's fixed or the person you work for (the owner, or a contributor on
their own branch) accepts it with `scripts/review.sh accept`. Advisory findings are fixed in the review too, and never
block: one left for a person goes to one follow-up issue per branch. Never accept a finding on the person's behalf, and never push with
`--no-verify` or with `GATE_SKIP_REVIEW` set. Contributors need Claude Code for this (`docs/CONTRIBUTING.md`): there's
no route around the review. Two things skip it: the Baseline's re-Apply (on `chore/reapply-baseline`, a diff that
changes only Owned files, which the Template's own PRs review), and Sandcastle's sandbox (`SANDBOX_ENV` in
`.sandcastle/lib/skills.mts`) until its reviewer runs the same review. A merge of `main` that leaves the branch's own
hunks as they were keeps the review; a new commit, a conflict resolution, or a `main` change inside one of the branch's
hunks needs a new one.

Push from a checkout of the branch being pushed, with nothing uncommitted or untracked in it: the hook gates the
checked-out commit, so it refuses `git push origin <other-branch>` from the `main` checkout. Push from the branch's
worktree (see `docs/PROCESS.md`). To push a branch that has none, check it out in a temporary
`git worktree add ../auth0-management-app-worktrees/<folder> <branch>` rather than stashing and switching in the main checkout.

## Git workflow

Branches, worktrees, commits, PR titles and descriptions, merging and releases follow
[docs/PROCESS.md](docs/PROCESS.md). Commit messages follow `.github/instructions/git-commit-instructions.md`.

Don't start work on an issue labelled `sandcastle:building`: a Sandcastle run is building it, and the label clears when
that build ends. Check before running `/implement-spec` or opening a branch for an issue.

Claude reviews a PR only when it has the `review:claude` label, and its review counts only where Copilot can't review the head. PR Auto-Merge
and `land.sh` add the label then, so don't add it yourself, except where [docs/PROCESS.md](docs/PROCESS.md) says to.

Watch every PR you open until it merges: Sandcastle's follow-up sweep acts only on the PRs Sandcastle opened itself and
the ones handed off to it (below), so nothing else answers a hand-opened PR's review threads or fixes its red checks,
and PR Auto-Merge holds it on every unresolved thread. Run `scripts/watch-pr.sh <n>` in the background after opening the PR and after every push. It
exits with the reason it woke you: the PR closed, it conflicts with or is behind `main`, a check failed, a review thread
or other feedback is waiting on you (exit 0), nothing changed until its timeout (120 minutes, `WATCH_PR_TIMEOUT`; exit 1), or it can't read the PR (exit 2). Act on it, then run it again:

- Merge `origin/main` into the branch in its worktree when it conflicts or is behind, and fix each red check.
- On a thread you agree with, fix it, push the fix, and only then reply saying what changed; then resolve it if Claude
  Review or Copilot opened it, and leave a person's thread for them to resolve. Resolving the last thread first would let
  PR Auto-Merge merge the head without the fix. On every other thread, whoever opened it (one you decline, one raising a
  finding someone accepted, one waiting on a person's decision), reply only "Left for the owner." with the marker
  below, and leave it unresolved so the hold keeps it for the owner. The same reply on all of them doesn't say which
  thread an accepted security finding is on, while the PR's `## Review notes` count them. An accepted finding's reason
  stays in the local review's record, and one that isn't a security finding is also in the notes. No record holds why
  you declined a thread or what it waits on: tell the owner that when you stop.
- When Claude Review's thread finds a problem the local review missed, fix it with a lesson, so the next branch catches
  it locally: a test, a check in `.github/ci/gate-checks.sh`, or a sharper lens or `review-bar.md` instruction. Name the
  lesson in the reply (the `pre-push-review` skill's **Lessons from GitHub's review**).
- End every reply and comment you post with `<!-- claude-session -->`. The script tells your comments from the owner's by
  that marker, not by login, because a local session posts with the owner's token.
- Run `/pre-push-review` before pushing each fix, then push from the branch's worktree and update the description if the
  change moved, and its `## Review notes` once the person's accepts are made (the skill's step 9). Editing the
  description also starts PR Auto-Merge, so edit it only once the fix it describes is pushed.

Stop when the PR has merged or closed, when only threads waiting on a person or a check you can't fix remain, or when it
has sat quiet until the watcher's timeout with nothing to act on, and tell the owner which.

To hand a PR off when you stop watching it (the session is ending, the laptop is closing), add the
`sandcastle:follow-up` label to it. Once it's on, stop running `scripts/watch-pr.sh` and push nothing more to the
branch, so two writers never push to one branch. Sandcastle then answers its bot and owner threads, fixes red checks and
catches the branch up with `main`, resolving only the Claude Review and Copilot threads it fixed and leaving declined
and people's threads open for the owner. Only the owner's label counts, and an edit to the PR's title or body by anyone
else after it stops the follow-up until the owner removes and re-adds it. To take the PR back, remove the label.
Don't hand off a PR whose local review has an accepted security finding: Sandcastle's follow-up can't see the
acceptance, and could fix the finding or answer its thread in public.
