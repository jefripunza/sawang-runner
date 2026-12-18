FROM ubuntu:26.04 AS os

LABEL maintainer="sawang-runner"
LABEL description="Multi-runner container for GitHub Actions with PM2 Process Manager"

ENV DEBIAN_FRONTEND=noninteractive
ENV LANG=en_US.UTF-8
ENV LANGUAGE=en_US:en
ENV LC_ALL=en_US.UTF-8
ENV HOME=/home/runner
ENV PM2_HOME=/home/runner/.pm2
ENV RUNNER_ALLOW_RUNASROOT=1
ENV BUILDAH_ISOLATION=chroot

# 1. Install dependensi dasar Linux, locales (UTF-8 untuk btop), dan runtime libraries
RUN apt-get update && apt-get install -y --no-install-recommends \
    locales \
    ca-certificates \
    htop \
    btop \
    curl \
    wget \
    git \
    jq \
    tar \
    gzip \
    unzip \
    zip \
    sudo \
    gnupg \
    lsb-release \
    iputils-ping \
    build-essential \
    libicu-dev \
    libssl-dev \
    libkrb5-3 \
    zlib1g \
    && locale-gen en_US.UTF-8 \
    && update-locale LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 \
    && printf '#!/bin/sh\nexport LANG="${LANG:-en_US.UTF-8}"\nexport LC_ALL="${LC_ALL:-en_US.UTF-8}"\nexec /usr/bin/btop --force-utf "$@"\n' > /usr/local/bin/btop \
    && chmod +x /usr/local/bin/btop \
    && rm -rf /var/lib/apt/lists/*

# 2. Install Node.js LTS (v22) dan PM2 secara global
RUN apt-get update && apt-get install -y --no-install-recommends \
    nodejs \
    npm \
    && npm install -g pm2 \
    && rm -rf /var/lib/apt/lists/*

# 3. Install Docker CLI, Podman, Buildah, QEMU User Binfmt & GitHub CLI (gh)
RUN apt-get update && apt-get install -y --no-install-recommends \
    docker.io \
    docker-buildx \
    podman \
    buildah \
    fuse-overlayfs \
    uidmap \
    qemu-user-binfmt \
    && mkdir -p -m 755 /etc/apt/keyrings \
    && curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | tee /etc/apt/keyrings/githubcli-archive-keyring.gpg > /dev/null \
    && chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | tee /etc/apt/sources.list.d/github-cli.list > /dev/null \
    && apt-get update && apt-get install -y --no-install-recommends gh \
    && mkdir -p /etc/containers \
    && printf '[engine]\ncgroup_manager = "cgroupfs"\nevents_logger = "file"\n' > /etc/containers/containers.conf \
    && printf '[storage]\ndriver = "vfs"\n' > /etc/containers/storage.conf \
    && printf '#!/bin/sh\nif [ "$(id -u)" -ne 0 ]; then\n    exec sudo -E env BUILDAH_ISOLATION=chroot /usr/bin/podman "$@"\nfi\nexec env BUILDAH_ISOLATION=chroot /usr/bin/podman "$@"\n' > /usr/local/bin/podman \
    && printf '#!/bin/sh\nif [ "$(id -u)" -ne 0 ]; then\n    exec sudo -E env BUILDAH_ISOLATION=chroot /usr/bin/buildah "$@"\nfi\nexec env BUILDAH_ISOLATION=chroot /usr/bin/buildah "$@"\n' > /usr/local/bin/buildah \
    && chmod +x /usr/local/bin/podman /usr/local/bin/buildah \
    && rm -rf /var/lib/apt/lists/*

# 4. Install GitLab Runner & Gitea Actions Runner (act_runner) binaries
RUN ARCH=$(dpkg --print-architecture) \
    && echo "Mengunduh gitlab-runner untuk arsitektur ${ARCH}..." \
    && curl -fsSL -o /usr/local/bin/gitlab-runner "https://gitlab-runner-downloads.s3.amazonaws.com/latest/binaries/gitlab-runner-linux-${ARCH}" \
    && chmod +x /usr/local/bin/gitlab-runner \
    && echo "Mengunduh gitea-runner untuk arsitektur ${ARCH}..." \
    && curl -fsSL -o /usr/local/bin/gitea-runner "https://gitea.com/gitea/runner/releases/download/v5.1.0/gitea-runner-5.1.0-linux-${ARCH}" \
    && chmod +x /usr/local/bin/gitea-runner \
    && ln -sf /usr/local/bin/gitea-runner /usr/local/bin/act_runner

# 5. Buat user 'runner' dengan akses sudo tanpa password & grup docker
RUN useradd -m -s /bin/bash runner \
    && echo "runner ALL=(ALL) NOPASSWD:SETENV:ALL" >> /etc/sudoers \
    && usermod --add-subuids 100000-165535 --add-subgids 100000-165535 runner \
    && groupadd -f docker \
    && usermod -aG docker runner \
    && echo 'export LANG=en_US.UTF-8' >> /home/runner/.bashrc \
    && echo 'export LC_ALL=en_US.UTF-8' >> /home/runner/.bashrc

# 6. Siapkan struktur direktori di dalam container
RUN mkdir -p /home/runner/runners \
             /home/runner/cache \
             /home/runner/.pm2 \
    && chown -R runner:runner /home/runner

WORKDIR /home/runner

# 7. Salin script operasional runner (GitHub, GitLab, Gitea)
COPY --chown=runner:runner entrypoint.sh /home/runner/entrypoint.sh
COPY --chown=runner:runner runner-list.sh /home/runner/runner-list.sh
COPY --chown=runner:runner watch.sh /home/runner/watch.sh
COPY --chown=runner:runner watch-all.sh /home/runner/watch-all.sh
COPY --chown=runner:runner github-init.sh /home/runner/github-init.sh
COPY --chown=runner:runner github-remove.sh /home/runner/github-remove.sh
COPY --chown=runner:runner gitlab-init.sh /home/runner/gitlab-init.sh
COPY --chown=runner:runner gitlab-remove.sh /home/runner/gitlab-remove.sh
COPY --chown=runner:runner gitea-init.sh /home/runner/gitea-init.sh
COPY --chown=runner:runner gitea-remove.sh /home/runner/gitea-remove.sh

RUN chmod +x /home/runner/*.sh

USER runner

ENTRYPOINT ["/home/runner/entrypoint.sh"]
