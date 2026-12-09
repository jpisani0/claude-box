# Install claude-code from https://code.claude.com/docs/en/setup
FROM debian:trixie-slim

# Install dependencies
RUN apt-get update -y && apt-get install -y --no-install-recommends curl ca-certificates ripgrep git \
    && rm -rf /var/lib/apt/lists/*

RUN useradd -m dev
USER dev

# Install claude-code and add to PATH
RUN curl -fsSL https://claude.ai/install.sh | bash
ENV PATH="/home/dev/.local/bin:${PATH}"

WORKDIR /workspace
CMD ["claude"]
