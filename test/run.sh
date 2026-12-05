#!/usr/bin/env bash
# test/run.sh — the tests. Needs bash, curl, perl and python3 (python3 only runs the fake server).
# Everything runs in a temporary HOME with a stub `claude`; nothing on this machine is touched.
#
#   test/run.sh                       every test under each locale: C, en_US.UTF-8, zh_TW.UTF-8
#   TEST_LOCALE=en_US.UTF-8 test/run.sh    one locale
#   REQUIRE_LOCALES=1                 a locale that is not installed is a failure, not a skip
#   SUT=<dir>                         test the claude-local and install.sh in another directory
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SUT="${SUT:-$ROOT}"
SH=bash; [ -x /bin/bash ] && SH=/bin/bash          # on macOS this is bash 3.2, the oldest one supported

if [ -z "${TEST_LOCALE:-}" ]; then
  rc=0
  for loc in C en_US.UTF-8 zh_TW.UTF-8; do
    if [ "$loc" != C ] && ! locale -a 2>/dev/null | tr '[:upper:]' '[:lower:]' | tr -d '-' | grep -qx "$(printf '%s' "$loc" | tr '[:upper:]' '[:lower:]' | tr -d '-')"; then
      echo "SKIP locale $loc: not installed"; [ "${REQUIRE_LOCALES:-0}" = 1 ] && rc=1
      continue
    fi
    TEST_LOCALE="$loc" bash "$0" || rc=1
  done
  exit "$rc"
fi
LOC="$TEST_LOCALE"

T="$(cd "$(mktemp -d)" && pwd -P)"; PASS=0; FAIL=0
cleanup() { if [ -n "${SRV:-}" ]; then kill "$SRV" 2>/dev/null; wait "$SRV" 2>/dev/null; fi; rm -rf "$T"; }
trap cleanup EXIT

ok() { PASS=$((PASS + 1)); }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL: %s\n' "$1"; [ -z "${2:-}" ] || printf '      %s\n' "$2" | head -12; }
has() { case "$2" in *"$1"*) ok ;; *) bad "$3" "wanted: $1 | got: $2" ;; esac; }
hasnt() { case "$2" in *"$1"*) bad "$3" "did not want: $1 | got: $2" ;; *) ok ;; esac; }
eq() { if [ "$1" = "$2" ]; then ok; else bad "$3" "wanted: $2 | got: $1"; fi; }

# ---- stubs: claude prints what it was given; curl records how it was called ----
STUB="$T/stub"; mkdir -p "$STUB"
cat > "$STUB/claude" <<'EOS'
#!/usr/bin/env bash
[ "${1:-}" = --version ] && { echo "9.9.9 (Claude Code)"; exit 0; }
echo "BASE=${ANTHROPIC_BASE_URL:-} MODEL=${ANTHROPIC_MODEL:-} TOKEN=${ANTHROPIC_AUTH_TOKEN:-} CTX=${CLAUDE_CODE_MAX_CONTEXT_TOKENS:-unset} APIKEY=${ANTHROPIC_API_KEY:-unset}"
for a in "$@"; do printf 'ARG<%s>\n' "$(printf '%s' "$a" | tr '\n' '|')"; done
EOS
chmod +x "$STUB/claude"
# A PATH with only what a fresh machine has: no jq, no python, no agent-reach.
MIN="$T/min"; mkdir -p "$MIN"
for c in bash sh curl awk sed grep tr head tail cat rm mktemp date mkdir cp mv chmod cmp ln rmdir readlink dirname basename env; do
  p="$(command -v "$c" 2>/dev/null)" && ln -s "$p" "$MIN/$c"
done
ARGV_LOG="$T/curl.argv"; CONF_LOG="$T/curl.conf"; : > "$ARGV_LOG"; : > "$CONF_LOG"
cat > "$STUB/curl" <<EOS
#!/bin/sh
echo "\$*" >> "$ARGV_LOG"
prev=""; for a in "\$@"; do [ "\$prev" = -K ] && cat "\$a" >> "$CONF_LOG"; prev="\$a"; done
exec "$MIN/curl" "\$@"
EOS
chmod +x "$STUB/curl"
BASEPATH="$STUB:$MIN"

