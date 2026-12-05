#!/usr/bin/env bash
# install.sh — install claude-local.
#
#   curl -fsSL https://raw.githubusercontent.com/miles990/claude-local/main/install.sh | bash
#   ./install.sh                      from a clone
#
# Everything is inside main(), called on the last line: a download cut short runs nothing.
set -euo pipefail

usage() {
  cat <<'EOF'
install.sh — install claude-local

  curl -fsSL https://raw.githubusercontent.com/miles990/claude-local/main/install.sh | bash
  ./install.sh                      from a clone

  --prefix DIR    install to DIR/bin (default: ~/.local)
  --no-skills     do not install agent-reach (the web search tool the model is pointed at)
  --no-doctor     do not run `claude-local doctor` at the end

Safe to run again. It never touches an existing config. What was at the target before
(a link into another project, or another program) is replaced, named in the output and
remembered; `claude-local uninstall` puts it back.

Written outside the prefix: the install record (~/.local/share/claude-local/install) and,
unless --no-skills, agent-reach (installed by uv into uv's own directories) and a link to
its skill in ~/.claude/skills.
EOF
}

TMP=""
main() {
  local RAW="${CLAUDE_LOCAL_RAW:-https://raw.githubusercontent.com/miles990/claude-local/main}"
  local ZIP="https://github.com/Panniantong/Agent-Reach/releases/latest/download/agent-reach.zip"
  local PREFIX="$HOME/.local" SKILLS=1 DOCTOR=1
  while [ $# -gt 0 ]; do
    case "$1" in
      --prefix) if [ $# -lt 2 ] || [ -z "$2" ]; then echo "install.sh: --prefix needs a directory" >&2; exit 2; fi; PREFIX="$2"; shift ;;
      --no-skills) SKILLS=0 ;;
      --no-doctor) DOCTOR=0 ;;
      -h|--help) usage; exit 0 ;;
      *) echo "install.sh: unknown option $1" >&2; exit 2 ;;
    esac
    shift
  done

  local ZH=0
  case "${CLAUDE_LOCAL_LANG:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}" in zh*) ZH=1 ;; esac
  # t <english> <中文>   (in the texts, every variable is written ${LIKE_THIS}: bash 3.2 in a
  # UTF-8 locale reads the first byte of a following full-width character into the name)
  t() { if [ "$ZH" = 1 ]; then printf '%s\n' "$2"; else printf '%s\n' "$1"; fi; }

  # The prefix is made absolute so that uninstall finds the same path from any directory.
  mkdir -p "$PREFIX/bin"
  PREFIX="$(cd "$PREFIX" && pwd -P)"
  local BIN="$PREFIX/bin" TARGET="$PREFIX/bin/claude-local"
  local STATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/claude-local"
  local MANIFEST="$STATE_DIR/install"

  # 1. the program. The copy next to this script is used only when this script is a real
  #    file; piped into bash there is no script path and the current directory is not trusted.
  local SRC="" self="${BASH_SOURCE[0]:-}" here=""
  if [ -n "$self" ] && [ -f "$self" ] && grep -q '^# install.sh — install claude-local' "$self" 2>/dev/null; then
    here="$(cd "$(dirname "$self")" && pwd -P)"
    if [ -f "$here/claude-local" ]; then SRC="$here/claude-local"; fi
  fi
  if [ -z "$SRC" ]; then
    TMP="$(mktemp)"
    trap 'rm -f "$TMP"' EXIT
    if ! curl -fsSL -m 60 -o "$TMP" "$RAW/claude-local" || ! head -1 "$TMP" | grep -q '^#!.*bash' || ! bash -n "$TMP"; then
      t "install.sh: could not download ${RAW}/claude-local" "install.sh：下載不到 ${RAW}/claude-local" >&2; exit 1
    fi
    SRC="$TMP"
  fi

  # 2. put it in place, remembering what was there
  mkdir -p "$STATE_DIR"
  local KIND=none RESTORE="" prev="" OLD="" KEEP=""
  if [ -f "$MANIFEST" ]; then prev="$(awk -F'\t' -v b="$TARGET" '$1 == b { print; exit }' "$MANIFEST")"; fi
  if [ -n "$prev" ]; then
    KIND="$(printf '%s\n' "$prev" | awk -F'\t' '{ print $2 }')"; RESTORE="$(printf '%s\n' "$prev" | awk -F'\t' '{ print $3 }')"
  fi
  if [ -L "$TARGET" ]; then
    OLD="$(readlink "$TARGET")"
    t "Replacing an existing link: ${TARGET} -> ${OLD} (remembered; claude-local uninstall puts it back)" \
      "換掉原本的連結：${TARGET} -> ${OLD}（記下來了，claude-local uninstall 會接回去）"
    KIND="link"; RESTORE="$OLD"; rm -f "$TARGET"
  elif [ -f "$TARGET" ] && ! grep -q '^# claude-local — run Claude Code against a model server' "$TARGET"; then
    KEEP="$TARGET.before-claude-local"
    if [ -e "$KEEP" ]; then
      t "install.sh: ${TARGET} is another program and ${KEEP} already exists; move one of them away and run this again." \
        "install.sh：${TARGET} 是別的程式，而 ${KEEP} 已經存在；先把其中一個移走再重跑。" >&2
      exit 1
    fi
    t "A different program was at ${TARGET}; it was moved to ${KEEP} (claude-local uninstall puts it back)" \
      "${TARGET} 原本是別的程式，已經搬到 ${KEEP}（claude-local uninstall 會放回去）"
    mv "$TARGET" "$KEEP"; KIND="file"; RESTORE="$KEEP"
  fi
  cp "$SRC" "$TARGET.new"; chmod 755 "$TARGET.new"; mv "$TARGET.new" "$TARGET"
  # the install record: one line per installed copy
  { if [ -f "$MANIFEST" ]; then awk -F'\t' -v b="$TARGET" '$1 != b' "$MANIFEST"; fi
    printf '%s\t%s\t%s\n' "$TARGET" "$KIND" "$RESTORE"; } > "$MANIFEST.new"
  mv "$MANIFEST.new" "$MANIFEST"
  local ver; ver="$("$TARGET" --version)"
  t "Installed ${ver} at ${TARGET}" "裝好了：${ver}，在 ${TARGET}"

  case ":$PATH:" in
    *":$BIN:"*) ;;
    *) t "${BIN} is not on your PATH. Add this line to your shell profile (~/.zshrc or ~/.bashrc), then open a new terminal:" \
         "${BIN} 不在 PATH 裡。把下面這一行加進 ~/.zshrc 或 ~/.bashrc，再開一個新的終端機："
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
        if uv tool install "$ZIP" && command -v agent-reach >/dev/null 2>&1; then
          agent-reach setup || t "agent-reach setup did not finish; run it yourself later." "agent-reach setup 沒有做完，之後自己再跑一次。"
        else
          t "agent-reach could not be installed. To do it by hand: uv tool install ${ZIP} && agent-reach setup" \
            "agent-reach 沒裝成。手動裝：uv tool install ${ZIP} && agent-reach setup"
        fi
      else
        t "agent-reach is not installed and installing it needs uv (https://docs.astral.sh/uv/). After installing uv: uv tool install ${ZIP} && agent-reach setup" \
          "agent-reach 還沒裝，裝它要先有 uv（https://docs.astral.sh/uv/）。裝好 uv 之後：uv tool install ${ZIP} && agent-reach setup"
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
}

main "$@"
