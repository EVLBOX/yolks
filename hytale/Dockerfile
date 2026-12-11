#
# EVLBOX Hytale image.
#
# The java_25 yolk with its entrypoint kept as /java.sh, plus our own
# /entrypoint.sh, which installs or updates the Hytale server and runs first.
# See README.md for what it does and why.
#

FROM        --platform=$TARGETOS/$TARGETARCH ghcr.io/pterodactyl/yolks:java_25

LABEL       org.opencontainers.image.source="https://github.com/EVLBOX/yolks"
LABEL       org.opencontainers.image.description="EVLBOX Hytale server runtime"
LABEL       org.opencontainers.image.licenses=MIT

USER        root

COPY        --from=ghcr.io/pterodactyl/yolks:java_25 entrypoint.sh /java.sh
RUN         chmod +x /java.sh

RUN         apt-get update -y \
                && apt-get install -y --no-install-recommends unzip \
                && rm -rf /var/lib/apt/lists/*

# MIT notice for the pterodactyl/yolks code this image builds on
# (/java.sh carries its own header too).
COPY        ./licenses/ /opt/evlbox/licenses/

USER        container
ENV         USER=container HOME=/home/container
WORKDIR     /home/container

COPY        ./entrypoint.sh /entrypoint.sh

CMD         [ "/bin/bash", "/entrypoint.sh" ]
