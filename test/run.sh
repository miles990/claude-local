#!/usr/bin/env bash
# test/run.sh — the tests. Needs bash, curl and python3 (python3 only runs the fake server).
# Everything runs in a temporary HOME with a stub `claude`; nothing on this machine is touched.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SH=bash; [ -x /bin/bash ] && SH=/bin/bash          # on macOS this is bash 3.2, the oldest one supported
T="$(mktemp -d)"; PASS=0; FAIL=0
cleanup() { if [ -n "${SRV:-}" ]; then kill "$SRV" 2>/dev/null; wait "$SRV" 2>/dev/null; fi; rm -rf "$T"; }
trap cleanup EXIT

ok() { PASS=$((PASS + 1)); }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL: %s\n' "$1"; [ -z "${2:-}" ] || printf '      %s\n' "$2" | head -12; }
has() { case "$2" in *"$1"*) ok ;; *) bad "$3" "wanted: $1 | got: $2" ;; esac; }
hasnt() { case "$2" in *"$1"*) bad "$3" "did not want: $1 | got: $2" ;; *) ok ;; esac; }
eq() { if [ "$1" = "$2" ]; then ok; else bad "$3" "wanted: $2 | got: $1"; fi; }

# ---- stubs: claude prints what it was given ----
STUB="$T/stub"; mkdir -p "$STUB"
cat > "$STUB/claude" <<'EOS'
#!/usr/bin/env bash
[ "${1:-}" = --version ] && { echo "9.9.9 (Claude Code)"; exit 0; }
echo "BASE=${ANTHROPIC_BASE_URL:-} MODEL=${ANTHROPIC_MODEL:-} TOKEN=${ANTHROPIC_AUTH_TOKEN:-} CTX=${CLAUDE_CODE_MAX_CONTEXT_TOKENS:-unset}"
for a in "$@"; do printf 'ARG<%s>\n' "$(printf '%s' "$a" | tr '\n' '|')"; done
EOS
chmod +x "$STUB/claude"
# A PATH with only what a fresh machine has: no jq, no python, no agent-reach.
MIN="$T/min"; mkdir -p "$MIN"
for c in bash sh curl awk sed grep tr head tail cat rm mktemp date mkdir cp mv chmod cmp ln rmdir readlink dirname env; do
  p="$(command -v "$c" 2>/dev/null)" && ln -s "$p" "$MIN/$c"
done
BASEPATH="$STUB:$MIN"

# ---- the fake server ----
STATE="$T/state.json"; echo '{}' > "$STATE"
python3 "$ROOT/test/fake-server.py" "$STATE" "$T/port" & SRV=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [ -s "$T/port" ] && break; sleep 0.2; done
PORT="$(cat "$T/port")"; URL="http://127.0.0.1:$PORT"
state() { printf '%s' "$1" > "$STATE"; }
GATEWAY='{"models":{"data":[{"id":"embed","context_length":2048},{"id":"main","object":"model","status":{"value":"loaded","serves_title":"Test Model 35B","context_tokens":262144}}]},"key":"sekret"}'
PLAIN='{"models":{"object":"list","data":[{"id":"first-model","object":"model"},{"id":"other","object":"model"}]}}'

# run <home> [VAR=value…] -- args…   → OUT (stdout+stderr), RC
run() {
  local home="$1"; shift; local envs=()
  while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
  OUT="$(env -i HOME="$home" PATH="$BASEPATH" LANG=C CLAUDE_LOCAL_PROBE_PORTS="$PORT" ${envs[@]+"${envs[@]}"} "$SH" "$ROOT/claude-local" "$@" 2>&1 </dev/null)"; RC=$?
}
newhome() { H="$T/home.$RANDOM$RANDOM"; mkdir -p "$H"; }

