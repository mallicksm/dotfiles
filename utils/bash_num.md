# `num` — desk calculator that answers in dec / hex / binary / ascii

Type an expression, get the value every way at once: decimal, hex, binary with
the nibbles color-banded, and — when it lands in the ASCII range — the character
it stands for. Built for staring at register fields and packet bytes, so bases
mix freely in one expression and the output always shows all of them.

## Location & wiring

- Library: `~/dotfiles/utils/bash_num.sh` (spec: this file).
- Sourced by `~/dotfiles/bash_functions.sh` in the alphabetical loop, after
  `~/dotfiles/utils/bash_first.sh`, which supplies `print`, `printne`,
  `print_sequence`, `error` and `has`.
- **Sourcing only defines functions — nothing runs at login.** The `python3`
  dependency below is paid when you type `num`, never at shell startup.

## Synopsis

```
num EXPR...     evaluate EXPR and print decimal / hex / binary / ascii
num             interactive prompt, Ctrl-D or 'q' to leave
num -t [FILTER] print the ascii table, optionally filtered
num -h          usage
```

All arguments are joined with spaces, so `num 0xff & 3` and `num '0xff & 3'`
are the same expression — but see [Quoting](#quoting), because the shell gets
to the string first.

## What it accepts

| Category  | Forms                                                                           |
| --------- | ------------------------------------------------------------------------------- |
| Literals  | `1234`  `3.14`  `0xdeadbeef`  `0b1101`  `0o17`  `2#1101`  `16#ff`  any `base#digits` for base 2–36 |
| Ascii     | a bare word is its characters (`a` → 97, `abc` → `0x616263`); `@` forces it (`@43` → the chars `'4','3'`) |
| Operators | `+ - * / // % **`  ·  `<< >>`  ·  `& \| ^ ~`  ·  `( )`                          |
| Functions | `sqrt exp log log2 log10 sin cos tan asin acos atan atan2 floor ceil round abs min max hypot gcd fact deg rad` |
| Constants | `pi`  `euler`  `tau`  `inf`                                                      |

## Division and floats

Division keeps **C and bash semantics on purpose**, so existing habits still
work:

| Expression | Result                 | Why                                               |
| ---------- | ---------------------- | ------------------------------------------------- |
| `7/2`      | `3`                    | both operands are integers → truncate toward zero |
| `-7/2`     | `-3`                   | truncation is toward zero, not toward `-inf`      |
| `7//2`     | `3`                    | explicit floor division                            |
| `2/2.1`    | `0.9523809523809523`   | a float is involved → real division                |
| `10.0/2`   | `5` (+ hex and binary) | float result that landed exactly on a whole number |

A result that is not a whole number prints the decimal value only — hex and
binary are meaningless for a fraction, so they are omitted rather than faked.

## Ascii, in both directions

### Typing characters in

A bare word is **its characters**, not a name, so there is nothing to remember:

```
num a           97
num A           65
num abc         6382179      = 0x616263
num a+1         98
```

Digits are the exception, because `num 43` has to stay the number 43. Prefix
with `@` to force the character reading:

```
num @43         13363        = 0x3433, the chars '4' and '3'
num @5          53
num @z-@a       25
```

`@` takes a run of `[0-9A-Za-z_]`, so `@+` is an error rather than a guess.
A leftover `@` is rejected outright instead of being silently ignored.

Only `pi`, `euler`, `tau` and `inf` are reserved, and function names are only
special when actually called — a bare `sqrt` is just four characters. **`e` is
the letter `e` (101)**; Euler's number is spelled `euler`.

### Reading characters out

A result whose bytes are all printable gets a fourth line, written in the same
`@` form you could type back in:

```
num 0x41        asc: @A
num 0x616263    asc: @abc
num 13363       asc: @43
```

When the characters are printable but not re-typable as a `@literal`, they come
back quoted instead — `num 0x412b` gives `asc: 'A+'`. A single byte that is one
of the 33 non-printing codes gets caret notation plus its mnemonic, which is the
half that matters when the number came out of a packet:

```
num 10          asc: ^J (LF)
num 0           asc: ^@ (NUL)
num 27          asc: ^[ (ESC)
num 127         asc: ^? (DEL)
num 32          asc: ' ' (SP)
```

### Browsing the table — `num -t`

`num -t` prints all 128 rows; a filter narrows it. There is no flag to say which
*kind* of filter you mean — it is inferred from what the argument looks like:

| You type        | Matched as        | Result                          |
| --------------- | ----------------- | ------------------------------- |
| `num -t`        | —                 | the whole table                 |
| `num -t 65`     | decimal code      | one row                         |
| `num -t 0x41`   | hex code          | one row                         |
| `num -t A`      | a single character| one row, **exact** — not a substring |
| `num -t bell`   | name              | code 7                          |
| `num -t start`  | name, substring   | `SOH` and `STX`                 |

The single-character case is exact on purpose. The retired `ascii` function
substring-matched its description column, so `ascii A` returned twenty-odd rows
— every entry whose name happened to contain an "a", like `acknowledge` and
`cancel`. `num -t A` returns the one row you asked for.

This absorbs **`utils/bash_ascii.sh`**, which has been removed. It was the only
thing that could dump the table or look a code up by name, and nothing else in
the repo referenced it. It also leaked `i`, `char`, `hex` and `arg` into the
calling shell, which `num -t` does not.

Note that a bare word is still *characters*, so `num bel` is `0x62656c`, not 7.
Use `num -t bel` to ask about the mnemonic.

### Where the names come from

`_NUM_CTRL` holds the non-printing codes as `MNEMONIC:description`, indexed by
code, and is the single source of truth for both `num -t` and the `asc:` line.
`SP` (32) lives in the array because it has nothing useful to print; `DEL` (127)
sits in `_NUM_DEL` because it is outside the run.

The line is simply omitted when there is nothing sensible to show: `num 128`,
`num -5`, `num 2/2.1`, anything wider than 8 bytes, and any multi-byte value
containing a non-printing byte such as `num 0x4100`.

The decode runs off the **hex** field rather than the decimal one. Splitting
bytes out of hex is trivial at any width, whereas python returns
arbitrary-precision integers and handing `fact(25)` to bash arithmetic would
overflow it. It also means the fallback back end gets the `asc:` line for free.

The label is `asc:` rather than `ascii:` to keep all four lines on one column.

## Negative numbers

Negatives have no natural unsigned form, so they print as **two's complement at
64 bits** (wider only if the value genuinely needs it), with the width called
out underneath:

```
num -5
dec: -5
hex: 0xFFFFFFFFFFFFFFFB
bin: 2#1111111111111111111111111111111111111111111111111111111111111011
     (two's complement, 64-bit)
```

## Quoting

The shell parses your command line **before** `num` is ever called, so three
characters never survive as you typed them:

| You type        | The shell does                                                             | `num` receives |
| --------------- | -------------------------------------------------------------------------- | -------------- |
| `num 2+3<<4`    | reads `<<4` as a heredoc and waits at its `> ` prompt for a delimiter line `4` | `2+3`          |
| `num 2+3>>4`    | appends stdout to a **file named `4`**                                       | `2+3`          |
| `num 8>>1`      | points fd 8 at a file named `1`                                              | nothing at all |
| `num 3*4`       | glob — expands if a file in `.` matches `3*4`                                | varies         |

At an interactive prompt you do not have to care — the
[readline guard](#the-readline-guard) quotes the line for you as you press
Enter. The rest of this section is what happens without it (in scripts, or with
`NUM_NO_READLINE=1`).

Quote it yourself:

```bash
num '0xab<<2'
```

…or run **bare `num`** and type at the prompt, where no shell parsing happens
at all and nothing needs quoting:

```
$ num
num> 0xab<<2
dec: 684
hex: 0x000002AC
bin: 2#001010101100
num> q
```

The prompt has readline editing and history. Blank lines are ignored; `q`,
`quit`, `exit` or Ctrl-D leaves.

### The readline guard

No shell function can prevent any of this: by the time a function or a `DEBUG`
trap runs, bash has already parsed the line — and for `<<` has already stopped to
read the heredoc body. **readline is the only layer that sees the text before the
parser**, so prevention has to be a keybinding.

`bash_num.sh` therefore binds Enter to `_num_quote_line`, which rewrites
`num 2+3<<4` into `num '2+3<<4'` before the line is accepted. The parser never
sees a heredoc, so there is no pause at all. It is deliberately timid:

- only lines already beginning with `num ` are touched — Enter is a plain
  `accept-line` for everything else you ever type
- already-quoted lines are left alone
- the raw text must evaluate cleanly first, so `num 0xff > saved.txt` still
  redirects
- it prints nothing, because output from a `bind -x` function corrupts the prompt

Both `\C-m` (the Enter key) and `\C-j` (pasted or piped newlines, which matters
here because `enable-bracketed-paste` is **off** in `~/dotfiles/initrc/inputrc`)
route through a private `\C-x\C-m` alias for `accept-line`, so the macro cannot
re-enter itself. The bindings are installed in the `emacs`, `vi-insert` **and**
`vi-command` keymaps, because `~/.bashrc` runs `set -o vi` and an emacs-only
bind would never fire at the prompt.

To disable: `NUM_NO_READLINE=1` before sourcing, or `bind '"\C-m": accept-line'`
in a running shell.

### Without the guard

In a script, or with the guard disabled, an unquoted `<<` still parks bash at its
continuation prompt. **Press Ctrl-D there, not Ctrl-C.** Ctrl-D closes the
heredoc, so `num` runs and reports what happened. Ctrl-C discards the whole line
before `num` runs — and an interrupted line never enters `history` either, so
there is nothing left for the recovery below to find. That asymmetry is why `>>`
used to look "fixed" while `<<` looked broken: `>>` never pauses, so its message
always appeared.

The continuation prompt itself is worth making legible — `continuation_prompt`
in `~/corp/starship.toml` now spells out that bash wants more input and how to
get out, instead of showing a bare faint dot.

But it is detectable afterwards. `history` still holds the line as typed, so
`num` recovers it, tells you which character the shell stole, and prints the
answer you actually meant rather than the answer to the truncated expression:

```
$ num 2+3<<4
> 4
x the shell read the < or > in "num 2+3<<4" as a redirection, not an operator
  quote it:  num '2+3<<4'   -- or run bare `num` and type it at the prompt
  note: bash created a file named '4' in /tmp
dec: 80
hex: 0x00000050
bin: 2#01010000
```

All of that goes to **stderr**, because in the `num 2+3>>4` case stdout *is* the
junk file. The junk file is reported but never deleted — it might not be ours.

A deliberate redirect still works, and is told apart by re-parsing the recovered
text: `2+3>>4` is a valid expression, so it was a mistake, whereas `num 0xff >
saved.txt` recovers as `0xff > saved.txt`, which isn't an expression `num`
accepts, so the redirection is left alone. Already-quoted input never trips it
either — the recovered text still has its quotes, which don't parse as a number.

## Back ends

| Back end          | When                | Capability                                                          |
| ----------------- | ------------------- | -------------------------------------------------------------------- |
| `_num_eval`       | `python3` on `PATH` | Everything in this document                                           |
| `_num_eval_bash`  | otherwise           | Integer-only bash arithmetic                                          |

The fallback exists so `num` stays usable on a box without `python3` instead of
erroring out. Both back ends emit the same one-line tab-separated record
(`INT`/`FLT`/`ERR` plus fields), which `_num_show` renders — that narrow
contract is what lets either side be swapped without touching the output code.
Because the `asc:` decode lives in the renderer, the fallback gets it too.

### When python3 is missing

The first `num` of the shell says so once, on stderr, and then gets out of the
way:

```
! num: python3 is not installed, so only integer arithmetic is available.
     works        + - * / % ** << >> & | ^ ~ ( )   on  123  0xff  0755  2#1101
     needs python floats (2/2.1), ascii (a, abc, @43), 0b1101,
                  sqrt/log/sin/..., and pi/euler/tau/inf
     install it, or run num on a box that has it, to get all of the above
```

It is said from `num` rather than from `_num_evaluate`, because that one runs
inside a command substitution and a "warn only once" flag set in a subshell dies
with it. stderr matters for the same reason it does in `_num_rescue`: the notice
must not land inside the record, nor in the file when you write
`num 0xff > saved.txt`.

Beyond the notice, the fallback **refuses what it cannot do rather than
guessing**, and names the specific reason:

```
num a        x names, ascii words and functions: that needs python3, which is not installed
num 2/2.1    x floating point: that needs python3, which is not installed
num @43      x @ character literals: that needs python3, which is not installed
num 0b1101   x 0b literals (bash does understand 2#1101): that needs python3, ...
```

Refusing matters most for the first one. Bash arithmetic resolves a bare word as
a *variable*, so without the check `num a` would quietly answer `0` — or, if the
shell happened to have `a=999` set, `999`. Hex and `base#digits` literals are
stripped before that test so `0xff` and `16#ff` are not mistaken for names.

A `python3` that exists but is broken (half-installed, bad `PYTHONHOME`) is
reported too, rather than surfacing as an empty record:

```
x python3 is installed but did not answer -- check: python3 -c "import ast, math"
```

### Why `python3`, and is it safe

`python3` understands every literal base, the whole bitwise operator set, `**`
and floats in a single pass, which is most of the convenience here for free.

It is **not** `eval()`. The expression is parsed to an AST and walked against an
explicit whitelist of operators, names and functions, so anything outside the
tables above is a clean error:

```
num '__import__("os").system("id")'
x unknown function
```

### The `#` hazard

`#` starts a comment in python, so `2#1101` would silently truncate to `2` — a
wrong answer, which is worse than an error. Based literals are therefore
rewritten to decimal before parsing, and any `#` still standing afterwards is
rejected rather than ignored.

## Related

- `print_sequence` in `~/dotfiles/utils/bash_first.sh` does the red/blue nibble
  banding on the hex and binary lines (hex grouped by 8, binary by 4).
- `~/dotfiles/scripts/fmt.md` — the other spec'd tool in this directory.
