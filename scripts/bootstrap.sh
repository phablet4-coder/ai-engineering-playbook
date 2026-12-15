#!/usr/bin/env bash
# Sets up a macOS or Linux machine for the pipeline, the way checklists/machine-setup.md describes:
# checks every prerequisite, installs the tools that are missing, clones the playbook (and any project repos you
# name), then runs scripts/install.ps1 -RegisterMcp -SecurityAudit with PowerShell 7.
#
# Works for the base playbook (cloned to ~/github/ai-playbook) and for an organization playbook (cloned to
# ~/github/ai-playbook-<id>). When you run the copy inside a playbook clone, it finds which playbook that is
# (org/org.json and the clone's origin), so no option is needed.
#
# It is bash, not PowerShell, because a new machine may not have pwsh yet. Safe to run again at any time:
# it never deletes anything, skips repos that are already cloned, and only pulls a clone that is clean and on main.
#
# Usage (works from any folder):
#   bash bootstrap.sh                 check, install missing required tools, clone or update the playbook, run the installer
#   bash bootstrap.sh --check         only check and report; install nothing
#   bash bootstrap.sh --all           also install the optional tools (Aider, LM Studio) for a local-model machine
#   bash bootstrap.sh --org acme      set up the organization playbook <owner>/ai-playbook-acme in ~/github/ai-playbook-acme
#   bash bootstrap.sh my-app other    also clone <owner>/my-app and <owner>/other into ~/github
#
# Environment: PLAYBOOK_OWNER (GitHub account; default: the account of the clone this script is in, else the
# signed-in gh account), PLAYBOOK_REPO (owner/name of the playbook repo, when its name is not the folder name).
# Installs use Homebrew on macOS. On Linux, tools with no simple install are listed with the steps to follow.
# Exit code: 0 when every required tool is present and the steps ran, 1 otherwise.
# Written for the bash 3.2 that ships with macOS: no associative arrays, mapfile or ${var,,}.

set -u

INSTALL=1
INSTALL_OPTIONAL=0
ORG_ID=""
REPOS=""
while [ $# -gt 0 ]; do
    case "$1" in
        --install) INSTALL=1 ;;  # the default now; still accepted
        --check) INSTALL=0 ;;
        --all) INSTALL_OPTIONAL=1 ;;
        --org) [ $# -ge 2 ] || { echo "--org needs the organization id, for example: --org acme"; exit 2; }; shift; ORG_ID="$1" ;;
        --org=*) ORG_ID="${1#--org=}" ;;
        -h|--help) sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) echo "Unknown option: $1 (use --check, --all, --org <id> or --help)"; exit 2 ;;
        *) REPOS="$REPOS $1" ;;
    esac
    shift
done

# The playbook clone this script sits in, if any. Read from files, not with git: on a new Mac, the first call to
# /usr/bin/git opens the Apple developer tools dialog, and step 1 checks those first.
SCRIPT_DIR="$(cd "$(dirname "$0")" 2>/dev/null && pwd)"
SELF_PLAYBOOK="$(dirname "$SCRIPT_DIR")"
SELF_ORG=""
SELF_REPO=""
if [ -f "$SELF_PLAYBOOK/scripts/install.ps1" ]; then
    if [ -f "$SELF_PLAYBOOK/org/org.json" ]; then
        SELF_ORG="$(sed -n 's/^[[:space:]]*"id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$SELF_PLAYBOOK/org/org.json" | head -n 1)"
    fi
    if [ -f "$SELF_PLAYBOOK/.git/config" ]; then
        # The url line of [remote "origin"], made into owner/name.
        SELF_REPO="$(awk '/^\[remote "origin"\]/{o=1;next} /^\[/{o=0} o && $1=="url"{print $3; exit}' "$SELF_PLAYBOOK/.git/config" \
            | sed -n 's#^.*github\.com[:/]\([^/]*/[^/]*\)$#\1#p' | sed 's/\.git$//')"
    fi
fi
SELF_OWNER="${SELF_REPO%%/*}"
if [ -z "$ORG_ID" ]; then
    ORG_ID="$SELF_ORG"