# 1. auto-detect by port: first model in the list, no key, context unknown
state "$PLAIN"; newhome; run "$H" -- -p hi
eq "$RC" 0 "probe: starts"
has "BASE=$URL MODEL=first-model TOKEN=local CTX=unset" "$OUT" "probe: env for claude"
has "context size unknown" "$OUT" "probe: says the context is unknown"
has "ARG<--strict-mcp-config>" "$OUT" "lean by default"
has "ARG<--append-system-prompt>" "$OUT" "identity sentence added"
has 'local model "first-model"' "$OUT" "identity names the model"
has "There is no web search here" "$OUT" "no agent-reach: says there is no search"
eq "$(printf '%s\n' "$OUT" | tail -2 | tr '\n' ' ')" "ARG<--disallowedTools> ARG<WebSearch> " "WebSearch is disallowed, last on the line"
has "ARG<-p>" "$OUT" "user args passed through"

# 2. the macmini-setup adapter: gateway address and key from its file, model main, title and context from the server
state "$GATEWAY"; newhome; mkdir -p "$H/.config/macmini-setup"
printf 'LLM_BASE_URL=%s/v1\nLLM_API_KEY="sekret"\n' "$URL" > "$H/.config/macmini-setup/llm.env"
run "$H" CLAUDE_LOCAL_PROBE_PORTS=1 -- -p hi
has "BASE=$URL MODEL=main TOKEN=sekret CTX=262144" "$OUT" "adapter: env for claude"
has "Using local model Test Model 35B (context 256K)" "$OUT" "adapter: start line"
# 3. a config file wins over the adapter; the environment wins over the config
mkdir -p "$H/.config/claude-local"; printf 'base_url=%s\nmodel=embed\napi_key=sekret\n' "$URL" > "$H/.config/claude-local/config"
run "$H" -- -p hi; has "MODEL=embed TOKEN=sekret CTX=2048" "$OUT" "config over adapter (context_length read)"
has "has a 2K context" "$OUT" "small context warning"
run "$H" CLAUDE_LOCAL_MODEL=main -- -p hi; has "MODEL=main" "$OUT" "env over config"
echo sekret > "$H/keyfile"; printf 'base_url=%s\nmodel=main\napi_key_file=%s\n' "$URL" "$H/keyfile" > "$H/.config/claude-local/config"
run "$H" -- -p hi; has "TOKEN=sekret" "$OUT" "key from a file"
run "$H" CLAUDE_LOCAL_API_KEY=wrong -- -p hi; eq "$RC" 3 "wrong key: not started"; has "Cannot reach the model server" "$OUT" "wrong key: says so"

# 4. context fields in the wild
newhome
state '{"models":{"data":[{"id":"m","max_model_len":32768}]}}'; run "$H" -- ; has "CTX=32768" "$OUT" "max_model_len"
state '{"models":{"data":[{"id":"m","loaded_context_length":8192,"max_context_length":131072}]}}'; run "$H" -- ; has "CTX=8192" "$OUT" "loaded_context_length before max_context_length"
state '{"models":{"data":[{"id":"m","meta":{"n_ctx_train":1000000}}]},"props":{"default_generation_settings":{"n_ctx":65536}}}'; run "$H" -- ; has "CTX=65536" "$OUT" "llama.cpp /props n_ctx (not n_ctx_train)"
state '{"models":{"data":[{"id":"m","display_name":"Nice Name"}]}}'; run "$H" -- ; has "Using local model Nice Name" "$OUT" "display_name as the title"

# 5. down, not served, nothing configured, no claude
state "$PLAIN"; newhome
run "$H" CLAUDE_LOCAL_BASE_URL=http://127.0.0.1:1 CLAUDE_LOCAL_MODEL=x -- -p hi; eq "$RC" 3 "down: exit 3"; has "Cannot reach the model server at http://127.0.0.1:1" "$OUT" "down: message"; hasnt "BASE=" "$OUT" "down: claude not started"
run "$H" CLAUDE_LOCAL_MODEL=missing -- -p hi; eq "$RC" 3 "not served: exit 3"; has 'no model "missing" right now' "$OUT" "not served: message"; has "first-model other" "$OUT" "not served: lists what it has"
run "$H" CLAUDE_LOCAL_PROBE_PORTS=1 -- -p hi; eq "$RC" 2 "nothing configured: exit 2"; has "claude-local setup" "$OUT" "nothing configured: points to setup"
OUT="$(env -i HOME="$H" PATH="$MIN" LANG=C CLAUDE_LOCAL_PROBE_PORTS="$PORT" "$SH" "$ROOT/claude-local" -p hi 2>&1)"; eq "$?" 127 "no claude: exit 127"; has "claude.ai/install.sh" "$OUT" "no claude: official install command"

