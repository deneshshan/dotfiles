---
name: mp-code-review
description: MP's adversarial review of a PR or local branch against the project's own conventions (AGENTS.md, STYLE.md, CONTRIBUTING, README) plus language-agnostic checks (correctness, error handling, test coverage, naming, dead code, scope creep, security basics, back-compat of public interfaces and saved data). Works for any stack, from web apps to desktop apps to Lua game mods. Use when asked to "review a PR", "check my branch", "what's wrong with this change", or runs `/mp-code-review`. Returns findings grouped by severity with file:line, the rule violated, and a concrete fix.
argument-hint: "[pr-number or pr-url]"
allowed-tools: Bash(gh pr *) Bash(gh api *) Bash(git diff:*) Bash(git log:*) Bash(git show:*) Bash(git rev-parse:*) Read Glob Grep Task
effort: xhigh
---

# Code Review

Find what's wrong with the diff. Hold the line on conventions. Fast-growing codebases rarely get pushed back on; this skill exists to push back.

## When to use

- Reviewer about to approve a PR (especially AI-generated, >500 LOC, or from someone new to the codebase).
- Author wants a sanity check before requesting human review.
- Standing review on a stacked PR before pushing the next one.

## Hard rules

- Findings must cite `file:line`. No vague "consider tightening" notes.
- The project's own convention files are the source of rules. Before reviewing, read whichever exist: `AGENTS.md` (and any nested ones near the changed files), `STYLE.md`, `CONTRIBUTING.md`, `CLAUDE.md`, the `README`, and any linter or formatter config. Cite the file and section a finding rests on.
- Don't restate what the project's linters, formatters or scanners already catch *as findings* (don't paste their output, don't bikeshed in their terms). CI runs those, and duplicating their output trains reviewers to skim. But do still **pre-empt obvious CI failures** when you can see them in the diff: if something is going to break the build (syntax errors, missing required files), flag it once as **Should fix** and tell the author to run the project's check locally. Where the project's convention files ask for something its linters don't enforce, a green build is not a reason to skip it: hunt it by hand.
- Don't comment on style nits that aren't in the project's convention files. Anything subjective gets dropped.
- Skip generated and vendored files (lockfiles, generated schema dumps, generated API specs, generated fixtures, vendored libraries).
- One finding per issue. If three lines share the same bug, cite one line and note `(also <other-lines>)`.

## Flow

### 1. Fetch context

```
gh pr view <num> --json title,body,headRefName,baseRefName,files,additions,deletions
gh pr diff <num>
```

For a local branch with no PR:
```
git fetch origin main --quiet
git diff origin/main...HEAD
```

If the PR description references an issue-tracker key (e.g. `ABC-1234`), capture it. Don't fetch the ticket unless a finding hinges on the original intent.

### 2. Pick a depth from diff size

| Bucket | LOC range | Coverage |
|--------|-----------|----------|
| Small  | <100  | Inline each finding |
| Medium | 100 to 500 | Group findings, cite representative lines |
| Large  | 500+ | Demand a split unless the diff is a generator output. Still review; flag the size as the first finding. |

### 3. Run the rubric

Walk each diff section against the checks below. Note every hit with `file:line`. Don't editorialise until step 5.

#### Project conventions (from the convention files)

- **Architecture rules.** Flag anything that puts code where the convention files say it doesn't belong, or that breaks a pattern they document (module layout, layering, naming of files and types).
- **Banned directories, patterns and dependencies.** Flag anything the convention files ban outright. A new dependency needs the agreement the project asks for, if it asks for one.
- **Mandated building blocks.** Where the convention files name a shared component, base class, helper or UI kit to use, flag new code that hand-rolls its own instead. Leftover legacy call sites are fine until migrated; do not demand a rewrite in an unrelated PR.

#### Correctness

- Does the change do what the PR and ticket say it does? Trace each changed path with concrete inputs, including empty, missing and boundary values.
- Off-by-one errors, inverted conditions, wrong operator precedence, unhandled branches in a `switch` / `case` / `if` chain.
- State and ordering: things that must happen in sequence, partial updates that leave data inconsistent if a later step fails, shared state mutated from more than one place.

#### Error handling

- Failures surface to someone who can act on them. Flag swallowed errors, catch-all handlers, and errors logged then ignored where the caller needed to know.
- Error handling for states that can't happen is noise (see Implementation discipline below); error handling missing for states that can happen (I/O, network, user input, missing files, nil or absent values) is a finding.

#### Security basics

- No credentials, tokens or keys in code, fixtures, config or env files (an example env file with placeholders only).
- Untrusted input (user input, files, network payloads, data from other mods or plugins) is validated before use. Flag string-built queries, shell commands or file paths that include it.
- Anything that changes state or exposes data checks the caller is allowed to, using whatever authorisation mechanism the project already has.

#### Back-compat of public interfaces and saved data

Run this pass when the diff touches anything another party depends on: a public API or endpoint, a library's exported functions, CLI flags, a plugin or mod API (events, hooks, exported tables), config keys, or a persisted format (save files, settings files, database schema, serialised payloads, message formats).

- **Narrowing:** a removed or renamed field, function, flag, event, enum value or config key that existing callers or files still use. **Blocker** unless the PR ships an upgrade path.
- **Widening:** a new enum value, type or kind flowing through an existing field. It looks additive, but old consumers that switch on the value may break. Check what the consumers do with a value they don't know.
- **Same shape, new meaning:** a changed ID format, date format, unit or default. No signature change at all, so it is the hardest to spot.
- **Saved data:** old save files, settings and stored records must still load after the change, and if the project supports rolling back, the previous version must still read what this version writes.

