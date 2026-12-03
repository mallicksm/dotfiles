#!/usr/bin/env bash
# shellcheck shell=bash
#===============================================================================
# bash_cd_func.sh -- `cd` with a directory stack, plus `cd..` to walk upwards.
#
# Spec: ~/dotfiles/utils/bash_cd_func.md
#
# Public API:
#   cd [-LPe@] [DIR]  -- change directory, remembering where you came from
#   cd                -- $HOME
#   cd -              -- previous directory
#   cd -N             -- the Nth entry of the directory stack
#   cd --             -- list the stack
#   cd ... / cd ..../x-- a leading run of dots means that many levels up
#   cd.. [N|NAME]     -- up N levels, or to the nearest ancestor named NAME
#   cd_func [...]     -- back-compat name for cd
#
# Why wrap cd at all: the builtin REPLACES the top of the directory stack, so
# plain `cd` leaves no trail (`pushd /tmp; cd /etc; dirs` shows only /etc).
# Navigating with pushd instead keeps slot 0 plus the last 10, which is what
# makes `cd -N` and `cd --` worth having.
#
# Depends on bash_first.sh for: error.
#===============================================================================

#--- CDPATH --------------------------------------------------------------------
# Directories that `cd` searches when given a bare relative name. Order matters
# -- bash stops at the first match, so `.` is first and the cwd always wins.
#   .      -> cwd
#   $HOME  -> `cd dotfiles` from anywhere lands in ~/dotfiles
#
# Site-specific roots (EDA workspaces) are NOT hardcoded here. They live in
# ~/corp/corp_settings.sh, which exports $CORP_CDPATH (a colon-list) BEFORE this
# file is sourced, and we append it after the portable base. Unset on non-corp
# boxes, where the append is a no-op and dotfiles stays portable.
#
# Deliberately NOT exported. An exported CDPATH reaches every child process, and
# the builtin cd PRINTS the directory it resolved whenever CDPATH was consulted
# -- which silently doubles the output of the commonest idiom in shell
# scripting, `$(cd "$dir" && pwd)`. `export -n` also demotes a copy inherited
# from a shell that ran the older version of this file.
CDPATH=".:$HOME"
[[ -n ${CORP_CDPATH:-} ]] && CDPATH+=":$CORP_CDPATH"
export -n CDPATH 2>/dev/null

