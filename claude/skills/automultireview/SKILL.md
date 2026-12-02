---
name: automultireview
description: Unattended review of someone else's PR. Runs /multireview's reviews and summary, keeps the findings worth raising, drops what's already been said on the PR, checks the rest against the code, and submits a GitHub review as a comment. Trigger with `/automultireview`.
argument-hint: "[notes, e.g. \"current branch. pull the ticket from the tracker\" or \"ticket ABC-1234\"]"
disable-model-invocation: true
effort: xhigh
---

# /automultireview

Reviews someone else's PR on the checked-out branch with no human in the loop. It runs `/multireview`'s three reviews and `summary.md`, triages the findings, has a sceptic try to disprove the survivors, and submits them as a GitHub review with the `COMMENT` event, never approving or requesting changes.

**Unattended:** every question is asked in step 1, and each carries a default the run takes after 30 seconds without a reply. From step 2 to the hand-over in step 7 the run asks the user nothing; it makes each call itself and records the reason in `triage.md`.

**Blocked:** when the run stops or needs the user before step 7 (a step's stop condition, a failed `post_review.sh`, or a refused tool call such as a hook blocking a subagent's write), notify before ending the turn, since the user is likely away. Send a macOS notification, then a push notification with the `PushNotification` tool (load it with `ToolSearch` query `select:PushNotification`), both naming the PR and the one-line reason:

```sh
osascript -e 'display notification "PR #<n> blocked: <reason>" with title "automultireview" sound name "Basso"'
```

`<out>` below is the output folder chosen in step 1. `rules.md` is the sibling file `~/.claude/skills/automultireview/rules.md`, the single source of truth for triage, verification, comment and file formats.

## Terms

- **Finding:** one row of `summary.md`, with an ID (`D1`) and a severity `C`, `H`, `M` or `L`, prefixed `~` when inferred. `~H` counts as `H` everywhere.
- **Source review:** `brief_pr.md`, `mp.md`, `pk.md` or `builtin.md`, the documents `summary.md` is built from.
- **Thread:** anything already said on the PR, by anyone: inline review threads, review summaries (Copilot's lists its issues) and PR comments, including the user's own from an earlier run.
- **Outcome:** what the run did with a finding. Every finding ends with exactly one, recorded in `triage.md`.

## Steps

### 1. Preflight and questions

Gather in parallel:

- `gh pr view --json number,url,title,author,headRefName,headRefOid,baseRefName,additions,deletions,changedFiles`
- `gh pr diff --name-only`
- `gh repo view --json nameWithOwner --jq .nameWithOwner`
- `gh api user --jq .login`
- `git rev-parse HEAD` and `git status --porcelain`
- `git ls-remote origin refs/heads/<headRefName>`, run once `headRefName` is known: it reads the remote branch live, without fetching

Stop with a one-line reason when any of these holds:

- The branch has no PR.
- The PR's author is the user's login. This skill reviews other people's PRs.
- The branch is not synced with origin: local `HEAD` differs from the SHA `git ls-remote` printed, or from `headRefOid`. Hand over `! git pull` when origin is ahead, or say the local branch is ahead of origin and the PR.
- The working tree has uncommitted changes.
- The user already has a pending review on the PR (GitHub allows one per person): `gh api --paginate repos/<repo>/pulls/<n>/reviews --jq '.[] | select(.state == "PENDING") | .id'` prints an id.

**Ticket key:** a key named in the arguments wins, then the PR title (`[ABC-123]`), then the branch name (`abc_123/...`, `abc-123-...`). Fetch the issue and its comments with the issue tracker's tools when they are available.

**Questions**, in one plain-text message that states each question's default. Ask in plain text because `AskUserQuestion` waits for a reply with no time limit:

- **Output folder**, always. Check your memory first for this user's automultireview output root and how it is laid out. When you have it, offer `<root>/<folder>/multireview/` as the default. When you don't, ask where reviews should be stored, then save the answer to memory: the root, the `<root>/<folder>/multireview/` layout and that `verify_stats.md` sits in the root, so later runs offer it without asking. The user may reply with any path. `<folder>` is the ticket key lowercased with `_` (`abc_123`), or with no ticket the branch name with any owner prefix (`jd/`) dropped and slashes turned into `-`.
- **Ticket**, only when no key was found: "Which ticket is this PR for?", default "No ticket". When the issue tracker's tools are unavailable, ask for the ticket text instead, with the same default.

End the message with "Reply within 30 seconds to change these; otherwise I'll go with the defaults." In the same turn, start the timer with Bash `sleep 30` and `run_in_background: true`, then end the turn:

- **The user replies first:** use their answers, defaults for anything they left out. Ignore the timer's notification when it arrives.
- **The timer's notification arrives first:** take every default and continue. A reply that lands afterwards does not reopen step 1.

Create the folder. If it already holds files, use the next free sibling (`multireview_2/`, `multireview_3/`).

Done when the repo, PR number, head SHA, base ref, diff stat, ticket text (or "no ticket") and `<out>` are all known.

### 2. Reviews and summary

Read `~/.claude/skills/multireview/SKILL.md` and run its step 2 (three reviews in parallel) and step 3 (`summary.md`) exactly as written, using the context from step 1. This skill's step 1 replaces multireview's step 1, and the run continues here after multireview's step 3.

Then save everything already said on the PR:

```sh
gh api graphql -F owner=<owner> -F name=<name> -F pr=<n> -f query='
  query($owner: String!, $name: String!, $pr: Int!) {
    repository(owner: $owner, name: $name) {
      pullRequest(number: $pr) {
        reviewThreads(first: 100) {
          nodes {
            id isResolved isOutdated path line
            comments(first: 50) { nodes { author { login } body url } }
          }
        }
        reviews(first: 100) { nodes { author { login } state body url } }
        comments(first: 100) { nodes { author { login } body url } }
      }
    }
  }' > <out>/pr_threads.json
```

Done when `brief_pr.md`, `mp.md`, `pk.md`, `builtin.md`, `summary.md` and `pr_threads.json` are all in `<out>`.

### 3. Triage

Dispatch one `general-purpose` agent with `effort: xhigh`. Its brief carries the repo, PR number, head SHA, `<out>`, the ticket text, and multireview's persistence contract verbatim (from multireview's step 2). Its task:

