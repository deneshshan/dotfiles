---
name: dsstandup
description: Describe a class, method, PR or change the way you would at standup, in 10 to 15 seconds of plain English. Trigger with `/dsstandup [subject]`.
argument-hint: "[subject: class, method, file, PR or change; defaults to what we were just discussing]"
disable-model-invocation: true
---

# /dsstandup

Explain the subject as if you were at standup with only 10 to 15 seconds to describe it: brief, precise and concise, the way you would say it out loud to the team.

1. **Pin the subject.** Use the argument; with none, take what the conversation was just about. If that is still ambiguous, ask which one in a single question.
2. **Read the real thing first.** Open the code, PR or doc and confirm what it does now. The line describes the current behaviour, verified, not what a name suggests.
3. **Say it.** Reply with only the line, in quotes:
   - 30 to 45 words, two or three sentences.
   - Plain English a teammate follows by ear: what it is for, what it works out or changes, and the one condition or limit that matters most.
   - Spoken register: no file paths, line numbers, method lists or code formatting. Name the class or concept once, as you would say it.
   - British English, commas and colons for joins.

The line is done when someone who has never seen the code could repeat back what the subject does.
