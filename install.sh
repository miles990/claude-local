#!/usr/bin/env bash
# install.sh — install claude-local.
#
#   curl -fsSL https://raw.githubusercontent.com/miles990/claude-local/main/install.sh | bash
#   ./install.sh                      在 clone 下來的資料夾裡
#
# 全部都在 main() 裡，最後一行才呼叫：下載到一半斷掉的話什麼都不會執行。
# 訊息裡的變數一律寫成 ${名字}：bash 3.2 在 UTF-8 語系下會把後面全形字的第一個位元組讀進變數名字。
set -euo pipefail

usage() {
  cat <<'EOF'
install.sh：安裝 claude-local

  curl -fsSL https://raw.githubusercontent.com/miles990/claude-local/main/install.sh | bash
  ./install.sh                      在 clone 下來的資料夾裡

  --prefix 目錄   裝到 目錄/bin（預設 ~/.local）
  --no-skills     不要裝 agent-reach（模型用它上網搜尋）
  --no-doctor     裝完不要跑 claude-local doctor

可以重跑，不會動已經有的設定。目標位置原本的東西（連到別的專案的連結，或別的程式）
會被換掉、印出來並記下來；claude-local uninstall 會放回去。

CLAUDE_LOCAL_REF=v0.3.1 這樣的環境變數可以指定要裝哪一個標籤的版本（預設 main 分支）。

寫在 --prefix 以外的東西：安裝紀錄（~/.local/share/claude-local/install）；沒加 --no-skills 時
還有 uv 裝的 agent-reach（在 uv 自己的目錄）與 ~/.claude/skills 裡它的 skill 連結。
EOF
}

