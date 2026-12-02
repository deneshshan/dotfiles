---
name: pk-skeptical-review
description: Run PK's sceptical PR review on the currently checked-out branch: a thorough, adversarial review that tries to disprove correctness, prioritised by critical / high / medium / low severity, with one `file:line` entry point per finding. Asks for the ticket text up-front, then either presents the review inline or writes it to a file. Trigger with `/pk-skeptical-review`.
argument-hint: "[optional: ticket text or notes about the branch]"
effort: xhigh
---

# /pk-skeptical-review

A single-style sceptical PR review on the **currently checked-out branch**. Treats the implementation as something to disprove, not validate. Produces findings prioritised by severity with one `file:line` citation per finding.

## When to use

- User types `/pk-skeptical-review`.
- Before merging a change where a focused adversarial read is what's needed.
- When the user wants the sceptical perspective specifically, not the broader code-review style, not the briefing-heavy chain.

## Hard rules

- **Do not treat existing tests as proof of correctness.** The whole point of this review is to actively look for places the implementation could be wrong, including weak or misleading tests.
- **One `file:line` entry point per finding**, near the top. Do not pepper `file:line` after every class or method name in the prose, as that makes findings hard to read. Inside the prose, name classes and methods only; the reader navigates from the entry point.
- **Severity is mandatory** on every finding: critical / high / medium / low.
- **If the solution looks correct overall, do not simply approve it.** Explain what was checked, which risky areas were examined most closely, and what was attempted to invalidate.
- **Prompt for the ticket description.** The template depends on the ticket as a cross-check against the implementation. If the user did not pass it as the argument, ask for it.
- **British English, no em/en dashes** in the review prose.

## Flow

### 1. Gather branch context (in the main conversation)

Run these in parallel via Bash:

- `git branch --show-current`
- Determine the base ref: `gh pr view --json baseRefName -q .baseRefName` if a PR exists for the branch; otherwise fall back to `main`.
- `git diff --stat <base>..HEAD` and `git status` (to flag a dirty tree).
- `gh pr list --head <branch> --json number,title,url,baseRefName,additions,deletions,changedFiles,author,body` (may return `[]` for local-only branches).

If `git status` shows uncommitted changes, warn the user briefly before fanning out: the review reflects the working tree state, not just the commits.

### 2. Ticket text + output format

Ask in one `AskUserQuestion` block (two questions):

- **Ticket text?** Options: "Paste ticket now" / "No ticket, review against branch only" / "I'll paste in the next message".
  - The template explicitly cross-checks implementation against ticket requirements. Without a ticket, the agent reviews against the diff and surrounding code only; surface this clearly to the user when they pick "No ticket".
  - If the user pasted ticket text as the slash-command argument, skip this question and use it directly.
- **Output format?** Options: "Inline in this session" (default: drops the markdown into the conversation), "Write to a file" (if chosen, prompt the user for the output path in the next message; create parent dirs if missing).

### 3. Dispatch the review

Spawn one `Agent` tool call with `subagent_type: general-purpose` and `effort: xhigh`.

The agent prompt must include, verbatim or near-verbatim:

- Branch name, base ref, PR number + URL (or "no PR yet"), diff stat.
- The full ticket text (or "no ticket provided": review against the branch and surrounding code only).
- The PK review prompt body (embedded below; do **not** reference an external template file).
- Reminder that the sub-agent has no inherited context: it must read project conventions itself (e.g. `AGENTS.md`, `STYLE.md`, `CLAUDE.md` if present) and the changed files itself.
- Either:
  - **Inline output**: instruct the agent to return the review markdown directly in its reply, wrapped in a fenced code block, and **not** invoke the Write tool. The skill pastes it into the conversation.
  - **File output**: instruct the agent to write the review to the chosen path with the Write tool. **Persistence contract (verbatim):** "You MUST call the `Write` tool with the final review content to the output path. Do NOT return the document content inline in your reply, do NOT claim the harness is blocking the write, do NOT defer the write to the parent agent. Your reply back to the parent should be only a short report-back characterisation (e.g. severity counts); if the file is not on disk when you finish, you have failed the task."

### 4. Present the result

**Inline output:**
- Paste the review markdown into the response inside a fenced code block (```markdown ... ```).
- Above the block, a one-line characterisation (e.g. "Sceptical review below: 2 critical, 4 high, 6 medium, 3 low.").

**File output:**
- Print the path written and the severity counts the agent reported back.
- Do not paste the file body into the response.

Do not summarise findings, do not pick a "verdict", do not pre-empt the user's read. The block (or file) is the deliverable.

### 5. Offer the interactive walk-through

After the review is delivered (inline or file), ask via `AskUserQuestion`:

- **"Walk through the critical and high findings now?"**
  - Options: "Yes, walk me through" / "No, I'll handle from here".
  - On "No": end the turn.
  - On "Yes": continue to step 6.