If the PR doesn't say what it was checked against, that is itself the finding.

#### Performance

- Flag work repeated per item that could be done once: a query, file read or network call inside a loop, or a collection rebuilt on every iteration.
- Flag obvious regressions in code that runs often (per frame, per request, per tick).

#### Code style and implementation discipline

- File, method and parameter-count limits from the convention files: flag once per file as a refactor candidate, not per method.
- Comments and docs follow the project's comment rules. Narrating or class-header
  comment blocks are **Should fix**: delete them, or replace with clearer names or a 1 to 2 line call-site
  *why*. Dumping essays into `AGENTS.md`, creating a nested `AGENTS.md` without a recurring footgun,
  or parking runbooks, measurements or encyclopedias there is also **Should fix**. Point-in-time
  review context is one Notes bullet on the PR or a ticket link, never a second copy of the diff,
  and never a multi-paragraph comment or AGENTS section.
- **PR prose budgets** (the project's PR rules, if it has them): flag as **Should fix** when the body
  breaks them, e.g. an AI-draft or "raw material" banner, phase or file recaps of the diff, empty
  template headings left as padding, or prose that blows the project's length budget with no real
  gotcha. Prefer suggesting a sentence plus a table or screenshot over narrated facts or default bullet lists
  when that would help; do **not** require every PR to use one fixed shape. Cite the PR body (no
  `file:line` needed); Fix is "lighten the body; delete unused headings".
- **Naming.** Names say what a thing is or does in the project's domain language. Flag misleading names, names that contradict behaviour, and the same concept named two ways in one change.
- **Dead code.** Flag code the change made unreachable or unused: orphaned functions, variables, parameters no longer passed, branches that can never fire.
- **Scope creep.** Flag changes that don't trace back to the PR's stated purpose (drive-by refactors, unrelated reformatting, bundled features). Suggest a separate PR.
- **Implementation discipline:** flag over-engineering (future-proofing, premature abstraction, error handling for states that can't happen, unasked-for backwards-compat shims). Flag symptom-silencing too (a defensive nil-guard or a widened exception handler masking a real bug).
- Imperative mood in commit subject lines (check `git log origin/main..HEAD`).

#### Tests

- New behaviour needs coverage that exercises its observable outcomes, with a happy and a sad path per branch, per the project's testing conventions. Flag missing coverage, and flag a bug fix with no test that would have caught the bug.
- Flag tautological tests ("the getter returns what we set"), assertions that only echo defaults, and tests named after a mechanism (a private field or helper) rather than behaviour.
- Don't mock the thing under test. Follow the project's convention on what may be stubbed (typically external services only).
- End-to-end tests use the project's existing harness.
- No skipped, pending or disabled tests. Send flaky ones to the project's flaky-test process, if it has one.

#### Integrations

- Must read the integration's README (if the project keeps one per integration) when modifying that integration. Cite the README in the finding if violated.
- New external calls go through whatever client or wrapper the convention files mandate.

#### PR hygiene

- Body matches the project's PR rules (short, lightest useful shape, no AI draft banner). Do
  not fail a PR for using template headers or for skipping bullets or tables when another shape is
  clearer. Flag empty padded sections and CI-output checklists.

### 4. Cross-cutting

- **Spec mismatch.** If the PR description references a chat thread or a ticket, check whether the implementation matches the agreed approach. A PR that ships a design the team already said no to is the kind of thing the skill catches when the PR body links the conversation.
- **Docs vs code drift.** If a doc or constant says one thing and the code says another (e.g. `DEFAULT_LIMIT`), flag it.
- **Flag lifecycle.** If the project uses feature flags and requires new behaviour to be gated, flag ungated new behaviour and quote the project's flag policy.

### 5. Emit findings

Group by severity. Format each finding as:

```
### <severity>: <one-line summary>
**Where:** `path/to/file.ext:42`
**Why:** <the rule, one sentence, reference the convention file and section if applicable>
**Fix:** <concrete change: a code snippet if 3 lines or less, otherwise a clear instruction>
```

Severity buckets:
- **Blocker**: wrong behaviour, data leak or missing authorisation check, a breaking change to a public interface or saved data format with no upgrade path, a destructive data change without sign-off.
- **Should fix**: convention violation, missing test, missing error handling, missing flag.
- **Consider**: style judgement calls, refactor opportunities, naming.

End with a one-line summary: `N blockers, M should-fix, K consider`.

If there are zero findings, say so; don't manufacture nits. Either way, continue to step 6: a clean pass still needs the pre-push gate cleared.

### 6. Record a clean pass for the pre-push gate (only if it's installed)

Some checkouts run a local pre-push review gate: a `PreToolUse` hook in `.claude/settings.local.json` that blocks `git push` until the reviewed commit is recorded in `.context/.code-review-passed`. If that hook is present **and** this review is clean, clear the gate so the push isn't blocked a second time:

```
git rev-parse HEAD > .context/.code-review-passed
```

- **Only if the gate is installed.** Read `.claude/settings.local.json`; if it has no hook referencing `.context/.code-review-passed`, there's nothing to clear, so do nothing.
- **Only on a clean pass**: zero Blocker and zero Should-fix findings (Consider-level is fine). If any Blocker or Should-fix stands, do **not** write it: fix those first, which moves `HEAD` and re-arms the gate, so the next clean review records the new tip.
- This clears the gate for the exact commit you reviewed, nothing more. Never write it to silence the gate.
