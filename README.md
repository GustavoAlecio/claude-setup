# claude-setup

My personal [Claude Code](https://claude.com/claude-code) configuration — skills, agents, workflows and helper scripts I use across projects.

> Opinionated, shared as-is. Borrow what's useful, ignore what isn't.

The **Smart Flow** (spec → plan → tasks → implement → verify → complete, with a model-escalation ladder and G0/G1/G2 gates) lives in its own repo: [smart-flow](https://github.com/GustavoAlecio/smart-flow). The Tracker Flow here hands features to it, and its G1 gates use the review agents below.

## What's inside

### Skills (`skills/`)

| Skill | Purpose |
|---|---|
| **Review Flow** (`review`, `approve-review`, `post-review`) | Multi-stack PR review with stack-specialized agents → user approval → post inline comments to GitHub |
| `design`, `ui` | Design and UI scaffolding skills |
| `dart-clean-arch` | Opinionated Dart conventions (sealed freezed, naming, extensions, lint) |
| `flutter-clean-arch` | Opinionated Flutter architecture (Cubit-first, multi-state, manual DI, go_router) |
| `refine` | Standalone technical refinement of a task against the project's codebase |
| **Tracker Flow** (`kickoff`, `ado-get`, `ado-comment`, `ado-close`, `ado-refine`, `jira-refine`) | Card pipeline — triage, refine, comment, close; features go on to the Smart Flow. The tracker (Azure DevOps, Jira or Linear) is per org: `orgs[].tracker` in `~/.claude/workflow/.dashboard.json`, set in the app |
| `pr-open`, `pr-status` | Open PRs linked to work items and track in-flight PRs (review/CI/comments digest) |
| `orcamento` | Commercial proposal generator (Markdown/HTML/PDF) driven by a local `company.json` — see `company.example.json` |
| `app` | Hands the terminal session over to the Claude Flow macOS app (`app/`) |

### Agents (`agents/`)

35 specialized review agents organized as a 7 × 5 matrix:

| Stack | Architecture | Correctness | Performance | Security | Testing |
|---|---|---|---|---|---|
| Flutter | ✓ | ✓ | ✓ | ✓ | ✓ |
| Dart | ✓ | ✓ | ✓ | ✓ | ✓ |
| Android (Kotlin) | ✓ | ✓ | ✓ | ✓ | ✓ |
| iOS (Swift) | ✓ | ✓ | ✓ | ✓ | ✓ |
| React | ✓ | ✓ | ✓ | ✓ | ✓ |
| NestJS | ✓ | ✓ | ✓ | ✓ | ✓ |
| GCP / Terraform | ✓ | ✓ | ✓ | ✓ | ✓ |

These are invoked automatically by the `review` skill based on the stack of the changed files, and by the Smart Flow G1 gate by the names its stack profiles give.

Plus one ops agent: `gcp-cloudsql-ops` — inspects and operates on GCP Cloud SQL (PostgreSQL) instances via `gcloud sql connect`.

### Bin (`bin/`)

Helper scripts used by skills and hooks:

- `pr-review.sh`, `pr-inspect.sh`, `pr-registry.sh` — `gh` PR helpers for Review Flow and `pr-status`
- `tracker.py` — resolves the org's tracker for a repo and normalizes card IDs
- `ado.sh`, `jira.py` — Azure DevOps and Jira REST helpers (org/project/site from the org's tracker, or `ADO_*` / `JIRA_*` env vars)
- `current_json.py`, `get-project.sh`, `to-slug.sh` — small utilities

## Installation

This installer creates **symlinks** from `~/.claude/{skills,agents,bin}/` into this repo, so `git pull` updates your installed Claude Code config in place.

```bash
git clone https://github.com/GustavoAlecio/claude-setup.git
cd claude-setup

# Install everything
./install.sh

# Or pick specific bundles
./install.sh ado-flow clean-arch agents-flutter

# See what's available
./install.sh --list

# Preview without writing
./install.sh --dry-run all

# Remove all symlinks pointing into this repo
./install.sh --uninstall
```

Your previous `~/.claude/{skills,agents,bin}/` content is backed up to `~/.claude/backups/pre-claude-setup-<timestamp>/` before any change.

See [INSTALL.md](INSTALL.md) for prerequisites and troubleshooting.

## Bundles

Bundles are named subsets defined as plain text files under `bundles/`. Use them to install only what you need.

| Bundle | Contents |
|---|---|
| `review-flow` | review + approve + post |
| `design` | design + ui |
| `clean-arch` | dart-clean-arch + flutter-clean-arch |
| `agents-flutter` | Flutter + Dart agents (10) |
| `agents-android` | Android agents (5) |
| `agents-ios` | iOS agents (5) |
| `agents-mobile` | flutter + android + ios |
| `agents-react` | React agents (5) |
| `agents-backend` | NestJS + GCP + Go + Python agents (20, incl. `gcp-cloudsql-ops`) |
| `agents-all` | All 45 review agents |
| `ado-flow` | Card pipeline skills (kickoff, refine, ado-*, jira-refine, linear-refine, pr-open, pr-status) and their bin scripts |
| `discovery` | `/discovery` + `product-devils-advocate` |
| `app` | `/app` + `to-app.py` |
| `all` | Everything (default) |

Bundles can reference other bundles with `@<name>` lines. Bundle files are simple — feel free to edit or add your own.

## Review Flow

A staged code review for PRs:

```
/review         → multi-agent review of a PR (specialized agents per stack/concern), proposes inline comments
/approve-review → mark a draft as approved, ready to publish
/post-review    → publish the approved review to GitHub (approve / comment / request_changes)
```

The `review` skill spawns parallel agents based on the changed files' stack.

## Repository structure

```
claude-setup/
├── README.md
├── INSTALL.md
├── install.sh                # symlink installer with bundle support
├── skills/                   # skills (1:1 with ~/.claude/skills/<name>/)
├── agents/                   # agents (1:1 with ~/.claude/agents/<name>.md)
├── bin/                      # helper scripts symlinked into ~/.claude/bin/
├── app/, engine/             # Claude Flow macOS app and its local engine
├── tests/                    # ./tests/run.sh — bin smoke tests + engine tests
├── bundles/                  # named subsets (plain .txt files)
├── settings/                 # example settings.json + hooks.example.json
└── docs/                     # review-flow, agents-matrix, ADRs
```

## License

MIT — see [LICENSE](LICENSE).