elif [ -n "$SELF_REPO" ] && [ "$ORG_ID" != "$SELF_ORG" ]; then
    SELF_REPO=""  # --org names another playbook than the one this script is in
fi
case "$ORG_ID" in
    "") ;;
    *[!a-z0-9-]*) echo "The organization id '$ORG_ID' must have only lowercase letters, digits and hyphens (the id in org/org.json)."; exit 2 ;;
esac

GITHUB_DIR="$HOME/github"
if [ -n "$ORG_ID" ]; then FOLDER_NAME="ai-playbook-$ORG_ID"; else FOLDER_NAME="ai-playbook"; fi
PLAYBOOK="$GITHUB_DIR/$FOLDER_NAME"
# The GitHub account and the playbook repo. Set when they are known; step 4 asks gh for the account if not.
OWNER="${PLAYBOOK_OWNER:-$SELF_OWNER}"
PLAYBOOK_REPO="${PLAYBOOK_REPO:-$SELF_REPO}"

OS="$(uname -s)"
ARCH="$(uname -m)"
case "$OS" in
    Darwin) OSNAME="macOS" ;;
    Linux) OSNAME="Linux" ;;
    *) echo "This script is for macOS and Linux. On Windows follow checklists/machine-setup.md in PowerShell 7."; exit 2 ;;
esac

if [ -t 1 ]; then G=$'\033[32m'; Y=$'\033[33m'; R=$'\033[31m'; B=$'\033[1m'; N=$'\033[0m'; else G=""; Y=""; R=""; B=""; N=""; fi
ok()   { printf '  %sOK%s    %s\n' "$G" "$N" "$1"; }
warn() { printf '  %sWARN%s  %s\n' "$Y" "$N" "$1"; }
bad()  { printf '  %sFAIL%s  %s\n' "$R" "$N" "$1"; }
step() { printf '\n%s%s%s\n' "$B" "$1" "$N"; }

MISSING_REQUIRED=""
MISSING_OPTIONAL=""
PROBLEMS=0

# Folders the installers use that a fresh shell may not have on PATH yet. This run adds them; step 6 makes sure new
# terminals get them too (found on the first Mac run: everything installed, but pwsh was "not found" in Terminal).
PATH_DIRS="/opt/homebrew/bin /usr/local/bin $HOME/.local/bin $HOME/.lmstudio/bin"
ORIG_PATH="$PATH"
add_path_dirs() {
    for dir in $PATH_DIRS; do
        if [ -d "$dir" ]; then
            case ":$PATH:" in *":$dir:"*) ;; *) PATH="$dir:$PATH" ;; esac
        fi
    done
    export PATH
}
add_path_dirs
if [ "$OS" = "Darwin" ]; then PROFILE="$HOME/.zprofile"; else PROFILE="$HOME/.profile"; fi
# Never let git stop the script with a username, password or new-host prompt: fail and print the fix instead.
export GIT_TERMINAL_PROMPT=0
export GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new}"

step "Machine: $OSNAME $ARCH ($(uname -r))"

