#!/usr/bin/env bash
#===============================================================================
# shellcheck_local_install.sh -- ShellCheck shell linter, static binary, non-root.
#
# Newest release by default; pin with $SHELLCHECK_VERSION or -r (e.g. v0.12.0).
#
# Spec: ~/dotfiles/install/recipe.md
#===============================================================================
set -uo pipefail
source "$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/recipe.sh"

TOOL=shellcheck
TOOL_DESC="static analysis linter for shell scripts"
TOOL_REPO=koalaman/shellcheck
TOOL_PIN_VAR=SHELLCHECK_VERSION
TOOL_PIN_DEFAULT=v0.12.0
TOOL_BINS=(shellcheck)
TOOL_NEEDS=(curl tar)
TOOL_JOBS=(check fetch install verify)
TOOL_USAGE_EXTRA="The sh/bash linter behind nvim-lint's <leader>cl. It emits the SCxxxx codes that the
'# shellcheck disable=' and '# shellcheck shell=bash' directives in these dotfiles refer to."

# Tarball keeps the leading v in both the tag and the extracted directory.
shellcheck_dir() { printf 'shellcheck-%s' "$VER"; }

job_fetch() {
   rc_workdir
   rc_fetch_extract "https://github.com/$TOOL_REPO/releases/download/$VER/$(shellcheck_dir).linux.$(uname -m).tar.xz"
}

job_install() {
   rc_install_bin "./$(shellcheck_dir)/shellcheck"
}

recipe_main "$@"
# vim: ts=3 sts=3 sw=3 et
