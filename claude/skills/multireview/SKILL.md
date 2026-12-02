---
name: multireview
description: Run three parallel PR-review styles on the currently checked-out branch: (1) `/brief-pr` chained into MP's `/mp-code-review` skill, (2) PK's sceptical review from the `/pk-skeptical-review` skill, (3) the built-in `/review` style. Then synthesise a cross-comparison summary showing which issues each review missed, pause for reading, then offer a walk-through of the findings. Use when comparing review styles or before merging a change you want a multi-angle read on. Trigger with `/multireview`.
argument-hint: "[optional notes about the branch]"
effort: xhigh
---

# /multireview

Three-style PR review on the **currently checked-out branch**, plus a cross-comparison summary. Reviews run in parallel; the summary runs sequentially after all three complete. Output is five files in the output directory.

## When to use

- Comparing review-skill output side-by-side.
- Before merging a change where one review style alone feels insufficient (large diff, AI-authored, sensitive area, stacked PR).
- User types `/multireview`.

## Hard rules

- Never summarise or pre-empt the review output yourself. The point is for the user to compare raw outputs.
- All three reviews look at the **same branch state**. If `git status` shows uncommitted changes, warn before fanning out.

## Flow

### 1. Gather context (sequential, in the main conversation, before fan-out)

Run these in parallel via Bash tool calls:

- `git branch --show-current` and `git diff --stat <merge-base>..HEAD` where the merge-base comes from `gh pr view --json baseRefName`. Fall back to `main` if no PR exists.
- `gh pr list --head <branch> --json number,title,url,baseRefName,additions,deletions,changedFiles,author,body` (may return `[]` if the branch is local-only).
- Quick `git status` to detect dirty tree.

Then ask the user, in one `AskUserQuestion` block:

- **Ticket?** Options: paste ticket text now / "no ticket" / "I'll paste later". PK's template explicitly prompts for the ticket; the other reviews use it as a cross-check.
- **Output directory?** Check your memory first for this user's review output directory and how it is laid out. When you have it, propose a path following that layout (inferring any `<area>` part from the branch name). When you don't, ask for a path in this question, then save the answer and its layout to memory so later runs don't ask again. Don't gate on confirmation if you have a sensible default: announce the path and proceed unless the user objects.

Create the output directory if it doesn't exist.

### 2. Fan out three reviews in parallel

Issue all three `Agent` tool calls in a **single message** so they run concurrently. Each agent gets a self-contained prompt, as they cannot see this conversation.

**Common context to pass to every agent:**

- Branch name, base ref, PR number + URL (or "no PR yet"), diff stat.
- The output file path it must write to.
- The full ticket text (or "no ticket provided" if the user skipped it).
- Reminder that it must read `AGENTS.md`, `STYLE.md`, and the changed files itself, as it has no inherited context.
- **Persistence contract (verbatim in every subagent prompt):** "You MUST call the `Write` tool with the final document content to the output path. Do NOT return the document content inline in your reply, do NOT claim the harness is blocking the write, do NOT defer the write to the parent agent. Your reply back to the parent should be only the short report-back characterisation specified below; if the file is not on disk when you finish, you have failed the task. The `Write` tool is available to general-purpose subagents and has no `.md` or path-based restriction in this skill's flow."

#### Agent 1: `/brief-pr` → MP's `/mp-code-review` chain

