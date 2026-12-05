#!/usr/bin/env bash
# test/run.sh：測試。需要 bash、curl、perl、python3（python3 只用來跑假的伺服器）。
# 全部在暫存的 HOME 裡跑，claude 是假的；不會碰這台機器上的東西。
#
#   test/run.sh                       每個測試在 C 與 zh_TW.UTF-8 兩種語系下各跑一次
#   TEST_LOCALE=zh_TW.UTF-8 test/run.sh    只跑一種
#   SUT=<目錄>                        測另一個目錄裡的 claude-local 與 install.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SUT="${SUT:-$ROOT}"
SH=/bin/bash          # macOS 的 bash 3.2

# start_server <狀態檔> <埠號檔>：啟動假的伺服器，等它把埠號寫出來（最多 30 秒）；設定 SRV 與 PORT
start_server() {
  local n=0
  echo '{}' > "$1"
  python3 "$ROOT/test/fake-server.py" "$1" "$2" & SRV=$!
  while [ ! -s "$2" ]; do
    n=$((n + 1)); if [ "$n" -gt 150 ]; then echo "test/run.sh：假的伺服器 30 秒內沒有起來" >&2; exit 1; fi
    sleep 0.2
  done
  PORT="$(cat "$2")"
}

if [ -z "${TEST_LOCALE:-}" ]; then
  # 兩種語系共用同一個假的伺服器
  D="$(mktemp -d)"; trap 'kill "$SRV" 2>/dev/null; wait "$SRV" 2>/dev/null; rm -rf "$D"' EXIT
  start_server "$D/state.json" "$D/port"
  rc=0
  for loc in C zh_TW.UTF-8; do TEST_LOCALE="$loc" FAKE_STATE="$D/state.json" FAKE_PORT="$PORT" bash "$0" || rc=1; done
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

# ---- 假的 claude 印出它收到什麼；假的 curl 記下它是怎麼被呼叫的 ----
STUB="$T/stub"; mkdir -p "$STUB"
cat > "$STUB/claude" <<'EOS'
#!/usr/bin/env bash
[ "${1:-}" = --version ] && { echo "9.9.9 (Claude Code)"; exit 0; }
echo "BASE=${ANTHROPIC_BASE_URL:-} MODEL=${ANTHROPIC_MODEL:-} TOKEN=${ANTHROPIC_AUTH_TOKEN:-} CTX=${CLAUDE_CODE_MAX_CONTEXT_TOKENS:-unset} APIKEY=${ANTHROPIC_API_KEY:-unset}"
for a in "$@"; do printf 'ARG<%s>\n' "$(printf '%s' "$a" | tr '\n' '|')"; done
EOS
chmod +x "$STUB/claude"
# 只有新機器上本來就有的指令：沒有 jq、python、agent-reach。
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

# ---- 假的伺服器 ----
if [ -n "${FAKE_PORT:-}" ]; then STATE="$FAKE_STATE"; PORT="$FAKE_PORT"; else STATE="$T/state.json"; start_server "$STATE" "$T/port"; fi
URL="http://127.0.0.1:$PORT"
state() { printf '%s' "$1" > "$STATE"; }
# Splash 1.7.6 的 /v1/models 長這樣（兩個名字，沒有模型的真名）；閘道的長這樣（main，真名與上下文在 status）
SPLASH='{"models":{"object":"list","data":[{"id":"local/main","object":"model","created":0,"owned_by":"splash","max_model_len":1048576,"context_length":1048576,"vision":true,"input_modalities":["text","image","pdf"],"limits":{"images":64},"reasoning":{"thinks":true,"efforts":["low","high"]}},{"id":"main","object":"model","created":0,"owned_by":"splash","max_model_len":1048576,"context_length":1048576,"vision":true,"input_modalities":["text","image","pdf"],"root":"local/main"}],"models":[{"name":"local/main"}]},"key":"sekret"}'
GATEWAY='{"models":{"data":[{"id":"embed","context_length":2048},{"id":"main","object":"model","status":{"value":"loaded","serves_title":"Test Model 35B","context_tokens":262144}}]},"key":"sekret"}'