# ---- the fake server ----
STATE="$T/state.json"; echo '{}' > "$STATE"
python3 "$ROOT/test/fake-server.py" "$STATE" "$T/port" & SRV=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [ -s "$T/port" ] && break; sleep 0.2; done
PORT="$(cat "$T/port")"; URL="http://127.0.0.1:$PORT"
state() { printf '%s' "$1" > "$STATE"; }
GATEWAY='{"models":{"data":[{"id":"embed","context_length":2048},{"id":"main","object":"model","status":{"value":"loaded","serves_title":"Test Model 35B","context_tokens":262144}}]},"key":"sekret"}'
PLAIN='{"models":{"object":"list","data":[{"id":"first-model","object":"model"},{"id":"other","object":"model"}]}}'

# runp <home> <program> [VAR=value…] -- args…   → OUT (stdout+stderr), RC.  Messages are forced
# to English (the assertions are English) while the locale under test stays in LC_ALL.
runp() {
  local home="$1" prog="$2"; shift 2; local envs=()
  while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
  OUT="$(cd "$home" && env -i HOME="$home" PATH="$BASEPATH" LC_ALL="$LOC" CLAUDE_LOCAL_LANG=en TMPDIR="$home/tmp" CLAUDE_LOCAL_PROBE_PORTS="$PORT" CLAUDE_LOCAL_RAW="file://$SUT" ${envs[@]+"${envs[@]}"} "$SH" "$prog" "$@" 2>&1 </dev/null)"; RC=$?
}
run() { local home="$1"; shift; runp "$home" "$SUT/claude-local" "$@"; }
inst() { runp "$H" "$SUT/install.sh" -- "$@"; }
# pipe <dir> args…: install.sh piped into bash from <dir>, the way curl | bash runs it
pipe() {
  local dir="$1"; shift
  OUT="$(cd "$dir" && env -i HOME="$H" PATH="$BASEPATH" LC_ALL="$LOC" CLAUDE_LOCAL_LANG=en CLAUDE_LOCAL_PROBE_PORTS="$PORT" CLAUDE_LOCAL_RAW="file://$SUT" bash -s -- "$@" < "${PIPE_FROM:-$SUT/install.sh}" 2>&1)"; RC=$?
}
newhome() { H="$T/home.$RANDOM$RANDOM"; mkdir -p "$H/tmp"; }
leftovers() { find "$H/tmp" -mindepth 1 | head -3; }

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
eq "$(leftovers)" "" "S9 no temp files left after a run"

# 2. the macmini-setup adapter: gateway address and key from its file, model main, title and context from the server
state "$GATEWAY"; newhome; mkdir -p "$H/.config/macmini-setup"
printf 'LLM_BASE_URL=%s/v1\nLLM_API_KEY="sekret"\n' "$URL" > "$H/.config/macmini-setup/llm.env"
: > "$ARGV_LOG"; : > "$CONF_LOG"
run "$H" CLAUDE_LOCAL_PROBE_PORTS=1 -- -p hi
has "BASE=$URL MODEL=main TOKEN=sekret CTX=262144" "$OUT" "adapter: env for claude"
has "Using local model Test Model 35B (context 256K)" "$OUT" "adapter: start line"
hasnt "sekret" "$(cat "$ARGV_LOG")" "S8a the key is not on curl's command line"
has "sekret" "$(cat "$CONF_LOG")" "S8a the key reaches curl through a private file"
# setup from the adapter points at the key's file instead of copying the secret
run "$H" CLAUDE_LOCAL_PROBE_PORTS=1 -- setup
has "api_key_file=$H/.config/macmini-setup/llm.env" "$(cat "$H/.config/claude-local/config" 2>&1)" "S8d setup references the key file"
hasnt "sekret" "$(cat "$H/.config/claude-local/config" 2>&1)" "S8d setup does not copy the secret"
run "$H" CLAUDE_LOCAL_PROBE_PORTS=1 -- doctor; has "settings from: config file" "$OUT" "S8d the written config is used"; has "[ok] tool call works" "$OUT" "S8d …and its key reference works"
# 3. a config file wins over the adapter; the environment wins over the config
mkdir -p "$H/.config/claude-local"; printf 'base_url=%s\nmodel=embed\napi_key=sekret\n' "$URL" > "$H/.config/claude-local/config"
run "$H" -- -p hi; has "MODEL=embed TOKEN=sekret CTX=2048" "$OUT" "config over adapter (context_length read)"
has "has a 2K context" "$OUT" "small context warning"
run "$H" CLAUDE_LOCAL_MODEL=main -- -p hi; has "MODEL=main" "$OUT" "env over config"
run "$H" CLAUDE_LOCAL_BASE_URL="$URL/v1/" CLAUDE_LOCAL_MODEL=main -- -p hi; has "TOKEN=sekret" "$OUT" "S8b config key used when the env address is the configured one"
: > "$ARGV_LOG"; : > "$CONF_LOG"
run "$H" CLAUDE_LOCAL_BASE_URL="http://localhost:$PORT" CLAUDE_LOCAL_MODEL=main -- -p hi
has "that key was not sent" "$OUT" "S8b config key not sent to another address: says so"
hasnt "sekret" "$(cat "$ARGV_LOG" "$CONF_LOG")" "S8b config key not sent to another address"
hasnt "TOKEN=sekret" "$OUT" "S8b …nor handed to Claude Code for it"
echo sekret > "$H/keyfile"; printf 'base_url=%s\nmodel=main\napi_key_file=%s\n' "$URL" "$H/keyfile" > "$H/.config/claude-local/config"
run "$H" -- -p hi; has "TOKEN=sekret" "$OUT" "key from a file"
run "$H" CLAUDE_LOCAL_API_KEY=wrong -- -p hi; eq "$RC" 3 "wrong key: not started"; has "Cannot reach the model server" "$OUT" "wrong key: says so"
run "$H" CLAUDE_LOCAL_API_KEY_FILE="$H/nope" -- -p hi; eq "$RC" 2 "missing key file: exit 2"; has "does not exist" "$OUT" "missing key file: says so"; hasnt "BASE=" "$OUT" "missing key file: claude not started"
run "$H" ANTHROPIC_API_KEY=realkey -- -p hi; has "APIKEY=unset" "$OUT" "S8c ANTHROPIC_API_KEY does not reach the local run"; has "ANTHROPIC_API_KEY is set" "$OUT" "S8c …and a line says so"

