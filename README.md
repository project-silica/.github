# .github

Organization-wide files for Project Silica: the organization profile
(`profile/README.md`) and the reusable CI workflows (`.github/workflows/`) that
every other repository calls with a few-line workflow file.

Belongs here: organization metadata and reusable workflows. Does not belong
here: code, or workflow logic that is not shared. Workflows call the same
`tools/` scripts used locally, so local and hosted results match.

| Workflow | For |
| --- | --- |
| `alone.yml` | A repository whose tests need no guest: one job, with only what it needs. |
| `pre-merge.yml` | A repository tested in guests, and the workshop, which runs everything. |
| `rules.yml` | A fork: no comments and no other interpreter in our files. |
| `nightly.yml` | The long tests, each night. |
