# .github

Organization-wide files for Project Silica: the organization profile
(`profile/README.md`) and the reusable CI workflows (`.github/workflows/`) that
every other repository calls with a few-line workflow file.

Belongs here: organization metadata and reusable workflows. Does not belong
here: code, or workflow logic that is not shared. Workflows call the same
`tools/` scripts used locally, so local and hosted results match.

| Workflow | For |
| --- | --- |
| `alone.yml` | A repository whose tests need no guest, a fork too: one job that runs `dev test` with only what it needs. |
| `pre-merge.yml` | A repository tested in guests, and the workshop, which runs everything. |
| `rules.yml` | A repository with a job of its own: no comments and no other interpreter in our files. |
| `nightly.yml` | The long tests, each night. |

`alone.yml` takes two more inputs. `compiler: true` installs the published
compiler and hands `dev test` the cargo that builds for Silica, for a repository
whose programs run there. `first` is a script that runs before `dev test`, in the
repository's clone beside those it needs: packages its tests need, or tests
nobody else has.