# 4. context and title, per model object
newhome
state '{"models":{"data":[{"id":"m","max_model_len":32768}]}}'; run "$H" -- ; has "CTX=32768" "$OUT" "max_model_len"
state '{"models":{"data":[{"id":"m","meta":{"n_ctx_train":1000000}}]},"props":{"default_generation_settings":{"n_ctx":65536}}}'; run "$H" -- ; has "CTX=65536" "$OUT" "llama.cpp /props n_ctx (not n_ctx_train)"
state '{"models":{"data":[{"id":"m"},{"id":"n"}]},"props":{"default_generation_settings":{"n_ctx":65536}}}'; run "$H" -- ; has "CTX=unset" "$OUT" "S1 /props not trusted when several models are listed"
state '{"models":{"data":[{"id":"m","display_name":"Nice Name"}]}}'; run "$H" -- ; has "Using local model Nice Name" "$OUT" "display_name as the title"
state '{"models":{"data":[{"display_name":"Alpha","context_length":100000,"id":"alpha"},{"display_name":"Beta","context_length":200000,"id":"beta"}]}}'
run "$H" CLAUDE_LOCAL_MODEL=alpha -- ; has "CTX=100000" "$OUT" "S1 fields before id belong to their own model (context)"; has "Using local model Alpha" "$OUT" "S1 fields before id belong to their own model (title)"
run "$H" CLAUDE_LOCAL_MODEL=beta -- ; has "CTX=200000" "$OUT" "S1 second model keeps its own context"
state '{"models":{"object":"list","data":[{"id":"real","permission":[{"id":"modelperm-1","context_length":5}],"max_model_len":4096}]}}'
run "$H" -- ; has "MODEL=real TOKEN=local CTX=4096" "$OUT" "S1 nested fields are not the model's"
run "$H" CLAUDE_LOCAL_MODEL=missing -- ; has "It has: real" "$OUT" "S1 nested id is not a model"; hasnt "modelperm" "$OUT" "S1 nested id is not listed"
state '{"models":[{"id":"top","context_length":50000}]}'; run "$H" -- ; has "MODEL=top TOKEN=local CTX=50000" "$OUT" "a top-level array is a model list too"
state '{"models":{"data":[{"id":"m","context_length":"big"}]}}'; run "$H" -- ; has "CTX=unset" "$OUT" "a context that is not a number is unknown"
# a 200 that is not a model list
state '{"models":{"status":"ok"}}'
run "$H" CLAUDE_LOCAL_BASE_URL="$URL" -- -p hi; eq "$RC" 3 "S7 no model list and no model: exit 3"; has "not with a model list" "$OUT" "S7 no model list: says so"; hasnt "BASE=" "$OUT" "S7 no model list: claude not started"
run "$H" CLAUDE_LOCAL_BASE_URL="$URL" CLAUDE_LOCAL_MODEL=mine -- -p hi; eq "$RC" 0 "S7 no model list but a configured model: starts"; has "MODEL=mine TOKEN=local CTX=unset" "$OUT" "S7 …with the context unknown"
run "$H" CLAUDE_LOCAL_BASE_URL="$URL" -- doctor; eq "$RC" 1 "S7 doctor fails on no model list"; has "[!!] the server answers, but /v1/models is not a model list" "$OUT" "S7 doctor says so"

