# Modern tool wrappers — `cat`, the `ls` family, `du`, `df`

Rust and Python replacements for the classic file tools, each one falling back
to the coreutils original when the modern tool is not installed. The point is
that the same muscle memory works on every box: a laptop with `bat` and `eza`
and a bare build server behave the same way, just prettier on one of them.

## Location & wiring

`~/dotfiles/utils/bash_modern_tools.sh`, sourced by `bash_functions.sh` in its
alphabetical sweep over `utils/bash_*.sh`.

It pulls in `ucol.sh` by explicit path at source time, for `LS_COLORS` and
`EZA_COLORS`. That is deliberate: the sweep is alphabetical and makes no
ordering promises, so a source-time dependency names its own file rather than
hoping. The source is guarded, so a machine missing `ucol.sh` gets default
colors instead of an error on every login.

`ucol.sh` still exports the pre-rename `EXA_COLORS`. eza reads `EZA_COLORS` and
keeps the old name only as a compatibility shim, so this file mirrors the value
forward to the current name.

## Synopsis

| Command | Runs | Falls back to |
|---|---|---|
| `cat [FILE...]` | `bat` | `cat` |
| `ls [OPT...] [PATH...]` | `eza` grid-details: size + icon, flags translated | real `ls`, dressed — see below |
| `tree [OPT...] [PATH...]` | `eza --tree`, depth 4, build dirs hidden | real `tree`, same defaults |
| `du [ARG...]` | `ncdu`, bare interactive call only | `du` |
| `df [ARG...]` | `pydf`, bare interactive call only | `df -h --total` |

## One name per job

Anything that can be spelled as an `ls` invocation does not get a second name.
That is why there is no `ll`, `la`, `l`, or `lsd`:

| gone | say instead |
|---|---|
| `ll` | `ls -l` |
| `la` | `ls -la` |
| `l` | `ls` — it is the eza grid now |
| `lsd` | `ls -ldtr */` |