TMP=""
main() {
  # 從哪裡抓 claude-local：預設是 main 分支；CLAUDE_LOCAL_REF 可以指定標籤（例：v0.3.1）
  local RAW="${CLAUDE_LOCAL_RAW:-https://raw.githubusercontent.com/miles990/claude-local/${CLAUDE_LOCAL_REF:-main}}"
  local ZIP="https://github.com/Panniantong/Agent-Reach/releases/latest/download/agent-reach.zip"
  local PREFIX="$HOME/.local" SKILLS=1 DOCTOR=1
  while [ $# -gt 0 ]; do
    case "$1" in
      --prefix) if [ $# -lt 2 ] || [ -z "$2" ]; then echo "install.sh：--prefix 後面要接一個目錄" >&2; exit 2; fi; PREFIX="$2"; shift ;;
      --no-skills) SKILLS=0 ;;
      --no-doctor) DOCTOR=0 ;;
      -h|--help) usage; exit 0 ;;
      *) echo "install.sh：不認得 $1" >&2; exit 2 ;;
    esac
    shift
  done

  # 把 prefix 變成完整路徑，uninstall 從哪個目錄跑都找得到同一個位置。
  mkdir -p "$PREFIX/bin"
  PREFIX="$(cd "$PREFIX" && pwd -P)"
  local BIN="$PREFIX/bin" TARGET="$PREFIX/bin/claude-local"
  local STATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/claude-local"
  local MANIFEST="$STATE_DIR/install"

  # 1. 程式本體。只有這支腳本是一個真的檔案時才用它旁邊那一份；
  #    用管線餵給 bash 時沒有腳本路徑，不相信目前所在的目錄，一律下載。
  local SRC="" self="${BASH_SOURCE[0]:-}" here=""
  if [ -n "$self" ] && [ -f "$self" ] && grep -q '^# install.sh — install claude-local' "$self" 2>/dev/null; then
    here="$(cd "$(dirname "$self")" && pwd -P)"
    if [ -f "$here/claude-local" ]; then SRC="$here/claude-local"; fi
  fi
  if [ -z "$SRC" ]; then
    TMP="$(mktemp)"
    trap 'rm -f "$TMP"' EXIT
    if ! curl -fsSL -m 60 -o "$TMP" "$RAW/claude-local" || ! head -1 "$TMP" | grep -q '^#!.*bash' || ! bash -n "$TMP"; then
      echo "install.sh：下載不到 ${RAW}/claude-local" >&2; exit 1
    fi
    SRC="$TMP"
  fi

  # 2. 放到位，並記下原本在那裡的東西
  mkdir -p "$STATE_DIR"
  local KIND=none RESTORE="" SKILL="" prev="" OLD="" KEEP=""
  if [ -f "$MANIFEST" ]; then prev="$(awk -F'\t' -v b="$TARGET" '$1 == b { print; exit }' "$MANIFEST")"; fi
  if [ -n "$prev" ]; then
    KIND="$(printf '%s\n' "$prev" | awk -F'\t' '{ print $2 }')"; RESTORE="$(printf '%s\n' "$prev" | awk -F'\t' '{ print $3 }')"; SKILL="$(printf '%s\n' "$prev" | awk -F'\t' '{ print $4 }')"
  fi
  if [ -L "$TARGET" ]; then
    OLD="$(readlink "$TARGET")"
    echo "換掉原本的連結：${TARGET} -> ${OLD}（記下來了，claude-local uninstall 會接回去）"
    KIND="link"; RESTORE="$OLD"; rm -f "$TARGET"
  elif [ -f "$TARGET" ] && ! grep -q '^# claude-local — run Claude Code against a model server' "$TARGET"; then
    KEEP="$TARGET.before-claude-local"
    if [ -e "$KEEP" ]; then
      echo "install.sh：${TARGET} 是別的程式，而 ${KEEP} 已經存在；先把其中一個移走再重跑。" >&2
      exit 1
    fi
    echo "${TARGET} 原本是別的程式，已經搬到 ${KEEP}（claude-local uninstall 會放回去）"
    mv "$TARGET" "$KEEP"; KIND="file"; RESTORE="$KEEP"
  fi
  cp "$SRC" "$TARGET.new"; chmod 755 "$TARGET.new"; mv "$TARGET.new" "$TARGET"
  # 安裝紀錄：一份一行（路徑、原本是什麼、原本的東西、這次建立的 skill 連結）
  record() {
    { if [ -f "$MANIFEST" ]; then awk -F'\t' -v b="$TARGET" '$1 != b' "$MANIFEST"; fi
      printf '%s\t%s\t%s\t%s\n' "$TARGET" "$KIND" "$RESTORE" "$SKILL"; } > "$MANIFEST.new"
    mv "$MANIFEST.new" "$MANIFEST"
  }
  record
  local ver; ver="$("$TARGET" --version)"
  echo "裝好了：${ver}，在 ${TARGET}"

  case ":$PATH:" in
    *":$BIN:"*) ;;
    *) echo "${BIN} 不在 PATH 裡。把下面這一行加進 ~/.zshrc，再開一個新的終端機："
       # shellcheck disable=SC2016   # 這一行是給使用者貼的，$PATH 要原樣印出來
       printf '  export PATH="%s:$PATH"\n' "$BIN" ;;
  esac

  # 3. Claude Code 本身：不替使用者偷偷安裝
  if ! command -v claude >/dev/null 2>&1; then
    echo "還沒裝 Claude Code。用官方的指令裝好，再跑 claude-local doctor："
    echo "  curl -fsSL https://claude.ai/install.sh | bash"
    exit 0
  fi

  # 4. 模型被告知要用的搜尋工具
  if [ "$SKILLS" = 1 ]; then
    if ! command -v agent-reach >/dev/null 2>&1; then
      if command -v uv >/dev/null 2>&1; then
        echo "安裝 agent-reach（讓模型能上網搜尋、讀網頁；不要裝就加 --no-skills）…"
        if uv tool install "$ZIP" && command -v agent-reach >/dev/null 2>&1; then
          agent-reach setup || echo "agent-reach setup 沒有做完，之後自己再跑一次。"
        else
          echo "agent-reach 沒裝成。手動裝：uv tool install ${ZIP} && agent-reach setup"
        fi
      else
        echo "agent-reach 還沒裝，裝它要先有 uv（https://docs.astral.sh/uv/）。裝好 uv 之後：uv tool install ${ZIP} && agent-reach setup"
      fi
    fi
    # 它的 skill，連給 Claude Code
    if command -v agent-reach >/dev/null 2>&1 && [ ! -e "$HOME/.claude/skills/agent-reach" ]; then
      mkdir -p "$HOME/.claude/skills"
      if agent-reach skill link "$HOME/.claude/skills" >/dev/null 2>&1; then
        echo "把 agent-reach 的 skill 連給 Claude Code 了（${HOME}/.claude/skills/agent-reach；claude-local uninstall 會移除這個連結）。"
        SKILL="$HOME/.claude/skills/agent-reach"; record
      else
        echo "agent-reach 的 skill 沒連上；自己跑：agent-reach skill link ~/.claude/skills"
      fi
    fi
  fi

  # 5. 檢查
  if [ "$DOCTOR" = 1 ]; then
    echo
    "$TARGET" doctor || true
  fi
}

main "$@"
