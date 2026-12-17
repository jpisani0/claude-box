# claude-box
Dockerfile for running `claude-code` in a docker container, only allowing access to a specific directory and its contents.

## Installation
Download the Dockerfile or clone the repo with

### Scripted Install
Clone the repo and run the install script:

```bash
git clone https://github.com/jpisani0/claude-box.git
./claude-box/scripts/claude-box.sh install
```

This creates a `claude-box` command by symlinking the script to `~/.local/bin/claude-box`. If `~/.local/bin` isn't already on your `PATH`, it also adds it in your `~/.bashrc` (or `~/.zshrc` if zsh is your shell). Open a new terminal, then from the directory you want `claude-code` to have access to, run:

```bash
claude-box
```

The image is built automatically the first time you run it. Other commands:

| Command | Description |
| --- | --- |
| `claude-box [args...]` | Start `claude-code` in the current directory. Extra arguments go to `claude` (e.g. `claude-box --continue`) |
| `claude-box rebuild` | Rebuild the image to get the latest version of `claude-code` |
| `claude-box uninstall` | Remove the image, the `claude-box` command, and the `PATH` line if install added one. Add `--purge` to also delete the `claude-config` volume |
| `claude-box help` | Show all commands |

Keep the cloned repo where it is, because the `claude-box` command is a link to the script inside it.

### Manual

```bash
git clone https://github.com/jpisani0/claude-box.git
```

Build the image with 

```bash
docker build --build-arg UID=$(id -u) --build-arg GID=$(id -g) -t claude-box .
```

This will automatically be given the tag of `latest`. Give it whichever tag you prefer. The `UID`/`GID` build args give the container user your user and group IDs, so files `claude-code` creates in your project are owned by you on the host. They default to `1000` if omitted.

## Usage
From the repo you want `claude-code` to have access to, run the image with

```bash
docker run -it --rm \
    --cap-drop=ALL \
    --security-opt no-new-privileges \
    -v claude-config:/home/dev/.claude \
    -v "$PWD":/workspace/"$(basename "$PWD")" \
    -w /workspace/"$(basename "$PWD")" \
    -e CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 \
    claude-box
```

This will start a container with `claude-code` running with access only to your present working directory. `claude-config` is a docker volume where `claude-code` stores your login, settings, and history that is persistent between containers. 

Your directory is mounted at `/workspace/<name-of-dir>` rather than plain `/workspace` because `claude-code` keeps memory and chat history per working directory. With a unique path per project, `claude --continue`, `/resume` and memory stay separate for each repo. Note that two directories with the same name (e.g. `~/a/app` and `~/b/app`) will share history.

## Updating
When this Dockerfile is built into an image, it automatically downloads and installs the current version of `claude-code`. The resulting image will always have that version of `claude-code` installed in it, so to update to a newer version, you will need to rebuild the image with `claude-box rebuild`, or with `docker build --no-cache ...` if you built it manually (without `--no-cache`, docker reuses the cached layer and installs the same version again). You will not need to redo your login, settings, etc. when upgrading to an image with a newer version as all of the data is stored in `claude-config` and can be mounted to new containers.

## Limitations
`claude-box` stops `claude-code` from reading or changing anything outside the directory you start it in. It does not protect you from what `claude-code` writes *inside* that directory. Some files in a project run on your host later, outside the container, for example:

- `.git/hooks/*`, which run on your next `git commit`, `git push`, etc.
- `Makefile`, `package.json` scripts, `.envrc` and `.vscode/tasks.json`, which run when you use them

Review changes to files like these before running them on your host.

The container also has full network access, which `claude-code` needs to reach the API. So it limits what `claude-code` can access on your machine, not what it can send over the network.