`lsd` held out the longest, on the grounds that `ls` has no directories-only
switch. It does not need one: the **shell** filters by type, and `*/` matches
only directories. See [Listing directories only](#listing-directories-only).

`tree` is the single name left beside `ls`, because a recursive indented view
is not expressible as an `ls` invocation at all. Even that is not an invented
name — it is the real command, dressed, exactly as `ls` is.

The same rule holds in the csh half of these dotfiles, `~/dotfiles/initrc/shellrc`,
which keeps only a plain `ls`. It stays on coreutils deliberately: it exists for
remote and locked-down machines where nothing extra is installed.

## Known issue: eza timestamps

eza stamps every file with the UTC offset in force *right now* rather than the
one in force when the file was written, so in winter anything touched during
DST reads an hour early, and in summer the error flips to winter files reading
an hour late. Sorting by time can also interleave files incorrectly near the
boundary.

| file | `stat` / `ls` | `eza` |
|---|---|---|
| modified Jul 30 (PDT) | 10:36 | 09:36 |
| modified Nov 17 (PST) | 08:16 | 08:16 |

Confirmed on eza 0.23.4 and 0.23.5. No setting fixes it — not `--time-style`
in any form, and not `TZ`. See
[eza#653](https://github.com/eza-community/eza/issues/653), open since 2023,
whose fix is still an unmerged PR.

**This is a documented cost, not a design constraint.** It is not why any
command here chose one backend over another. When the exact mtime matters,
`command ls -l` and `stat` both bypass these functions and report the truth.

Two smaller differences come with eza. `ls` is denser, carrying link count,
group, and the `total` line, none of which eza shows by default. And the
per-extension `LS_COLORS` tuned in `ucol.sh` are honored by `ls`, while eza
ignores them in favor of its own type-based scheme.

Speed is not a factor either way. eza is roughly 3–5× slower, but that is 11 ms
against 2 ms.

Where the coreutils fallback renders a date it passes `--time-style=long-iso`,
an idea borrowed from eza: plain `ls` drops the year on recent files and the
clock on old ones, so two entries six months apart cannot be compared at a
glance.

## Functions, not aliases

Every one of these shadows a real command, so each body calls through
`command` to avoid recursing into itself.

They are functions rather than aliases, which has a consequence worth knowing:
**scripts do not inherit them.** A script that runs `du -sh x` or `cat f` always
gets the coreutils version. Only interactive typing reaches the modern tool.

Any pre-existing alias of the same name is cleared first. An alias is expanded
at parse time and would win over the function, so the definitions would never be
reached.

## Why `du` and `df` are gated

`ncdu` and `pydf` are full-screen interactive programs that speak a different
flag vocabulary than `du` and `df`. Shadowing them outright turns `du -sh *`
into `ncdu -sh *`, and hands `du | sort -n` a TUI instead of text.

So the modern tool is reached only by the **bare interactive call** — no
arguments, with both stdin and stdout on a terminal. That is the "what is eating
this disk" case it is genuinely good at. Anything with arguments, and anything
in a pipe or a script, gets the real tool untouched.

`cat` needs no such gate: `bat` detects a non-terminal stdout and drops its
decorations by itself, so `cat f | grep x` and `cat f > g` behave like plain
`cat`.

## `ls` — size and icon together

A bare `ls` is eza's **grid-details** mode: `--long` for the size column,
`--grid` to keep the compact multi-column layout instead of one entry per line.
That is the whole point — the size `ls -s` gives you *and* the icon, side by
side:

```
   -   atuin/        -   nvim.pack/   5.2k  README.md        5.2k  claude.sh*
   -   docs/         -   utils/       1.3k  bash_aliases.sh   13k  dotfiles.sh*
```

Directories show `-` rather than a size. The column is the apparent size, not
allocated blocks; eza's `-S` does not replace that column, it adds a second one
beside it, which is more clutter than it is worth.

Through a pipe the grid collapses to one entry per line, exactly as `ls` does.

### Flags are translated, not forwarded

The two tools disagree about what the same letter means, so forwarding is not an
option: `ls -h` is human-readable while `eza -h` is `--header`, `ls -t` sorts by
mtime while `eza -t` is `--time <FIELD>`, `ls -S` sorts by size while `eza -S`
is `--blocksize`. Passing `ls -ltr` straight through makes eza exit with
`invalid value 'r' for '--time <FIELD>'`.

| `ls` | becomes | note |
|---|---|---|
| `-l` `-1` `-a` `-A` `-R` `-i` `-d` `-x` `-F` `-n` `-u` | the same eza flag | direct |
| `-h` | *dropped* | eza is human-readable already |
| `-s` | `--blocksize` | eza's own `-s` is `--sort` |
| `-t` | `--sort=modified` + reverse | eza sorts oldest-first |
| `-S` | `--sort=size` + reverse | eza sorts smallest-first |
| `-X` | `--sort=extension` | same direction already |
| `-U` | `--sort=none` | |
| `-r` | toggles the reverse above | |
| *(no sort given)* | `--sort=extension --group-directories-first` | |

`-r` has to **toggle** rather than append, because `-t` and `-S` already imply
one. `ls -t` is newest-first, so it maps to `--sort=modified --reverse`, and
`ls -tr` is oldest-first, which is plain `--sort=modified`.

### Fail-closed

Anything not in that table — every long option, and the genuinely conflicting
`-g -G -L -H -T -o -b -B -D -f -Z` — hands the **original** argv to the real
`ls`, untouched. Those letters exist in both tools with different meanings, so
guessing would silently produce a wrong answer, which is worse than not
translating at all.

An explicit `--color=...` is also respected rather than overridden.

### Falling back to the real `ls`

Both routes to coreutils — no eza installed, and the fail-closed branch above —
go through the same helper, so a long listing looks the same however it got
there. It is the format the retired `ll` used:

```
total 28K
drwxr-xr-x 2 smallick smallick    0 2026-06-08 22:54 lazygit/
-rw-rw-r-- 1 smallick smallick 2.3K 2026-07-30 10:36 bash_functions.sh
```

A `-l` listing picks up `-F` to classify, `-h` for human sizes,
`--time-style=long-iso` so the year is always present, and `-tr` for
oldest-first, putting the newest entry nearest the prompt. A bare `ls` with no
arguments at all gets `-Fs` instead, the block-size look.

Each addition is **withheld when the caller asked for something of their own**.
`ls -lS` keeps its size sort rather than having `-tr` appended, which would
silently win since `ls` honors the last sort flag given; `ls -lt` stays
newest-first; and an explicit `--time-style` or `--full-time` is left alone.

## The no-operand pipe quirk

`ls` and `tree` pass an explicit `.` when called with no path.

This is not cosmetic. `eza` with no operand prints the directory on a terminal
but **nothing at all** through a pipe, so `ls | grep foo` silently comes back
empty. `eza .` is correct in both cases. Observed on eza 0.23.4 and 0.23.5.

## Listing directories only

`ls -ldtr */` — long, directories themselves, oldest-first. That is the whole
feature, and it is why there is no `lsd` here any more.

### How `-d` actually works

`-d` looks like it should be a filter and is not. It is a recursion switch, and
it acts on the **operands** rather than the output: `ls` collects its operands,
defaulting to `.`, then expands any that are directories. `-d` cancels that
expansion. So a bare `ls -d` has one operand, `.`, and prints exactly that.
Give it three and you get three lines back, none expanded. Its original purpose
is `ls -ld somedir`, to stat a directory instead of listing it.

The filtering is the **shell's** job, not `ls`'s. `ls` has no type filter at
all — `-a`, `-A`, `-B`, `--ignore`, `--hide` all match on the name, and none of
them looks at the type. A trailing-slash glob matches only directories, so
`*/` does the selecting and `ls` only displays. `find` covers anything more.

So `-d` and `*/` are two halves of one idiom: the glob picks the directories,
and `-d` stops `ls` from descending into each one.

### The trailing-slash trap

`ls -F` on an operand that already ends in a slash prints it doubled —
`ls -ldF sub/` gives `sub//`. That is real `ls` behaviour, not a wrapper bug,
but the coreutils fallback here dresses `-l` listings with `-F`, which would
have surfaced it on every `ls -ldtr */`. So `-F` is now withheld when any
operand already ends in `/`. The eza path is unaffected.

### Known gaps

Two, both minor, and neither worth a wrapper:

- An empty directory has nothing for `*/` to match, so the pattern reaches `ls`
  literally and it reports a no-such-file error. Harmless, just noisy.
- Hidden directories are skipped, as with `ls` without `-a`. Add `.*/` for
  those, at the cost of also matching `.` and `..`.

Symlinks to directories **are** included, which is the wanted behaviour — the
glob gets this right for free, since the kernel resolves the trailing slash.

## `tree`

The other thing `ls` cannot do, and the second of the two names that earn their
keep. This used to be a `tree` alias plus a separate `lt` function; they are now
one command, drawn by eza when it is installed and by real `tree` when it is
not.

Defaults either way: depth 4, and `__pycache__` and `obj_dir` hidden.

Most flags need no translation, because for once the two tools agree — `-L` is
depth and `-I` is an ignore glob in both, and `-a` means all. Only `-d`
disagrees: `tree -d` is directories-only while `eza -d` is
`--treat-dirs-as-files`, so it is mapped to `--only-dirs`. Everything else is
fail-closed to real `tree`, the same policy `ls` uses.

A caller's own `-L` or `-I` replaces the default rather than stacking with it.

### The two-`-I` trap

Real `tree` keeps only the **last** `-I` it is given, so the long-standing
`-I '__pycache__' -I 'obj_dir'` was quietly ignoring only `obj_dir`. Both
patterns now go into a single `-I '__pycache__|obj_dir'`. `-L` behaves the same
way, which is why the defaults are placed before the caller's arguments — the
later flag wins, so passing `-L 1` overrides the built-in 4.

## Process viewers

`psh`, `psm`, and `psg` used to live here. They are gone —
`~/dotfiles/utils/bash_fkill.sh` provides `fkill`, an fzf process picker that
covers browsing interactively, and plain `pgrep` covers the scriptable case.

## Related

- `~/dotfiles/utils/ucol.sh` — the color definitions this file depends on.
- `~/dotfiles/utils/bash_fkill.sh` — `fkill`, which replaced the `ps` family
  that used to live here.
- `~/dotfiles/utils/bash_cd_func.md` — the other spec'd library in this
  directory, and the one this file's header style follows.