# --- 1. Package manager --------------------------------------------------------
if [ "$OSNAME" = "macOS" ]; then
    # git, Homebrew and most brew installs need Apple's developer tools, with the Xcode license accepted if Xcode
    # is installed. Without them every brew install fails and /usr/bin/git refuses to run, so check first.
    step "1. Apple developer tools"
    if ! xcode-select -p >/dev/null 2>&1; then
        if [ "$INSTALL" = 1 ]; then
            xcode-select --install >/dev/null 2>&1
            bad "Apple's command line tools are not installed. A window has opened: click Install, wait for it to finish, then re-run this script"
        else
            bad "Apple's command line tools are not installed. Run: xcode-select --install   (then re-run this script)"
        fi
        PROBLEMS=1
        XCODE_BLOCKED=1
    else
        git_out="$(/usr/bin/git --version 2>&1 </dev/null)"
        case "$git_out" in
            *license*|*License*)
                if [ "$INSTALL" = 1 ] && [ -t 0 ]; then
                    echo "  The Xcode license has not been accepted. Accepting it (sudo asks for your password)..."
                    sudo xcodebuild -license accept </dev/tty
                    git_out="$(/usr/bin/git --version 2>&1 </dev/null)"
                fi
                case "$git_out" in
                    *license*|*License*)
                        bad "The Xcode license has not been accepted. Run: sudo xcodebuild -license accept   (then re-run this script)"
                        PROBLEMS=1
                        XCODE_BLOCKED=1 ;;
                    *) ok "Xcode license accepted; $(xcode-select -p)" ;;
                esac ;;
            *) ok "$(xcode-select -p)" ;;
        esac
    fi
    if [ "${XCODE_BLOCKED:-0}" = 1 ]; then
        step "Stopped: fix the developer tools first. Nothing can be installed or cloned until then."
        exit 1
    fi

    step "1a. Homebrew"
    if command -v brew >/dev/null 2>&1; then
        ok "brew $(brew --version 2>/dev/null | head -n 1 | awk '{print $2}')"
    elif [ "$INSTALL" = 1 ]; then
        echo "  Installing Homebrew (it asks for your password)..."
        /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        if [ -x /opt/homebrew/bin/brew ]; then eval "$(/opt/homebrew/bin/brew shellenv)"; fi
        if [ -x /usr/local/bin/brew ]; then eval "$(/usr/local/bin/brew shellenv)"; fi
        if command -v brew >/dev/null 2>&1; then ok "brew installed"; else bad "Homebrew install failed"; PROBLEMS=1; fi
    else
        bad "brew not found. Install it from https://brew.sh, or run this script without --check"
        PROBLEMS=1
    fi
fi

# --- 2. Tools ------------------------------------------------------------------
# name | command | required (1) or optional (0) | why
TOOLS="git|git|1|Everything is a Git repo
gh|gh|1|Clone the private repos, pull requests
pwsh|pwsh|1|The playbook scripts and the Aider test wrapper
docker|docker|1|Every project runs and tests in Docker
node|node|1|The playbook MCP server (Node 20 or later)
claude|claude|1|Claude Code: tasks, tests, review
aider|aider|0|Drives the local model (only where it runs)
lms|lms|0|LM Studio CLI (only where the local model runs)
agy|agy|0|Antigravity: refines"

# How to install each tool. Prints nothing for a tool with no automatic install.
install_hint() {
    if [ "$OSNAME" = "macOS" ]; then
        case "$1" in
            git) echo "brew install git" ;;
            gh) echo "brew install gh" ;;
            pwsh) echo "brew install powershell" ;;
            docker) echo "brew install --cask docker-desktop" ;;
            node) echo "brew install node" ;;
            claude) echo "curl -fsSL https://claude.ai/install.sh | bash" ;;
            aider) echo "curl -LsSf https://aider.chat/install.sh | sh" ;;
            lms) echo "brew install --cask lm-studio" ;;
        esac
    else
        case "$1" in
            git) echo "sudo apt install git" ;;
            claude) echo "curl -fsSL https://claude.ai/install.sh | bash" ;;
            aider) echo "curl -LsSf https://aider.chat/install.sh | sh" ;;
        esac
    fi
}

manual_hint() {
    case "$1" in
        gh) echo "see https://github.com/cli/cli/blob/trunk/docs/install_linux.md" ;;
        pwsh) echo "see https://learn.microsoft.com/powershell/scripting/install/install-ubuntu (or: sudo snap install powershell --classic)" ;;
        docker) echo "Docker Engine with the compose plugin: https://docs.docker.com/engine/install/" ;;
        node) echo "Node 20 or later: https://nodejs.org/en/download" ;;
        lms) echo "start LM Studio once, then run ~/.lmstudio/bin/lms bootstrap" ;;
        agy) echo "Google's Antigravity download page; then add its bin folder to PATH" ;;
        *) echo "see checklists/machine-setup.md" ;;
    esac
}

tool_version() {
    case "$1" in
        git) git --version 2>/dev/null | awk '{print $3}' ;;
        gh) gh --version 2>/dev/null | head -n 1 | awk '{print $3}' ;;
        pwsh) pwsh -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' 2>/dev/null ;;
        docker) docker --version 2>/dev/null | sed 's/^Docker version //; s/,.*//' ;;
        node) node --version 2>/dev/null ;;
        claude) claude --version 2>/dev/null | head -n 1 ;;
        aider) aider --version 2>/dev/null | head -n 1 | awk '{print $NF}' ;;
        lms) lms version 2>/dev/null | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 ;;
        agy) agy --version 2>/dev/null | head -n 1 ;;
    esac
}