# 5. down, not served, nothing configured, no claude
state "$PLAIN"; newhome
run "$H" CLAUDE_LOCAL_BASE_URL=http://127.0.0.1:1 CLAUDE_LOCAL_MODEL=x -- -p hi; eq "$RC" 3 "down: exit 3"; has "Cannot reach the model server at http://127.0.0.1:1" "$OUT" "down: message"; hasnt "BASE=" "$OUT" "down: claude not started"
eq "$(leftovers)" "" "S9 no temp files left when the server is down"
run "$H" CLAUDE_LOCAL_BASE_URL="127.0.0.1:$PORT" -- -p hi; has "BASE=$URL " "$OUT" "an address without a scheme gets http://"
run "$H" CLAUDE_LOCAL_MODEL=missing -- -p hi; eq "$RC" 3 "not served: exit 3"; has 'no model "missing" right now' "$OUT" "not served: message"; has "first-model other" "$OUT" "not served: lists what it has"
run "$H" CLAUDE_LOCAL_PROBE_PORTS=1 -- -p hi; eq "$RC" 2 "nothing configured: exit 2"; has "claude-local setup" "$OUT" "nothing configured: points to setup"
OUT="$(env -i HOME="$H" PATH="$MIN" LC_ALL="$LOC" CLAUDE_LOCAL_LANG=en CLAUDE_LOCAL_PROBE_PORTS="$PORT" "$SH" "$SUT/claude-local" -p hi 2>&1)"; eq "$?" 127 "no claude: exit 127"; has "claude.ai/install.sh" "$OUT" "no claude: official install command"

# 6. the user's own flags are respected; only session runs get the wrapper's flags
run "$H" CLAUDE_LOCAL_MCP=1 -- -p hi; hasnt "strict-mcp-config" "$OUT" "CLAUDE_LOCAL_MCP=1 loads connectors"; hasnt "connectors and plugin tools not loaded" "$OUT" "…and the start line does not say lean"
run "$H" -- -p hi --strict-mcp-config --mcp-config x.json; eq "$(printf '%s\n' "$OUT" | grep -c 'ARG<--strict-mcp-config>')" 1 "user --strict-mcp-config not doubled"
run "$H" -- -p hi --disallowedTools Bash; hasnt "ARG<WebSearch>" "$OUT" "user --disallowedTools left alone"; has "You passed --disallowedTools yourself" "$OUT" "…and a line says so"
hasnt "There is no web search here" "$OUT" "user --disallowedTools without WebSearch: the model is not told search is off"
run "$H" -- -p hi --disallowedTools Bash WebSearch; has "There is no web search here" "$OUT" "user --disallowedTools with WebSearch: the model is told search is off"; hasnt "You passed --disallowedTools yourself" "$OUT" "…and no warning"
run "$H" -- -p hi --append-system-prompt MINE; eq "$(printf '%s\n' "$OUT" | grep -c 'ARG<--append-system-prompt>')" 1 "user --append-system-prompt: one flag"; has "ARG<MINE||Important correction" "$OUT" "…with the identity after the user's text"
run "$H" -- -p hi --append-system-prompt=MINE; has "ARG<--append-system-prompt=MINE||Important correction" "$OUT" "same with the = form"
run "$H" -- -p hi --append-system-prompt-file f.txt; hasnt "Important correction: the answers" "$OUT" "user --append-system-prompt-file: nothing added"; has "was not added" "$OUT" "…and a line says so"
run "$H" -- -p -- "my prompt"; eq "$(printf '%s\n' "$OUT" | tail -4 | tr '\n' ' ')" "ARG<--disallowedTools> ARG<WebSearch> ARG<--> ARG<my prompt> " "S2 the wrapper's flags go before --, the prompt stays positional"
run "$H" CLAUDE_LOCAL_PROBE_PORTS=1 -- mcp list; eq "$RC" 0 "S2 mcp list needs no server"
eq "$(printf '%s\n' "$OUT" | grep '^ARG' | tr '\n' ' ')" "ARG<mcp> ARG<list> " "S2 a claude subcommand goes through untouched"
has "BASE= MODEL= " "$OUT" "S2 …without the local-model environment"
run "$H" CLAUDE_LOCAL_PROBE_PORTS=1 -- --help; eq "$RC" 0 "S2 --help works without a server"; has "claude-local doctor" "$OUT" "S2 --help lists its own commands"; has "CLAUDE_LOCAL_BASE_URL" "$OUT" "S2 --help lists the environment"; has "goes to claude unchanged" "$OUT" "S2 --help says the rest goes to claude"

