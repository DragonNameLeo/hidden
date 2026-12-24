# Proof: keep agent folders local and move changelog fragments

Harness and docs only. `kit.toml` sets `agent_files = "local"` and `changelog_dir = ".changes/"`. The agent folders stay on disk and out of git. No app code changed.

Check used in every block: no tracked file under the agent folders or `changelog.d`.

## Green run

```
Command: test "$(git ls-files .claude .codex .cursor .gemini .agents changelog.d | wc -l)" -eq 0
Exit: 0
Output:
(no output: zero tracked files under the agent folders or changelog.d)
Verdict: PASS
```

```
Command: repokit check
Exit: 0
Output:
Level: M2 enforced
Controls: 33 of 33 pass (profile public-app)
S1 Design 2/2, S2 Plan 2/2, S3 Build 8/8, S4 Verify 6/6, S5 Merge 5/5, S6 CI 6/6, S7 Release 4/4
(two soft warns: agents_size_max, contributor-cold-start; 2 more lines cut)
Verdict: PASS
```

## Negative control

Force-add one agent file, run the same check, then restore it with `git rm --cached`.

```
Command: git add -f .claude/memory/MEMORY.md && test "$(git ls-files .claude .codex .cursor .gemini .agents changelog.d | wc -l)" -eq 0
Exit: 1
Output:
.claude/memory/MEMORY.md
Verdict: RED, as expected
```

```
Command: git rm --cached .claude/memory/MEMORY.md && test "$(git ls-files .claude .codex .cursor .gemini .agents changelog.d | wc -l)" -eq 0
Exit: 0
Output:
(no output: restored, zero tracked files)
Verdict: PASS
```
