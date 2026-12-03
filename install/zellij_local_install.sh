#!/usr/bin/env bash
#===============================================================================
# zellij_local_install.sh -- zellij terminal multiplexer, prebuilt, non-root.
#
# Prebuilt binary from zellij-org/zellij release assets into ~/.local/bin.
# Newest release by default; pin with $ZELLIJ_VERSION or -r.
#
# NOT the musl asset, deliberately: it is statically linked, and a static musl
# binary cannot dlopen() at all. Since 0.46 zellij's clipboard pulls in winit,
# whose x11-dl backend resolves libX11.so.6 by dlopen at runtime -- under musl
# that always fails with "Failed to load one of xlib's shared libraries", even
# though the library is installed. The gnu asset is dynamically linked and
# loads it fine.
#
# Spec: ~/dotfiles/install/recipe.md
#===============================================================================
set -uo pipefail
source "$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/recipe.sh"

TOOL=zellij
TOOL_DESC="terminal multiplexer"
TOOL_REPO=zellij-org/zellij
TOOL_PIN_VAR=ZELLIJ_VERSION
TOOL_PIN_DEFAULT=v0.44.2
TOOL_BINS=(zellij)
TOOL_JOBS=(check fetch install verify)
TOOL_USAGE_EXTRA="Layouts and config are dotfiles, not part of this install: ~/dotfiles/initrc/zellij
is linked by 'dotfiles.sh linkrc', and the shell glue lives in utils/bash_zellij.sh."

TOOL_NEEDS=(curl tar)

job_fetch() {
   local target
   case "$(uname -s):$(uname -m)" in
      Darwin:arm64)  target=aarch64-apple-darwin ;;
      Darwin:x86_64) target=x86_64-apple-darwin ;;
      Linux:*)       target="$(uname -m)-unknown-linux-gnu" ;;
      *)             record fetch FAIL "unsupported platform"; return 1 ;;
   esac
   rc_workdir
   rc_fetch_extract "https://github.com/zellij-org/zellij/releases/download/${VER}/zellij-${target}.tar.gz"
}

job_install() {
   rc_install_bin ./zellij
}

recipe_main "$@"
# vim: ts=3 sts=3 sw=3 et