# 6. the user's own flags are respected
run "$H" CLAUDE_LOCAL_MCP=1 -- -p hi; hasnt "strict-mcp-config" "$OUT" "CLAUDE_LOCAL_MCP=1 loads connectors"; hasnt "connectors and plugin tools not loaded" "$OUT" "…and the start line does not say lean"
run "$H" -- -p hi --strict-mcp-config --mcp-config x.json; eq "$(printf '%s\n' "$OUT" | grep -c 'ARG<--strict-mcp-config>')" 1 "user --strict-mcp-config not doubled"
run "$H" -- -p hi --disallowedTools Bash; hasnt "ARG<WebSearch>" "$OUT" "user --disallowedTools left alone"; has "You passed --disallowedTools yourself" "$OUT" "…and a line says so"
run "$H" -- -p hi --append-system-prompt MINE; eq "$(printf '%s\n' "$OUT" | grep -c 'ARG<--append-system-prompt>')" 1 "user --append-system-prompt: one flag"; has "ARG<MINE||Important correction" "$OUT" "…with the identity after the user's text"
run "$H" -- -p hi --append-system-prompt=MINE; has "ARG<--append-system-prompt=MINE||Important correction" "$OUT" "same with the = form"
run "$H" -- -p hi --append-system-prompt-file f.txt; hasnt "Important correction: the answers" "$OUT" "user --append-system-prompt-file: nothing added"; has "was not added" "$OUT" "…and a line says so"

# 7. agent-reach present: the model is pointed at it
AR="$T/ar"; mkdir -p "$AR"; printf '#!/bin/sh\nexit 0\n' > "$AR/agent-reach"; chmod +x "$AR/agent-reach"
OUT="$(env -i HOME="$H" PATH="$AR:$BASEPATH" LANG=C CLAUDE_LOCAL_PROBE_PORTS="$PORT" "$SH" "$ROOT/claude-local" -p hi 2>&1)"
has 'agent-reach web search' "$OUT" "agent-reach: in the system text"; has "agent-reach is used instead" "$OUT" "agent-reach: in the start line"

# 8. language
run "$H" LANG=zh_TW.UTF-8 -- -p hi; has "這次用本機的 first-model" "$OUT" "zh locale: Chinese start line"; has "你不是 Claude" "$OUT" "zh locale: Chinese identity"
run "$H" LANG=zh_TW.UTF-8 CLAUDE_LOCAL_LANG=en -- -p hi; has "Using local model" "$OUT" "CLAUDE_LOCAL_LANG overrides"
keys() { awk -v want="$1" '/^fmt\(\)/ { on = 1 } on && /if \[ "\$ZH" = 1 \]/ { blk = "zh" } on && /^  else$/ { blk = "en" } on && /^}/ { on = 0 } on && blk == want && match($0, /^      [a-z_0-9]+\)/) { print substr($0, 7, RLENGTH - 7) }' "$ROOT/claude-local" | sort; }
eq "$(keys zh)" "$(keys en)" "both languages have the same message keys"
if [ "$(keys zh | wc -l)" -gt 40 ]; then ok; else bad "message table found"; fi

