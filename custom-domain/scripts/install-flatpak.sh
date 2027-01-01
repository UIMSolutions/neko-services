#!/bin/sh
# Optional: builds the desktop mode as a Flatpak and installs it for the current user.
#   install-flatpak.sh               build and install
#   install-flatpak.sh --build-only  build without installing
set -eu
cd "$(dirname "$0")/.."
id=io.github.UIMSolutions.CustomDomain
install="--user --install"
[ "${1:-}" = "--build-only" ] && install=
command -v flatpak-builder >/dev/null || { echo "flatpak-builder is missing" >&2; exit 1; }
# shellcheck disable=SC2086
flatpak-builder $install --user --install-deps-from=flathub --force-clean \
    --state-dir=build-flatpak/state build-flatpak/app packaging/flatpak/$id.yml
[ -z "$install" ] || echo "Start: flatpak run $id    Remove: flatpak uninstall --user $id"
