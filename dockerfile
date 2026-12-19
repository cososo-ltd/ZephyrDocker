FROM debian:trixie-slim@sha256:353279db7fe205451ab3aaf24621c31ce51c344b72fc8a1e9e8003dc03833747
LABEL Description="A pinned Zephyr workspace, the Arm toolchain, a host compiler, QEMU and Behave"

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# What Zephyr's build needs from the host, QEMU to run what it builds, and
# Python for west and Behave. QEMU is Debian's, the one the other cross images
# of this family run their targets on, so a target behaves the same under each.
# The compiler and C library are Debian's too: Zephyr's native_sim board builds
# an application as a program of the machine it is built on, with the host's
# compiler and not the SDK's.
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates cmake device-tree-compiler file gcc git gperf libc6-dev \
      make ninja-build openssh-client python3 python3-venv qemu-system-arm \
      sudo wget xz-utils \
 && rm -rf /var/lib/apt/lists/*

# The Zephyr SDK: its base bundle, and of its toolchains only the Arm one. The
# release is the one the pinned Zephyr names in its SDK_VERSION file, which the
# smoke test checks. Each archive is held to the checksum the SDK release
# publishes for it.
ARG ZEPHYR_SDK_VERSION=1.0.1
ARG ZEPHYR_SDK_BASE_SHA256=ca9bc0ff66fafca1dac9d592a36d953cf16d096a9d09b1c0357f021cf9f6a7eb
ARG ZEPHYR_SDK_ARM_SHA256=21b85981cb5a1818d9bc53d82af80f208946ec038b982ff1907287572ed3a634
RUN base="zephyr-sdk-${ZEPHYR_SDK_VERSION}_linux-x86_64_minimal.tar.xz" \
 && arm="toolchain_gnu_linux-x86_64_arm-zephyr-eabi.tar.xz" \
 && url="https://github.com/zephyrproject-rtos/sdk-ng/releases/download/v${ZEPHYR_SDK_VERSION}" \
 && cd /tmp \
 && wget -q "${url}/${base}" "${url}/${arm}" \
 && echo "${ZEPHYR_SDK_BASE_SHA256}  ${base}" | sha256sum -c - \
 && echo "${ZEPHYR_SDK_ARM_SHA256}  ${arm}" | sha256sum -c - \
 && mkdir -p /opt/zephyr-sdk/gnu \
 && tar -xf "${base}" -C /opt/zephyr-sdk --strip-components=1 \
 && tar -xf "${arm}" -C /opt/zephyr-sdk/gnu \
 && rm "${base}" "${arm}"
ENV ZEPHYR_SDK_INSTALL_DIR=/opt/zephyr-sdk
ENV ZEPHYR_TOOLCHAIN_VARIANT=zephyr

# west and Behave, in a virtual environment because Debian's Python is not
# pip's to change. Behave is pinned to match SolidSyslog's Bdd/requirements.txt,
# so this image and every other runner resolve to the same Behave.
# renovate: datasource=pypi packageName=west
ARG WEST_VERSION=1.5.0
ARG BEHAVE_VERSION=1.3.3
RUN python3 -m venv /opt/zephyr-venv \
 && /opt/zephyr-venv/bin/pip install --no-cache-dir \
      "west==${WEST_VERSION}" "behave==${BEHAVE_VERSION}"
ENV PATH=/opt/zephyr-venv/bin:${PATH}

# The workspace, from the manifest beside this file. Each repository is
# fetched at the one commit the manifest names, with no history. The
# requirements are the ones the fetched Zephyr asks of its build.
#
# west records where Zephyr is the first time one of Zephyr's own commands
# runs, by writing the workspace's configuration. Recording it here leaves
# nothing to write, so a user who does not own the workspace can build.
COPY west.yml /opt/zephyrproject/manifest/west.yml
RUN cd /opt/zephyrproject \
 && west init -l manifest \
 && west update --narrow -o=--depth=1 \
 && west config zephyr.base zephyr \
 && pip install --no-cache-dir -r zephyr/scripts/requirements-base.txt
ENV ZEPHYR_BASE=/opt/zephyrproject/zephyr

# A container is not always run as the user that built the workspace, and git
# refuses a repository another user owns. Zephyr's build asks git for the
# version it prints at boot.
RUN git config --system --add safe.directory '*'

# Zephyr keeps what it learns about the compiler in the user's cache
# directory, and for a user with none, in the workspace. A user of this image
# may have none and does not own the workspace, so that fallback is writable
# by anyone. Zephyr's own .gitignore names it, so the checkout stays clean.
RUN mkdir -m 1777 /opt/zephyrproject/zephyr/.cache

# The user a devcontainer runs as, the one the other images of this family
# have, so that what it writes in a mounted checkout belongs to the host's
# user. It does not own the workspace, which nothing needs to write to.
# SolidSyslog's CI lanes run the image as root.
ARG USERNAME=developer
ARG USER_UID=1000
ARG USER_GID=${USER_UID}
RUN groupadd --gid ${USER_GID} ${USERNAME} \
 && useradd --uid ${USER_UID} --gid ${USER_GID} --create-home ${USERNAME} \
 && echo "${USERNAME} ALL=(root) NOPASSWD:ALL" > /etc/sudoers.d/${USERNAME} \
 && chmod 0440 /etc/sudoers.d/${USERNAME}

USER ${USERNAME}

WORKDIR /opt/zephyrproject
