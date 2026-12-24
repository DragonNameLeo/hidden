# Onboarding

For a new contributor. This page gets you from a fresh clone to green local checks and your first PR.

## First-time setup

Run `bash scripts/doctor.sh --fix` once per clone: it turns the git hooks on. In a repo that keeps agent files local (`agent_files = "local"`), the skills and the command guard are not in git; get them with `brew install consolelabs/tap/repokit && repokit sync`. Without repokit, the rules in `AGENTS.md` and `bash scripts/check.sh` still apply.

## Prerequisites

Fill in the tools and versions this repo needs, and one command to verify each.

| Tool | Why | Check |
|---|---|---|
| `git`, `bash`, `gh` | Branching, local harness checks and PR workflow | `bash scripts/doctor.sh` |
| (add language toolchain) | Build, test and lint | (add version check command) |

## First hour

Run the local check from the repo root on a fresh clone:

```sh
bash scripts/doctor.sh --fix
bash scripts/check.sh
```

Add the repo's build, test and dev-server commands here (keep them in step with the Commands table in `AGENTS.md`).

## Architecture map

Point new readers at `docs/SYSTEM-DESIGN.md` for the system overview and `docs/decisions/README.md` for past decisions.

| Component | Directory | What it does |
|---|---|---|
| (add component) | (add path) | (one-line summary) |

## Before your first PR

1. Read `AGENTS.md` (the rules) and `docs/team/TEAM-WORKFLOW.md` (the reasons behind each rule).
2. Run `bash scripts/check.sh` before every push.
3. For any behavior change, add a proof file under `docs/verification/<slug>.md` (see `docs/verification/README.md`).
