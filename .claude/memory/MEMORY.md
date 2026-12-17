# Lessons

Durable repo lessons, one line each. Read matching notes before related work.

Add a lesson as `.claude/memory/<slug>.md` with YAML `name` and `description` frontmatter (<=1,200 chars, no personal names/dates), then append `- [Title](slug.md): one sentence` below. Keep this index <=10,000 chars.

- [Live host test boundary](live-host-test-boundary.md): app-hosted HiddenTests launch Hidden Bar.app on the desktop; live hosts run `scripts/test.sh --unit-only`, HiddenTests only in a Lume VM or CI.
