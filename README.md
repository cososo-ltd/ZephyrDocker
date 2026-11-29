# Zephyr Docker

The container image [SolidSyslog](https://github.com/cososo-ltd/solid-syslog)'s Zephyr
lanes build and run in, published as `ghcr.io/cososo-ltd/zephyr`.

It is to carry the Zephyr SDK's Arm toolchain, west, QEMU, Behave, and a west workspace
at one pinned Zephyr release. The manifest that pins the release will live here, so that
it is stated once: the image is built from it, and `west init -m` on this repository
gives a developer the workspace CI has.

## Status

Nothing is published yet. The image, its publishing workflow and its smoke test arrive
with [S37.01](https://github.com/cososo-ltd/solid-syslog/issues/1334), and the automation
that moves its pins with [S37.15](https://github.com/cososo-ltd/solid-syslog/issues/1348).

## Licence

MIT - see [LICENSE](LICENSE). Zephyr, its SDK and the other software the image carries
keep their own licences.