1. Read the "Triage" and "triage.md" sections of `rules.md`, then `summary.md`, `pr_threads.json`, and the source reviews where a finding needs more detail.
1. Apply the triage rules to every finding.
1. Write `<out>/triage.md`.

Report back one line of counts per outcome and pending mark.

Done when every row of `summary.md` appears in `triage.md` exactly once.

### 4. Verify

Skip to step 7 when `triage.md` has no `to post` or `to reply` rows.

Dispatch a fresh `general-purpose` agent with `effort: xhigh` and the same brief. Its task: read the "Verification" section of `rules.md`, then act as the sceptic on every `to post` and `to reply` row of `triage.md`, reading the code in the working tree (it is the PR's head commit), and update `triage.md`.

Done when every `to post` and `to reply` row has been proved, disproved or marked `unsettled`.

### 5. Write the comments

Skip to step 7 when no `to post` or `to reply` rows remain.

Dispatch a fresh `general-purpose` agent with `effort: xhigh` and the same brief. Its task:

1. Read the "Comments" and "triage.md" sections of `rules.md`, then `triage.md`, `summary.md` and the source reviews for each finding's substance, and `gh pr diff <n>` for the lines that can take a comment.
1. Write `<out>/github_review.json` and `<out>/github_replies.json`.
1. Replace every pending mark in `triage.md` with its final outcome and fill the Comment column.

Done when no pending mark remains in `triage.md` and every inline comment's lines fall inside `gh pr diff <n>`.

### 6. Submit the review

Write `<out>/post_review.sh` from the sibling template, filling in the repo, PR number and head SHA, then run it:

```sh
sed -e 's|__REPO__|<repo>|' -e 's|__PR__|<n>|' -e 's|__SHA__|<sha>|' \
  ~/.claude/skills/automultireview/post_review_template.sh > <out>/post_review.sh
bash <out>/post_review.sh
```

Run it as that one `bash` command, never by pasting its `gh api` calls inline. The script creates a pending review, attaches file comments and replies, then submits it with the `COMMENT` event. When it fails (the PR head moved, or a comment was refused), stop: report its error output, and say what was created on GitHub before the failure; a review left pending is the user's to submit or delete.

### 7. Hand over

Append one row to `verify_stats.md` in the output root from step 1 (columns in its table header; when the file is missing, create it with the header `| Date | PR | Ticket | To verify | Disproved | Unsettled | Proved | Corrected | Tokens | Minutes | Disproved IDs | Folder |`): the date, PR number, ticket key, the count of `to post` plus `to reply` rows before step 4, how many step 4 disproved, left `unsettled` and proved, how many of the proved or unsettled it corrected (Reasons carrying `corrected:`), the verify agent's `subagent_tokens` and `duration_ms` (as minutes) from its completion notification, the disproved IDs, and `<out>`. When step 4 was skipped, write `0` for the counts and `skipped` for tokens and time.

Send a macOS notification, which shows even when the terminal is focused:

```sh
osascript -e 'display notification "PR #<n> review submitted: <a> comments, <c> replies" with title "automultireview" sound name "Glass"'
```

When nothing reached step 5, the text is "PR #<n>: nothing to post".

Then send a push notification with the `PushNotification` tool (load it with `ToolSearch` query `select:PushNotification`): "automultireview: PR #<n> is done, the review is submitted", or "automultireview: PR #<n> is done, nothing to post" when nothing reached step 5. Send it after `post_review.sh` has run, so the notification never arrives before the review exists.

Then end with exactly this message, counts taken from `triage.md`:

```text
/automultireview: PR #<n> (<TICKET or "no ticket">), files in <out>
Posted <a>, merged <b>, replies <c>.
Dropped: low <d>, medium <e>, already raised <f>, disproved <g>.

Review submitted:
https://github.com/<repo>/pull/<n>/files
```

When nothing reached step 5, replace the last two lines with "Nothing to post."
