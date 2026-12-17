# Zephyr Docker

The container image [SolidSyslog](https://github.com/cososo-ltd/solid-syslog)'s Zephyr
lanes build and run in: a west workspace at one pinned Zephyr release, the Zephyr SDK's
Arm toolchain, a host compiler, QEMU and Behave.

## Image

| Image | Built from | Carries | Use |
|---|---|---|---|
| `ghcr.io/cososo-ltd/zephyr` | `debian:trixie-slim`, pinned by digest | The Zephyr SDK's base bundle and its `arm-zephyr-eabi` toolchain at `/opt/zephyr-sdk`, a west workspace at `/opt/zephyrproject`, `west` and `behave` in a virtual environment on `PATH`, Debian's `qemu-system-arm`, Debian's `gcc` and C library, CMake, Ninja and the devicetree compiler | Building a Zephyr application for an Arm board or for `native_sim/native/64`, running it under QEMU or as a program of the container, and driving it with Behave. The 32-bit `native_sim` build is not included: it needs a 32-bit C library the image does not carry |

`ZEPHYR_BASE`, `ZEPHYR_SDK_INSTALL_DIR` and `ZEPHYR_TOOLCHAIN_VARIANT` are set, so an
application outside the workspace builds against it:

```bash
docker run --rm -v "$PWD:/work" -w /work ghcr.io/cososo-ltd/zephyr:latest \
    west build -b mps2/an385 -d build/app path/to/app
```

The image is built on Debian and not on Zephyr's own CI image, which carries every
toolchain Zephyr supports and is several times the size. Debian's QEMU is the one the
other cross images of this family run their targets on.

## What is pinned, and where

Each pin is stated once, in the file that uses it, and not repeated here.

| Pin | Stated in |
|---|---|
| The Zephyr release, as a commit with its tag beside it | [`west.yml`](west.yml) |
| The modules taken from Zephyr's manifest | the allowlist in [`west.yml`](west.yml) |
| The Zephyr SDK release, and the checksum of each archive | [`dockerfile`](dockerfile) |
| `west` and Behave | [`dockerfile`](dockerfile) |
| The Debian base, by digest | [`dockerfile`](dockerfile) |

Zephyr's own manifest pins each module by commit, so the allowlist chooses modules and
their revisions follow the Zephyr release. The SDK release is the one that Zephyr
release names in its `SDK_VERSION` file. Behave matches SolidSyslog's
`Bdd/requirements.txt`.

## Keeping the pins current

[Renovate](https://docs.renovatebot.com/), installed on the organisation as the Mend
GitHub App, opens the pull request that moves a pin. `renovate.json` holds the
configuration. It moves:

- the Zephyr release, changing the commit and the tag beside it in `west.yml` together;
- `west`, found by the `# renovate:` comment above its `ARG` in the dockerfile;
- the digest of the Debian base;
- the SHA-pinned actions in the publishing workflow.

Two pins are moved by hand, in a pull request that edits the dockerfile:

- The Zephyr SDK. Its release is whichever one the pinned Zephyr names, which Renovate
  cannot read, and each archive is held to a checksum. A Zephyr release that names
  another SDK fails the smoke test, which says which SDK is wanted. Move the SDK
  release and both checksums on that pull request's branch.
- Behave, which moves when SolidSyslog's `Bdd/requirements.txt` does.

## What merges itself

A Renovate pull request whose `build-and-push` check passes, smoke test included, merges
itself: `renovate.json` sets `automerge`, and branch protection on `main` requires the
check, so GitHub's auto-merge waits for it. That includes a Zephyr patch release. The
publish that follows sends solid-syslog its bump pull request, and that one is merged by
hand there.

These come to the maintainer instead, by assignment, which is a GitHub notification:

- A pull request whose check fails. Renovate assigns an automerge pull request only
  then.
- A Zephyr feature release, such as 4.5 to 4.6. Once it is on `main` every later bump
  of the image is behind it, so it stays open until SolidSyslog is ready to move.
- A major of a GitHub Action, which is where its inputs change. A pull request cannot
  exercise that for the login, push and notify steps, which run only on `main`.

A major of Zephyr or of `west` opens no pull request. Under SolidSyslog's support
statement a new major is platform work, so it is listed on the Dependency Dashboard
issue and opens only when ticked there. It does not merge itself then either.

A publish that fails on `main` after a green pull request sends no event, so no bump
pull request opens. solid-syslog's weekly Image Drift workflow is the alarm for that: it
fails when the pin there lags this repository's `main` with no bump pull request to
carry it.

## The same workspace on your own machine

`west.yml` is an ordinary west manifest, so west makes the workspace CI has from this
repository:

```bash
west init -m https://github.com/cososo-ltd/ZephyrDocker zephyrproject
cd zephyrproject
west update
```

That gives `zephyrproject/zephyr` at the pinned release and the allowlisted modules
under `zephyrproject/modules`. Zephyr's
[getting started guide](https://docs.zephyrproject.org/latest/develop/getting_started/index.html)
has the host tools and the SDK it needs beside them.

## Who the image runs as

The default user is `developer`, user id 1000, as in the other images of this family,
so that what a devcontainer writes in a mounted checkout belongs to the host's user.
This repository's smoke test runs as that user. SolidSyslog's CI lanes run the image as
root. Neither needs to write to the workspace:

- west is told where Zephyr is when the image is built. It otherwise records that in
  the workspace the first time a Zephyr command runs.
- Zephyr keeps what it learns about the compiler in the user's cache directory, and
  falls back to a directory in the workspace for a user with none. That directory is
  writable by anyone.
- git is told to trust every directory, since the workspace's owner is not always the
  user asking.

## Smoke test

[`smoke/smoke.sh`](smoke/smoke.sh) runs inside a built image, as its default user:

```bash
docker build -f dockerfile -t zephyr:smoke .
docker run --rm -v "$PWD:/smoke:ro" zephyr:smoke /smoke/smoke/smoke.sh /smoke/dockerfile /smoke/west.yml
```

It checks what the image carries and not any project built on it:

- Each tool answers.
- The workspace is at the commit `west.yml` names, and that commit is the release
  written beside it.
- The SDK is the release that Zephyr names, and the one the dockerfile pins.
- Behave is the release the dockerfile pins.
- Zephyr's `hello_world` sample builds for `nucleo_f767zi` and for `mps2/an385`, the
  boards the SolidSyslog targets use, and prints its greeting under QEMU on the second.
- The same sample builds for `native_sim/native/64` with the host compiler, and prints
  its greeting when run.

## Publishing

The workflow builds the image and runs the smoke test on every pull request. A push to
`main` publishes the image to the GitHub Container Registry as `latest` and as
`sha-<short>`, the first seven characters of the commit it was built from. Consumers pin
the digest of a `sha-<short>` tag.

The publish then sends solid-syslog an `image-published` event naming the image and the
tag. Its Image Bump workflow answers with a pull request that moves every reference
there onto the new digest and runs CI on it.

## Licence

MIT - see [LICENSE](LICENSE). Zephyr, its SDK and the other software the image carries
keep their own licences.