If the output was **inline** and the user picks "Yes", surface a follow-up before walking: offer to save the review to a file first so resolutions can be persisted as `✅` markers. Prompt the user for the output path. If the user declines, run the walk-through in-conversation and track resolutions verbally only, with no file edits, no persisted ticks. Surface that trade-off clearly.

### 6. Interactive walk-through

Run two passes through the findings, in severity order.

**Pass 1: critical and high**

Skip any finding whose heading already begins with `✅`. Before pass 1 begins, tally the totals: count the critical findings and the high findings in the review, excluding any already marked `✅`. Hold those totals for the duration of pass 1. For each remaining critical/high finding:

1. **Read the finding from the review.** Locate the heading for the finding (typically `### Critical N` / `### High N` or similar; the exact wording depends on the agent's output; grep for `critical`, `high` case-insensitively if the pattern is unclear). Read from that heading to the next `### ` heading.
2. **Show the finding inline.** Print the severity, the one-line issue summary, the `file:line` entry point, and the body of the finding (the issue, why it matters, the risk, the suggestion). Cite `file:line` per the original review. **Prepend a progress line** of the form `**Progress:** X/N critical, Y/M high` where:
   - `N` and `M` are the pass-1 totals tallied above (critical and high respectively).
   - `X` is the count of critical findings already stepped through, including the one about to be shown and any skipped. On the first critical that reads `1/N critical`.
   - `Y` is the count of high findings already stepped through. While still inside the critical tier, `Y` stays at `0`; once the first high is reached it jumps straight to `1`, and so on.
   - When a tier is fully done, the count reads `N/N critical` or `M/M high` and stays there for the rest of the pass.
   - Resolution and skip both count as "stepped through". Re-asks ("Suggest a fix", "Explain in simple English", or any other option that loops back to the same finding) do **not** advance the counter.
   - Omit a tier from the line when its total is zero (e.g. with no criticals, show just `Y/M high`).
3. **Ask via `AskUserQuestion` with exactly four options** (AskUserQuestion's hard cap):
   - **"Mark this resolved?"**
     - "Yes, resolve" → follow-up `AskUserQuestion` with "Added comment / fix" vs "Dismissed as non-issue", then prompt for a one-line reason (≤ 80 chars). Mark with `✅ ... - Added comment (<reason>)` or `✅ ... - Dismissed (<reason>)`.
     - "Suggest a fix" → draft a concrete code fix for the finding. Read the cited file (and any sibling files needed) for the *current* surrounding code, then compose a "Concrete fix" subsection containing (a) a short prose explanation of the change, (b) a fenced Ruby (or appropriate language) code block showing the actual code as it should look, (c) a one-line note on what stays the same vs what changes. Print it in full. **For file-output reviews, then offer to persist it:** ask a short yes/no `AskUserQuestion` ("Add this fix to the review file?"). On "Yes", insert the subsection into the review file under the finding (anchored per the walk-through note below) with the `Edit` tool; if the user persists a fix for the same finding again, replace the previous subsection rather than stacking. For inline-only reviews there is no file to write to, so skip the offer. Then re-ask the original `AskUserQuestion`.
     - "Explain in simple English" → spawn the `documentation-agent` with `effort: xhigh` for a 250 to 400-word plain-English explainer of the finding, aimed at a developer who is not steeped in this code's internals. Brief it with: the severity, the `file:line` citation, a verbatim quote of the finding, any surrounding-code context worth reading, a target word count, and the house style (British English, no em/en dashes, short paragraphs). Print its reply in full. **For file-output reviews, then offer to persist it:** ask a short yes/no `AskUserQuestion` ("Add this explainer to the review file?"). On "Yes", insert the explainer as a "Plain English" subsection into the review file under the finding (anchored per the walk-through note below) with the `Edit` tool; if the user persists an explainer for the same finding again, replace the previous subsection rather than stacking. For inline-only reviews there is no file to write to, so skip the offer. Then re-ask the same `AskUserQuestion`. The user can pick this again to go deeper: re-brief the agent to expand on whatever they're still unsure about rather than repeating the same explainer. **Raw-evidence variant:** if the user would rather see the actual code than prose (they say so via "Other", e.g. "show me the real code"), skip the agent and fetch it yourself: read the cited file, the relevant spec if the finding is about test coverage, and any sibling collaborators the finding implicates, then explain in plain prose what the code actually does, what the real risk is, and what the smallest sensible fix would look like. Either way this never resolves the finding; it always re-asks.
     - "Skip" → move to next finding. The "Other" free-text option lets the user type `stop` to exit the walk-through entirely.
4. **On either "Yes" choice, persist the resolution:**
   - **If the review was written to a file**: locate the finding's heading in the file and rewrite it as `### ✅ <original heading text> - <Added comment | Dismissed> (<reason>)`. If the heading already starts with `### ✅`, leave the existing prefix and append the suffix.
   - **If the review is inline-only** (the user declined the offer to save in step 5): track the resolution in-conversation. After all findings in this pass are handled, paste a compact "Resolutions" block summarising which findings were ticked and how. No file edits possible.

After every critical and high finding is dealt with (or the user picks "Stop walk-through"), ask via `AskUserQuestion`:

- **"Walk through the medium findings too?"**
  - Options: "Yes, walk me through mediums" / "No, stop here".
  - On "Yes": run **pass 2** with the same procedure as pass 1, but filtered to medium-severity findings. Re-tally the pass-2 total (count unresolved medium findings) at the start of pass 2; the progress line for pass 2 reads `**Progress:** X/N medium`.
  - On "No": end the turn.

When pass 2 completes (or the user stops), end the turn.

**Walk-through notes**

- Never write to the review file without an explicit user choice: marking a finding resolved ("Yes, resolve"), or accepting the offer to persist a "Suggest a fix" or "Explain in simple English" draft. Drafting a fix or explainer only prints to the conversation until the user accepts the persist offer.
- Persisting a "Suggest a fix" draft does NOT mark the finding resolved. The user reviews the fix in their markdown editor and comes back to the walk-through to tick or dismiss.
- When writing a "Concrete fix" or "Plain English" subsection into the review file, anchor on the finding's `Suggestion:` line (or, if absent, the bottom of the finding body before the next `### ` heading) so the existing prose stays intact.
- Reasons should be terse (≤ 80 chars), e.g. `Dismissed (full CI runs on rebase before merge)`, `Added comment`.
- The walk-through never touches low-severity findings. If the user wants to walk through lows, they can ask explicitly.
- If a severity tier has zero findings, skip that pass silently; do not announce "no criticals to walk".

### 7. Iterate

If the user asks for tightening, deeper drill-down on a specific finding, or a re-review against an updated branch:

- Small edits ("drop the medium nits", "tighten the high section"): apply yourself in the next response.
- Substantive re-review (branch has new commits, new context to factor in): re-dispatch the agent.

---

## Review prompt body (embed verbatim into the sub-agent prompt)

```text
Please perform a thorough, sceptical review of this branch. Do not assume the implementation is correct. Treat this as an attempt to find flaws, bugs, regressions, missing behaviour, incorrect assumptions, and weak test coverage before this is merged.

Review the solution against the ticket requirements and the surrounding system behaviour. Do not limit yourself to whether the code "looks reasonable". Try to actively disprove correctness.

In particular, look for:

- places where the implementation does not fully satisfy the ticket requirements
- logic bugs or incorrect business behaviour
- regressions or broken existing flows
- edge cases, nil cases, empty states, and failure paths not handled correctly
- incorrect assumptions about existing codepaths, models, associations, validations, callbacks, jobs, transactions, or integrations
- race conditions, idempotency issues, state transition issues, and data consistency risks
- misleading, missing, or weak tests
- cases where tests pass but the implementation is still fragile or incorrect
- unnecessary duplication, over-abstraction, under-abstraction, or avoidable complexity
- deviations from existing project patterns where those patterns are sensible and align with Rails best practices
- maintainability issues that are likely to cause future bugs

Do not treat existing tests as proof of correctness. Check whether the tests themselves are incomplete, misleading, or too closely coupled to the implementation.

For each issue you find, provide:
1. the issue
2. why it is a problem
3. the risk or impact
4. a concrete suggestion for fixing or improving it
5. **One** `file:line` citation per issue as an entry point so the reader can jump straight to the relevant spot without grepping. Put it near the top of the finding (e.g. on the "the issue" line). Do **not** repeat `file:line` after every class or method mentioned in the prose — that makes the finding hard to read. Inside the prose, refer to classes and methods by name only; the reader can navigate from the entry point if they need to dig deeper. Add a short code excerpt (typically 3-8 lines) when the snippet meaningfully clarifies the issue; skip the snippet when the citation alone is enough (e.g. a missing call, a one-liner naming nit, or a finding that spans many lines and would only get noisier with a quoted block). Use code blocks where they earn their place, not as decoration.

Please prioritise findings by severity:
- critical
- high
- medium
- low

Also explicitly call out:
- anything that should be tested but currently is not
- anything ambiguous in the ticket that could make the implementation wrong
- anything that technically works but feels brittle or unsafe

If the solution appears correct overall, do not simply approve it. First explain what you checked, what risky areas you examined most closely, and what you attempted to invalidate.
```

## Notes

- The sub-agent inherits broad tool access but **cannot invoke skills**. It reads project convention files (`AGENTS.md`, `STYLE.md`, `CLAUDE.md`) directly via the Read tool.
- If `gh pr list` returns empty, the branch hasn't been pushed. Still run the review against `<base>..HEAD` (default `main`); just note "PR not yet opened" in the agent's context.
- The skill never posts comments to a PR or pushes anything anywhere. The deliverable is the review document; the user decides what to do with it.
