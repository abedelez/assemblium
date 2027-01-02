#!/usr/bin/env bash
# Assemblium v0.11.0 Installer (Linux x86_64 & macOS x86_64 / arm64 via Rosetta 2)
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/abedelez/assemblium/main/scripts/install.sh | bash
# Optional environment overrides:
#   ASSEMBLIUM_VERSION=0.11.0
#   ASSEMBLIUM_REPO=abedelez/assemblium
#   ASSEMBLIUM_BASE_URL=https://github.com/abedelez/assemblium/releases/download/v0.11.0
#   ASSEMBLIUM_INSTALL_DIR=/usr/local/bin

set -euo pipefail

VERSION="${ASSEMBLIUM_VERSION:-0.11.0}"
VERSION="${VERSION#v}"
REPO="${ASSEMBLIUM_REPO:-abedelez/assemblium}"
BASE_URL="${ASSEMBLIUM_BASE_URL:-https://github.com/${REPO}/releases/download/v${VERSION}}"

log()  { printf '[assemblium-install] %s\n' "$*"; }
err()  { printf '[assemblium-install] ERROR: %s\n' "$*" >&2; exit 1; }

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || err "Required command '$1' not found."
}

detect_target() {
    local os arch
    os="$(uname -s)"
    arch="$(uname -m)"

    case "$os" in
        Linux)
            case "$arch" in
                x86_64|amd64)
                    TARGET="linux-x86_64"
                    BIN_NAME="assemblium"
                    ;;
                *)
                    err "Unsupported Linux architecture '${arch}'. Assemblium requires x86_64."
                    ;;
            esac
            ;;
        Darwin)
            case "$arch" in
                x86_64)
                    TARGET="macos-x86_64"
                    BIN_NAME="assemblium"
                    ;;
                arm64|aarch64)
                    TARGET="macos-x86_64"
                    BIN_NAME="assemblium"
                    log "Apple Silicon (${arch}) detected; Assemblium runs seamlessly via Rosetta 2."
                    if ! arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
                        log "NOTE: Rosetta 2 does not appear to be installed yet."
                        log "Install it with: softwareupdate --install-rosetta --agree-to-license"
                    fi
                    ;;
                *)
                    err "Unsupported macOS architecture '${arch}'."
                    ;;
            esac
            ;;
        *)
            err "Unsupported OS '${os}'. Supported: Linux x86_64, macOS x86_64/arm64 (Rosetta 2)."
            ;;
    esac
}

choose_install_dir() {
    if [ -n "${ASSEMBLIUM_INSTALL_DIR:-}" ]; then
        INSTALL_DIR="${ASSEMBLIUM_INSTALL_DIR}"
        mkdir -p "${INSTALL_DIR}"
        return
    fi

    if [ -d "/usr/local/bin" ] && [ -w "/usr/local/bin" ]; then
        INSTALL_DIR="/usr/local/bin"
    else
        INSTALL_DIR="${HOME}/.local/bin"
        mkdir -p "${INSTALL_DIR}"
    fi
}

sha256_file() {
    local path="$1"
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$path" | awk '{print $1}'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$path" | awk '{print $1}'
    else
        err "Neither 'sha256sum' nor 'shasum' found for SHA-256 verification."
    fi
}

download() {
    local url="$1" dst="$2"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --retry 3 --retry-delay 1 "$url" -o "$dst"
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$dst" "$url"
    else
        err "Neither 'curl' nor 'wget' is available."
    fi
}

main() {
    need_cmd tar
    detect_target
    choose_install_dir

    local archive="assemblium-v${VERSION}-${TARGET}.tar.gz"
    local archive_url="${BASE_URL}/${archive}"
    local sums_url="${BASE_URL}/SHA256SUMS"

    TMPDIR_WORK="$(mktemp -d)"
    trap 'rm -rf "${TMPDIR_WORK}"' EXIT

    log "Downloading ${archive} (v${VERSION}, ${TARGET})..."
    download "${archive_url}" "${TMPDIR_WORK}/${archive}"

    log "Downloading SHA256SUMS..."
    download "${sums_url}" "${TMPDIR_WORK}/SHA256SUMS"

    local expected actual
    expected="$(awk -v f="${archive}" '$2 == f || $2 == ("*" f) || $2 == ("./" f) { print $1; exit }' "${TMPDIR_WORK}/SHA256SUMS")"
    [ -n "${expected}" ] || err "Checksum entry for '${archive}' not found in SHA256SUMS."

    actual="$(sha256_file "${TMPDIR_WORK}/${archive}")"
    if [ "${actual}" != "${expected}" ]; then
        err "SHA-256 mismatch for ${archive}! expected=${expected} actual=${actual}"
    fi
    log "SHA-256 verified: ${actual}"

    tar -xzf "${TMPDIR_WORK}/${archive}" -C "${TMPDIR_WORK}"

    local found_bin=""
    for candidate in \
        "${TMPDIR_WORK}/assemblium-v${VERSION}-${TARGET}/${BIN_NAME}" \
        "${TMPDIR_WORK}/assemblium-v${VERSION}-${TARGET}/assemblium-macos-x64" \
        "${TMPDIR_WORK}/${BIN_NAME}" \
        "${TMPDIR_WORK}/assemblium-macos-x64"; do
        if [ -f "${candidate}" ]; then
            found_bin="${candidate}"
            break
        fi
    done
    [ -n "${found_bin}" ] || err "Could not locate assemblium binary inside ${archive}."

    install -m 0755 "${found_bin}" "${INSTALL_DIR}/assemblium"
    log "Installed Assemblium to ${INSTALL_DIR}/assemblium"

    case ":${PATH}:" in
        *":${INSTALL_DIR}:"*) ;;
        *)
            log "Add ${INSTALL_DIR} to your PATH:"
            log "  export PATH=\"${INSTALL_DIR}:\$PATH\""
            ;;
    esac

    if "${INSTALL_DIR}/assemblium" --version >/dev/null 2>&1; then
        "${INSTALL_DIR}/assemblium" --version
    fi
}

main "$@"