#--- internals -----------------------------------------------------------------
# _cd_dots TARGET : rewrite a leading run of three or more dots into the ../..
# chain it stands for, echoing TARGET untouched if it does not start with one.
# N dots means N-1 levels up, matching the `...` aliases further down:
#   ...       -> ../..
#   ..../src  -> ../../../src
# Only the FIRST path component is considered, because that is where the idiom
# reads naturally; `../...` stays literal. Two dots are left alone -- that is a
# real directory entry and the builtin already knows what to do with it.
_cd_dots() {
   local target="$1" lead rest n up=''

   lead=${target%%/*}
   [[ $lead =~ ^\.\.\.+$ ]] || { printf '%s' "$target"; return 0; }

   rest=${target#"$lead"}
   for (( n = 1; n < ${#lead}; n++ )); do up+='../'; done
   printf '%s' "${up%/}$rest"
}

# _cd_resolve TARGET : echo the directory TARGET names, or fail with no output.
# The precedence mirrors the builtin's, which matters most for the third rule:
#   1. a directory that actually exists
#   2. $CDPATH, but only for a bare name -- never for /, ./ or ../
#   3. cdable_vars (a shell variable holding a path) LAST, so that a real
#      directory is never shadowed by a stray variable of the same name
_cd_resolve() {
   local target="$1" entry candidate
   local -a search

   [[ -d $target ]] && { printf '%s' "$target"; return 0; }

   case $target in
      /* | ./* | ../*) ;;
      *)
         IFS=: read -ra search <<< "$CDPATH"
         for entry in "${search[@]}"; do
            candidate="${entry:-.}/$target"       # an empty entry means cwd
            if [[ -d $candidate ]]; then
               printf '%s' "$candidate"
               return 0
            fi
         done
         ;;
   esac

   if [[ $target =~ ^[A-Za-z_][A-Za-z_0-9]*$ ]] && [[ -d ${!target-} ]]; then
      printf '%s' "${!target}"
      return 0
   fi

   return 1
}

# _cd_remember : cap the stack at slots 0..10 and drop any older copy of where
# we now are. Called after the pushd, so slot 0 is already the new directory.
_cd_remember() {
   local here entry i

   builtin popd -n +11 >/dev/null 2>&1           # discard anything past slot 11
   here=$(pwd)

   for (( i = 1; i <= 10; i++ )); do
      entry=$(builtin dirs +$i 2>/dev/null) || break
      # shellcheck disable=SC2088   # matching a literal ~ printed by `dirs`
      [[ $entry == '~'* ]] && entry="$HOME${entry#\~}"
      if [[ $entry == "$here" ]]; then
         builtin popd -n +$i >/dev/null 2>&1
         i=$(( i - 1 ))                          # the stack shifted under us
      fi
   done
   return 0
}

#--- public: cd ----------------------------------------------------------------
cd() {
   local -a opts=()
   local target resolved index

   # Collect the real cd options. `-` and `-N` are stack references rather than
   # options, and neither matches this pattern.
   while [[ ${1-} =~ ^-[LPe@]+$ ]]; do
      opts+=("$1")
      shift
   done

   # `cd --` lists the stack. This deliberately shadows the POSIX "end of
   # options" meaning of -- : it is the long-standing local idiom.
   if [[ ${1-} == -- ]]; then
      builtin dirs -v
      return 0
   fi

   target=${1-}
   [[ -z $target ]] && target=$HOME

   if [[ $target == - || $target =~ ^-[0-9]+$ ]]; then
      index=${target#-}
      [[ -z $index ]] && index=1
      if ! target=$(builtin dirs +"$index" 2>/dev/null); then
         error "cd: no directory stack entry $index -- try: cd --"
         return 1
      fi
   fi

   # shellcheck disable=SC2088   # matching a literal ~ the user typed, not expanding one
   [[ $target == '~' || $target == '~/'* ]] && target="$HOME${target#\~}"

   # Expanded here rather than in _cd_resolve so that the rewrite is invisible:
   # the stderr note below compares against the expanded target and stays quiet.
   # Guarded by -d so a directory genuinely named `...` is never shadowed.
   [[ -d $target ]] || target=$(_cd_dots "$target")

   if ! resolved=$(_cd_resolve "$target"); then
      error "cd: $target: No such file or directory"
      return 1
   fi

   # Landing somewhere other than the literal argument means CDPATH or a
   # cdable_var fired; silently teleporting is the surprising part, so say so.
   # On stderr, so that `cd x && pwd` in a subshell stays clean.
   [[ $resolved == "$target" ]] || printf '%s\n' "$resolved" >&2

   # pushd understands none of -L/-P/-e/-@, so let the real builtin resolve the
   # final path inside a subshell (where its cd cannot disturb our stack) and
   # push the answer.
   if (( ${#opts[@]} > 0 )); then
      if ! resolved=$(builtin cd "${opts[@]}" -- "$resolved" >/dev/null 2>&1 && pwd); then
         error "cd: $target: cannot resolve with ${opts[*]}"
         return 1
      fi
   fi

   [[ $resolved == -* ]] && resolved="./$resolved"   # a dir literally named -x
   builtin pushd "$resolved" >/dev/null || return 1
   _cd_remember
}

# The previous version of this file exposed cd_func as the implementation and cd
# as a wrapper. Kept so anything that learned the old name still works.
cd_func() { cd "$@"; }

#--- public: cd.. --------------------------------------------------------------
# Named cd_up because a function cannot be called `cd..`; the alias below is the
# name actually typed.
#   cd.. 3      up three levels (0 stays put)
#   cd.. deep   up to the nearest ancestor whose name starts with "deep"
cd_up() {
   local arg="${1-1}" up="" probe i

   if [[ $arg =~ ^[0-9]+$ ]]; then
      (( arg == 0 )) && return 0
      for (( i = 0; i < arg; i++ )); do up+="../"; done
      cd "$up"
      return
   fi

   # Walk up deepest-first, so the nearest match wins. Starts at the PARENT:
   # this command only ever goes up, and otherwise `cd.. deep` from .../deeper
   # would match "deeper" and stay put. The pattern is "$arg"* -- arg is quoted,
   # so a dot or a star in a directory name stays literal, which the old
   # sed-based version got wrong.
   probe=${PWD%/*}
   while [[ -n $probe && $probe != / ]]; do
      if [[ ${probe##*/} == "$arg"* ]]; then
         cd "$probe"
         return
      fi
      probe=${probe%/*}
   done

   error "cd..: no ancestor of $PWD starts with '$arg'"
   return 1
}
alias 'cd..'='cd_up'

#--- completion ----------------------------------------------------------------
# Readline has never heard of the dot shorthand, so `cd .../<TAB>` goes looking
# for a literal directory named "..." and finds nothing. The fix is a shim that
# expands the dots, hands the real completer a path it understands, then folds
# the expansion back out of the answers so the line keeps the short form.
#
# _cd_complete_inner is whoever owned `cd` completion before us (bash-completion
# usually), captured below. We do NOT capture fzf: it is sourced after this file
# -- alphabetically bash_fzf.sh follows bash_cd_func.sh -- and it stashes the
# spec it finds and calls back into it for any word not ending in its `**`
# trigger. So registering here lands us underneath fzf rather than on top of it.
_cd_complete_inner=''

_cd_complete() {
   local cur lead chain expanded i

   cur=${COMP_WORDS[COMP_CWORD]-}
   lead=${cur%%/*}
   COMPREPLY=()

   if [[ $lead =~ ^\.\.\.+$ ]] && [[ ! -d $lead ]]; then
      chain=$(_cd_dots "$lead")
      expanded=$(_cd_dots "$cur")
      # Patch every view of the word: COMP_WORDS is what bash-completion reads,
      # COMP_LINE/COMP_POINT what the occasional completer prefers.
      COMP_WORDS[COMP_CWORD]=$expanded
      COMP_LINE="${COMP_LINE%"$cur"}$expanded"
      COMP_POINT=$(( COMP_POINT - ${#cur} + ${#expanded} ))
   fi

   if [[ -n $_cd_complete_inner ]] && declare -F "$_cd_complete_inner" >/dev/null; then
      "$_cd_complete_inner" "$@"
   else
      local IFS=$'\n'
      COMPREPLY=( $(compgen -d -S / -- "${COMP_WORDS[COMP_CWORD]}") )
   fi

   # Shorten the results back down. Guarded on the prefix because a completer
   # may also return CDPATH hits, which are bare names and must be left alone.
   if [[ -n $chain ]]; then
      for i in "${!COMPREPLY[@]}"; do
         [[ ${COMPREPLY[i]} == "$chain"* ]] && COMPREPLY[i]="$lead${COMPREPLY[i]#"$chain"}"
      done
   fi
}

if [[ $- == *i* ]]; then
   # Re-sourcing this file must not make us our own inner completer.
   if [[ $(complete -p cd 2>/dev/null) =~ -F[[:space:]]+([^[:space:]]+) ]] \
      && [[ ${BASH_REMATCH[1]} != _cd_complete ]]; then
      _cd_complete_inner=${BASH_REMATCH[1]}
   fi
   complete -o nospace -F _cd_complete cd cd_func
fi

# `..` `...` `....` ... up to nine dots. N dots means N-1 levels up, which is
# the long-standing convention here. Generated rather than written out, so the
# depth is one number to change and the climbing itself stays in cd_up -- which
# also means these inherit its stack push and its handling of spaces.
# Deeper than this, use `cd.. N`; the dots stop being countable by eye.
_cd_alias='..'
for _cd_n in 1 2 3 4 5 6 7 8; do
   # shellcheck disable=SC2139   # expand now: cd_up N must be baked in per alias
   alias "$_cd_alias"="cd_up $_cd_n"
   _cd_alias+='.'
done
unset _cd_alias _cd_n
