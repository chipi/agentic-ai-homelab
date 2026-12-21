# GitHub's runner image plus the tools GitHub's ubuntu-24.04 VMs have and it lacks, so jobs written
# for those VMs run unchanged. The list is what was measured missing (2026-11-26): common's `make
# check` stopped at "make: command not found". Each runner's engine builds this on its first start
# (ci-runner@.service); change the tag in IMAGE there whenever this file changes.
FROM ghcr.io/actions/actions-runner:2.338.2
USER root
# archive.ubuntu.com and security.ubuntu.com moved behind Cloudflare (104.20.28.246, 172.66.152.176), and from
# this LAN every connection to them times out (2026-11-30: the X3 and the mini both, ports 80 and 443) while
# nl.archive.ubuntu.com answers in 0.08 s. The image and every job's apt-get use the Dutch mirror, which also
# carries the -security pocket. Back to the default once archive.ubuntu.com answers from here again.
RUN sed -i -E 's#http://(archive|security)\.ubuntu\.com/#http://nl.archive.ubuntu.com/#g' \
      /etc/apt/sources.list.d/ubuntu.sources
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential pkg-config wget zip xz-utils zstd file rsync \
 && rm -rf /var/lib/apt/lists/*
# ffmpeg and its shared libraries (torchcodec and pyannote import them; Whisper runs the binary): public's
# install-ffmpeg action installs them in every Common and Player test job, 87 packages that took a 92 s median on
# the X3 (up to 7 min; 237 runs to 2026-12-21), almost all unpacking. In the image its install is a no-op.
RUN apt-get update \
 && apt-get install -y --no-install-recommends ffmpeg \
 && rm -rf /var/lib/apt/lists/*
# The browsers' system libraries, which GitHub's VMs have (they ship Firefox and Chrome): Playwright's
# Firefox stopped at "Host system is missing dependencies to run browsers" (integration's stack test,
# 2026-11-26). The list is the one Playwright printed.
RUN apt-get update \
 && apt-get install -y --no-install-recommends libasound2t64 libatk1.0-0t64 libcairo2 libcairo-gobject2 \
      libfontconfig1 libfreetype6 libgdk-pixbuf-2.0-0 libgtk-3-0t64 libpango-1.0-0 libpangocairo-1.0-0 \
      libx11-xcb1 libxcb-shm0 libxcomposite1 libxcursor1 libxdamage1 libxfixes3 libxi6 libxrandr2 libxrender1 \
 && rm -rf /var/lib/apt/lists/*
# Chromium's, which the line above lacked (2026-11-30): Player's lighthouse job failed with "chrome: error while
# loading shared libraries: libnspr4.so" (run 46396602855). public's install-playwright action installs them
# only on a cache miss: on a hit it looks for missing libraries under ~/.cache/ms-playwright, but the runner
# sets PLAYWRIGHT_BROWSERS_PATH elsewhere, so it finds none and skips install-deps. Playwright's Chromium list
# for ubuntu 24.04 plus its tools (xvfb, fonts), as GitHub's VMs have them.
RUN apt-get update \
 && apt-get install -y --no-install-recommends libnspr4 libnss3 libgbm1 libdrm2 libxkbcommon0 libxshmfence1 \
      libatk-bridge2.0-0t64 libatspi2.0-0t64 libcups2t64 libdbus-1-3 libglib2.0-0t64 libx11-6 libxcb1 libxext6 \
      xvfb fonts-liberation fonts-noto-color-emoji fonts-unifont fonts-ipafont-gothic fonts-wqy-zenhei \
      fonts-tlwg-loma-otf fonts-freefont-ttf xfonts-cyrillic xfonts-scalable \
 && rm -rf /var/lib/apt/lists/*
# setup-python's prebuilt Pythons find libpython through a RUNPATH fixed at /opt/hostedtoolcache;
# in the runner's default _work/_tool a Python started without LD_LIBRARY_PATH exits 127 (common's
# test_the_image_script_writes_the_record, run 45806431765 attempt 2).
ENV AGENT_TOOLSDIRECTORY=/opt/hostedtoolcache RUNNER_TOOL_CACHE=/opt/hostedtoolcache
RUN install -d -o runner -g runner /opt/hostedtoolcache
# docker compose: the base image has docker and buildx only, and integration's stack test stopped at
# `docker compose -f ...`: "unknown shorthand flag: 'f'" (2026-11-26).
RUN curl -fsSL -o /usr/local/lib/docker/cli-plugins/docker-compose \
      https://github.com/docker/compose/releases/download/v5.8.0/docker-compose-linux-x86_64 \
 && echo "b8840f5008c447f41fce0a57ae3adeab42c89b1eb6e6012524bcabbfb4ffbaf6  /usr/local/lib/docker/cli-plugins/docker-compose" | sha256sum -c - \
 && chmod 755 /usr/local/lib/docker/cli-plugins/docker-compose
USER runner