- `subagent_type: general-purpose`
- `effort: xhigh`
- `description: "brief-pr then MP's code-review on <branch>"`
- Prompt structure:
  1. Read `~/.claude/skills/brief-pr/SKILL.md` and follow its phases (parse & gather, investigate & understand). Write the structured briefing to `<output_dir>/brief_pr.md`. This is a standalone artefact the user can re-open later without rerunning the brief, so it must be self-contained (PR metadata, linked issue-tracker and chat context, surrounding-code notes, concerns to raise).
  2. Then read `~/.claude/skills/mp-code-review/SKILL.md` (MP's adversarial review skill) and follow it to produce the findings. Findings must cite `file:line` per the skill's hard rules.
  3. Write the findings to `<output_dir>/mp.md`. Start the file with a one-line cross-reference to `brief_pr.md` (relative path) so a reader knows where the context lives. Do not duplicate the briefing in the findings file.
- The sub-agent cannot invoke the `/brief-pr` or `/mp-code-review` skills; it reads the SKILL.md files via the Read tool and follows the instructions directly.

#### Agent 2: PK's sceptical review (from `/pk-skeptical-review`)

- `subagent_type: general-purpose`
- `effort: xhigh`
- `description: "Sceptical critical-to-low review on <branch>"`
- Prompt: Read the `pk-skeptical-review` skill definition at `~/.claude/skills/pk-skeptical-review/SKILL.md` and follow the **"Review prompt body"** section **literally and verbatim**: that block is the canonical PK prompt. The block is self-contained: it already specifies the severity tiers, the four-part finding structure, and the required call-outs. **Do not wrap it with your own structural requirements, do not restate what the block already says, do not impose section headers it doesn't ask for.** Ignore the orchestration steps in the surrounding SKILL.md (ticket-prompting, output-format question, inline-vs-file branching); this skill handles all of that already. The only things multireview adds on top of the prompt body are: (a) the ticket text passed inline (the prompt would otherwise ask for it), (b) the branch / base-ref / PR-number context the agent needs to find the diff, and (c) the output path. Write the result to `<output_dir>/pk.md`.

#### Agent 3: Built-in review style

- `subagent_type: general-purpose`
- `effort: xhigh`
- `description: "Generic thorough PR review on <branch>"`
- Prompt:
  1. Review the diff between the branch and its base ref thoroughly. No specific template: produce the kind of review the built-in `/review` slash-command would yield: structured summary, observations, suggestions, any concerns.
  2. Anchor against the project's conventions (`AGENTS.md`, `STYLE.md`) where relevant.
  3. Write the result to `<output_dir>/builtin.md`.

### 3. Synthesise cross-comparison summary

Once all three review agents have returned and the four files exist (`brief_pr.md`, `mp.md`, `pk.md`, `builtin.md`), spawn **one more** `Agent` call (sequential: must wait for the parallel three to complete first). This agent has the four reviews as input and produces `summary.md`.

- `subagent_type: general-purpose`
- `effort: xhigh`
- `description: "Cross-comparison summary of the four reviews"`
- Prompt the agent to (with the persistence contract from step 2 included verbatim):
  1. Read all four review files in `<output_dir>` (`brief_pr.md`, `mp.md`, `pk.md`, `builtin.md`) with the Read tool.
  2. Build a **deduplicated inventory of issues** across all four documents. Group issues by theme (atomicity, idempotency / replay, failure-path resilience, spec coverage gaps, brittleness / style, preconditions, naming / docs, CI / process, registry / forward-looking). For each issue, identify which review(s) raised it and which missed it. Render each theme as a markdown table with the columns **`ID | Severity | Resolved | Issue | Raised in | Missing from`**. The Severity column carries a single letter (`C` critical, `H` high, `M` medium, or `L` low), taken from the highest tier any raising review assigned (pk's explicit critical/high/medium/low tiers, mp's blocker→C / should-fix→H / consider→M / note→L, builtin's risk→H / observation→M / note→L). If only `brief_pr.md` raised it, infer the severity from the issue's substance and prefix the letter with `~` (e.g. `~M`) to mark it as inferred. The Resolved column starts empty for every row: the user ticks it with `✅` when a finding is resolved during the walk-through, or `⏳` when a finding is skipped (deliberately left open, e.g. a fix saved but not yet applied). Scan the raising reviews for resolution markers (pk uses `- Added comment` in the heading or `✅` next to the heading text); if any are already present at summary-generation time, copy the `✅` into this column. The Raised in column must cite the **heading line number** from each raising review file alongside the tier label, so the row links back to the source finding. Format: `pk.md:46 (H1)`, `code_review.md:75 (Consider 3)`, `builtin.md:163 (Risk 1)`, `brief_pr.md:9 (CI metadata)`. When a single review raises a finding under multiple tier labels (e.g. pk's `H2` plus an `Untested 1` call-out), cite the line of the primary tier heading and append the secondary label without a separate line number: `pk.md:58 (H2, Untested 1)`. Resolve the line numbers by greppping each review file for its heading markers (`^### ` for pk/mp/builtin findings, the section headers in brief_pr) before writing the table.
  3. Write a **per-review gap analysis**: for each of the four reviews, list which issues from the inventory it did not raise. Note explicitly where a review deliberately chose not to flag something (e.g. `mp.md`'s "deliberately not flagged" section) versus genuinely missed it.
  4. Identify **patterns** worth flagging: which family of findings clusters in which review, which review caught uniquely-load-bearing issues that nothing else did, and a one-paragraph recommendation on which doc to read first depending on the reviewer's priority (rollout risk, code-level depth, scope discipline, briefing context).
  5. Match the prose register of the four review files (the documentation-agent's flowing British-English style, no em-dashes or en-dashes).
  6. Write the result to `<output_dir>/summary.md`.

The summary agent must be told **not** to re-litigate findings or add new analysis: its job is to compare and synthesise what's already in the four files, not to reach into the codebase itself.

Report-back format: one-line characterisation of the summary (e.g. "summary.md: 25 deduplicated issues across 9 themes, per-review gap analysis, patterns section").

### 4. Print file paths and pause for reading

Once the summary agent returns and all five files exist, print the file paths and stop. Don't summarise findings, don't pick a winner, don't comment on overlap beyond what the summary already says. The user reads the files at their own pace.

End-of-turn line should be tight, e.g.:

```
Reviews written to <output_dir>:
- brief_pr.md     (brief-pr context, reusable)
- mp.md        (MP's code-review findings)
- pk.md        (PK's sceptical template)
- builtin.md      (built-in /review style)
- summary.md      (cross-comparison: missing-from-each-review)
```

### 5. Offer the interactive walk-through

When the user resumes (next message after they've read the files), ask via `AskUserQuestion`:

- **"Walk through the critical and high findings now?"**
  - Options: "Yes, walk me through" / "No, I'll handle from here".
  - On "No": end the turn.
  - On "Yes": go to step 6.

Don't volunteer a verbal summary: `summary.md` is the summary.

### 6. Interactive walk-through

Run two passes:

**Pass 1: critical and high (`C`, `H`, including `~C` / `~H`)**

Pass 1 is split into two sub-passes by severity:

1. **Critical first**: all `C` / `~C` findings, taken in `summary.md` table-order (atomicity → idempotency → failure-path → spec coverage → brittleness → preconditions → naming → CI → registry).
2. **Then high**: all `H` / `~H` findings, in the same table-order.

Skip rows whose Resolved column is already `✅`. Before pass 1 begins, tally the totals: count the C rows and the H rows in `summary.md`, including `~C` / `~H`, excluding rows already marked `✅`. Hold those totals for the duration of pass 1.

For each remaining C/H finding:

1. Read the source content for the finding. Pick the **highest-severity citation** from the Raised in column (pk H beats mp Consider, etc.) and `Read` from its cited line up to the next `### ` heading in that source file.
2. Show the user the finding inline: theme, ID, severity, the one-line issue summary from summary.md, and the source content just read. Cite `file:line` per the row. **Prepend a progress line** of the form `**Progress:** X/N C, Y/M H` where:
   - `N` and `M` are the pass-1 totals tallied above.
   - `X` is the count of C findings already stepped through (including the one about to be shown, and including any skipped). When pass 1 starts on the first C, that's `1/N C`.
   - `Y` is the count of H findings already stepped through. While still inside the C tier, `Y` stays at `0`. Once the first H is reached, jump straight to `Y=1`, and so on.
   - When a tier is fully done, the count reads `N/N C` or `M/M H` and stays that way for the rest of the pass.
   - Resolution and skip both count as "stepped through". Re-asks (Suggest a fix / Plain-language explainer / the raw-evidence variant, all of which loop back to the same finding) do **not** advance the counter.
3. Ask via `AskUserQuestion` with exactly four options (AskUserQuestion's hard cap):
   - **"Mark this resolved?"**
     - "Yes, resolve" → ask a follow-up `AskUserQuestion` with "Added comment / fix" vs "Dismissed as non-issue", then prompt for a one-line reason. Mark with `✅ ... - Added comment (<reason>)` or `✅ ... - Dismissed (<reason>)`.
     - "Suggest a fix" → draft a concrete code fix for the finding, then re-ask (see "On Suggest a fix" below). Does **not** resolve the finding.
     - "Plain-language explainer" → spawn the `documentation-agent` with `effort: xhigh` to produce a 250 to 400-word plain-language write-up of the finding (what the change is, why it matters, what the trade-offs are), then print the explainer back to the user and re-ask. Use this when the user is non-technical on the area, or when the finding requires careful prose to land. The agent must be briefed with: the finding ID, the cited file:line, the relevant surrounding context from the source review, and the question the explainer should answer. See "When to use Plain-language explainer" below. **Raw-evidence variant:** if the user would rather see the actual code than docs-agent prose (they say so via "Other", e.g. "show me the real code" or "more context"), skip the agent and fetch it yourself: read the production code (the file/line cited in the **Issue** column), the relevant spec if the finding is about test coverage, and any sibling collaborators the finding implicates, then explain in plain prose what the code actually does, what the real risk is, what the legacy behaviour was if applicable, and what the smallest sensible fix would look like. Re-ask afterwards; the user can pick this again to drill deeper, fetching new evidence each time rather than rephrasing what was already shown.
     - "Skip" → put `⏳` in the Resolved column for the row's ID in `summary.md` (a skipped-but-open marker, distinct from `✅` resolved; leave the source review files untouched), then move to next finding (or pick the "Other" free-text option to type `stop` and exit the walk-through entirely).

   **On "Suggest a fix":** read the highest-severity source file cited in the **Raised in** column (the same file you read the finding body from) plus the cited production file and any sibling files needed for the *current* surrounding code, then compose a "Suggested fix" block containing (a) a short prose explanation of the change, (b) a fenced Ruby (or appropriate language) code block showing the code as it should look, and (c) a one-line note on what stays the same versus what changes. Print it in full. Then offer to persist it: ask a short `AskUserQuestion` ("Add this fix to the review file?", options "Yes" / "No"). On "Yes", insert the block into that highest-severity source file **under the finding**, anchored on the finding's `Suggestion` / `Fix:` line (or, if absent, the bottom of the finding body before the next `### ` heading) with the `Edit` tool, so the existing prose stays intact; if the user persists a fix for the same finding again, **replace** the previous block rather than stacking. Do **not** touch `summary.md` and do **not** mark the finding resolved. Then re-ask the original `AskUserQuestion`.

   **When to use Plain-language explainer:** the option exists because a finding's prose in the source review files can be technical, terse, or assume reader familiarity with the area. The docs-agent is good at unpacking the finding into a flowing British-English explainer that names the change, the reasoning, the trade-offs, and the recommended next step without requiring the reader to read the diff. Brief the docs-agent with: (a) the finding ID and severity, (b) the file:line citations, (c) a verbatim quote of the finding's text from the highest-severity source review, (d) any cross-reference findings the user should know about, and (e) a target word count (250 to 400 words is the default; use less for trivial findings, more for genuinely tangled ones). Print the agent's reply back to the user, then re-ask the original `AskUserQuestion`. The user may pick "Plain-language explainer" again to ask the docs-agent a follow-up.
4. On the resolve follow-up ("Added comment" or "Dismissed", not the "Suggest a fix" persist prompt), perform the edits:
   - **In `summary.md`**: put `✅` in the Resolved column for the row's ID.
   - **In each source file cited in the Raised in column**: locate the heading at the cited line and rewrite it as `### ✅ <original heading text> - <Added comment | Dismissed> (<reason>)`. If the heading already starts with `### ✅ `, leave the existing prefix and append the suffix. If a citation points at a section header (e.g. pk's "Untested behaviour" at line 214 rather than a per-finding heading), mark only the per-finding sub-bullet, or skip the source edit if the sub-bullet has no editable anchor, and annotate the limitation back to the user briefly.

After every C/H finding is dealt with (or the user picks "Stop walk-through"), ask via `AskUserQuestion`:

- **"Walk through the medium findings too?"**
  - Options: "Yes, walk me through mediums" / "No, stop here".
  - On "Yes": run **pass 2** with the same procedure as pass 1, but filtered to severity `M` / `~M`. Re-tally the pass-2 totals (count unresolved M / `~M` rows in `summary.md`) at the start of pass 2; the progress line for pass 2 reads `**Progress:** X/N M`.
  - On "No": end the turn.

When pass 2 completes (or the user stops), end the turn.

**Notes on the walk-through**

- Never edit a file without the user's explicit "Yes" choice: either marking a finding resolved ("Yes, resolve"), or accepting the "Add this fix to the review file?" offer. Drafting a fix or explainer only prints to the conversation until the user accepts.
- Persisting a "Suggest a fix" draft does **not** mark the finding resolved. The user reviews the fix in their editor and comes back to the walk-through to tick or dismiss it.
- A persisted fix goes into the **highest-severity source review file only** (the one the finding body was read from), never `summary.md`. When a finding is raised in more than one file, the fix lands in that single highest-severity file, matching where the walk-through reads its context from.
- Reasons should be terse (≤ 80 chars) and read in the same voice as the existing markers (e.g. `Dismissed (full CI runs on rebase before merge)`, `Added comment`).
- The walk-through never touches `L` / `~L` severities. If the user wants to walk through lows, they can ask explicitly.

## Notes

- The three review agents run in parallel; total wall-clock for that step is roughly the slowest of the three, not the sum. The summary agent runs sequentially afterwards, typically much faster (a couple of minutes) because it only reads four files and synthesises, with no codebase exploration.
- `general-purpose` sub-agents inherit broad tool access but **cannot invoke skills**. They read SKILL.md files and follow them directly.
- If the output path doesn't exist (e.g. the user works on a fresh checkout), create the area directory tree before fan-out; don't fail the agents on a missing parent.
- If `gh pr list` returns empty, the branch hasn't been pushed. Still run the three reviews against `main..HEAD` (or whatever the user names as the base); just note "PR not yet opened" in the common context block.
- The summary agent must only compare and synthesise, never reach into the codebase to add new findings. Its scope is the four files in `<output_dir>`. If a user wants additional analysis beyond what those files contain, that's a separate prompt after the skill ends.
