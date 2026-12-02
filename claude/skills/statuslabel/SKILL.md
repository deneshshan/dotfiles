---
name: statuslabel
description: Set the purple label on this session's status line. Trigger with `/statuslabel <text>`.
argument-hint: "<label text>"
disable-model-invocation: true
allowed-tools: Bash(~/.claude/bin/sl:*)
---

!`~/.claude/bin/sl label "$ARGUMENTS" && echo "Status label set: $ARGUMENTS"`

Reply with only the line above. Do nothing else.