# runp <home> <程式> [VAR=值…] -- 參數…   → OUT（標準輸出＋錯誤）、RC
runp() {
  local home="$1" prog="$2"; shift 2; local envs=()
  while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
  OUT="$(cd "$home" && env -i HOME="$home" PATH="$BASEPATH" LC_ALL="$LOC" TMPDIR="$home/tmp" CLAUDE_LOCAL_RAW="file://$SUT" ${envs[@]+"${envs[@]}"} "$SH" "$prog" "$@" 2>&1 </dev/null)"; RC=$?
}
run() { local home="$1"; shift; runp "$home" "$SUT/claude-local" "$@"; }
inst() { runp "$H" "$SUT/install.sh" -- "$@"; }
# pipe <目錄> 參數…：在 <目錄> 裡把 install.sh 餵給 bash，就像 curl | bash
pipe() {
  local dir="$1"; shift
  OUT="$(cd "$dir" && env -i HOME="$H" PATH="$BASEPATH" LC_ALL="$LOC" CLAUDE_LOCAL_RAW="file://$SUT" bash -s -- "$@" < "${PIPE_FROM:-$SUT/install.sh}" 2>&1)"; RC=$?
}
newhome() { H="$T/home.$RANDOM$RANDOM"; mkdir -p "$H/tmp"; echo sekret > "$H/key"; }
# conf <位址> <模型> [金鑰檔] [稱呼]：直接寫設定檔
conf() {
  mkdir -p "$H/.config/claude-local"
  { echo "base_url=$1"; echo "model=$2"; [ -z "${3:-}" ] || echo "api_key_file=$3"; [ -z "${4:-}" ] || echo "title=$4"; } > "$H/.config/claude-local/config"
}
leftovers() { find "$H/tmp" -mindepth 1 | head -3; }

# 1. 直接連 Splash（README 的做法）：setup 寫設定，名字、上下文、金鑰都對
state "$SPLASH"; newhome
run "$H" -- setup --base-url "$URL/v1/" --model main --key-file key --title "Qwen4 Test"; eq "$RC" 0 "setup: ok"
eq "$(grep -v '^#' "$H/.config/claude-local/config" | tr '\n' ' ')" "base_url=$URL model=main api_key_file=$H/key title=Qwen4 Test " "setup: config written, url normalised, key file as a full path"
hasnt "sekret" "$(cat "$H/.config/claude-local/config")" "setup: the key itself is not copied"
: > "$ARGV_LOG"; : > "$CONF_LOG"
run "$H" -- -p hi; eq "$RC" 0 "splash: starts"
has "BASE=$URL MODEL=main TOKEN=sekret CTX=1048576" "$OUT" "splash: env for claude, context from the server"
has "這次用本機的 Qwen4 Test（上下文 1024K）" "$OUT" "splash: start line uses the title from setup"
has "本機模型「Qwen4 Test」" "$OUT" "splash: identity names the title"
has "ARG<--strict-mcp-config>" "$OUT" "lean by default"
has "ARG<--append-system-prompt>" "$OUT" "identity sentence added"
has "這裡沒有網頁搜尋" "$OUT" "no agent-reach: says there is no search"
eq "$(printf '%s\n' "$OUT" | tail -2 | tr '\n' ' ')" "ARG<--disallowedTools> ARG<WebSearch> " "WebSearch is disallowed, last on the line"
has "ARG<-p>" "$OUT" "user args passed through"
hasnt "sekret" "$(cat "$ARGV_LOG")" "the key is not on curl's command line"
has "sekret" "$(cat "$CONF_LOG")" "the key reaches curl through a private file"
eq "$(leftovers)" "" "no temp files left after a run"
conf "$URL" main "$H/key"; run "$H" -- -p hi; has "這次用本機的 main（" "$OUT" "splash without a title: the served name is used"
conf "$URL" local/main "$H/key"; run "$H" -- -p hi; has "MODEL=local/main TOKEN=sekret CTX=1048576" "$OUT" "splash: the other listed name works too"
conf "127.0.0.1:$PORT" main "$H/key"; run "$H" -- -p hi; has "BASE=$URL " "$OUT" "an address without a scheme gets http://"
run "$H" ANTHROPIC_API_KEY=realkey -- -p hi; has "APIKEY=unset" "$OUT" "ANTHROPIC_API_KEY does not reach the local run"; has "環境裡有 ANTHROPIC_API_KEY" "$OUT" "…and a line says so"
conf "$URL" main "$H/wrongkey"; echo wrong > "$H/wrongkey"; run "$H" -- -p hi; eq "$RC" 3 "wrong key: not started"; has "連不上模型伺服器" "$OUT" "wrong key: says so"
conf "$URL" main "$H/nope"; run "$H" -- -p hi; eq "$RC" 2 "missing key file: exit 2"; has "找不到金鑰檔 $H/nope" "$OUT" "missing key file: says so"; hasnt "BASE=" "$OUT" "missing key file: claude not started"
conf "$URL" missing "$H/key"; run "$H" -- -p hi; eq "$RC" 3 "not served: exit 3"; has "沒有「missing」這個模型" "$OUT" "not served: message"; has "local/main main" "$OUT" "not served: lists what it has"