# 7. agent-reach present: the model is pointed at it
AR="$T/ar"; mkdir -p "$AR"; printf '#!/bin/sh\nexit 0\n' > "$AR/agent-reach"; chmod +x "$AR/agent-reach"
run "$H" PATH="$AR:$BASEPATH" -- -p hi
has 'agent-reach web search' "$OUT" "agent-reach: in the system text"; has "agent-reach is used instead" "$OUT" "agent-reach: in the start line"
run "$H" PATH="$AR:$BASEPATH" -- -p hi --disallowedTools Bash
hasnt "There is no built-in web search here" "$OUT" "agent-reach + user --disallowedTools: no claim that search is off"; has 'agent-reach web search' "$OUT" "…but agent-reach is still offered"; hasnt "agent-reach is used instead" "$OUT" "…and the start line does not claim it either"

# 8. language
run "$H" CLAUDE_LOCAL_LANG= LC_ALL=zh_TW.UTF-8 -- -p hi; has "這次用本機的 first-model" "$OUT" "zh locale: Chinese start line"; has "你不是 Claude" "$OUT" "zh locale: Chinese identity"
run "$H" LC_ALL=zh_TW.UTF-8 CLAUDE_LOCAL_LANG=en -- -p hi; has "Using local model" "$OUT" "CLAUDE_LOCAL_LANG overrides"
run "$H" CLAUDE_LOCAL_LANG=zh -- --help; has "原樣交給 claude" "$OUT" "Chinese help"
keys() { awk -v want="$1" '/^fmt\(\)/ { on = 1 } on && /if \[ "\$ZH" = 1 \]/ { blk = "zh" } on && /^  else$/ { blk = "en" } on && /^}/ { on = 0 } on && blk == want && match($0, /^      [a-z_0-9]+\)/) { print substr($0, 7, RLENGTH - 7) }' "$SUT/claude-local" | sort; }
eq "$(keys zh)" "$(keys en)" "both languages have the same message keys"
if [ "$(keys zh | wc -l)" -gt 40 ]; then ok; else bad "message table found"; fi
eq "$(perl -ne 'print "$ARGV: $_" if /\$[A-Za-z_][A-Za-z_0-9]*[^\x00-\x7f]/' "$SUT/claude-local" "$SUT/install.sh" | head -3)" "" "M1 no \$VAR directly before a non-ASCII character"

# 9. doctor
state "$GATEWAY"; newhome
run "$H" CLAUDE_LOCAL_BASE_URL="$URL" CLAUDE_LOCAL_API_KEY=sekret CLAUDE_LOCAL_MODEL=main -- doctor
eq "$RC" 0 "doctor: all good exits 0"; has "[ok] Claude Code: 9.9.9" "$OUT" "doctor: claude"; has "[ok] message round trip works" "$OUT" "doctor: messages"; has "[ok] tool call works" "$OUT" "doctor: tools"; has "[ok] context 256K" "$OUT" "doctor: context"; has "[ok] the opening prompt fits" "$OUT" "doctor: fit"; has "[--] agent-reach is not installed" "$OUT" "doctor: agent-reach is a warning"
eq "$(leftovers)" "" "S9 no temp files left after doctor"
state '{"models":{"data":[{"id":"m","context_length":16384}]},"tools":false}'; run "$H" -- doctor
eq "$RC" 1 "doctor: failures exit 1"; has "[!!] tool call failed" "$OUT" "doctor: no tool_use"; has "[!!] a 16K context is too small" "$OUT" "doctor: too small"; has "2 check(s) failed" "$OUT" "doctor: counts"
has "raise the server context to 80K" "$OUT" "doctor: the threshold is shown in the same K as the context"
state '{"models":{"data":[{"id":"m","context_length":81920}]}}'; run "$H" -- doctor; has "[ok] context 80K" "$OUT" "doctor: 80K shown…"; has "[ok] the opening prompt fits" "$OUT" "…is the 80K that fits"
state '{"models":{"data":[{"id":"m"}]},"messages_status":404}'; run "$H" -- doctor; has "[!!] message round trip failed (/v1/messages returned HTTP 404)" "$OUT" "doctor: no messages api"; has "[--] context size unknown" "$OUT" "doctor: unknown context is a warning"
state '{"models":{"data":[{"id":"we\"ird","context_length":100000}]}}'; run "$H" -- doctor; has "[ok] tool call works" "$OUT" "S9 a model id with a quote is escaped in the request"
run "$H" CLAUDE_LOCAL_PROBE_PORTS=1 -- doctor; eq "$RC" 1 "doctor: nothing found exits 1"; has "[!!] no model server found" "$OUT" "doctor: nothing found"
run "$H" CLAUDE_LOCAL_LANG=zh CLAUDE_LOCAL_PROBE_PORTS=1 -- doctor; has "找不到模型伺服器" "$OUT" "doctor: Chinese"
# interrupted in the middle of a request: nothing left behind
state '{"models":{"data":[{"id":"m","context_length":100000}]},"delay":2}'
( cd "$H" && exec env -i HOME="$H" PATH="$BASEPATH" LC_ALL="$LOC" TMPDIR="$H/tmp" CLAUDE_LOCAL_PROBE_PORTS="$PORT" "$SH" "$SUT/claude-local" doctor >/dev/null 2>&1 ) & DPID=$!
sleep 1; kill -TERM "$DPID" 2>/dev/null; wait "$DPID" 2>/dev/null
eq "$(leftovers)" "" "S9 no temp files left when interrupted"

