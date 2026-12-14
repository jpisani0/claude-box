# Install claude-code from https://code.claude.com/docs/en/setup
FROM debian:trixie-slim

# Install dependencies
RUN apt-get update -y && apt-get install -y --no-install-recommends curl ca-certificates ripgrep git \
    && rm -rf /var/lib/apt/lists/*

# Create the container user. Pass your own UID/GID with
# --build-arg UID=$(id -u) --build-arg GID=$(id -g) so files created in the
# mounted directory are owned by you on the host. -o allows IDs that already
# exist in the image (e.g. GID 20 on macOS).
ARG UID=1000
ARG GID=1000
RUN groupadd -o -g "$GID" dev && useradd -m -o -u "$UID" -g "$GID" dev
USER dev

# Create the config dir as dev so the volume mounted here is writable by dev
RUN mkdir -p /home/dev/.claude

# Install claude-code
RUN curl -fsSL https://claude.ai/install.sh | bash

# Change the claude config dir to be encapulsated in .claude/
ENV CLAUDE_CONFIG_DIR=/home/dev/.claude

# Add claude-code to the PATH
ENV PATH="/home/dev/.local/bin:${PATH}"

WORKDIR /workspace
CMD ["claude"]