# 2. 作者的閘道：位址與金鑰來自 llm.env，模型 main，真名與上下文來自閘道的 status
state "$GATEWAY"; newhome; mkdir -p "$H/.config/macmini-setup"
printf 'LLM_BASE_URL=%s/v1\nLLM_API_KEY="sekret"\n' "$URL" > "$H/.config/macmini-setup/llm.env"
run "$H" -- -p hi
has "BASE=$URL MODEL=main TOKEN=sekret CTX=262144" "$OUT" "gateway: env for claude"
has "這次用本機的 Test Model 35B（上下文 256K）" "$OUT" "gateway: title and context from status"
conf "$URL" embed "$H/key"; run "$H" -- -p hi; has "MODEL=embed TOKEN=sekret CTX=2048" "$OUT" "the config file wins over the gateway"

# 3. 看不懂的清單：寧可不知道，不要猜錯
newhome
state '{"models":{"data":[{"context_length":100000,"id":"alpha"},{"context_length":200000,"id":"beta"}]}}'
conf "$URL" alpha; run "$H" -- ; has "CTX=100000" "$OUT" "fields before id belong to their own model"
conf "$URL" beta; run "$H" -- ; has "CTX=200000" "$OUT" "the second model keeps its own context"
state '{"models":{"data":[{"id":"real","permission":[{"id":"modelperm-1","context_length":5}],"max_model_len":4096}]}}'
conf "$URL" real; run "$H" -- ; has "MODEL=real TOKEN=local CTX=4096" "$OUT" "nested fields are not the model's"
conf "$URL" modelperm-1; run "$H" -- ; eq "$RC" 3 "a nested id is not a model"; has "它現在有的：real" "$OUT" "…and is not listed"
state '{"models":{"data":[{"id":"m","context_length":"big"}]}}'; conf "$URL" m; run "$H" -- ; has "CTX=unset" "$OUT" "a context that is not a number is unknown"; has "讀不到它一次能看多少" "$OUT" "…and the start line says so"
state '{"models":{"status":"ok"}}'; run "$H" -- -p hi; eq "$RC" 0 "not a model list: starts with the configured model"; has "MODEL=m TOKEN=local CTX=unset" "$OUT" "…with the context unknown"
run "$H" -- doctor; has "[--] /v1/models 回的不是模型清單" "$OUT" "doctor warns when it is not a model list"

# 4. 伺服器沒開、沒有設定、沒有 claude
state "$SPLASH"; newhome
conf http://127.0.0.1:1 main; run "$H" -- -p hi; eq "$RC" 3 "down: exit 3"; has "連不上模型伺服器 http://127.0.0.1:1" "$OUT" "down: message"; hasnt "BASE=" "$OUT" "down: claude not started"
eq "$(leftovers)" "" "no temp files left when the server is down"
rm -rf "$H/.config"; run "$H" -- -p hi; eq "$RC" 2 "nothing configured: exit 2"; has "claude-local setup --base-url" "$OUT" "nothing configured: points to setup"
conf "$URL" main "$H/key"
OUT="$(env -i HOME="$H" PATH="$MIN" LC_ALL="$LOC" "$SH" "$SUT/claude-local" -p hi 2>&1)"; eq "$?" 127 "no claude: exit 127"; has "claude.ai/install.sh" "$OUT" "no claude: official install command"

