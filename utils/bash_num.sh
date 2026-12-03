#!/usr/bin/env bash
# shellcheck shell=bash
#===============================================================================
# bash_num.sh -- `num`, a desk calculator that answers in dec / hex / binary.
#
# Spec: ~/dotfiles/utils/bash_num.md
#
# Public API:
#   num [EXPR...]   -- evaluate EXPR as decimal, hex, colored binary, and ascii
#   num             -- interactive prompt (no shell quoting to worry about)
#   num -t [FILTER] -- the ascii table (absorbed from the retired bash_ascii.sh)
#   num -h|--help   -- usage
#
# Design notes:
#   * Sourced, not executed. Nothing here runs at login -- sourcing only defines
#     functions -- so the python3 dependency below costs zero shell-startup time
#     and is only paid when you actually type `num`.
#   * Evaluation is done by python3 (see _num_eval) because it understands every
#     literal base (0x / 0b / 0o), the full bitwise operator set, ** and floats,
#     all in one pass. If python3 is absent we fall back to bash arithmetic
#     (_num_eval_bash), which is integer-only but keeps `num` usable everywhere.
#   * python3 does NOT see eval()/exec(). The expression is parsed to an AST and
#     walked against an explicit operator/function whitelist, so a stray
#     `num "__import__('os')"` is a clean error, not a shell compromise.
#   * Division keeps C/bash semantics on purpose: int / int truncates toward
#     zero (7/2 -> 3), and the result only goes floating point once a float is
#     actually involved (2/2.1 -> 0.9523809523809523).
#
# Depends on bash_first.sh for: print, printne, print_sequence, error, has.
#===============================================================================

#--- internals: evaluation -----------------------------------------------------
# All evaluators emit ONE tab-separated record on stdout, which _num_show parses:
#
#   INT <decimal> <hex> <binary> [note]   -- integral result
#   FLT <decimal>                         -- non-integral result
#   ERR <message>                         -- anything that went wrong
#
# Keeping the contract this narrow is what lets the python3 and bash back ends be
# swapped without the rendering code knowing which one ran.

