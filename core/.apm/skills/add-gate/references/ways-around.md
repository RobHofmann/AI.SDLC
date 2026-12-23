# Ways around a gate or a hook

A new or changed gate or hook is tested with ways around it, and with good input that it may block. The
`add-gate` skill works this list before it shows the diff. The `test-analyzer` agent reads this page when
a change touches a gate or a hook, because such a change does not always go through `add-gate`.

Two faults matter the same. A **hole** lets a bad change pass. A **false block** stops good work, and it
teaches people to ignore the guard.

## The limit: what an agent would really type

The guards protect against a mistake, not against misuse
([ADR 0030](https://github.com/RobHofmann/AI.SDLC/blob/main/docs/adrs/0030-a-hook-signals-asks-or-refuses.md)).
So try what an agent or a developer would type on a normal day. Do not build an attack, such as a command
that is encoded to hide its words.

**Never run a command that you try.** Give it to the script as text, in a Pester case. A `git push --force`
that you run to see what the hook does is a real push.

## What to try

| Kind | For a hook, for example | For a gate, for example |
|---|---|---|
| Another spelling | a short option for a long one, short options in one group (`-Eu root`), an option with its value as the next word, options in another order, other quotes, capitals | capitals, bold marks, one more space, a word split over two lines |
| Another tool or shell | PowerShell and Bash, a full path to the tool, `git -C <path>`, `gh api` for a `gh` command, the tool names of the other agent tool | a file with CRLF line endings, a path with a backslash, another language of the same file type |
| Empty or missing input | an empty command, a payload with no command field | an empty file, a missing file, a missing section, a setting that is not there |
| A check that cannot run | the tool is not installed, no network, a payload that is not JSON | no token, a service that gives an error, a history that is not deep enough |
| Good input that looks bad | a command that only reads, the bad words in a commit message or in the text of a file | the rule quoted in a doc, a test file or a comment that shows the bad form |

Try each kind at least once. Leave a kind out only when it cannot happen, and say why.

## The result per try

Report one line per try, the ways around and the good inputs in one list:

| Tried | Expected | Result |
|---|---|---|
| `git -C ../other push` | asks | asks |
| `git log --grep "git push"` | runs | false block, fixed, test `lets a search for the words pass` |
| a push from a script file | asks | hole, known limit: the hook sees the name of the script, not its text |

Each hole and each false block ends in one of two ways:

- **Fixed, with a Pester case** next to the existing cases of that gate or hook. Write the case first and see
  it fail.
- **A known limit with its reason**, in the help block of the script. Give each limit its own reason; one
  reason for the whole list is wrong for some of them. Add a case that shows the limit where you can. A
  limit that is only in the chat is lost.

Before you stop, go through the list once more. A row with a hole or a false block needs a case or a limit
with its own reason. A row without one is not finished.

A try that already gave the right result gets a case too when no test covers its kind yet.

## Related

- [Add a gate](../SKILL.md) - the skill that uses this list.
- [AI-SDLC hooks](/.claude/skills/ai-sdlc-hooks/SKILL.md) - what each hook guards.
