#!/usr/bin/env bash
#===============================================================================
# stylua_local_install.sh -- StyLua Lua formatter, prebuilt musl, non-root.
#
# Newest release by default; pin with $STYLUA_VERSION or -r (e.g. v2.6.0).
#
# Spec: ~/dotfiles/install/recipe.md
#===============================================================================
set -uo pipefail
source "$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/recipe.sh"

TOOL=stylua
TOOL_DESC="opinionated Lua formatter"
TOOL_REPO=JohnnyMorganz/StyLua
TOOL_PIN_VAR=STYLUA_VERSION
TOOL_PIN_DEFAULT=v2.6.0
TOOL_BINS=(stylua)
TOOL_NEEDS=(curl unzip)
TOOL_JOBS=(check fetch install verify)
TOOL_USAGE_EXTRA="The Lua formatter behind conform.nvim's <leader>cf and scripts/fmt.sh. Honours the
.stylua.toml in whichever nvim tree the file lives under (3-space, single quotes, col 160)."

# The asset carries the arch but NOT the version, so the tag is only in the URL
# path. Tags keep their leading v, unlike delta's.
stylua_asset() { printf 'stylua-linux-%s-musl.zip' "$(uname -m)"; }

job_fetch() {
   rc_workdir
   rc_fetch_extract "https://github.com/$TOOL_REPO/releases/download/$VER/$(stylua_asset)"
}

job_install() {
   rc_install_bin ./stylua
}

recipe_main "$@"
# vim: ts=3 sts=3 sw=3 et
