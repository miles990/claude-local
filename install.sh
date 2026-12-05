#!/usr/bin/env bash
# install.sh — install claude-local.
#
#   curl -fsSL https://raw.githubusercontent.com/miles990/claude-local/main/install.sh | bash
#   ./install.sh                      from a clone
#
#   --prefix DIR    install to DIR/bin (default: ~/.local)
#   --no-skills     do not install agent-reach (the web search tool the model is pointed at)
#   --no-doctor     do not run `claude-local doctor` at the end
#
# Safe to run again. It never touches an existing config. If the target is a link into
# another project, the link is replaced, the old target is printed and remembered, and
# `claude-local uninstall` puts it back.
set -euo pipefail

RAW="${CLAUDE_LOCAL_RAW:-https://raw.githubusercontent.com/miles990/claude-local/main}"
AGENT_REACH_ZIP="https://github.com/Panniantong/Agent-Reach/releases/latest/download/agent-reach.zip"
PREFIX="$HOME/.local"; SKILLS=1; DOCTOR=1
while [ $# -gt 0 ]; do
  case "$1" in
    --prefix) PREFIX="${2:?--prefix needs a directory}"; shift ;;
    --no-skills) SKILLS=0 ;;
    --no-doctor) DOCTOR=0 ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "install.sh: unknown option $1" >&2; exit 2 ;;
  esac
  shift
done

case "${CLAUDE_LOCAL_LANG:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}" in zh*) ZH=1 ;; *) ZH=0 ;; esac
# t <english> <中文>
t() { if [ "$ZH" = 1 ]; then printf '%s\n' "$2"; else printf '%s\n' "$1"; fi; }

BIN="$PREFIX/bin"; TARGET="$BIN/claude-local"
STATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/claude-local"; MANIFEST="$STATE_DIR/install"

# 1. the program: from this clone, or downloaded
SRC=""; TMP=""
HERE="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || true)"
if [ -n "$HERE" ] && [ -f "$HERE/claude-local" ] && [ -f "$HERE/install.sh" ]; then
  SRC="$HERE/claude-local"
else
  TMP="$(mktemp)"
  if ! curl -fsSL -m 60 -o "$TMP" "$RAW/claude-local" || ! head -1 "$TMP" | grep -q '^#!.*bash' || ! bash -n "$TMP"; then
    rm -f "$TMP"; t "install.sh: could not download $RAW/claude-local" "install.sh：下載不到 $RAW/claude-local" >&2; exit 1
  fi
  SRC="$TMP"
fi

# 2. put it in place
mkdir -p "$BIN" "$STATE_DIR"
REPLACED="$( [ -f "$MANIFEST" ] && sed -n 's/^replaced=//p' "$MANIFEST" | tail -1 || true )"
if [ -L "$TARGET" ]; then
  OLD="$(readlink "$TARGET")"
  t "Replacing an existing link: $TARGET -> $OLD (remembered; \`claude-local uninstall\` puts it back)" \
    "換掉原本的連結：$TARGET -> $OLD（記下來了，claude-local uninstall 會接回去）"
  REPLACED="$OLD"; rm -f "$TARGET"
elif [ -f "$TARGET" ] && ! grep -q '^# claude-local — run Claude Code against a model server' "$TARGET"; then
  KEEP="$TARGET.before-claude-local"
  t "A different program was at $TARGET; it was moved to $KEEP" "$TARGET 原本是別的程式，已經改名成 $KEEP"
  mv "$TARGET" "$KEEP"
fi
cp "$SRC" "$TARGET.new"; chmod 755 "$TARGET.new"; mv "$TARGET.new" "$TARGET"
[ -z "$TMP" ] || rm -f "$TMP"
{ printf 'bin=%s\n' "$TARGET"; [ -z "$REPLACED" ] || printf 'replaced=%s\n' "$REPLACED"; } > "$MANIFEST"
t "Installed $("$TARGET" --version) at $TARGET" "裝好了：$("$TARGET" --version)，在 $TARGET"

case ":$PATH:" in
  *":$BIN:"*) ;;
  *) t "$BIN is not on your PATH. Add this line to your shell profile (~/.zshrc or ~/.bashrc), then open a new terminal:" \
       "$BIN 不在 PATH 裡。把下面這一行加進 ~/.zshrc 或 ~/.bashrc，再開一個新的終端機："
     # shellcheck disable=SC2016   # the user pastes this line: $PATH must stay literal
     printf '  export PATH="%s:$PATH"\n' "$BIN" ;;
esac

# 3. Claude Code itself: never installed silently
if ! command -v claude >/dev/null 2>&1; then
  t "Claude Code is not installed. Install it with the official command, then run: claude-local doctor" \
    "還沒裝 Claude Code。用官方的指令裝好，再跑 claude-local doctor："
  echo "  curl -fsSL https://claude.ai/install.sh | bash"
  exit 0
fi

# 4. the search tool the model is told to use
if [ "$SKILLS" = 1 ]; then
  if ! command -v agent-reach >/dev/null 2>&1; then
    if command -v uv >/dev/null 2>&1; then
      t "Installing agent-reach (web search and page reading for the model; --no-skills skips this)…" \
        "安裝 agent-reach（讓模型能上網搜尋、讀網頁；不要裝就加 --no-skills）…"
      if uv tool install "$AGENT_REACH_ZIP" && command -v agent-reach >/dev/null 2>&1; then
        agent-reach setup || t "agent-reach setup did not finish; run it yourself later." "agent-reach setup 沒有做完，之後自己再跑一次。"
      else
        t "agent-reach could not be installed. To do it by hand: uv tool install $AGENT_REACH_ZIP && agent-reach setup" \
          "agent-reach 沒裝成。手動裝：uv tool install $AGENT_REACH_ZIP && agent-reach setup"
      fi
    else
      t "agent-reach is not installed and installing it needs uv (https://docs.astral.sh/uv/). After installing uv: uv tool install $AGENT_REACH_ZIP && agent-reach setup" \
        "agent-reach 還沒裝，裝它要先有 uv（https://docs.astral.sh/uv/）。裝好 uv 之後：uv tool install $AGENT_REACH_ZIP && agent-reach setup"
    fi
  fi
  # its skill, linked for Claude Code
  if command -v agent-reach >/dev/null 2>&1 && [ ! -e "$HOME/.claude/skills/agent-reach" ]; then
    mkdir -p "$HOME/.claude/skills"
    if agent-reach skill link "$HOME/.claude/skills" >/dev/null 2>&1; then
      t "Linked the agent-reach skill for Claude Code." "把 agent-reach 的 skill 連給 Claude Code 了。"
    else
      t "Could not link the agent-reach skill; run: agent-reach skill link ~/.claude/skills" "agent-reach 的 skill 沒連上；自己跑：agent-reach skill link ~/.claude/skills"
    fi
  fi
fi

# 5. the check
if [ "$DOCTOR" = 1 ]; then
  echo
  "$TARGET" doctor || true
fi
