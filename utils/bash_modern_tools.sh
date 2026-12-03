#!/usr/bin/env bash
# shellcheck shell=bash
#===============================================================================
# bash_modern_tools.sh -- Rust/Python replacements for the classic file tools,
# each degrading to the coreutils original when the modern tool is not present.
#
# Spec: ~/dotfiles/utils/bash_modern_tools.md
#
# Public API:
#   cat  [FILE...]    -- bat, else cat
#   ls   [OPT...] [PATH...] -- eza size+icon grid; ls flags translated, see below
#   tree [OPT...] [PATH...] -- eza tree, else real tree; depth 4, build dirs hid
#   du   [ARG...]     -- ncdu only when bare and interactive, else du
#   df   [ARG...]     -- pydf only when bare and interactive, else df -h --total
#
# These shadow real commands, so every body goes through `command` to avoid
# recursing into itself. They are functions rather than aliases, which means
# scripts do NOT inherit them -- a script running `du -sh x` always gets the
# coreutils one. Only interactive typing sees the modern tool.
#
# Depends on bash_first.sh for: has.
# Depends on ucol.sh for: LS_COLORS / EZA_COLORS.
#===============================================================================

#--- colors --------------------------------------------------------------------
# A source-time dependency, so it is pulled in by explicit path rather than left
# to the alphabetical sweep in bash_functions.sh. Guarded: a machine without it
# just gets default colors instead of an error on every login.
[[ -f "$HOME/dotfiles/utils/ucol.sh" ]] && source "$HOME/dotfiles/utils/ucol.sh"

# ucol.sh still exports the pre-rename EXA_COLORS. eza reads EZA_COLORS and
# keeps the old name only as a compatibility shim, so mirror it forward.
[[ -n ${EXA_COLORS:-} && -z ${EZA_COLORS:-} ]] && export EZA_COLORS="$EXA_COLORS"

#--- internals -----------------------------------------------------------------
# An alias of the same name would be expanded at parse time and win over the
# function, so the definitions below would never be reached. Clear them first.
unalias ls cat tree du df 2>/dev/null

