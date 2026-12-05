# claude-local

[中文](#中文) · [English](#english)

> 非官方工具，與 Anthropic 無關。Anthropic 不支援拿 Claude Code 去接非 Claude 的模型；出問題請不要找他們。
> Unofficial. Not affiliated with Anthropic. Anthropic does not support running Claude Code against non-Claude models.

## 中文

`claude-local` 讓 Claude Code 改接你自己機器上的模型伺服器。它是一支 bash 腳本：找到伺服器、問出模型一次能看多少、關掉在本地模型上會出錯的東西、告訴模型它自己是誰，然後啟動 `claude`。

### 安裝

```sh
curl -fsSL https://raw.githubusercontent.com/miles990/claude-local/main/install.sh | bash
```

需要：macOS 或 Linux、bash 3.2 以上、curl、已經裝好的 [Claude Code](https://claude.ai/install.sh)。不需要 jq、python、node。

裝到 `~/.local/bin`（要換地方加 `--prefix 目錄`）。重跑不會壞，也不會動你的設定。安裝程式會做兩件你該知道的事：

- 沒有 `agent-reach` 時會幫你裝（模型靠它上網搜尋，需要先有 `uv`）；不要就加 `--no-skills`。
- `~/.local/bin/claude-local` 原本若是連到別的專案的連結，會換掉、印出原本連到哪裡，`claude-local uninstall` 會接回去。

沒裝 Claude Code 時，安裝程式只印官方的安裝指令就停，不會替你裝。

### 60 秒開始

```sh
# 1. 啟動你的模型伺服器（例：llama.cpp）
llama-server -m model.gguf --jinja -c 131072
# 2. 檢查
claude-local doctor
# 3. 用
claude-local                                  # 互動
claude-local -p "修好 calc.py" </dev/null      # 一次問完；不在終端機裡跑時要加 </dev/null
```

伺服器不在常見的埠，或有金鑰：

```sh
claude-local setup --base-url http://127.0.0.1:9000 --model my-model --key-file ~/.config/my-key
```

設定的順序（前面的贏）：環境變數 `CLAUDE_LOCAL_BASE_URL`／`CLAUDE_LOCAL_API_KEY`／`CLAUDE_LOCAL_API_KEY_FILE`／`CLAUDE_LOCAL_MODEL` → `~/.config/claude-local/config` → 自動偵測（本機埠 8080、1234、11434 裡第一個有回應的）。

其他指令：`claude-local --version`、`claude-local update`、`claude-local uninstall [--purge]`。其餘參數原樣交給 `claude`。

### 會怎樣、不會怎樣

- **它知道自己是誰。** Claude Code 的提示寫著「你是 Claude」，本地模型會照著說。`claude-local` 補一句更正，問它是哪個模型，它會回答伺服器報的那個名字。
- **沒有內建的網頁搜尋。** 那個功能在 Anthropic 那邊執行，本地伺服器會回錯誤，所以預設關掉。有裝 `agent-reach` 時模型會改用它搜尋與讀網頁；`WebFetch` 與 `curl` 照常可用。
- **搜尋的關鍵字會離開這台機器。** 模型在本機跑，但 `agent-reach` 查的是外面的搜尋服務。
- **預設不載連接器與外掛工具（MCP）。** 它們是開場提示的大部分，本地模型每一輪都要重讀。要載：`CLAUDE_LOCAL_MCP=1 claude-local`，或自己給 `--mcp-config`。
- **上下文大小向伺服器問，不寫死。** 問不到就不告訴 Claude Code 上限（它會當成 100 萬），並且在開頭說出來。
- **你給的參數優先。** 自己給 `--disallowedTools`、`--append-system-prompt-file`、`--mcp-config` 時，`claude-local` 不會蓋掉，只會印一行說明少了什麼。
- 伺服器沒開、或沒有那個模型：印一行原因，結束碼非 0，不會啟動 Claude Code。

### 第一句要等多久（作者的機器實測）

以下只在一台機器上量過：Mac mini、32GB、35B 的 MoE 模型、上下文 1024K、Claude Code 2.1.337，日期 2026-12-05。你的數字會不同。

| | 開場提示 | 第一句回答 |
|---|---|---|
| 預設（不載連接器） | 每輪約 23K token | 早上量到沒有快取時 8–10 秒、有快取時 1–2 秒；同一天稍後同樣的設定量到 17–42 秒，原因沒有查 |
| `CLAUDE_LOCAL_MCP=1`（作者載了很多連接器） | 約 115K token | 整段重讀時 81 秒 |

修一個檔案的小工作：4–5 輪、14–68 秒。用 `agent-reach` 查天氣：2 輪、7–36 秒。上下文開 64K 或 128K 再載 115K 的連接器，Claude Code 會不停整理前文然後失敗。

### 支援的伺服器

需要伺服器會說 Anthropic 的 Messages 介面（`POST /v1/messages`），而且模型要會工具呼叫。

| 伺服器 | 預設埠 | 我實際跑過 | 它的文件寫有 `/v1/messages` |
|---|---|---|---|
| macmini-setup 的閘道（作者的環境） | 8800 | 有 | — |
| llama.cpp `llama-server` | 8080 | 沒有直接跑 | 有（server README） |
| LM Studio | 1234 | 沒有（沒裝） | 有（Anthropic compatibility 文件） |
| Ollama | 11434 | 沒有（沒裝） | 有（Anthropic compatibility 文件） |

「沒有」的那幾列：`claude-local doctor` 會告訴你在你的機器上通不通。上下文大小會從 `/v1/models` 的 `context_tokens`、`loaded_context_length`、`context_length`、`max_model_len`、`context_window`、`max_context_length`、`n_ctx` 找，再找 llama.cpp 的 `/props`。Ollama 與 LM Studio 的 `/v1/models` 是否會報這個數字我沒有驗證；報不出來時 `doctor` 會說「讀不到上下文大小」。

### 疑難排解

照 `claude-local doctor` 每一行「→」後面的做。常見的：

| doctor 說 | 做什麼 |
|---|---|
| Claude Code 沒裝 | `curl -fsSL https://claude.ai/install.sh \| bash` |
| 找不到模型伺服器 | 啟動伺服器，或 `claude-local setup --base-url … --model …` |
| 伺服器沒有回應 | 確認在跑；有金鑰的話確認金鑰 |
| 伺服器現在沒有這個模型 | 載入它，或 `claude-local setup --model <名字>` |
| 對話來回失敗（HTTP 404） | 伺服器版本太舊或不支援 `/v1/messages` |
| 工具呼叫失敗 | 換會工具呼叫的模型；llama.cpp 要加 `--jinja` |
| 上下文太小 | 把伺服器的上下文開到 80K 以上（80K 是估計值；載連接器要更多） |
| 讀不到上下文大小 | 可以用，但長對話快滿時不會先整理 |

啟動時會看到一行 `[claude-code:unrecognized_model]`，不影響使用。

### 移除

```sh
claude-local uninstall          # 只移除它裝的那個檔案；設定留著
claude-local uninstall --purge  # 設定也刪
```

`agent-reach` 不會被移除（要移除：`agent-reach uninstall`）。

---

## English

`claude-local` points Claude Code at a model server on your own machine. It is one bash script: it finds the server, asks how much the model can read at once, turns off what fails on local models, tells the model who it really is, and starts `claude`.

### Install

```sh
curl -fsSL https://raw.githubusercontent.com/miles990/claude-local/main/install.sh | bash
```

Needs: macOS or Linux, bash 3.2+, curl, and [Claude Code](https://claude.ai/install.sh) already installed. No jq, python or node.

It installs to `~/.local/bin` (`--prefix DIR` to change). Running it again is safe and it never touches your config. Two things the installer does that you should know:

- If `agent-reach` is missing it installs it (the model searches the web with it; needs `uv`). `--no-skills` skips this.
- If `~/.local/bin/claude-local` was a link into another project, the link is replaced, the old target is printed, and `claude-local uninstall` puts it back.

If Claude Code is missing, the installer prints the official install command and stops.

### 60-second start

```sh
# 1. start your model server (example: llama.cpp)
llama-server -m model.gguf --jinja -c 131072
# 2. check
claude-local doctor
# 3. use
claude-local                                  # interactive
claude-local -p "fix calc.py" </dev/null      # one shot; outside a terminal add </dev/null
```

Server on another port, or with a key:

```sh
claude-local setup --base-url http://127.0.0.1:9000 --model my-model --key-file ~/.config/my-key
```

Settings, first match wins: environment (`CLAUDE_LOCAL_BASE_URL`, `CLAUDE_LOCAL_API_KEY`, `CLAUDE_LOCAL_API_KEY_FILE`, `CLAUDE_LOCAL_MODEL`) → `~/.config/claude-local/config` → auto-detect (the first of local ports 8080, 1234, 11434 that answers).

Other commands: `claude-local --version`, `claude-local update`, `claude-local uninstall [--purge]`. Everything else goes to `claude` unchanged. Messages are Chinese when your locale starts with `zh`, English otherwise (`CLAUDE_LOCAL_LANG=en|zh` overrides).

### What works, what does not

- **It knows who it is.** Claude Code's prompt says "you are Claude" and a local model repeats that. `claude-local` adds a correction, so asked which model it is, it gives the name the server reports.
- **No built-in web search.** That tool runs on Anthropic's side and a local server rejects it, so it is off by default. With `agent-reach` installed the model uses that to search and read pages; `WebFetch` and `curl` keep working.
- **Search queries leave the machine.** The model is local; `agent-reach` asks outside search services.
- **Connectors and plugin tools (MCP) are not loaded by default.** They are most of the opening prompt, and a local model re-reads it every turn. To load them: `CLAUDE_LOCAL_MCP=1 claude-local`, or pass your own `--mcp-config`.
- **The context size comes from the server, never hard-coded.** If the server does not report it, Claude Code is given no limit (it assumes 1M) and the first line says so.
- **Your flags win.** With your own `--disallowedTools`, `--append-system-prompt-file` or `--mcp-config`, `claude-local` does not override them and prints one line about what was left out.
- Server down, or model not there: one line with the reason, a non-zero exit, and Claude Code is not started.

### How long the first answer takes (measured on the author's machine)

Measured on one machine only: Mac mini, 32GB, a 35B MoE model, 1024K context, Claude Code 2.1.337, on 2026-12-05. Yours will differ.

| | opening prompt | first answer |
|---|---|---|
| default (no connectors) | about 23K tokens per turn | 8–10 s uncached and 1–2 s cached in the morning; 17–42 s later the same day with the same setup, cause not investigated |
| `CLAUDE_LOCAL_MCP=1` (the author has many connectors) | about 115K tokens | 81 s when re-read in full |

A small one-file fix: 4–5 turns, 14–68 s. A weather lookup through `agent-reach`: 2 turns, 7–36 s. A 64K or 128K context with the 115K connector prompt makes Claude Code compact endlessly and fail.

### Supported servers

The server must speak the Anthropic Messages API (`POST /v1/messages`) and the model must do tool calls.

| server | default port | run by me | its docs state `/v1/messages` |
|---|---|---|---|
| the macmini-setup gateway (the author's setup) | 8800 | yes | — |
| llama.cpp `llama-server` | 8080 | not directly | yes (server README) |
| LM Studio | 1234 | no (not installed) | yes (Anthropic compatibility docs) |
| Ollama | 11434 | no (not installed) | yes (Anthropic compatibility docs) |

For the "no" rows, `claude-local doctor` tells you whether it works on your machine. The context size is looked up in `/v1/models` (`context_tokens`, `loaded_context_length`, `context_length`, `max_model_len`, `context_window`, `max_context_length`, `n_ctx`) and then in llama.cpp's `/props`. Whether Ollama and LM Studio report it in `/v1/models` is not verified; when they do not, `doctor` says the context size is unknown.

### Troubleshooting

Do what follows `->` on each `claude-local doctor` line. The common ones:

| doctor says | do |
|---|---|
| Claude Code is not installed | `curl -fsSL https://claude.ai/install.sh \| bash` |
| no model server found | start the server, or `claude-local setup --base-url … --model …` |
| server does not answer | check it is running; check the key if it has one |
| the server has no model "…" | load it, or `claude-local setup --model <id>` |
| message round trip failed (HTTP 404) | the server is too old or has no `/v1/messages` |
| tool call failed | use a model that does tool calls; on llama.cpp add `--jinja` |
| context too small | raise the server context to 80K or more (80K is an estimate; connectors need more) |
| context size unknown | usable, but long sessions will not compact before the limit |

A line `[claude-code:unrecognized_model]` at start is harmless.

### Uninstall

```sh
claude-local uninstall          # removes only the file it installed; config kept
claude-local uninstall --purge  # config too
```

`agent-reach` is left alone (`agent-reach uninstall` removes it).

### Tests

```sh
test/run.sh        # needs bash, curl, python3 (python3 only runs a fake server)
```

## License

MIT