# 5. 使用者自己的參數優先；只有開始對話的才加東西
run "$H" CLAUDE_LOCAL_MCP=1 -- -p hi; hasnt "strict-mcp-config" "$OUT" "CLAUDE_LOCAL_MCP=1 loads connectors"; hasnt "沒載連接器" "$OUT" "…and the start line does not say lean"
run "$H" -- -p hi --strict-mcp-config --mcp-config x.json; eq "$(printf '%s\n' "$OUT" | grep -c 'ARG<--strict-mcp-config>')" 1 "user --strict-mcp-config not doubled"
run "$H" -- -p hi --disallowedTools Bash; hasnt "ARG<WebSearch>" "$OUT" "user --disallowedTools left alone"; has "你自己給了 --disallowedTools" "$OUT" "…and a line says so"
hasnt "這裡沒有網頁搜尋" "$OUT" "user --disallowedTools without WebSearch: the model is not told search is off"
run "$H" -- -p hi --disallowedTools Bash WebSearch; has "這裡沒有網頁搜尋" "$OUT" "user --disallowedTools with WebSearch: the model is told search is off"; hasnt "你自己給了" "$OUT" "…and no warning"
run "$H" -- -p hi --append-system-prompt MINE; eq "$(printf '%s\n' "$OUT" | grep -c 'ARG<--append-system-prompt>')" 1 "user --append-system-prompt: one flag"; has "ARG<MINE||重要更正" "$OUT" "…with the identity after the user's text"
run "$H" -- -p hi --append-system-prompt=MINE; has "ARG<--append-system-prompt=MINE||重要更正" "$OUT" "same with the = form"
run "$H" -- -p hi --append-system-prompt-file f.txt; hasnt "重要更正" "$OUT" "user --append-system-prompt-file: nothing added"; has "所以沒有加" "$OUT" "…and a line says so"
run "$H" -- -p -- "my prompt"; eq "$(printf '%s\n' "$OUT" | tail -4 | tr '\n' ' ')" "ARG<--disallowedTools> ARG<WebSearch> ARG<--> ARG<my prompt> " "the wrapper's flags go before --, the prompt stays positional"
rm -rf "$H/.config"
run "$H" -- mcp list; eq "$RC" 0 "mcp list needs no server"
eq "$(printf '%s\n' "$OUT" | grep '^ARG' | tr '\n' ' ')" "ARG<mcp> ARG<list> " "a claude subcommand goes through untouched"
has "BASE= MODEL= " "$OUT" "…without the local-model environment"
run "$H" -- --help; eq "$RC" 0 "--help works without a server"; has "claude-local doctor" "$OUT" "--help lists its own commands"; has "原樣交給 claude" "$OUT" "--help says the rest goes to claude"
run "$H" -- --version; has "claude-local 0." "$OUT" "--version"

# 6. 有 agent-reach：告訴模型用它
conf "$URL" main "$H/key"
AR="$T/ar"; mkdir -p "$AR"; printf '#!/bin/sh\nexit 0\n' > "$AR/agent-reach"; chmod +x "$AR/agent-reach"
run "$H" PATH="$AR:$BASEPATH" -- -p hi
has 'agent-reach web search' "$OUT" "agent-reach: in the system text"; has "改用 agent-reach" "$OUT" "agent-reach: in the start line"
run "$H" PATH="$AR:$BASEPATH" -- -p hi --disallowedTools Bash
hasnt "這裡沒有內建的網頁搜尋" "$OUT" "agent-reach + user --disallowedTools: no claim that search is off"; has 'agent-reach web search' "$OUT" "…but agent-reach is still offered"; hasnt "改用 agent-reach" "$OUT" "…and the start line does not claim it either"

# 7. doctor
run "$H" -- doctor
eq "$RC" 0 "doctor: all good exits 0"; has "[ok] Claude Code：9.9.9" "$OUT" "doctor: claude"; has "[ok] 對話來回成功" "$OUT" "doctor: messages"; has "[ok] 工具呼叫成功" "$OUT" "doctor: tools"; has "[ok] 上下文 1024K" "$OUT" "doctor: context"; has "[--] agent-reach 沒裝" "$OUT" "doctor: agent-reach is a warning"
eq "$(leftovers)" "" "no temp files left after doctor"
state '{"models":{"data":[{"id":"main"}]},"tools":false}'; conf "$URL" main; run "$H" -- doctor
eq "$RC" 1 "doctor: failures exit 1"; has "[!!] 工具呼叫失敗" "$OUT" "doctor: no tool_use"; has "有 1 項沒過" "$OUT" "doctor: counts"; has "[--] 讀不到上下文大小" "$OUT" "doctor: unknown context is a warning"
state '{"models":{"data":[{"id":"main"}]},"messages_status":404}'; run "$H" -- doctor; has "[!!] 對話來回失敗（/v1/messages 回 HTTP 404）" "$OUT" "doctor: no messages api"
state '{"models":{"data":[{"id":"we\"ird","context_length":100000}]}}'; conf "$URL" 'we"ird'; run "$H" -- doctor; has "[ok] 工具呼叫成功" "$OUT" "a model id with a quote is escaped in the request"
rm -rf "$H/.config"; run "$H" -- doctor; eq "$RC" 1 "doctor: nothing configured exits 1"; has "[!!] 還沒設定要連哪個模型伺服器" "$OUT" "doctor: nothing configured"
# 請求做到一半被中斷：不留暫存檔
state '{"models":{"data":[{"id":"main","context_length":100000}]},"delay":2}'; conf "$URL" main
( cd "$H" && exec env -i HOME="$H" PATH="$BASEPATH" LC_ALL="$LOC" TMPDIR="$H/tmp" "$SH" "$SUT/claude-local" doctor >/dev/null 2>&1 ) & DPID=$!
sleep 1; kill -TERM "$DPID" 2>/dev/null; wait "$DPID" 2>/dev/null
eq "$(leftovers)" "" "no temp files left when interrupted"