# _mt_bare : true when called with no arguments on a real terminal. The gate for
# handing control to a full-screen TUI -- see the du/df note below.
_mt_bare() {
   (( $# == 0 )) && [[ -t 0 && -t 1 ]]
}

#--- cat -----------------------------------------------------------------------
# Safe to shadow unconditionally: bat detects a non-terminal stdout and drops
# its decorations, so `cat f | grep x` and `cat f > g` behave like plain cat.
cat() {
   if has bat; then
      command bat "$@"
   else
      command cat "$@"
   fi
}

#--- ls family -----------------------------------------------------------------
# `ls` is the only name here. Everything that could be spelled as an ls
# invocation was removed rather than kept as a second way to say the same
# thing: ll (`ls -l`), la (`ls -la`), l (`ls`), and lsd (`ls -ldtr */`).
#
# lsd held out longest on the grounds that ls has no directories-only switch.
# It does not need one -- `-d` is a recursion switch acting on the OPERANDS,
# and the shell does the type filtering, since `*/` matches only directories.
#
# KNOWN COST of routing ls through eza: eza stamps every timestamp with the UTC
# offset in force RIGHT NOW rather than the one in force when the file was
# written. Right now (December, PST) a 10:36 PDT file reads 09:36, and
# --time-style=full-iso labels it -0800. Setting TZ does not help, and the
# error flips sign with the season -- come summer it is winter files that read
# an hour late. Confirmed on eza 0.23.4 and 0.23.5; see the spec for the proof,
# and upstream issue #653, open since 2023, for why no setting fixes it.
#
# So `ls -l` times are off by an hour for roughly eight months of the year.
# This is a documented cost, not a design constraint -- it is not why anything
# here picked one backend over the other. When the exact mtime actually
# matters, reach for `command ls -l` or `stat`.

# _mt_ls_coreutils ARGS... : the real ls, dressed the way the old `ll` was.
#
# Reached two ways: no eza on the box at all, and the fail-closed branch below.
# Either way a long listing should look the same, so the dressing lives here
# rather than in one of them.
#
# What it adds to a -l listing: -F classify, -h human sizes, ISO stamps with
# the year, and -tr for oldest-first. Each one is withheld if the caller asked
# for something of their own -- appending -tr after an explicit -S would
# silently override the sort, since ls lets the last sort flag win.
_mt_ls_coreutils() {
   local -a opts=()
   local arg long=0 sorted=0 styled=0 slashed=0 opts_done=0

   for arg in "$@"; do
      if (( opts_done )); then
         [[ $arg == */ ]] && slashed=1
         continue
      fi
      case $arg in
         --)                           opts_done=1 ;;
         --sort=*)                     sorted=1 ;;
         --time-style=* | --full-time) styled=1 ;;
         --*)                          ;;
         -*)
            [[ $arg == *l* ]]        && long=1
            [[ $arg == *[tSUXrf]* ]] && sorted=1
            ;;
         */)                           slashed=1 ;;
      esac
   done

   if (( long )); then
      opts=(-h)
      # -F only when no operand already ends in a slash. `ls -F dir/` prints
      # `dir//`, so the idiomatic `ls -ldtr */` would come out doubled.
      (( slashed )) || opts+=(-F)
      (( styled ))  || opts+=(--time-style=long-iso)
      (( sorted ))  || opts+=(-tr)
   elif (( $# == 0 )); then
      opts=(-Fs)                             # bare call keeps the block-size look
   fi

   command ls --color=auto "${opts[@]}" "$@"
}

# ls itself, translated onto eza. A bare `ls` gets eza's grid-details look --
# --long for the size column, --grid to keep the compact multi-column layout --
# so you get the size that `ls -s` gives you AND the icon, side by side.
#
# Flags are TRANSLATED, not forwarded, because the two tools disagree on what
# the same letter means: ls -h is human-readable while eza -h is --header,
# ls -t sorts by mtime while eza -t is --time <FIELD>, ls -S sorts by size while
# eza -S is --blocksize. Forwarding `ls -ltr` verbatim makes eza exit with
# "invalid value 'r' for '--time <FIELD>'".
#
# The translation is FAIL-CLOSED. Any flag not in the table below -- including
# every long option, and the genuinely conflicting -g -G -L -H -T -o -b -B -D -f
# -- hands the original argv to the real ls untouched. Guessing at those would
# silently produce a wrong answer, which is worse than not translating.
#
# Caveat worth remembering: `ls -l` renders through eza, so its timestamps
# carry the DST error described above. When the exact mtime matters, reach for
# `command ls -l` or `stat`, both of which bypass this function entirely.
ls() {
   local -a orig=("$@") eza=() paths=()
   local arg ch i sort='' reverse=0 flip=0 layout=grid colored=0

   if ! has eza; then
      _mt_ls_coreutils "$@"
      return
   fi

   while (( $# )); do
      arg=$1
      case $arg in
         --)                    shift; paths+=("$@"); break ;;
         --color=* | --colour=*) eza+=( "--color=${arg#*=}" ); colored=1 ;;
         --*)                   _mt_ls_coreutils "${orig[@]}"; return ;;
         -)                     paths+=("$arg") ;;
         -*)
            # Clusters like -ltr have to be taken letter by letter.
            for (( i = 1; i < ${#arg}; i++ )); do
               ch=${arg:i:1}
               case $ch in
                  l) eza+=(--long); layout=long ;;
                  1) eza+=(--oneline); layout=oneline ;;
                  a) eza+=(--all) ;;
                  A) eza+=(--almost-all) ;;
                  R) eza+=(--recurse) ;;
                  i) eza+=(--inode) ;;
                  d) eza+=(--treat-dirs-as-files) ;;
                  x) eza+=(--across) ;;
                  F) eza+=(--classify) ;;
                  n) eza+=(--numeric) ;;
                  u) eza+=(--accessed) ;;
                  s) eza+=(--blocksize) ;;     # eza's own -s is --sort
                  h) : ;;                      # eza is human-readable already
                  r) reverse=1 ;;
                  t) sort=modified; flip=1 ;;  # eza sorts oldest-first
                  S) sort=size;     flip=1 ;;  # eza sorts smallest-first
                  X) sort=extension ;;
                  U) sort=none ;;
                  *) _mt_ls_coreutils "${orig[@]}"; return ;;
               esac
            done
            ;;
         *) paths+=("$arg") ;;
      esac
      shift
   done

   # ls and eza disagree on default direction for -t and -S, so those imply a
   # reverse -- which an explicit -r then cancels rather than repeats.
   if [[ -n $sort ]]; then
      eza+=( "--sort=$sort" )
      (( flip )) && reverse=$(( reverse ^ 1 ))
   else
      # No sort asked for: keep the by-extension, dirs-first order.
      eza+=(--sort=extension --group-directories-first)
   fi
   (( reverse )) && eza+=(--reverse)

   # The size+icon grid only makes sense when the caller has not already chosen
   # a layout of their own.
   if [[ $layout == grid ]]; then
      eza+=(--long --grid --no-time --no-user --no-permissions --classify)
   fi
   eza+=(--icons)
   (( colored )) || eza+=(--color=always)     # never override an explicit --color

   # eza given no operand prints the directory on a terminal but NOTHING
   # through a pipe, so `ls | grep x` would come back silently empty.
   (( ${#paths[@]} )) || paths=(.)

   command eza "${eza[@]}" -- "${paths[@]}"
}

#--- tree ----------------------------------------------------------------------
# A recursive, indented view is the other thing ls genuinely cannot do, so it
# earns a name -- but the name is `tree`, not a second invented one. eza grows a
# tree with --tree, and for the flags that matter it already agrees with tree:
# -L is depth and -I is an ignore glob in both. Only -d disagrees (tree means
# "directories only", eza means "treat directories as files"), so that one is
# translated and everything else falls back to the real tree.
_mt_tree_real() {
   # One -I holding both patterns, not two -I flags: tree keeps only the last
   # -I it is given, so `-I a -I b` silently ignores just b. Same for -L, which
   # is why the defaults go first -- a later -L from the caller wins.
   command tree -C -I '__pycache__|obj_dir' -L 4 "$@"
}

tree() {
   local -a orig=("$@") opts=() paths=()
   local leveled=0 ignored=0

   if ! has eza; then
      _mt_tree_real "$@"
      return
   fi

   while (( $# )); do
      case $1 in
         --) shift; paths+=("$@"); break ;;
         -L) opts+=(--level "$2");       leveled=1; shift ;;
         -I) opts+=(--ignore-glob "$2"); ignored=1; shift ;;
         -a) opts+=(--all) ;;
         -d) opts+=(--only-dirs) ;;
         -C) : ;;                        # colour is forced on below anyway
         -*) _mt_tree_real "${orig[@]}"; return ;;
         *)  paths+=("$1") ;;
      esac
      shift
   done

   (( leveled )) || opts+=(--level 4)
   (( ignored )) || opts+=(--ignore-glob '__pycache__|obj_dir')
   (( ${#paths[@]} )) || paths=(.)

   command eza --tree --icons --color=always "${opts[@]}" -- "${paths[@]}"
}

#--- du / df -------------------------------------------------------------------
# ncdu and pydf are full-screen interactive programs that speak a different flag
# vocabulary than du/df. Shadowing them outright turns `du -sh *` into
# `ncdu -sh *` and hands `du | sort -n` a TUI instead of text.
#
# So the modern tool is reached ONLY by the bare interactive call -- the "what
# is eating this disk" case it is actually good at. Anything with arguments, and
# anything in a pipe or a script, gets the real tool untouched.
du() {
   if _mt_bare "$@" && has ncdu; then
      command ncdu
   else
      command du "$@"
   fi
}

df() {
   if _mt_bare "$@" && has pydf; then
      command pydf
   else
      command df -h --total "$@"
   fi
}

# vim: ts=3 sts=3 sw=3 et
