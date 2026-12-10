# claude-box
Dockerfile for running `claude-code` in a docker container, only allowing access to a specific directory and its contents.

## Installation
Download the Dockerfile or clone the repo with

```bash
git clone https://github.com/jpisani0/claude-box.git
```

Build the image with 

```bash
docker build -t claude-box:1.0 -t claude-box:latest .
```

Or the tag of your choice.

## Usage
From the repo you want `claude-code` to have access to, run the image with

```bash
docker run -it --rm \
    --cap-drop=ALL \
    --security-opt no-new-privileges \
    -v claude-home:/home/dev \
    -v "$PWD":/workspace \
    -e CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 \
    docker:1.0
```

This will start a container with `claude-code` running with access only to your present working directory. `claude-home` is a docker volume where `claude-code` stores your login, settings, and history that is persistent between containers. 
