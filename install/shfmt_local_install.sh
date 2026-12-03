#!/usr/bin/env bash
#===============================================================================
# shfmt_local_install.sh -- shfmt shell formatter, static binary, non-root.
#
# Newest release by default; pin with $SHFMT_VERSION or -r (e.g. v3.15.0).
#
# Spec: ~/dotfiles/install/recipe.md
#===============================================================================
set -uo pipefail
source "$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/recipe.sh"

TOOL=shfmt
TOOL_DESC="shell script formatter (sh/bash/mksh)"
TOOL_REPO=mvdan/sh
TOOL_PIN_VAR=SHFMT_VERSION
TOOL_PIN_DEFAULT=v3.15.0
TOOL_BINS=(shfmt)
TOOL_NEEDS=(curl)
TOOL_JOBS=(check fetch install verify)
TOOL_USAGE_EXTRA="The sh/bash/zsh formatter behind conform.nvim's <leader>cf and scripts/fmt.sh.
Mason installs its own copy for nvim, but that one is not on PATH, so fmt.sh needs this."

# Released as a bare binary, not an archive -- the version is in the file name.
shfmt_asset() { printf 'shfmt_%s_linux_amd64' "$VER"; }

job_fetch() {
   rc_workdir
   rc_fetch "https://github.com/$TOOL_REPO/releases/download/$VER/$(shfmt_asset)"
}

job_install() {
   rc_install_bin "./$(shfmt_asset)" shfmt
}

recipe_main "$@"
# vim: ts=3 sts=3 sw=3 et
