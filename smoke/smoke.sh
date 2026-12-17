#!/usr/bin/env bash
# Smoke-tests a built zephyr image from inside it. It checks what the image
# carries, not any project built on it: each tool answers, the workspace is at
# the commit the manifest names and is the release the manifest says that
# commit is, the SDK is the one that release asks for, Behave is the release
# the dockerfile pins, and a Zephyr sample builds for both boards the
# SolidSyslog targets use and runs under QEMU on the one QEMU emulates, and
# builds and runs for native_sim. See README.md.
#
# Usage, from the repository root:
#   docker run --rm -v "$PWD:/smoke:ro" <image> /smoke/smoke/smoke.sh /smoke/dockerfile /smoke/west.yml
set -euo pipefail

dockerfile="$1"
manifest="$2"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

pinned_arg() {
    sed -n "s/^ARG $1=//p" "${dockerfile}"
}

fail() {
    echo "$*" >&2
    exit 1
}

echo "== tools"
gcc="${ZEPHYR_SDK_INSTALL_DIR}/gnu/arm-zephyr-eabi/bin/arm-zephyr-eabi-gcc"
for tool in west cmake ninja dtc "${gcc}" gcc qemu-system-arm behave; do
    version="$("${tool}" --version 2>&1 | sed -n 1p)" || fail "${tool}: ${version}"
    printf '%-22s %s\n' "$(basename "${tool}")" "${version}"
done

echo "== pins"
expected_commit="$(sed -n 's/^ *revision: *\([0-9a-f]\{40\}\) *# *v.*$/\1/p' "${manifest}")"
expected_release="$(sed -n 's/^ *revision: *[0-9a-f]\{40\} *# *v\(.*\)$/\1/p' "${manifest}")"
[ -n "${expected_commit}" ] && [ -n "${expected_release}" ] \
    || fail "west.yml names no commit with its release beside it"

commit="$(git -C "${ZEPHYR_BASE}" rev-parse HEAD)"
[ "${commit}" = "${expected_commit}" ] \
    || fail "Zephyr is at ${commit}, and west.yml names ${expected_commit}"

version_field() {
    sed -n "s/^$1 *= *//p" "${ZEPHYR_BASE}/VERSION"
}
release="$(version_field VERSION_MAJOR).$(version_field VERSION_MINOR).$(version_field PATCHLEVEL)"
# A release candidate carries the release's own numbers and says what it is
# only here, so without this a candidate would pass as the release.
prerelease="$(version_field EXTRAVERSION)"
[ -z "${prerelease}" ] || release="${release}-${prerelease}"
[ "${release}" = "${expected_release}" ] \
    || fail "Zephyr at ${commit} is ${release}, and west.yml says v${expected_release}"
echo "Zephyr ${release} at ${commit}"

wanted_sdk="$(tr -d '[:space:]' < "${ZEPHYR_BASE}/SDK_VERSION")"
sdk="$(tr -d '[:space:]' < "${ZEPHYR_SDK_INSTALL_DIR}/sdk_version")"
[ "${sdk}" = "${wanted_sdk}" ] \
    || fail "the SDK is ${sdk}, and Zephyr ${release} asks for ${wanted_sdk}"
[ "${sdk}" = "$(pinned_arg ZEPHYR_SDK_VERSION)" ] \
    || fail "the SDK is ${sdk}, and the dockerfile pins $(pinned_arg ZEPHYR_SDK_VERSION)"
echo "Zephyr SDK ${sdk}"

behave --version 2>&1 | grep -qF "$(pinned_arg BEHAVE_VERSION)" \
    || fail "Behave is $(behave --version 2>&1), and the dockerfile pins $(pinned_arg BEHAVE_VERSION)"
echo "Behave $(pinned_arg BEHAVE_VERSION)"

sample="${ZEPHYR_BASE}/samples/hello_world"

echo "== builds for nucleo_f767zi"
west build -b nucleo_f767zi -d "${work}/nucleo" "${sample}" > "${work}/nucleo.log" 2>&1 \
    || { cat "${work}/nucleo.log" >&2; fail "the sample did not build for nucleo_f767zi"; }

echo "== builds for mps2/an385, and runs under QEMU"
west build -b mps2/an385 -d "${work}/mps2" "${sample}" > "${work}/mps2.log" 2>&1 \
    || { cat "${work}/mps2.log" >&2; fail "the sample did not build for mps2/an385"; }

# The sample prints one line and idles, so QEMU is stopped by the timeout and
# its status says nothing. The line is the result.
timeout 20 qemu-system-arm -M mps2-an385 -m 16M -display none -serial stdio \
    -kernel "${work}/mps2/zephyr/zephyr.elf" > "${work}/qemu.log" 2>&1 || true
grep -F "Hello World! mps2" "${work}/qemu.log" \
    || { cat "${work}/qemu.log" >&2; fail "the sample printed no greeting under QEMU"; }

echo "== builds for native_sim/native/64, and runs"
west build -b native_sim/native/64 -d "${work}/native" "${sample}" > "${work}/native.log" 2>&1 \
    || { cat "${work}/native.log" >&2; fail "the sample did not build for native_sim/native/64"; }

# The sample idles here as it does under QEMU, so the simulator is told when
# to stop, in its own time.
"${work}/native/zephyr/zephyr.exe" -stop_at=1 > "${work}/native-run.log" 2>&1 || true
grep -F "Hello World! native_sim" "${work}/native-run.log" \
    || { cat "${work}/native-run.log" >&2; fail "the sample printed no greeting on native_sim"; }

echo "== smoke passed"