check_tools() {
    MISSING_REQUIRED=""
    MISSING_OPTIONAL=""
    while IFS='|' read -r name cmd required why; do
        if command -v "$cmd" >/dev/null 2>&1; then
            # </dev/null: a tool reading stdin would swallow the rest of the list.
            ver="$(tool_version "$name" </dev/null)"
            ok "$(printf '%-7s %-14s %s' "$name" "${ver:-(version unknown)}" "$why")"
        elif [ "$required" = 1 ]; then
            bad "$(printf '%-7s %-14s %s' "$name" "MISSING" "$why")"
            MISSING_REQUIRED="$MISSING_REQUIRED $name"
        else
            warn "$(printf '%-7s %-14s %s' "$name" "missing" "$why")"
            MISSING_OPTIONAL="$MISSING_OPTIONAL $name"
        fi
    done <<EOF
$TOOLS
EOF
}

step "2. Tools"
check_tools

TO_INSTALL="$MISSING_REQUIRED"
[ "$INSTALL_OPTIONAL" = 1 ] && TO_INSTALL="$TO_INSTALL $MISSING_OPTIONAL"
if [ "$INSTALL" = 1 ] && [ -n "$(echo $TO_INSTALL)" ]; then
    step "2a. Installing missing tools"
    for name in $TO_INSTALL; do
        hint="$(install_hint "$name")"
        if [ -z "$hint" ]; then
            warn "$name: install it by hand: $(manual_hint "$name")"
            continue
        fi
        case "$hint" in brew*) command -v brew >/dev/null 2>&1 || { warn "$name: needs Homebrew first"; continue; } ;; esac
        echo "  $name: $hint"
        if /bin/bash -c "$hint"; then ok "$name installed"; else bad "$name: install command failed"; fi
    done
    # The installers above may have added these.
    add_path_dirs
    hash -r 2>/dev/null
    step "2b. Tools after installing"
    check_tools
fi

if [ -n "$MISSING_REQUIRED$MISSING_OPTIONAL" ]; then
    echo
    if [ "$INSTALL" = 0 ]; then
        echo "  To install what is missing, re-run without --check, or by hand:"
    else
        echo "  Still missing. Install by hand, or re-run (optional tools install only with --all):"
    fi
    for name in $MISSING_REQUIRED $MISSING_OPTIONAL; do
        hint="$(install_hint "$name")"
        printf '    %-7s %s\n' "$name" "${hint:-$(manual_hint "$name")}"
    done
fi
[ -n "$MISSING_REQUIRED" ] && PROBLEMS=1

if command -v node >/dev/null 2>&1; then
    major="$(node --version 2>/dev/null | sed 's/^v//; s/\..*//')"
    if [ -n "$major" ] && [ "$major" -lt 20 ] 2>/dev/null; then
        if [ "$INSTALL" = 1 ] && [ "$OSNAME" = "macOS" ] && command -v brew >/dev/null 2>&1; then
            echo "  node $major is too old (the MCP server needs Node 20 or later). Updating it with Homebrew..."
            brew upgrade node >/dev/null 2>&1 || brew install node
            add_path_dirs
            hash -r 2>/dev/null
            major="$(node --version 2>/dev/null | sed 's/^v//; s/\..*//')"
        fi
        if [ -n "$major" ] && [ "$major" -lt 20 ] 2>/dev/null; then
            bad "node $major is too old: the MCP server needs Node 20 or later ($(command -v node))"
            PROBLEMS=1
        else
            ok "node $(node --version 2>/dev/null)"
        fi
    fi
fi