# 9. doctor
state "$GATEWAY"; newhome; printf '' > /dev/null
run "$H" CLAUDE_LOCAL_BASE_URL="$URL" CLAUDE_LOCAL_API_KEY=sekret CLAUDE_LOCAL_MODEL=main -- doctor
eq "$RC" 0 "doctor: all good exits 0"; has "[ok] Claude Code: 9.9.9" "$OUT" "doctor: claude"; has "[ok] message round trip works" "$OUT" "doctor: messages"; has "[ok] tool call works" "$OUT" "doctor: tools"; has "[ok] context 256K" "$OUT" "doctor: context"; has "[ok] the opening prompt fits" "$OUT" "doctor: fit"; has "[--] agent-reach is not installed" "$OUT" "doctor: agent-reach is a warning"
state '{"models":{"data":[{"id":"m","context_length":16384}]},"tools":false}'; run "$H" -- doctor
eq "$RC" 1 "doctor: failures exit 1"; has "[!!] tool call failed" "$OUT" "doctor: no tool_use"; has "[!!] a 16K context is too small" "$OUT" "doctor: too small"; has "2 check(s) failed" "$OUT" "doctor: counts"
state '{"models":{"data":[{"id":"m"}]},"messages_status":404}'; run "$H" -- doctor; has "[!!] message round trip failed (/v1/messages returned HTTP 404)" "$OUT" "doctor: no messages api"; has "[--] context size unknown" "$OUT" "doctor: unknown context is a warning"
run "$H" CLAUDE_LOCAL_PROBE_PORTS=1 -- doctor; eq "$RC" 1 "doctor: nothing found exits 1"; has "[!!] no model server found" "$OUT" "doctor: nothing found"
run "$H" LANG=zh_TW.UTF-8 CLAUDE_LOCAL_PROBE_PORTS=1 -- doctor; has "找不到模型伺服器" "$OUT" "doctor: Chinese"

# 10. setup
state "$PLAIN"; newhome
run "$H" -- setup; eq "$RC" 0 "setup: non-interactive from detection"; has "detected: server $URL, model first-model" "$OUT" "setup: shows what it detected"
eq "$(cat "$H/.config/claude-local/config" | grep -v '^#' | tr '\n' ' ')" "base_url=$URL model=first-model " "setup: config written"
run "$H" -- setup --base-url "$URL/v1/" --model other --key k1; has "saved as" "$OUT" "setup: keeps a backup"; eq "$(grep -c . "$H/.config/claude-local/config.bak")" 3 "setup: backup has the old one"
eq "$(grep -v '^#' "$H/.config/claude-local/config" | tr '\n' ' ')" "base_url=$URL model=other api_key=k1 " "setup: flags, url normalised"
run "$H" CLAUDE_LOCAL_PROBE_PORTS=1 -- setup --model x; newhome; run "$H" CLAUDE_LOCAL_PROBE_PORTS=1 -- setup; eq "$RC" 2 "setup: nothing to write exits 2"
run "$H" -- --version; has "claude-local 0." "$OUT" "--version"

