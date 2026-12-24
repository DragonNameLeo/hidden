# Doc-state stamp for the docs workflow

The `repokit-docs` run 50712075004 (21 Dec 2026, develop at 59a8dff) failed at the doc precheck because `kit.toml` had no `[docs.engine]` table and `.repokit/doc-state.json` did not exist. repokit v0.13.0, worktree of develop at 59a8dff.

## Negative control: without the stamp

Command: `repokit doc precheck`
Exit: 2
Output:
```
repokit: doc precheck: no [docs.engine] table in kit.toml; run repokit doc stamp --init
```
Verdict: RED (the same failure as the workflow run)

## With the stamp committed

Command: `repokit doc stamp --init`, commit `kit.toml` and `.repokit/doc-state.json`, then `repokit doc precheck`
Exit: 1
Output:
```
doc precheck: quiet (nothing to sync); 1 commits, 2 files since 59a8dff
```
Verdict: PASS (exit 1 is the quiet result the workflow treats as nothing to sync)

The stamp watches `docs/SYSTEM-DESIGN.md` and `docs/ARCHITECTURE.md` and records their hashes at 59a8dff. Surface findings are warnings only (`surface_severity = "warn"`).