# --- 3. Services and sign-in ---------------------------------------------------
step "3. Services and sign-in"
if command -v docker >/dev/null 2>&1; then
    DOCKER_UP=0
    docker info >/dev/null 2>&1 && DOCKER_UP=1
    if [ "$DOCKER_UP" = 0 ] && [ "$INSTALL" = 1 ] && [ "$OSNAME" = "macOS" ] && open -a Docker >/dev/null 2>&1; then
        # The first start shows Docker's terms and a sign-in screen: accept the terms; the sign-in can be skipped.
        printf '  Starting Docker Desktop (on the first start, accept its terms in the window that opens)'
        waited=0
        while [ "$waited" -lt 180 ]; do
            if docker info >/dev/null 2>&1; then DOCKER_UP=1; break; fi
            printf '.'
            sleep 5
            waited=$((waited + 5))
        done
        echo
    fi
    if [ "$DOCKER_UP" = 1 ]; then
        ok "Docker is running"
    elif [ "$OSNAME" = "macOS" ]; then
        bad "Docker is installed but not running: open Docker Desktop (open -a Docker), wait for it to start, re-run"
        PROBLEMS=1
    else
        bad "Docker is not reachable: start it (sudo systemctl start docker) and let your user run it without sudo (sudo usermod -aG docker \$USER, then log out and back in)"
        PROBLEMS=1
    fi
    if docker compose version >/dev/null 2>&1; then ok "docker compose $(docker compose version --short 2>/dev/null)"; else bad "docker compose plugin missing"; PROBLEMS=1; fi
    if [ "$OSNAME" = "macOS" ] && [ "$ARCH" = "arm64" ]; then
        warn "Apple silicon: pinned Docker images need an arm64 build, or platform: linux/amd64 in compose.yaml"
    fi
fi

# The security scan and probe images take about 4.5 GB; projects and their images need more.
free_kb="$(df -Pk "$HOME" 2>/dev/null | awk 'NR==2 {print $4}')"
if [ -n "$free_kb" ]; then
    free_gb=$((free_kb / 1024 / 1024))
    if [ "$free_gb" -lt 10 ]; then
        warn "Only $free_gb GB free on the disk of $HOME. Keep 10 GB free: the security tool images alone use about 4.5 GB"
    else
        ok "$free_gb GB free on the disk of $HOME"
    fi
fi

GH_OK=0
GH_USER=""
if command -v gh >/dev/null 2>&1; then
    if ! gh auth status >/dev/null 2>&1 && [ "$INSTALL" = 1 ] && [ -t 0 ]; then
        echo "  GitHub CLI is not signed in. Starting gh auth login (choose GitHub.com, and yes to authenticate Git):"
        gh auth login </dev/tty
    fi
    if gh auth status >/dev/null 2>&1; then
        GH_USER="$(gh api user --jq .login 2>/dev/null)"
        ok "GitHub CLI signed in as ${GH_USER:-(unknown)}"
        GH_OK=1
        # Lets git pull over HTTPS with the gh sign-in, so a pull never stops at a password prompt.
        gh auth setup-git >/dev/null 2>&1
    else
        bad "GitHub CLI is not signed in. Run: gh auth login   (then re-run this script)"
        PROBLEMS=1
    fi
fi

if command -v claude >/dev/null 2>&1; then
    if [ -d "$HOME/.claude" ]; then ok "Claude Code has been started before (~/.claude exists)"
    else warn "Claude Code has not been started yet: run claude once to sign in, then /exit"; fi
fi

if command -v lms >/dev/null 2>&1; then
    if curl -fsS --max-time 3 http://localhost:1234/v1/models >/dev/null 2>&1; then ok "LM Studio server answers on localhost:1234"
    else warn "LM Studio server is not answering on localhost:1234 (only needed when the local model runs)"; fi
fi