# 11. install → doctor → uninstall, twice, and a foreign link
state "$GATEWAY"; newhome; mkdir -p "$H/.config/claude-local"; printf 'base_url=%s\nmodel=main\napi_key=sekret\n' "$URL" > "$H/.config/claude-local/config"
inst() { OUT="$(env -i HOME="$H" PATH="$BASEPATH" LANG=C "$SH" "$ROOT/install.sh" "$@" 2>&1 </dev/null)"; RC=$?; }
inst; eq "$RC" 0 "install: ok"; has "Installed claude-local 0." "$OUT" "install: says what and where"; has "is not on your PATH" "$OUT" "install: PATH hint"
has "[ok] tool call works" "$OUT" "install: ends with doctor"; has "agent-reach is not installed and installing it needs uv" "$OUT" "install: no uv, explains the manual step"
if [ -x "$H/.local/bin/claude-local" ]; then ok; else bad "install: binary in place"; fi
eq "$(grep -c . "$H/.config/claude-local/config")" 3 "install: config untouched"
inst --no-skills --no-doctor; eq "$RC" 0 "re-install: ok"; hasnt "agent-reach" "$OUT" "--no-skills: silent about agent-reach"; hasnt "[ok]" "$OUT" "--no-doctor: no doctor"; eq "$(cat "$H/.local/share/claude-local/install")" "bin=$H/.local/bin/claude-local" "re-install: one manifest line"
OUT="$(env -i HOME="$H" PATH="$H/.local/bin:$BASEPATH" LANG=C claude-local uninstall 2>&1)"; has "Removed $H/.local/bin/claude-local" "$OUT" "uninstall: removes the binary"; has "Config kept" "$OUT" "uninstall: keeps the config"
if [ ! -e "$H/.local/bin/claude-local" ] && [ -f "$H/.config/claude-local/config" ]; then ok; else bad "uninstall: only what it installed"; fi
mkdir -p "$H/other"; printf '#!/bin/sh\necho old\n' > "$H/other/claude-local"; chmod +x "$H/other/claude-local"; ln -s "$H/other/claude-local" "$H/.local/bin/claude-local"
inst --no-skills --no-doctor; has "Replacing an existing link: $H/.local/bin/claude-local -> $H/other/claude-local" "$OUT" "foreign link: says what it replaced"
if [ ! -L "$H/.local/bin/claude-local" ]; then ok; else bad "foreign link: now a real file"; fi; eq "$(cat "$H/other/claude-local" | tail -1)" "echo old" "foreign link: the other project's file is untouched"
inst --no-skills --no-doctor; has "replaced=$H/other/claude-local" "$(cat "$H/.local/share/claude-local/install")" "foreign link: remembered across re-installs"
OUT="$(env -i HOME="$H" PATH="$H/.local/bin:$BASEPATH" LANG=C claude-local uninstall --purge 2>&1)"; has "Put the previous link back" "$OUT" "uninstall: link restored"; eq "$(readlink "$H/.local/bin/claude-local")" "$H/other/claude-local" "uninstall: link points where it did"; if [ ! -e "$H/.config/claude-local/config" ]; then ok; else bad "uninstall --purge: config gone"; fi
# with uv present and agent-reach missing: installs it and links the skill
newhome; UV="$T/uv.$RANDOM"; mkdir -p "$UV"
printf '#!/bin/sh\necho "uv $*" >> "%s/log"\nprintf "#!/bin/sh\\necho agent-reach \\$* >> %s/log\\n" > "%s/agent-reach"; chmod +x "%s/agent-reach"\n' "$UV" "$UV" "$UV" "$UV" > "$UV/uv"; chmod +x "$UV/uv"
OUT="$(env -i HOME="$H" PATH="$UV:$BASEPATH" LANG=C CLAUDE_LOCAL_PROBE_PORTS=1 "$SH" "$ROOT/install.sh" --no-doctor 2>&1 </dev/null)"
has "Installing agent-reach" "$OUT" "skills: says it installs agent-reach"; has "uv tool install https://github.com/Panniantong/Agent-Reach/releases/latest/download/agent-reach.zip" "$(cat "$UV/log")" "skills: the documented install command"
has "agent-reach setup" "$(cat "$UV/log")" "skills: runs its setup"; has "agent-reach skill link $H/.claude/skills" "$(cat "$UV/log")" "skills: links the skill for Claude Code"
# no claude: prints the official command and stops
OUT="$(env -i HOME="$H" PATH="$MIN" LANG=C "$SH" "$ROOT/install.sh" 2>&1 </dev/null)"; has "curl -fsSL https://claude.ai/install.sh | bash" "$OUT" "install without Claude Code: official command"; hasnt "doctor" "$(printf '%s' "$OUT" | grep -v 'then run')" "…and stops there"

# 12. nothing personal in the repository
if grep -rnE '/Use''rs/|/ho''me/[a-z]|sk-[A-Za-z0-9]{8}|(^|[^0-9])(10|192\.168|172\.(1[6-9]|2[0-9]|3[01]))\.[0-9]+\.[0-9]+' "$ROOT" --exclude-dir=.git >/dev/null; then bad "no personal paths, keys or private addresses in the repo" "$(grep -rnE '/Use''rs/|/ho''me/[a-z]' "$ROOT" --exclude-dir=.git | head -3)"; else ok; fi

printf '%s passed, %s failed (%s, %s)\n' "$PASS" "$FAIL" "$("$SH" --version | head -1 | sed 's/,.*//;s/GNU //')" "$(uname -s)"
[ "$FAIL" = 0 ]
