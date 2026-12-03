# `claude.sh` — resume a pinned Cursor agent chat

Relaunches `cursor-agent` against a saved chat id so a long conversation picks
up where it left off instead of starting cold. The id of the session the script
was generated from is baked in, so a bare `claude.sh` is "take me back".

## Location & wiring

`~/dotfiles/claude.sh`. It lives at the repo root rather than in `scripts/`,
and is **not** on `PATH` — run it by path:

```sh
~/dotfiles/claude.sh
```

That placement is deliberate: the script takes its workspace from its own
directory (`here="$(dirname "${BASH_SOURCE[0]}")"`), so sitting at the root is
what makes `--workspace ~/dotfiles` the default. Moving it into `scripts/`
would silently point the agent one directory too deep.

It needs `cursor-agent` on `PATH` and fails early with a clear message if it
is missing.

## Synopsis

```
claude.sh [options] [prompt...]
```

Trailing non-flag words are passed through as the opening prompt.

| Option | Effect |
|---|---|
| `-s, --session <id>` | Resume a different chat id |
| `-w, --workspace <d>` | Workspace directory (default: the repo root) |
| `-m, --model <name>` | Model override handed to `cursor-agent` |
| `-c, --continue` | Resume the most recent session instead of the pinned id |
| `-l, --list` | List known sessions in the transcript dir, then exit |
| `-n, --dry-run` | Print the exact command, run nothing |
| `-h, --help` | Usage |

```sh
claude.sh                          # back into the pinned session
claude.sh -n                       # show the command first
claude.sh "where did we leave off" # resume with an opening prompt
claude.sh -l                       # find another id to pass to -s
claude.sh -s <uuid> -m gpt-5       # another session, another model
```

## The pinned id

```
SESSION="${CLAUDE_SESSION:-e40c8694-f9d4-46f0-a63e-44827d83a922}"
```

Three ways to change which chat is resumed, in increasing permanence: `-s` for
one run, `$CLAUDE_SESSION` for a shell, or editing the default for good.

`-c` clears `SESSION` entirely, which switches the invocation from
`--resume <id>` to `--continue`. That is the "most recent chat, whatever it
was" escape hatch for when the pinned id is not the one you want.

`-l` reads the transcript directory and prints each id with its mtime and the
first user query, marking the pinned one. Use it to find an id for `-s`.

## Dry run

Every path out of the script funnels through one `step` helper, so `-n` is
guaranteed to show the real command — there is no second code path that could
drift from it. `step` either prints a `%q`-quoted argv or `exec`s it.

Worth knowing: because it `exec`s, the script replaces itself with the agent.
Nothing after `step` ever runs.

## Gotcha: `CLAUDE_AGENT_BIN`, not `CURSOR_AGENT`

The override for the binary is `$CLAUDE_AGENT_BIN`. `$CURSOR_AGENT` is **not**
usable for this — the IDE sets it to `1` inside agent shells, so keying off it
would try to execute `1`.

## Related

- `~/dotfiles/claude.sh` — the script this documents.
- `~/dotfiles/README.md` — repo layout.