# --- 4. Repos ------------------------------------------------------------------
# Clone owner/name into ~/github/name, or check and fast-forward an existing clone.
clone_or_update() {
    repo="$1"; dest="$2"
    if [ -d "$dest/.git" ]; then
        origin="$(git -C "$dest" remote get-url origin 2>/dev/null </dev/null)"
        case "$origin" in
            *"$repo"|*"$repo.git") ;;
            "")
                bad "$dest has a .git folder but no origin remote, so it is not a clone of $repo (an empty repo, or a clone that did not finish). Look inside with: ls -la $dest"
                bad "If it holds nothing you need, move it aside and re-run: mv $dest $dest.old"
                return 1 ;;
            *) bad "$dest exists but its origin is '$origin', not $repo. Left alone."; return 1 ;;
        esac
        branch="$(git -C "$dest" rev-parse --abbrev-ref HEAD 2>/dev/null)"
        # Only changes to tracked files block the pull. New files (a .DS_Store, a scratch note) are safe: git refuses
        # the pull by itself if one would be overwritten, and that is reported below.
        if [ -n "$(git -C "$dest" status --porcelain --untracked-files=no 2>/dev/null)" ]; then
            warn "$dest has uncommitted changes (branch $branch). Not pulled. See them with: git -C $dest status --short"
        elif [ "$branch" != "main" ]; then
            warn "$dest is on branch $branch, not main. Not pulled."
        elif pull_err="$(git -C "$dest" pull --ff-only -q 2>&1 </dev/null)"; then
            ok "$dest up to date with origin/main ($(git -C "$dest" rev-parse --short HEAD))"
            untracked="$(git -C "$dest" status --porcelain 2>/dev/null | grep -c '^??')"
            [ "$untracked" -gt 0 ] && warn "$dest has $untracked new file(s) not in git (left alone). See them with: git -C $dest status --short"
        else
            case "$pull_err" in
                *"would be overwritten"*)
                    bad "$dest: a new file there has the same name as one coming from GitHub, so git did not pull."
                    bad "Move it aside and re-run. Details: $(printf '%s' "$pull_err" | head -n 3 | tr '\n' ' ')"
                    return 1 ;;
            esac
            case "$origin" in
                https://*)
                    bad "$dest: git could not sign in over HTTPS (origin $origin)."
                    bad "Use SSH: git -C $dest remote set-url origin git@github.com:$repo.git   or keep HTTPS: gh auth setup-git" ;;
                *)
                    bad "$dest: git pull --ff-only failed: $(printf '%s' "$pull_err" | head -n 2 | tr '\n' ' ')"
                    bad "Check the SSH key with: ssh -T git@github.com" ;;
            esac
            return 1
        fi
        return 0
    elif [ -e "$dest" ]; then
        bad "$dest exists but is not a Git clone. Move it aside, then re-run."
        return 1
    fi
    if [ "$GH_OK" != 1 ]; then
        bad "Cannot clone $repo: GitHub CLI is not signed in"
        return 1
    fi
    if gh repo clone "$repo" "$dest" -- -q; then
        ok "Cloned $repo to $dest"
    else
        bad "Clone of $repo failed"
        return 1
    fi
}

# Files the OS makes in every folder (Finder's .DS_Store and friends) go in the user's global git ignore, so they
# never show up as changes in any repo. Uses core.excludesfile when it is set, otherwise git's default file.
ignore_os_files() {
    ignore_file="$(git config --global core.excludesfile 2>/dev/null)"
    case "$ignore_file" in "~/"*) ignore_file="$HOME/${ignore_file#\~/}" ;; esac
    [ -z "$ignore_file" ] && ignore_file="${XDG_CONFIG_HOME:-$HOME/.config}/git/ignore"
    mkdir -p "$(dirname "$ignore_file")"
    added=""
    for pattern in .DS_Store ._* .Spotlight-V100 .Trashes; do
        if ! grep -qxF "$pattern" "$ignore_file" 2>/dev/null; then
            printf '%s\n' "$pattern" >> "$ignore_file"
            added="$added $pattern"
        fi
    done
    if [ -n "$added" ]; then ok "Git now ignores macOS folder files in every repo (added$added to $ignore_file)"
    else ok "Git already ignores macOS folder files ($ignore_file)"; fi
}

