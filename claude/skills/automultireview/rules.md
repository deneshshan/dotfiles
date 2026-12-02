# /automultireview rules

The rules the `/automultireview` agents apply. Each agent reads only the sections its brief names.

## Triage

Every finding in `summary.md` gets exactly one result, decided in this order:

1. **Severity.** `L` and `~L` are `dropped as low`. `C`, `H` and their `~` forms go forward. `M` and `~M` go forward only when important (below).
1. **Already raised.** Compare each finding still going forward with every entry in `pr_threads.json`: inline review threads, review summaries and PR comments, from any author, resolved and outdated included. Match on the underlying problem, wherever it is anchored.
   - The thread already says everything the finding says: `dropped as already raised`, with the thread URL as the Reason.
   - The finding adds a point the thread lacks: `to reply`, with the thread's `id` and the new point as the Reason. When the match is a review summary item, reply on the inline thread that item links to. When it is a PR comment, which has no thread, mark it `to post` and post only the new point.
1. **Otherwise:** `to post`.

### Important mediums

A medium is important when it is any of:

- **A ticket gap:** the PR doesn't do something the ticket asks for.
- **A production risk:** wrong money or records, a silent failure, a locking or race problem, a transaction that rolls back too much.
- **An untested rule:** a rule the ticket or PR states that no spec would catch being removed.

Every other medium is `dropped as unimportant medium`: style, naming, spec layout, comments, docs, message or flash wording, hypothetical future concerns, audit-trail polish. Give every medium a one-line Reason, kept or dropped.

## Verification

Be the sceptic. For each `to post` and `to reply` row, try to disprove the finding: read the cited code in the working tree (it is the PR's head commit), its callers, and the specs that cover it.

- **Disproved:** set the outcome to `dropped as disproved`, with the evidence as `path:line` in the Reason.
- **Proved:** leave the mark as it is.
- **Neither:** leave the mark and add `unsettled` to the Reason, so the comment asks about the doubt rather than asserting it.
- **Corrected:** a proved or unsettled finding whose claim was wrong or wider than the code supports (a wrong fact, an overstated effect or exposure). Add `corrected: <what changed>` to the Reason, so the comment carries the narrower claim.

## Comments

### Anchors

Inline comments go on lines inside `gh pr diff <n>`: `side: RIGHT` for added and context lines, `LEFT` for deleted ones.

1. **In the diff:** the changed line where the problem starts, or a line range (`start_line` to `line`) when it spans a block.
1. **Outside the diff:** the changed line that causes the problem (the new call, hook or branch), linking the untouched code at the head commit.
1. **About a whole file:** a file-level comment, in `file_comments`.
1. **About nothing in the diff:** an inline comment on the file it most belongs to (a missing spec goes on its spec file when the PR touches it, otherwise on the file under test), on that file's last line in the diff.
1. **Sharing an anchor:** findings on the same anchor become one comment, tagged with the highest severity among them. The others' outcome is `merged into <ID>`.

### Voice

Write each comment as a colleague who found the problem while reading the PR:

- First line, alone: `**Critical**`, `**High**` or `**Medium**`. A `~` severity uses its plain word.
- The problem in plain terms, code named in backticks, and its concrete consequence: what the person using it sees go wrong, or what ends up wrong in anything that's kept (a save, settings, a database, another component relying on it). End with a question ("Should it…?", "Could this…?"). Use bullets only for several separate reasons.
- Code outside the anchored lines gets a link at the head commit: `https://github.com/<repo>/blob/<sha>/<path>#L<n>`.
- The comment speaks for itself: it carries no finding IDs, no review or reviewer names, no mention of reviews or tools, and no `suggestion` blocks.
- British English, no em-dashes, 50 to 150 words.
- A reply follows the same rules and carries only the new point.

The following example is given in the context of web development:

```markdown
**High**

One deletion path still skips this. The settings page's Remove address button goes
through `AddressesController#destroy`, which still calls `discard!`
([addresses_controller.rb:48](https://github.com/<repo>/blob/<sha>/...)). It removes the
edited address, then the hook clears every saved order pointing at that address with no
reassignment and no flash, which is the bug in the ticket.

Should it call `discard_reassigning_orders` after removing the edited address?
```

### Files

`github_review.json` is the REST body for creating the review, plus `file_comments`, which the script posts separately. It has no `event` key: the review must stay pending while the script attaches file comments and replies, and the script submits it as a comment at the end. The `body` is exactly the line shown; the script sets it regardless.

```json
{
  "commit_id": "<head sha>",
  "body": "Changes requested:",
  "comments": [
    { "path": "app/models/a.rb", "line": 42, "side": "RIGHT", "body": "**High**\n\n..." },
    {
      "path": "app/models/b.rb",
      "start_line": 10, "start_side": "RIGHT", "line": 14, "side": "RIGHT",
      "body": "**Medium**\n\n..."
    }
  ],
  "file_comments": [{ "path": "spec/models/a_spec.rb", "body": "**Medium**\n\n..." }]
}
```

`github_replies.json` holds the replies, `[]` when there are none:

```json
[{ "thread_id": "PRRT_...", "body": "**High**\n\n..." }]
```

## triage.md

```markdown
# Triage: PR #<n> (<TICKET>)

| ID | Severity | Outcome | Reason | Comment |
| -- | -- | -- | -- | -- |
| D1 | H | posted | | `app/models/a.rb:42` |
```

Rows follow `summary.md`'s order, one per finding. Final outcomes:

- `posted`
- `merged into <ID>`
- `reply in existing thread`
- `dropped as low`
- `dropped as unimportant medium`
- `dropped as already raised`
- `dropped as disproved`

`to post` and `to reply` are pending marks between steps, and none remain at the end. The Comment column holds the anchor as `path:line` for a posted comment and the thread URL for a reply.