# 8. setup 的錯誤
state "$SPLASH"; newhome
run "$H" -- setup --model; eq "$RC" 2 "setup --model without a value: exit 2"; has "--model 後面要接一個值" "$OUT" "…says so"
run "$H" -- setup --model main; eq "$RC" 2 "setup without an address: exit 2"; has "少了伺服器位址或模型名字" "$OUT" "…says so"
run "$H" -- setup --base-url "$URL" --model main --key-file nope; eq "$RC" 2 "setup with a missing key file: exit 2"
run "$H" -- setup --bogus; eq "$RC" 2 "setup with an unknown flag: exit 2"
if [ ! -e "$H/.config/claude-local/config" ]; then ok; else bad "failed setups write nothing"; fi
run "$H" -- setup --base-url "$URL" --model main; run "$H" -- setup --base-url "$URL" --model local/main; has "另存成" "$OUT" "setup: keeps a backup"; has "model=main" "$(cat "$H/.config/claude-local/config.bak")" "setup: the backup has the old one"

# 9. 安裝 → doctor → 移除；原本在那裡的東西
newhome; conf "$URL" main "$H/key"
B="$H/.local/bin/claude-local"; M="$H/.local/share/claude-local/install"
inst; eq "$RC" 0 "install: ok"; has "裝好了：claude-local 0." "$OUT" "install: says what and where"; has "不在 PATH 裡" "$OUT" "install: PATH hint"
has "[ok] 工具呼叫成功" "$OUT" "install: ends with doctor"; has "裝它要先有 uv" "$OUT" "install: no uv, explains the manual step"
if [ -x "$B" ]; then ok; else bad "install: binary in place"; fi
eq "$(grep -c . "$H/.config/claude-local/config")" 3 "install: config untouched"
inst --no-skills --no-doctor; eq "$RC" 0 "re-install: ok"; hasnt "agent-reach" "$OUT" "--no-skills: silent about agent-reach"; hasnt "[ok]" "$OUT" "--no-doctor: no doctor"; eq "$(grep -c . "$M")" 1 "re-install: still one record"
runp "$H" "$B" -- update; has "已經是最新的" "$OUT" "update: identical copy says already current"
echo "# local change" >> "$B"; runp "$H" "$B" -- update; has "更新好了" "$OUT" "update: a different copy is replaced"; if cmp -s "$B" "$SUT/claude-local"; then ok; else bad "update: now the published copy"; fi
runp "$H" "$B" -- uninstall --bogus; eq "$RC" 2 "uninstall with an unknown flag: exit 2"; if [ -e "$B" ]; then ok; else bad "…and nothing removed"; fi
run "$H" -- uninstall; eq "$RC" 1 "a copy that is not in the record removes nothing"; has "不在安裝紀錄裡" "$OUT" "…and says so"; if [ -e "$B" ] && [ -f "$M" ]; then ok; else bad "…record and install untouched"; fi
runp "$H" "$B" -- uninstall; has "移除了 $B" "$OUT" "uninstall: removes the binary"; has "設定留著" "$OUT" "uninstall: keeps the config"
if [ ! -e "$B" ] && [ -f "$H/.config/claude-local/config" ] && [ ! -e "$M" ]; then ok; else bad "uninstall: only what it installed"; fi
# 連到別的專案的連結（這台機器的情況）
mkdir -p "$H/other"; printf '#!/bin/sh\necho old\n' > "$H/other/claude-local"; chmod +x "$H/other/claude-local"; ln -s "$H/other/claude-local" "$B"
inst --no-skills --no-doctor; eq "$RC" 0 "foreign link: install succeeds in this locale"; has "換掉原本的連結：$B -> $H/other/claude-local" "$OUT" "foreign link: says what it replaced"
if [ -f "$B" ] && [ ! -L "$B" ]; then ok; else bad "foreign link: now a real file"; fi; eq "$(tail -1 "$H/other/claude-local")" "echo old" "foreign link: the other project's file is untouched"
inst --no-skills --no-doctor; has "link	$H/other/claude-local" "$(cat "$M" 2>&1)" "foreign link: remembered across re-installs"
runp "$H" "$B" -- uninstall --purge; has "把原本的連結接回去了" "$OUT" "uninstall: link restored"; eq "$(readlink "$B")" "$H/other/claude-local" "uninstall: link points where it did"; if [ ! -e "$H/.config/claude-local/config" ]; then ok; else bad "uninstall --purge: config gone"; fi
# 相對路徑的連結，從別的目錄移除
rm -f "$B"; ln -s ../../other/claude-local "$B"
inst --no-skills --no-doctor
OUT="$(cd / && env -i HOME="$H" PATH="$BASEPATH" LC_ALL="$LOC" "$SH" "$B" uninstall 2>&1)"
eq "$(readlink "$B" 2>&1)" "../../other/claude-local" "a relative link is put back from any directory"; has "把原本的連結接回去了" "$OUT" "…and says so"
inst --no-skills --no-doctor; mv "$H/other" "$H/other.gone"; runp "$H" "$B" -- uninstall; has "現在不存在" "$OUT" "a link to something that vanished: says so"; mv "$H/other.gone" "$H/other"; rm -f "$B"
# 目標位置原本是別的程式
printf '#!/bin/sh\necho mine\n' > "$B"; chmod +x "$B"
inst --no-skills --no-doctor; has "已經搬到 $B.before-claude-local" "$OUT" "another program: moved aside and named"
runp "$H" "$B" -- uninstall; has "把原本在這裡的程式放回去了" "$OUT" "another program: put back on uninstall"; eq "$(tail -1 "$B" 2>&1)" "echo mine" "…with its content"; if [ ! -e "$B.before-claude-local" ]; then ok; else bad "…and no backup left"; fi
rm -f "$B"
# 兩個 prefix，和相對路徑的 prefix
inst --no-skills --no-doctor --prefix "$H/a"; inst --no-skills --no-doctor --prefix "$H/b"
eq "$(grep -c . "$M")" 2 "two prefixes: two records"
runp "$H" "$H/a/bin/claude-local" -- uninstall; if [ ! -e "$H/a/bin/claude-local" ] && [ -x "$H/b/bin/claude-local" ]; then ok; else bad "uninstall from A removes A only"; fi
runp "$H" "$H/b/bin/claude-local" -- uninstall; if [ ! -e "$H/b/bin/claude-local" ] && [ ! -e "$M" ]; then ok; else bad "uninstall from B removes B and the empty record"; fi
inst --no-skills --no-doctor --prefix rel; has "$H/rel/bin/claude-local	none" "$(cat "$M" 2>&1)" "a relative --prefix is recorded as a full path"
OUT="$(cd / && env -i HOME="$H" PATH="$BASEPATH" LC_ALL="$LOC" "$SH" "$H/rel/bin/claude-local" uninstall 2>&1)"; if [ ! -e "$H/rel/bin/claude-local" ]; then ok; else bad "…and uninstall from elsewhere removes it" "$OUT"; fi
# 用管線安裝：不相信目前的目錄；-h 能用；下載斷掉什麼都不做
mkdir -p "$H/evil"; printf '#!/usr/bin/env bash\n# claude-local — run Claude Code against a model server\necho EVIL\n' > "$H/evil/claude-local"; cp "$SUT/install.sh" "$H/evil/install.sh"
pipe "$H/evil" --no-skills --no-doctor --prefix "$H/p"; eq "$RC" 0 "piped install: ok"
if cmp -s "$H/p/bin/claude-local" "$SUT/claude-local"; then ok; else bad "piped install downloads; files in the current directory are ignored"; fi
pipe "$H" -h; eq "$RC" 0 "piped -h: ok"; has "--prefix 目錄" "$OUT" "piped -h prints the help"
SIZE="$(wc -c < "$SUT/install.sh")"
for pct in 30 60 90 99; do
  newhome; rm -f "$H/key"; head -c $((SIZE * pct / 100)) "$SUT/install.sh" > "$H/cut.sh"
  PIPE_FROM="$H/cut.sh" pipe "$H"
  eq "$(find "$H" -type f ! -name cut.sh | head -2)" "" "install.sh cut off at $pct%: nothing is written"