step "4. Repos in $GITHUB_DIR"
if command -v git >/dev/null 2>&1; then
    mkdir -p "$GITHUB_DIR"
    [ "$OSNAME" = "macOS" ] && ignore_os_files
    # Old locations from before ~/github was the rule. On macOS ~/GitHub is the same folder (the disk ignores case).
    for old in "$HOME/$FOLDER_NAME" "$HOME/Documents/GitHub/$FOLDER_NAME" "$HOME/Developer/$FOLDER_NAME"; do
        [ -d "$old/.git" ] && warn "Old playbook clone at $old. The playbook expects $PLAYBOOK; delete the old one once nothing uses it."
    done
    [ -z "$OWNER" ] && OWNER="$GH_USER"
    [ -z "$PLAYBOOK_REPO" ] && [ -n "$OWNER" ] && PLAYBOOK_REPO="$OWNER/$FOLDER_NAME"
    if [ -z "$PLAYBOOK_REPO" ]; then
        bad "No GitHub account known for the playbook: sign in to gh, or set PLAYBOOK_OWNER (or PLAYBOOK_REPO=owner/name) and re-run"
        PROBLEMS=1
    else
        echo "  Playbook: $PLAYBOOK_REPO -> $PLAYBOOK"
        clone_or_update "$PLAYBOOK_REPO" "$PLAYBOOK" || PROBLEMS=1
    fi
    for name in $REPOS; do
        case "$name" in */*) repo="$name"; name="${name##*/}" ;; *) repo="$OWNER/$name" ;; esac
        case "$repo" in /*) bad "No GitHub account known for $name: write it as owner/$name"; PROBLEMS=1; continue ;; esac
        clone_or_update "$repo" "$GITHUB_DIR/$name" || PROBLEMS=1
    done
else
    bad "git is missing, so nothing was cloned"
fi

# --- 5. Playbook installer -----------------------------------------------------
step "5. Playbook installer (install.ps1 -RegisterMcp -SecurityAudit)"
if [ ! -f "$PLAYBOOK/scripts/install.ps1" ]; then
    bad "No playbook at $PLAYBOOK yet: fix the steps above and re-run"
    PROBLEMS=1
elif ! command -v pwsh >/dev/null 2>&1; then
    bad "pwsh is missing: install PowerShell 7 and re-run"
    PROBLEMS=1
elif ! command -v node >/dev/null 2>&1 || ! command -v claude >/dev/null 2>&1; then
    warn "node or claude is missing, so the MCP server is not registered. Running the installer without -RegisterMcp."
    pwsh -NoProfile -File "$PLAYBOOK/scripts/install.ps1" -SecurityAudit || PROBLEMS=1
else
    pwsh -NoProfile -File "$PLAYBOOK/scripts/install.ps1" -RegisterMcp -SecurityAudit || PROBLEMS=1
fi

# --- 6. PATH for new terminals -------------------------------------------------
# This run found some tools only because it added their folders to PATH itself. Put those folders in the login
# profile, so a new Terminal window finds pwsh, gh, node and the rest too. Never adds a line twice.
step "6. PATH for new terminals ($PROFILE)"
path_fixed=0
for dir in $PATH_DIRS; do
    [ -d "$dir" ] || continue
    case ":$ORIG_PATH:" in *":$dir:"*) continue ;; esac
    if [ -x "$dir/brew" ]; then
        line="eval \"\$($dir/brew shellenv)\""
    else
        line="export PATH=\"$dir:\$PATH\""
    fi
    if [ -f "$PROFILE" ] && grep -qF "$line" "$PROFILE"; then
        ok "$dir is already in $PROFILE (open a new Terminal window to pick it up)"
    else
        printf '\n# Added by ai-playbook bootstrap.sh\n%s\n' "$line" >> "$PROFILE"
        ok "Added $dir to $PROFILE"
    fi
    path_fixed=1
done
if [ "$path_fixed" = 1 ]; then
    warn "Close this Terminal window and open a new one (or run: source $PROFILE) before typing pwsh."
else
    ok "Every tool folder is already on PATH"
fi

# --- Summary -------------------------------------------------------------------
step "Summary"
[ -n "$MISSING_REQUIRED" ] && bad "Required tools missing:$MISSING_REQUIRED"
[ -n "$MISSING_OPTIONAL" ] && warn "Optional tools missing:$MISSING_OPTIONAL (needed only for the local model or for refining with Antigravity)"
if [ "$PROBLEMS" = 0 ]; then
    ok "The foundation is in place. Next: run checklists/live-test.md in pwsh (see $PLAYBOOK/checklists/live-test.md)."
    exit 0
fi
bad "Fix the FAIL lines above, then run this script again. It is safe to repeat."
exit 1
