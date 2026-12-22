#!/usr/bin/env bash
# Fetches official CluvexStudio/Aether Android binaries with SHA-256 verification
# and installs them into android/app/src/main/jniLibs/<abi>/libaether.so.
# Duplicate pt/ transports are skipped because MiliConfig already bundles
# libpsiphon.so and libtor.so natively.
set -euo pipefail

AETHER_VERSION="${AETHER_VERSION:-v2.5.0}"
REPO="CluvexStudio/Aether"
BASE_URL="https://github.com/${REPO}/releases/download/${AETHER_VERSION}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
JNI_DIR="${ROOT}/android/app/src/main/jniLibs"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fetch_abi() {
  local abi="$1"
  local arch="$2"
  local archive="aether-android-${arch}.tar.gz"
  local out_dir="${JNI_DIR}/${abi}"
  local out_file="${out_dir}/libaether.so"

  echo "[fetch_aether] ${abi} (${archive} @ ${AETHER_VERSION})"
  mkdir -p "${out_dir}" "${TMP}/${abi}"

  curl -fsSL --retry 3 -o "${TMP}/${archive}" "${BASE_URL}/${archive}"
  curl -fsSL --retry 3 -o "${TMP}/${archive}.sha256" "${BASE_URL}/${archive}.sha256"

  local expected actual
  expected="$(awk '{print $1}' "${TMP}/${archive}.sha256" | tr -d '\r\n')"
  actual="$(sha256sum "${TMP}/${archive}" | awk '{print $1}')"
  if [[ -n "${expected}" && "${expected}" != "${actual}" ]]; then
    echo "ERROR: SHA-256 mismatch for ${archive}: expected ${expected}, got ${actual}" >&2
    exit 1
  fi

  tar -xzf "${TMP}/${archive}" -C "${TMP}/${abi}"
  local bin
  bin="$(find "${TMP}/${abi}" -type f -name 'aether' | head -n 1)"
  if [[ -z "${bin}" || ! -f "${bin}" ]]; then
    echo "ERROR: aether binary not found inside ${archive}" >&2
    exit 1
  fi
  cp -f "${bin}" "${out_file}"
  chmod 0755 "${out_file}"
  ls -lh "${out_file}"
}

fetch_abi "arm64-v8a" "arm64"
fetch_abi "armeabi-v7a" "armv7"
fetch_abi "x86_64" "x86_64"

echo "[fetch_aether] All Android ABIs installed cleanly."