# 10. setup
state "$PLAIN"; newhome
run "$H" -- setup; eq "$RC" 0 "setup: non-interactive from detection"; has "detected: server $URL, model first-model" "$OUT" "setup: shows what it detected"
eq "$(grep -v '^#' "$H/.config/claude-local/config" | tr '\n' ' ')" "base_url=$URL model=first-model " "setup: config written"
run "$H" -- setup --base-url "$URL/v1/" --model other --key k1; has "saved as" "$OUT" "setup: keeps a backup"; eq "$(grep -c . "$H/.config/claude-local/config.bak")" 3 "setup: backup has the old one"
eq "$(grep -v '^#' "$H/.config/claude-local/config" | tr '\n' ' ')" "base_url=$URL model=other api_key=k1 " "setup: flags, url normalised"
run "$H" -- setup --model; eq "$RC" 2 "setup --model without a value: exit 2"; has "--model needs a value" "$OUT" "setup --model without a value: says so"
eq "$(grep -v '^#' "$H/.config/claude-local/config" | tr '\n' ' ')" "base_url=$URL model=other api_key=k1 " "…and the config is not touched"
newhome; run "$H" CLAUDE_LOCAL_PROBE_PORTS=1 -- setup; eq "$RC" 2 "setup: nothing to write exits 2"
run "$H" -- --version; has "claude-local 0." "$OUT" "--version"
newhome; run "$H" -- setup --title "My Model 9B"; has "title=My Model 9B" "$(cat "$H/.config/claude-local/config" 2>&1)" "setup --title is written"
run "$H" -- -p hi; has "Using local model My Model 9B" "$OUT" "a configured title is used in the start line"; has 'local model "My Model 9B"' "$OUT" "…and in the identity sentence"

