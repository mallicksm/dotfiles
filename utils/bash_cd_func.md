# `cd` — directory stack, and `cd..` to walk back up

A `cd` that remembers where you have been. Where you are now plus the last 10
directories stay on a stack you can list and jump back into, and `cd..` climbs
back out by count or by name.

## Location & wiring

- Library: `~/dotfiles/utils/bash_cd_func.sh` (spec: this file).
- Sourced by `~/dotfiles/bash_functions.sh` in the alphabetical loop, after
  `~/dotfiles/utils/bash_first.sh`, which supplies `error`.
- Overrides the `cd` builtin as a shell **function**. Functions are not
  exported, so scripts you run still get the real builtin.

## Why wrap `cd` at all

The builtin *replaces* the top of the directory stack rather than adding to it:

```bash
pushd /tmp ; cd /etc ; dirs      # -> /etc ~   ... /tmp is gone
```

So plain `cd` leaves no trail. Navigating with `pushd` instead is what makes the
stack, and therefore `cd -N` and `cd --`, worth having.

## Synopsis

```
cd [-LPe@] [DIR]   change directory, remembering where you came from
cd                 $HOME
cd -               previous directory
cd -N              the Nth entry of the stack
cd --              list the stack
cd.. [N|NAME]      up N levels, or to the nearest ancestor named NAME
cd_func [...]      back-compat name for cd
```

`cd --` shadows the POSIX "end of options" meaning of `--`. That is deliberate
and long-standing here; use `cd ./-weird` for a directory whose name starts with
a dash.

## `cd..`

`cd..` is an alias for `cd_up`, because a function cannot be named `cd..`.

| Command        | Behavior                                                     |
| -------------- | ------------------------------------------------------------ |
| `cd..`         | up one level                                                  |
| `cd.. 3`       | up three levels                                               |
| `cd.. 0`       | stays put                                                     |
| `cd.. deep`    | up to the nearest ancestor whose name starts with `deep`      |
| `cd.. "a b"`   | names with spaces are fine                                    |

The name search starts at the **parent**, not at `$PWD`, because this command
only ever goes up — otherwise `cd.. deep` from `…/deep/deeper` would match
`deeper` and do nothing. The nearest match wins. A name that matches no ancestor
is an error rather than a silent no-op.

### Dots as a `cd` argument

A leading run of three or more dots in the target expands to the `../..` chain
it stands for, so `cd ../../../src` can be typed `cd ..../src`. Same convention
as the aliases below: **N dots is N-1 levels up**.

```
cd ...            ../..
cd ....           ../../..
cd ..../src       ../../../src
```

Only the first path component is rewritten — `../...` stays literal, because the
idiom only reads naturally at the front. Two dots are never touched; that is a
real directory entry the builtin already understands.

A directory genuinely named `...` wins over the expansion. The rewrite is
guarded by a `-d` test, which keeps the rule consistent with the resolution
order below: something that actually exists on disk is never shadowed.

#### Tab completion

`cd .../<TAB>` completes, and the results stay short — `.../zz`, not
`../../zz`. Readline has no idea what the dots mean, so `_cd_complete` expands
them, lets the real completer work on a path it understands, then folds the
expansion back out of the candidates.

It layers rather than replaces. `_cd_complete_inner` holds whoever owned `cd`
completion beforehand — bash-completion's `_cd` on this box — and fzf, sourced
later (`bash_fzf.sh` sorts after `bash_cd_func.sh`), stashes our spec and calls
back into it for any word not ending in its `**` trigger. So the chain is
fzf → `_cd_complete` → `_cd`, and all three keep working. If nothing was
registered first, the shim falls back to plain `compgen -d`.

CDPATH hits are returned as bare names, not as `../..` paths, so the fold-back
is conditional on the prefix and leaves them untouched.

### The dot aliases

`..` through `.........` go up 1 to 8 levels. **N dots means N-1 levels up**,
which is the long-standing convention here:

```
..          up 1          ......      up 5
...         up 2          .......     up 6
....        up 3          ........    up 7
.....       up 4          .........   up 8
```

They are generated in a loop rather than written out, so the depth is one number
to change and the climbing itself stays in `cd_up` — which means they inherit
its stack push and its handling of names with spaces. Deeper than eight, use
`cd.. N`; the dots stop being countable by eye.

These moved here from `~/dotfiles/bash_aliases.sh`, where each was a separate
hardcoded `cd ../../..`. The old numeric twins `..3` `..4` `..5` `..6` were
dropped: `cd.. 3` does the same job, without their gap at 1–2 and without a
ceiling.

## How a target is resolved

In this order, which mirrors the builtin's:

1. **A directory that actually exists**, relative to the cwd.
2. **`$CDPATH`**, but only for a bare name — never for `/…`, `./…` or `../…`.
   An empty entry in the list means the cwd.
3. **`cdable_vars`** — a shell variable holding a path — **last**.

The ordering of rule 3 is load-bearing. Applied first, a stray shell variable
silently wins over a real directory of the same name:

```bash
other=/etc          # and /tmp/cdt/other also exists
cd other            # must land in /tmp/cdt/other, not /etc
```

When the landing directory is not the literal argument — meaning `$CDPATH` or a
`cdable_var` fired — the resolved path is printed, because teleporting silently
is the surprising part. It goes to **stderr**, so `cd x && pwd` in a subshell
stays clean.

## `CDPATH`

```
.      cwd, first, so the cwd always wins
$HOME  `cd dotfiles` from anywhere lands in ~/dotfiles
```

Site-specific roots are not hardcoded. `~/corp/corp_settings.sh` exports
`$CORP_CDPATH` (a colon-list) before this file is sourced, and it is appended
after the portable base. On a non-corp box the append is a no-op.

**It is deliberately not exported**, and `export -n` demotes any copy inherited
from a shell that ran an older version of this file. An exported `CDPATH` is a
well-known footgun: it reaches every child process, and the builtin `cd` prints
the directory it resolved whenever `CDPATH` was consulted. That silently doubles
the output of the commonest idiom in shell scripting:

```
$(cd some_dir && pwd)   ->   /home/you/some_dir
                             /home/you/some_dir
```

Both lines land in one variable, and every path built from it is wrong.

## `-L`, `-P`, `-e`, `-@`

`pushd` understands none of them, so they cannot simply be forwarded. The real
builtin resolves the final path inside a subshell — where its `cd` cannot
disturb our stack — and the answer is what gets pushed. `cd -P /x` therefore
lands on the physical path, as it should.

`-` and `-N` are stack references, not options, and are matched separately.

## Stack maintenance

After each `pushd`, anything past slot 11 is discarded and any older copy of the
directory you just entered is removed. So a directory appears at most once, and
the stack settles at slots `0..10` — where you are, plus the last 10 places you
were. `cd --` lists it with the indices `cd -N` takes.

## Related

- `~/dotfiles/utils/bash_z.sh` — frecency jumping, a different way to get
  somewhere you have been.
- `~/dotfiles/utils/bash_modern_tools.md` — the `ls` family you land in once you
  get there.
- `~/dotfiles/utils/bash_num.md` — the other spec'd library in this directory.