# _num_eval EXPR : python3 back end. Full operator set, both bases, floats.
_num_eval() {
   python3 - "$1" <<'PY'
import ast, math, re, sys


# bash writes "2#1101" / "16#ff" for based literals, but '#' starts a comment in
# python -- left alone it would silently truncate the expression to "2". Rewrite
# those literals to plain decimal up front, then refuse any '#' still standing.
BASE_LIT = re.compile(r"\b([0-9]{1,2})#([0-9A-Za-z_]+)")

# "@43" means the CHARACTERS '4' and '3', not the number 43 -- the only way to
# ask for the ascii code of a digit, since a bare 43 is already a number.
CHAR_LIT = re.compile(r"@([0-9A-Za-z_]+)")


def pack(text):
    """Pack characters into one big-endian integer: "abc" -> 0x616263."""
    v = 0
    for ch in text:
        c = ord(ch)
        if c > 0x7F:
            raise ValueError("not an ascii character: " + ch)
        v = (v << 8) | c
    return v


def expand_chars(s):
    s = CHAR_LIT.sub(lambda m: str(pack(m.group(1))), s)
    if "@" in s:
        raise ValueError("stray '@' -- character literals look like @a or @43")
    return s


def expand_bases(s):
    def sub(m):
        base, digits = int(m.group(1)), m.group(2).replace("_", "")
        if not 2 <= base <= 36:
            raise ValueError("base must be 2..36: " + m.group(0))
        try:
            return str(int(digits, base))
        except ValueError:
            raise ValueError("bad digits for base {}: {}".format(base, m.group(0)))

    s = BASE_LIT.sub(sub, s)
    if "#" in s:
        raise ValueError("stray '#' -- based literals look like 2#1101 or 16#ff")
    return s


def _div(a, b):
    """Truncate toward zero for int/int (C and bash semantics); else true divide."""
    if isinstance(a, int) and isinstance(b, int):
        q = abs(a) // abs(b)
        return -q if (a < 0) != (b < 0) else q
    return a / b


def _mod(a, b):
    """Remainder matching _div, so (a/b)*b + a%b == a."""
    if isinstance(a, int) and isinstance(b, int):
        return a - _div(a, b) * b
    return math.fmod(a, b)


BINOP = {
    ast.Add: lambda a, b: a + b,
    ast.Sub: lambda a, b: a - b,
    ast.Mult: lambda a, b: a * b,
    ast.Div: _div,
    ast.FloorDiv: lambda a, b: a // b,
    ast.Mod: _mod,
    ast.Pow: lambda a, b: a ** b,
    ast.LShift: lambda a, b: a << b,
    ast.RShift: lambda a, b: a >> b,
    ast.BitAnd: lambda a, b: a & b,
    ast.BitOr: lambda a, b: a | b,
    ast.BitXor: lambda a, b: a ^ b,
}
UNOP = {
    ast.UAdd: lambda a: +a,
    ast.USub: lambda a: -a,
    ast.Invert: lambda a: ~a,
}
# `e` is deliberately NOT here: single letters belong to ASCII, so `e` is 101.
# Euler's number is spelled out instead.
NAMES = {"pi": math.pi, "euler": math.e, "tau": math.tau, "inf": math.inf}
FUNCS = {
    "abs": abs, "round": round, "min": min, "max": max,
    "sqrt": math.sqrt, "exp": math.exp,
    "log": math.log, "log2": math.log2, "log10": math.log10,
    "sin": math.sin, "cos": math.cos, "tan": math.tan,
    "asin": math.asin, "acos": math.acos, "atan": math.atan, "atan2": math.atan2,
    "floor": math.floor, "ceil": math.ceil, "hypot": math.hypot,
    "gcd": math.gcd, "fact": math.factorial,
    "deg": math.degrees, "rad": math.radians,
}

# python3 < 3.8 parses literals to ast.Num; 3.8+ uses ast.Constant. Support both.
NUM_NODE = getattr(ast, "Num", ())


def ev(n):
    if isinstance(n, ast.Expression):
        return ev(n.body)
    if NUM_NODE and isinstance(n, NUM_NODE):
        return n.n
    if isinstance(n, ast.Constant):
        if isinstance(n.value, bool) or not isinstance(n.value, (int, float)):
            raise ValueError("only numbers are allowed")
        return n.value
    if isinstance(n, ast.BinOp):
        op = BINOP.get(type(n.op))
        if op is None:
            raise ValueError("unsupported operator")
        return op(ev(n.left), ev(n.right))
    if isinstance(n, ast.UnaryOp):
        op = UNOP.get(type(n.op))
        if op is None:
            raise ValueError("unsupported operator")
        return op(ev(n.operand))
    if isinstance(n, ast.Name):
        # A bare word that is not a known constant is ascii: `a` is 97 and
        # `abc` is 0x616263. Function names only ever appear in Call nodes, so
        # they are not shadowed by this.
        return NAMES[n.id] if n.id in NAMES else pack(n.id)
    if isinstance(n, ast.Call):
        if not isinstance(n.func, ast.Name) or n.func.id not in FUNCS:
            raise ValueError("unknown function")
        if n.keywords:
            raise ValueError("keyword arguments are not allowed")
        return FUNCS[n.func.id](*[ev(a) for a in n.args])
    raise ValueError("unsupported expression")


def emit(*fields):
    sys.stdout.write("\t".join(str(f) for f in fields) + "\n")


def main():
    src = (sys.argv[1] if len(sys.argv) > 1 else "").strip()
    try:
        v = ev(ast.parse(expand_bases(expand_chars(src)), mode="eval"))
    except ZeroDivisionError:
        return emit("ERR", "division by zero")
    except SyntaxError:
        return emit("ERR", "cannot parse: " + src)
    except Exception as exc:
        return emit("ERR", str(exc) or exc.__class__.__name__)

    # A float that landed exactly on a whole number is worth showing in all three
    # bases (10.0/2 -> 5), so demote it to int before deciding how to render.
    if isinstance(v, float) and v.is_integer() and abs(v) < (1 << 63):
        v = int(v)

    if not isinstance(v, int):
        return emit("FLT", repr(v))

    if v >= 0:
        return emit("INT", v, format(v, "X"), format(v, "b"), "")

    # Negatives have no natural unsigned form; show two's complement at the
    # smallest power-of-two width that holds the value (64-bit like bash, unless
    # the value is genuinely bigger).
    width = 64
    while v < -(1 << (width - 1)):
        width *= 2
    u = v + (1 << width)
    emit("INT", v, format(u, "0{}X".format(width // 4)), format(u, "0{}b".format(width)),
         "two's complement, {}-bit".format(width))


main()
PY
}

# _num_no_python : one polite heads-up per shell that we are in reduced mode.
# Always on stderr -- it must never end up inside the record, nor in the file
# when someone writes `num 0xff > saved.txt`.
_num_no_python() {
   [[ -n ${_NUM_SAID_NO_PYTHON-} ]] && return 0
   _NUM_SAID_NO_PYTHON=1
   {
      warn "num: python3 is not installed, so only integer arithmetic is available."
      print "GRAY" "     works        + - * / % ** << >> & | ^ ~ ( )   on  123  0xff  0755  2#1101"
      print "GRAY" "     needs python floats (2/2.1), ascii (a, abc, @43), 0b1101,"
      print "GRAY" "                  sqrt/log/sin/..., and pi/euler/tau/inf"
      print "GRAY" "     install it, or run num on a box that has it, to get all of the above"
   } >&2
   return 0
}

# _num_eval_bash EXPR : fallback back end for boxes without python3.
# Integer-only. It refuses anything it cannot do RATHER than guessing, because
# bash arithmetic resolves a bare word as a variable -- `num a` would quietly
# answer 0 (unset), or worse, whatever $a happens to hold in the shell.
_num_eval_bash() {
   local expr="$1" probe v u i bin="" why=

   # Strip the literals that legitimately contain letters, so that whatever
   # letters remain really are names rather than 0xff / 16#ff digits.
   probe=$(sed -E 's/[0-9]{1,2}#[0-9A-Za-z_]+//g; s/0[xX][0-9A-Fa-f]+//g' <<< "$expr" 2>/dev/null)

   if [[ $expr == *0[bB][01]* ]]; then
      why="0b literals (bash does understand 2#1101)"
   elif [[ $probe == *[A-Za-z_]* ]]; then
      why="names, ascii words and functions"
   elif [[ $expr == *.* ]]; then
      why="floating point"
   elif [[ $expr == *@* ]]; then
      why="@ character literals"
   fi
   if [[ -n $why ]]; then
      printf 'ERR\t%s: that needs python3, which is not installed\n' "$why"
      return
   fi

   if ! v=$( { echo "$(( expr ))"; } 2>/dev/null ) || [[ -z $v ]]; then
      printf 'ERR\tcannot evaluate this with bash arithmetic alone: %s\n' "$expr"
      return
   fi

   if (( v >= 0 )); then
      u=$v
      while (( u > 0 )); do bin="$(( u & 1 ))$bin"; u=$(( u >> 1 )); done
      printf 'INT\t%s\t%X\t%s\t\n' "$v" "$v" "${bin:-0}"
   else
      # Arithmetic right shift sign-extends, so walking the 64 bit positions and
      # masking each one yields the two's complement pattern directly. bash's
      # printf %X already prints negatives as unsigned 64-bit.
      for (( i = 63; i >= 0; i-- )); do bin+="$(( (v >> i) & 1 ))"; done
      printf "INT\t%s\t%016X\t%s\ttwo's complement, 64-bit\n" "$v" "$v" "$bin"
   fi
}

#--- internals: the ascii table -------------------------------------------------
# One source of truth for the non-printing codes, as "MNEMONIC:description",
# indexed by code. Used both by the asc: line and by `num -t`. 32 (SP) is in
# here because it prints as nothing useful; 127 (DEL) sits outside the run.
_NUM_CTRL=(
   "NUL:null"                 "SOH:start of heading"    "STX:start of text"
   "ETX:end of text"          "EOT:end of transmission" "ENQ:enquiry"
   "ACK:acknowledge"          "BEL:bell"                "BS:backspace"
   "HT:horizontal tab"        "LF:line feed"            "VT:vertical tab"
   "FF:form feed"             "CR:carriage return"      "SO:shift out"
   "SI:shift in"              "DLE:data link escape"    "DC1:device control 1"
   "DC2:device control 2"     "DC3:device control 3"    "DC4:device control 4"
   "NAK:negative acknowledge" "SYN:synchronous idle"    "ETB:end of transmission block"
   "CAN:cancel"               "EM:end of medium"        "SUB:substitute"
   "ESC:escape"               "FS:file separator"       "GS:group separator"
   "RS:record separator"      "US:unit separator"       "SP:space"
)
_NUM_DEL="DEL:delete"

# _num_table [FILTER] : print the ascii table, optionally filtered.
# FILTER is matched by what it looks like rather than by a flag, so a decimal,
# a 0xNN, a single character and a name all just work:
#
#   num -t          the lot
#   num -t 65       by code      num -t 0x41   by code
#   num -t A        by character (exact -- not a substring, or every row with
#                                 an "a" in its description would match)
#   num -t bell     by name      num -t start  by name, substring
_num_table() {
   local filter="${1-}" mode=all want=-1 lc code hex chr mnem desc row hits=0

   if [[ -n $filter ]]; then
      if [[ $filter =~ ^[0-9]+$ ]]; then
         mode=code; want=$filter
      elif [[ $filter =~ ^0[xX][0-9A-Fa-f]+$ ]]; then
         mode=code; want=$(( filter ))
      elif (( ${#filter} == 1 )); then
         mode=code; printf -v want '%d' "'$filter"
      else
         mode=name; lc=${filter,,}
      fi
   fi

   print "WHITE" "  Dec   Hex   Char   Name"
   print "CYAN"  "  ----  ----  -----  -----------------------------"

   for (( code = 0; code <= 127; code++ )); do
      if (( code == 127 )); then
         mnem=${_NUM_DEL%%:*}; desc=${_NUM_DEL#*:}; chr='^?'
      elif (( code <= 32 )); then
         mnem=${_NUM_CTRL[code]%%:*}; desc=${_NUM_CTRL[code]#*:}
         if (( code == 32 )); then
            chr="' '"
         else
            printf -v chr "^\\$(printf '%03o' $(( code + 64 )))"
         fi
      else
         mnem=''; desc=''
         printf -v chr "\\$(printf '%03o' "$code")"
      fi

      case $mode in
         code) (( code == want )) || continue ;;
         name) [[ "${mnem,,} ${desc,,}" == *"$lc"* ]] || continue ;;
      esac

      hits=$(( hits + 1 ))
      printf -v row '  %-4d  0x%02X  %-5s  %s' "$code" "$code" "$chr" "${mnem:+$mnem  $desc}"
      [[ -n $mnem ]] && print "CYAN" "$row" || print "WHITE" "$row"
   done

   (( hits == 0 )) && warn "nothing in the ascii table matches '$filter'"
   return 0
}

#--- internals: rendering ------------------------------------------------------
# _num_ascii DEC : echo the ASCII rendering of DEC, or fail if it has none.
# Printable characters come back quoted; the 33 non-printing codes come back as
# caret notation plus their mnemonic, which is the useful part when you are
# staring at a byte out of a packet.
# Driven off the HEX string, not the decimal: splitting bytes out of hex is
# trivial at any width, whereas python can hand back integers far too large for
# bash arithmetic. Output is the @ form whenever the characters could be typed
# straight back in as a @literal, so `num 0x616263` answers `@abc`.
_num_ascii() {
   local hex="$1" i n code chr out="" tokenish=1

   [[ $hex =~ ^[0-9A-Fa-f]+$ ]] || return 1
   (( ${#hex} % 2 == 1 )) && hex="0$hex"
   n=$(( ${#hex} / 2 ))
   (( n == 0 || n > 8 )) && return 1

   # One byte gets the descriptive treatment, including the 33 non-printing
   # codes -- that is the case where the mnemonic is the whole point.
   if (( n == 1 )); then
      code=$(( 16#$hex ))
      (( code > 127 )) && return 1
      if (( code == 127 )); then
         printf '^? (DEL)'
      elif (( code < 32 )); then
         printf -v chr "\\$(printf '%03o' $(( code + 64 )))"   # caret is code+64
         printf '^%s (%s)' "$chr" "${_NUM_CTRL[code]%%:*}"
      elif (( code == 32 )); then
         printf "' ' (SP)"
      elif (( code == 39 )); then
         printf '"%s" (single quote)' "'"
      else
         printf -v chr "\\$(printf '%03o' "$code")"
         [[ $chr == [0-9A-Za-z_] ]] && printf '@%s' "$chr" || printf "'%s'" "$chr"
      fi
      return 0
   fi

   # Several bytes: only worth showing if every one of them is printable.
   for (( i = 0; i < n; i++ )); do
      code=$(( 16#${hex:i*2:2} ))
      (( code < 32 || code > 126 )) && return 1
      printf -v chr "\\$(printf '%03o' "$code")"
      [[ $chr == [0-9A-Za-z_] ]] || tokenish=0
      out+=$chr
   done

   (( tokenish )) && printf '@%s' "$out" || printf "'%s'" "$out"
}

# _num_show RECORD : turn one evaluator record into the colored output lines.
_num_show() {
   local kind dec hex bin note asc
   IFS=$'\t' read -r kind dec hex bin note <<< "$1"

   case "$kind" in
      INT)
         print   "WHITE"   "dec: $dec"
         printne "GREEN"   "hex: 0x"; print_sequence "$hex" 8
         printne "MAGENTA" "bin: 2#"; print_sequence "$bin" 4
         [[ $dec == -* ]] || { asc=$(_num_ascii "$hex") && print "CYAN" "asc: $asc"; }
         [[ -n $note ]] && print "GRAY" "     ($note)"
         ;;
      FLT)
         print   "WHITE"   "dec: $dec"
         ;;
      *)
         error "${dec:-num: something went wrong}"
         return 1
         ;;
   esac
   return 0
}

#--- internals: recovering from shell redirection -------------------------------
# The shell parses the command line before num is ever called, so the redirection
# characters never arrive as typed:
#
#   num 2+3<<4   heredoc -- bash blocks on PS2 waiting for a delimiter line `4`,
#                then calls num with just "2+3" and stdin on the heredoc body
#   num 2+3>>4   stdout is appended to a FILE named 4; num still sees only "2+3"
#   num 8>>1     fd 8 to a file named 1; num sees NO arguments at all
#
# None of that is interceptable -- it happens during parsing, before any trap or
# function runs -- but history still holds the line as typed. That is enough to
# explain what happened and, when the recovered text parses as a real expression,
# to answer the question that was actually asked.

# _num_as_typed : echo this invocation's argument text as originally typed.
# Fails (non-zero, no output) unless we are interactive, the line really was a
# plain `num ...`, and it contained a redirection character.
_num_as_typed() {
   local HISTTIMEFORMAT= line

   [[ $- == *i* ]] || return 1

   line=$(history 1 2>/dev/null) || return 1
   line=${line%%$'\n'*}                                            # heredoc body is on later lines
   [[ $line =~ ^[[:space:]]*[0-9]+[[:space:]]+(.*)$ ]] || return 1  # strip the history number
   line=${BASH_REMATCH[1]}

   [[ $line == num[[:space:]]* ]] || return 1                      # not a bare `num ...` call
   line=${line#num}
   line=${line#"${line%%[![:space:]]*}"}
   [[ $line == *[\<\>]* ]] || return 1                             # nothing was redirected

   printf '%s' "$line"
}

# _num_rescue : if the shell mangled this call, explain it and answer anyway.
# Returns 0 only when it handled the call, so num can stop there.
_num_rescue() {
   local typed record

   typed=$(_num_as_typed) || return 1

   # If the recovered text is not a valid expression then the redirection was
   # deliberate (`num 0xff > /tmp/out`), so stay out of the way.
   record=$(_num_evaluate "$typed")
   [[ $record == ERR* ]] && return 1

   # Everything goes to stderr: with `num 2+3>>4` stdout IS the junk file.
   {
      error "the shell read the < or > in \"num $typed\" as a redirection, not an operator"
      print "YELLOW" "  quote it:  num '$typed'   -- or run bare \`num\` and type it at the prompt"
      # A `>` redirection already created its target before we ran; say so, since
      # an unexpected file named `4` is easy to miss. Deleting it is not our call.
      if [[ $typed =~ \>+[[:space:]]*([^[:space:]\<\>]+)[[:space:]]*$ ]]; then
         print "YELLOW" "  note: bash created a file named '${BASH_REMATCH[1]}' in $PWD"
      fi
      _num_show "$record"
   } >&2
   return 0
}

#--- optional: readline guard on Enter ------------------------------------------
# _num_rescue above explains the damage AFTER the fact, which is the best a shell
# function can do -- by the time any function runs, bash has already parsed (and
# for `<<`, already blocked on) the line. readline is the only layer that sees
# the text BEFORE the parser, so the pause can only be prevented from a keybind.
#
# The guard rewrites `num 2+3<<4` into `num '2+3<<4'` at the moment Enter is
# pressed, so the parser never sees a heredoc at all. It is deliberately timid:
#
#   * only lines that already begin with `num ` are touched, so Enter is a plain
#     accept-line for literally everything else you ever type
#   * already-quoted lines are left alone
#   * the raw text must evaluate cleanly first, so a deliberate redirection like
#     `num 0xff > saved.txt` still redirects
#   * it prints nothing -- output from a bind -x function corrupts the prompt
#
# Set NUM_NO_READLINE=1 before sourcing to skip the whole thing. To drop it from
# a running shell: bind '"\C-m": accept-line'
_num_quote_line() {
   local prefix body record

   [[ $READLINE_LINE =~ ^([[:space:]]*num[[:space:]]+)(.*)$ ]] || return 0
   prefix=${BASH_REMATCH[1]}
   body=${BASH_REMATCH[2]}

   [[ $body == *[\'\"]* ]] && return 0            # already quoted; hands off
   [[ $body == *[\<\>\*\&\|\;\(\)]* ]] || return 0 # nothing the shell would eat

   record=$(_num_evaluate "$body" 2>/dev/null)
   [[ $record == ERR* ]] && return 0              # a real redirection, not a typo

   READLINE_LINE="$prefix'$body'"
   READLINE_POINT=${#READLINE_LINE}
}

# Installed in all three keymaps: ~/.bashrc runs `set -o vi`, so the prompt is
# normally in vi-insert and an emacs-only bind would never fire.
# Both Enter keys are covered: a terminal sends \C-m, but \C-j accepts a line
# too and is what arrives from pasted or piped text. They are routed through a
# private \C-x\C-m alias for accept-line rather than through each other, so the
# macro cannot re-enter itself.
if [[ $- == *i* && -z ${NUM_NO_READLINE-} ]]; then
   for _num_km in emacs vi-insert vi-command; do
      bind -m "$_num_km" -x '"\C-x\C-n": _num_quote_line' 2>/dev/null
      bind -m "$_num_km" '"\C-x\C-m": accept-line' 2>/dev/null
      bind -m "$_num_km" '"\C-m": "\C-x\C-n\C-x\C-m"' 2>/dev/null
      bind -m "$_num_km" '"\C-j": "\C-x\C-n\C-x\C-m"' 2>/dev/null
   done
   unset _num_km
fi

#--- internals: help -----------------------------------------------------------
_num_usage() {
   cat <<'EOF'
Usage:
   num EXPR     evaluate EXPR as decimal, hex, binary (+ ascii when printable)
   num          interactive prompt -- no quoting needed, Ctrl-D or 'q' to leave
   num -t [X]   ascii table; X filters by code (65, 0x41), character (A)
                or name (bell, start). Replaces the old `ascii` function.
   num -h       this message

Input bases   1234    0xdeadbeef   0b1101   2#1101   0o17   3.14
Ascii         a -> 97     abc -> 0x616263     @43 -> the chars '4','3'
              a bare word is its characters; @ forces it, so @43 is not 43
Operators     + - * / // % **   << >>   & | ^ ~   ( )
Functions     sqrt exp log log2 log10 sin cos tan asin acos atan atan2
              floor ceil round abs min max hypot gcd fact deg rad
Constants     pi  euler  tau  inf      (euler, because `e` is the letter e)

Division follows C: 7/2 is 3, and you only get a float once one is involved,
so 2/2.1 is 0.9523809523809523.

Quoting: the shell eats  << >> * & | ; ( )  before num ever sees them. At an
interactive prompt a readline guard rewrites `num 2+3<<4` into `num '2+3<<4'`
when you press Enter, so you can just type it. In a script there is no readline,
so quote it yourself -- num '2+3<<4' -- or pipe it into bare `num`.

With the guard off (NUM_NO_READLINE=1) an unquoted << parks bash at its
continuation prompt. Press Ctrl-D, not Ctrl-C: Ctrl-D closes the heredoc so num
runs, reports what the shell ate and still prints the right answer, while Ctrl-C
discards the line before num ever runs.
EOF
}

#--- public: num ---------------------------------------------------------------
num() {
   local expr line

   case "${1-}" in
      -h | --help | help)
         _num_usage
         return 0
         ;;
      -t | --table | table)
         shift
         _num_table "${1-}"
         return 0
         ;;
   esac

   # Said from here, not from _num_evaluate: that one runs inside a command
   # substitution, so a "only warn once" flag set there dies with the subshell.
   has python3 || _num_no_python

   # Checked before the no-args branch below, because `num 8>>1` consumes the
   # whole expression into a redirection and reaches us with nothing at all.
   _num_rescue && return 1

   # No arguments -> interactive prompt. This is the only way to type `0xab<<2`
   # or `3*4` literally, because the shell would otherwise read << as a heredoc
   # and * as a glob long before num is called.
   if (( $# == 0 )); then
      while IFS= read -r -e -p "num> " line; do
         [[ -z ${line//[[:space:]]/} ]] && continue
         [[ $line == q || $line == quit || $line == exit ]] && break
         _num_show "$(_num_evaluate "$line")"
      done
      return 0
   fi

   expr="$*"
   _num_show "$(_num_evaluate "$expr")"
}

# _num_evaluate EXPR : pick a back end. Split out so the prompt loop and the
# one-shot path cannot drift apart.
_num_evaluate() {
   local record

   if ! has python3; then
      _num_eval_bash "$1"
      return
   fi

   # python3 exists but could still be broken (half-installed, bad PYTHONHOME).
   # Say so plainly instead of letting _num_show report an empty record.
   record=$(_num_eval "$1")
   if [[ -z $record ]]; then
      printf 'ERR\tpython3 is installed but did not answer -- check: python3 -c "import ast, math"\n'
      return
   fi
   printf '%s\n' "$record"
}