# 11. install → doctor → uninstall, twice, and what was there before
state "$GATEWAY"; newhome; mkdir -p "$H/.config/claude-local"; printf 'base_url=%s\nmodel=main\napi_key=sekret\n' "$URL" > "$H/.config/claude-local/config"
B="$H/.local/bin/claude-local"; M="$H/.local/share/claude-local/install"
inst; eq "$RC" 0 "install: ok"; has "Installed claude-local 0." "$OUT" "install: says what and where"; has "is not on your PATH" "$OUT" "install: PATH hint"
has "[ok] tool call works" "$OUT" "install: ends with doctor"; has "agent-reach is not installed and installing it needs uv" "$OUT" "install: no uv, explains the manual step"
if [ -x "$B" ]; then ok; else bad "install: binary in place"; fi
eq "$(grep -c . "$H/.config/claude-local/config")" 3 "install: config untouched"
inst --no-skills --no-doctor; eq "$RC" 0 "re-install: ok"; hasnt "agent-reach" "$OUT" "--no-skills: silent about agent-reach"; hasnt "[ok]" "$OUT" "--no-doctor: no doctor"; eq "$(grep -c . "$M")" 1 "re-install: still one record"
runp "$H" "$B" -- update; has "Already up to date" "$OUT" "update: identical copy says already current"
echo "# local change" >> "$B"; runp "$H" "$B" -- update; has "Updated" "$OUT" "update: a different copy is replaced"; if cmp -s "$B" "$SUT/claude-local"; then ok; else bad "update: now the published copy"; fi
runp "$H" "$B" -- uninstall --bogus; eq "$RC" 2 "uninstall with an unknown flag: exit 2"; if [ -e "$B" ]; then ok; else bad "…and nothing removed"; fi
run "$H" -- uninstall; eq "$RC" 1 "S6 a copy that is not in the record removes nothing"; has "not in the install record" "$OUT" "S6 …and says which copies are recorded"; if [ -e "$B" ] && [ -f "$M" ]; then ok; else bad "S6 …record and install untouched"; fi
runp "$H" "$B" -- uninstall; has "Removed $B" "$OUT" "uninstall: removes the binary"; has "Config kept" "$OUT" "uninstall: keeps the config"
if [ ! -e "$B" ] && [ -f "$H/.config/claude-local/config" ] && [ ! -e "$M" ]; then ok; else bad "uninstall: only what it installed"; fi
# a link into another project (absolute)
mkdir -p "$H/other"; printf '#!/bin/sh\necho old\n' > "$H/other/claude-local"; chmod +x "$H/other/claude-local"; ln -s "$H/other/claude-local" "$B"
inst --no-skills --no-doctor; eq "$RC" 0 "M1 foreign link: install succeeds in this locale"; has "Replacing an existing link: $B -> $H/other/claude-local" "$OUT" "foreign link: says what it replaced"
if [ -f "$B" ] && [ ! -L "$B" ]; then ok; else bad "foreign link: now a real file"; fi; eq "$(tail -1 "$H/other/claude-local")" "echo old" "foreign link: the other project's file is untouched"
inst --no-skills --no-doctor; has "link	$H/other/claude-local" "$(cat "$M" 2>&1)" "foreign link: remembered across re-installs"
runp "$H" "$B" -- uninstall --purge; has "Put the previous link back" "$OUT" "uninstall: link restored"; eq "$(readlink "$B")" "$H/other/claude-local" "uninstall: link points where it did"; if [ ! -e "$H/.config/claude-local/config" ]; then ok; else bad "uninstall --purge: config gone"; fi
# the same, with Chinese messages
rm -f "$B"; ln -s "$H/other/claude-local" "$B"
runp "$H" "$SUT/install.sh" CLAUDE_LOCAL_LANG= LC_ALL=zh_TW.UTF-8 -- --no-skills --no-doctor; eq "$RC" 0 "M1 foreign link: install succeeds with Chinese messages"; has "換掉原本的連結" "$OUT" "M1 foreign link: Chinese line"
runp "$H" "$B" -- uninstall >/dev/null
# a relative link, uninstalled from another directory
rm -f "$B"; ln -s ../../other/claude-local "$B"
inst --no-skills --no-doctor
OUT="$(cd / && env -i HOME="$H" PATH="$BASEPATH" LC_ALL="$LOC" CLAUDE_LOCAL_LANG=en "$SH" "$B" uninstall 2>&1)"
eq "$(readlink "$B" 2>&1)" "../../other/claude-local" "S3 a relative link is put back from any directory"; has "Put the previous link back" "$OUT" "S3 …and says so"
# a link whose target is gone by uninstall time: restored and reported as dangling
inst --no-skills --no-doctor; mv "$H/other" "$H/other.gone"; runp "$H" "$B" -- uninstall; has "does not exist now" "$OUT" "S3 a link to something that vanished: says so"; mv "$H/other.gone" "$H/other"; rm -f "$B"
# another program at the target
printf '#!/bin/sh\necho mine\n' > "$B"; chmod +x "$B"
inst --no-skills --no-doctor; has "it was moved to $B.before-claude-local" "$OUT" "another program: moved aside and named"
runp "$H" "$B" -- uninstall; has "Put back the program that was here before" "$OUT" "S3 another program: put back on uninstall"; eq "$(tail -1 "$B" 2>&1)" "echo mine" "S3 …with its content"; if [ ! -e "$B.before-claude-local" ]; then ok; else bad "S3 …and no backup left"; fi
rm -f "$B"
# two prefixes, and a relative one
inst --no-skills --no-doctor --prefix "$H/a"; inst --no-skills --no-doctor --prefix "$H/b"
eq "$(grep -c . "$M")" 2 "S6 two prefixes: two records"
runp "$H" "$H/a/bin/claude-local" -- uninstall; if [ ! -e "$H/a/bin/claude-local" ] && [ -x "$H/b/bin/claude-local" ]; then ok; else bad "S6 uninstall from A removes A only"; fi
runp "$H" "$H/b/bin/claude-local" -- uninstall; if [ ! -e "$H/b/bin/claude-local" ] && [ ! -e "$M" ]; then ok; else bad "S6 uninstall from B removes B and the empty record"; fi
inst --no-skills --no-doctor --prefix rel; has "$H/rel/bin/claude-local	none" "$(cat "$M" 2>&1)" "S6 a relative --prefix is recorded as an absolute path"
OUT="$(cd / && env -i HOME="$H" PATH="$BASEPATH" LC_ALL="$LOC" CLAUDE_LOCAL_LANG=en "$SH" "$H/rel/bin/claude-local" uninstall 2>&1)"; if [ ! -e "$H/rel/bin/claude-local" ]; then ok; else bad "S6 …and uninstall from elsewhere removes it" "$OUT"; fi
# piped: the current directory is not trusted, -h works, a cut-off download runs nothing
mkdir -p "$H/evil"; printf '#!/usr/bin/env bash\n# claude-local — run Claude Code against a model server\necho EVIL\n' > "$H/evil/claude-local"; cp "$SUT/install.sh" "$H/evil/install.sh"
pipe "$H/evil" --no-skills --no-doctor --prefix "$H/p"; eq "$RC" 0 "piped install: ok"
if cmp -s "$H/p/bin/claude-local" "$SUT/claude-local"; then ok; else bad "S4 piped install downloads; files in the current directory are ignored"; fi
pipe "$H" -h; eq "$RC" 0 "piped -h: ok"; has "--prefix DIR" "$OUT" "piped -h prints the help"
SIZE="$(wc -c < "$SUT/install.sh")"
for pct in 30 60 90 99; do
  newhome; head -c $((SIZE * pct / 100)) "$SUT/install.sh" > "$H/cut.sh"
  PIPE_FROM="$H/cut.sh" pipe "$H"
  eq "$(find "$H" -type f ! -name cut.sh | head -2)" "" "S5 install.sh cut off at $pct%: nothing is written"