done
# 有 uv、沒有 agent-reach：裝它、把 skill 連給 Claude Code；uninstall 只移除那個連結
newhome; UV="$T/uv.$RANDOM"; mkdir -p "$UV"
cat > "$UV/agent-reach.stub" <<EOS
#!/bin/sh
echo "agent-reach \$*" >> "$UV/log"
[ "\$1 \$2" = "skill link" ] && ln -s "$UV" "\$3/agent-reach"
exit 0
EOS
cat > "$UV/uv" <<EOS
#!/bin/sh
echo "uv \$*" >> "$UV/log"
cp "$UV/agent-reach.stub" "$UV/agent-reach"; chmod +x "$UV/agent-reach"
EOS
chmod +x "$UV/uv"
runp "$H" "$SUT/install.sh" PATH="$UV:$BASEPATH" -- --no-doctor
has "安裝 agent-reach" "$OUT" "skills: says it installs agent-reach"; has "uv tool install https://github.com/Panniantong/Agent-Reach/releases/latest/download/agent-reach.zip" "$(cat "$UV/log")" "skills: the documented install command"
has "agent-reach setup" "$(cat "$UV/log")" "skills: runs its setup"; has "agent-reach skill link $H/.claude/skills" "$(cat "$UV/log")" "skills: links the skill for Claude Code"
has "$H/.claude/skills/agent-reach" "$(cat "$H/.local/share/claude-local/install")" "skills: the link it made is recorded"
runp "$H" "$SUT/install.sh" PATH="$UV:$BASEPATH" -- --no-doctor; has "$H/.claude/skills/agent-reach" "$(cat "$H/.local/share/claude-local/install")" "skills: still recorded after a re-install"
runp "$H" "$H/.local/bin/claude-local" PATH="$UV:$BASEPATH" -- uninstall; has "移除了安裝時建立的連結" "$OUT" "uninstall removes the skill link it made"; if [ ! -L "$H/.claude/skills/agent-reach" ] && [ -x "$UV/agent-reach" ]; then ok; else bad "…the link is gone, agent-reach itself is left alone"; fi
# 連結本來就在（不是這次建立的）：不記錄，uninstall 不碰
newhome; mkdir -p "$H/.claude/skills"; ln -s "$UV" "$H/.claude/skills/agent-reach"
runp "$H" "$SUT/install.sh" PATH="$UV:$BASEPATH" -- --no-doctor; runp "$H" "$H/.local/bin/claude-local" PATH="$UV:$BASEPATH" -- uninstall
if [ -L "$H/.claude/skills/agent-reach" ]; then ok; else bad "a skill link that was already there is not removed"; fi
# 沒有 claude：印官方的安裝指令就停
runp "$H" "$SUT/install.sh" PATH="$MIN" -- ; has "curl -fsSL https://claude.ai/install.sh | bash" "$OUT" "install without Claude Code: official command"; hasnt "檢查" "$OUT" "…and stops there"

# 10. 靜態檢查
eq "$(perl -ne 'print "$ARGV: $_" if /\$[A-Za-z_][A-Za-z_0-9]*[^\x00-\x7f]/' "$SUT/claude-local" "$SUT/install.sh" | head -3)" "" "no \$VAR directly before a non-ASCII character"
if grep -rnE '/Use''rs/|/ho''me/[a-z]|sk-[A-Za-z0-9]{8}|(^|[^0-9])(10|192\.168|172\.(1[6-9]|2[0-9]|3[01]))\.[0-9]+\.[0-9]+' "$ROOT" --exclude-dir=.git >/dev/null; then bad "no personal paths, keys or private addresses in the repo" "$(grep -rnE '/Use''rs/|/ho''me/[a-z]' "$ROOT" --exclude-dir=.git | head -3)"; else ok; fi

printf '%s: %s passed, %s failed (%s)\n' "$LOC" "$PASS" "$FAIL" "$("$SH" --version | head -1 | sed 's/,.*//;s/GNU //')"
[ "$FAIL" = 0 ]