done
# with uv present and agent-reach missing: installs it and links the skill
newhome; UV="$T/uv.$RANDOM"; mkdir -p "$UV"
printf '#!/bin/sh\necho "uv $*" >> "%s/log"\nprintf "#!/bin/sh\\necho agent-reach \\$* >> %s/log\\n" > "%s/agent-reach"; chmod +x "%s/agent-reach"\n' "$UV" "$UV" "$UV" "$UV" > "$UV/uv"; chmod +x "$UV/uv"
runp "$H" "$SUT/install.sh" PATH="$UV:$BASEPATH" CLAUDE_LOCAL_PROBE_PORTS=1 -- --no-doctor
has "Installing agent-reach" "$OUT" "skills: says it installs agent-reach"; has "uv tool install https://github.com/Panniantong/Agent-Reach/releases/latest/download/agent-reach.zip" "$(cat "$UV/log")" "skills: the documented install command"
has "agent-reach setup" "$(cat "$UV/log")" "skills: runs its setup"; has "agent-reach skill link $H/.claude/skills" "$(cat "$UV/log")" "skills: links the skill for Claude Code"
# no claude: prints the official command and stops
runp "$H" "$SUT/install.sh" PATH="$MIN" -- ; has "curl -fsSL https://claude.ai/install.sh | bash" "$OUT" "install without Claude Code: official command"; hasnt "doctor" "$(printf '%s' "$OUT" | grep -v 'then run')" "…and stops there"

# 12. nothing personal in the repository
if grep -rnE '/Use''rs/|/ho''me/[a-z]|sk-[A-Za-z0-9]{8}|(^|[^0-9])(10|192\.168|172\.(1[6-9]|2[0-9]|3[01]))\.[0-9]+\.[0-9]+' "$ROOT" --exclude-dir=.git >/dev/null; then bad "no personal paths, keys or private addresses in the repo" "$(grep -rnE '/Use''rs/|/ho''me/[a-z]' "$ROOT" --exclude-dir=.git | head -3)"; else ok; fi

printf '%s: %s passed, %s failed (%s, %s)\n' "$LOC" "$PASS" "$FAIL" "$("$SH" --version | head -1 | sed 's/,.*//;s/GNU //')" "$(uname -s)"
[ "$FAIL" = 0 ]
