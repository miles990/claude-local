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

這個 repo 還沒公開時上面那一行抓不到；有權限的人改用 clone：`git clone git@github.com:miles990/claude-local.git && cd claude-local && ./install.sh`。

需要：macOS 或 Linux、bash 3.2 以上、curl、已經裝好的 [Claude Code](https://claude.ai/install.sh)。不需要 jq、python、node。

裝到 `~/.local/bin`（要換地方加 `--prefix 目錄`）。重跑不會壞，也不會動你的設定。安裝程式會做這些你該知道的事：

- 沒有 `agent-reach` 時會幫你裝（模型靠它上網搜尋，需要先有 `uv`）；不要就加 `--no-skills`。
- 目標位置原本若是連到別的專案的連結，或是別的程式（會改名成 `claude-local.before-claude-local`），會換掉並印出來；`claude-local uninstall` 會放回去。
- 寫在 `--prefix` 以外的東西：安裝紀錄 `~/.local/share/claude-local/install`；沒加 `--no-skills` 時還有 `uv` 裝的 `agent-reach`（在 `uv` 自己的目錄）與 `~/.claude/skills/agent-reach` 這個連結。設定檔 `~/.config/claude-local/config` 只有 `claude-local setup` 會寫。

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

設定的順序（前面的贏）：

1. 環境變數 `CLAUDE_LOCAL_BASE_URL`、`CLAUDE_LOCAL_API_KEY`、`CLAUDE_LOCAL_API_KEY_FILE`、`CLAUDE_LOCAL_MODEL`、`CLAUDE_LOCAL_TITLE`
2. `~/.config/claude-local/config`
3. 這台有 macmini-setup 時，它的 `~/.config/macmini-setup/llm.env`
4. 本機埠 8080、1234、11434 裡第一個回模型清單的

金鑰只會送到它被指定的那個位址：設定檔裡的金鑰不會跟著環境變數指到的另一個位址走。環境裡的 `ANTHROPIC_API_KEY` 不會被帶進去。

其他指令：`claude-local --help`、`--version`、`update`、`uninstall [--purge]`。Claude Code 自己的子指令（`mcp`、`plugin`…）與其餘參數原樣交給 `claude`；它自己的 `doctor`、`update` 請直接跑 `claude doctor`、`claude update`。

訊息的語言跟著 locale：`zh` 開頭是中文，其他是英文；`CLAUDE_LOCAL_LANG=zh|en` 可以指定。

### 會怎樣、不會怎樣

- **它知道自己是誰。** Claude Code 的提示寫著「你是 Claude」，本地模型會照著說。`claude-local` 補一句更正，問它是哪個模型，它會回答伺服器報的名字（或你用 `setup --title` 取的稱呼）。
- **沒有內建的網頁搜尋。** 那個功能在 Anthropic 那邊執行，本地伺服器會回錯誤，所以預設關掉。有裝 `agent-reach` 時模型會改用它搜尋與讀網頁；`WebFetch` 與 `curl` 照常可用。
- **搜尋的關鍵字會離開這台機器。** 模型在本機跑，但 `agent-reach` 查的是外面的搜尋服務。
- **預設不載連接器與外掛工具（MCP）。** 它們是開場提示的大部分，本地模型每一輪都要重讀。要載：`CLAUDE_LOCAL_MCP=1 claude-local`，或自己給 `--mcp-config`。
- **上下文大小向伺服器問，不寫死。** 問不到就不告訴 Claude Code 上限（它會當成 100 萬），並且在開頭說出來。
- **你給的參數優先。** 自己給 `--disallowedTools` 或 `--append-system-prompt-file` 時，`claude-local` 不會蓋掉，只印一行說明少了什麼；自己給 `--mcp-config` 時照你的載。
- 伺服器沒開、沒有那個模型、或回的不是模型清單：印一行原因，結束碼非 0，不會啟動 Claude Code。

### 第一句要等多久（作者的機器實測）

以下只在一台機器上量過：Mac mini M6、32GB、下面推薦的那一組、Claude Code 2.1.337，2026-12-05。你的數字會不同。

| | 開場提示 | 第一句回答 |
|---|---|---|
| 預設（不載連接器） | 每輪約 23K token | 觀察到 1–42 秒：有快取時 1–2 秒，沒有快取時 8–10 秒，同一天其他幾次 17–42 秒，變動的原因沒有查 |
| `CLAUDE_LOCAL_MCP=1` | 看你載了多少，可以大很多（作者的機器量到約 115K token） | 115K 整段重讀時 81 秒 |

修一個檔案的小工作：4–5 輪，觀察到 14–86 秒（變動的原因沒有查）。用 `agent-reach` 查天氣：2 輪、7–36 秒。上下文只開 64K 或 128K、又載了 115K 的連接器時，Claude Code 會不停整理前文然後失敗。

### 推薦的組合：Splash 1.7.6 ＋ Qwen4-35B-A3B OpenUncensored（Mac mini M6 32GB）

這是作者每天在用的組合。下面每個數字都是在一台 Mac mini M6 32GB 上、2026-12-04／05、用我們自己的題目量的，不是通則。

為什麼是它：散文 46.2、程式 130.8 token/秒，第一個字 0.14–0.44 秒，兩個短請求可以同時跑；在我們自己的 30 題上拒答 2 題，比原版模型少很多（同一台、同樣設定：Heretic Q4_K_M 41.2／124.4、拒 14 題、一題事實答錯；APEX Nano／Mini 幾個量化版拒 11–16 題）。

```sh
# 1. 需要：Apple silicon、macOS 26 以上、硬碟約 40GB 空間、已經裝好 Claude Code 與 claude-local
# 2. 裝 Splash
brew install incoai/tap/splash
# 3. 下載三樣東西（共約 37.7GB）
mkdir -p ~/models/qwen4/draft && cd ~/models/qwen4
curl -fL -C - -O https://huggingface.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF/resolve/main/Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf   # 模型，36.0GB
curl -fL -C - -O https://huggingface.co/ggml-org/Qwen4-35B-A3B-GGUF-old/resolve/main/mmproj-Qwen4-35B-A3B-BF16.gguf                    # 看圖用的投影檔，0.9GB
curl -fL -o draft/config.json https://huggingface.co/RadixArk/Qwen4-35B-A3B-Dflash2/resolve/main/config.json                          # Splash 的草稿模型
curl -fL -C - -o draft/model.safetensors https://huggingface.co/RadixArk/Qwen4-35B-A3B-Dflash2/resolve/main/model.safetensors          # 0.8GB
# 4. 做一把金鑰，啟動（這個視窗留著；第一次啟動要先準備模型，要等）
mkdir -p ~/.config/claude-local && openssl rand -hex 24 > ~/.config/claude-local/splash.key && chmod 600 ~/.config/claude-local/splash.key
SPLASH_API_KEY="$(cat ~/.config/claude-local/splash.key)" splash serve \
  --model local/main --served-model-name main \
  --model-dir ~/models/qwen4/Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf \
  --mmproj ~/models/qwen4/mmproj-Qwen4-35B-A3B-BF16.gguf \
  --draft-model ~/models/qwen4/draft \
  --host 127.0.0.1 --port 8840 --expert-memory 13G --idle-release off \
  --persistent-cache --max-concurrent-requests 2 --max-cache-disk-writes 100G --no-webui
# 5. 另開一個終端機：接上、檢查、問第一句
claude-local setup --base-url http://127.0.0.1:8840 --model main \
  --key-file ~/.config/claude-local/splash.key --title "Qwen4-35B-A3B OpenUncensored"
claude-local doctor
claude-local -p "你是哪個模型？" </dev/null
```

哪些是照跑過的：`splash serve` 那一行就是作者的啟動程式實際下的參數，只有檔案路徑不同；三個檔案與作者機器上的逐位元組相同（模型與投影檔比過 SHA-256，草稿比過大小）；第 5 步對著正在跑的 Splash 直接跑過。沒有從零照跑過的：`brew install` 之後的第一次啟動要多久、只裝模型不裝投影檔或草稿能不能跑（作者一直三樣都帶）。開機自動啟動這裡不寫，因為沒有驗過單獨可用的指令。

**記憶體。** 量到常駐 22.3GB（`--expert-memory 13G`），剩餘記憶體 20–22%，所以 32GB 的機器上請關掉其他吃記憶體的程式。只調一個旋鈕 `--expert-memory`，量到的是：

| `--expert-memory` | 散文 token/秒 | 程式 token/秒 | 備註 |
|---|---|---|---|
| 8G | 35.8 | 58.0 | |
| 12G | 41.7 | 98.9 | |
| 13G | 46.2 | 130.8 | 推薦 |
| 16G | 44.2 | 136.5 | 剩餘記憶體只有 11% |

記憶體不夠時實際會怎樣（變慢到什麼程度、會不會失敗）沒有量過；看「活動監視器」的記憶體壓力，偏黃就往下調。

**上下文可以用到多少。** 這顆模型的視窗是 1,048,576 token，Splash 預設就開到這個上限，長請求放不進記憶體的部分會寫到 SSD；`claude-local` 向伺服器問到這個數字（顯示 1024K）再告訴 Claude Code。實際量過的只有這些：

- 開場提示約 23K token（作者載連接器時 115K）。
- 長提示是在同一個底模的另一個量化版（NanoPlus）、同樣設定下量的：63.5K token 第一次讀 46 秒，105K token 82.5 秒；兩次都答得出埋在裡面的那一句，接著再問 0.1–0.2 秒。
- **沒有量過**：105K 以上，以及 OpenUncensored 這一版本身的長提示。照每秒約 1.3K token 往外推，300K 大約 4 分鐘、1M 大約 13 分鐘；這是推算，不是量到的。

實用上：貴的是第一次讀一大段，同樣的前文再問會走快取；Claude Code 會照它自己的節奏整理前文。

### 支援的伺服器

需要伺服器會說 Anthropic 的 Messages 介面（`POST /v1/messages`），而且模型要會工具呼叫。

| 伺服器 | 預設埠 | 我實際跑過 | 它的文件寫有 `/v1/messages` |
|---|---|---|---|
| Splash 1.7.6 | 8000（上面用 8840；不在自動偵測的埠裡，要 `setup`） | 有，直接連 | — |
| macmini-setup 的閘道（作者的環境） | 8800 | 有 | — |
| llama.cpp `llama-server` | 8080 | 沒有直接跑 | 有（server README） |
| LM Studio | 1234 | 沒有（沒裝） | 有（Anthropic compatibility 文件） |
| Ollama | 11434 | 沒有（沒裝） | 有（Anthropic compatibility 文件） |

「沒有」的那幾列：`claude-local doctor` 會告訴你在你的機器上通不通。上下文大小從 `/v1/models` 裡那個模型自己的 `status.context_tokens`、`context_length`、`max_model_len` 讀；都沒有、而且清單裡只有一個模型時，再問 llama.cpp 的 `/props`。Ollama 與 LM Studio 會不會報這個數字我沒有驗證；讀不到時 `doctor` 會說「讀不到上下文大小」，不會猜。

### 疑難排解

照 `claude-local doctor` 每一行「→」後面的做。常見的：

| doctor 說 | 做什麼 |
|---|---|
| Claude Code 沒裝 | `curl -fsSL https://claude.ai/install.sh \| bash` |
| 找不到模型伺服器 | 啟動伺服器，或 `claude-local setup --base-url … --model …` |
| 伺服器沒有回應 | 確認在跑；有金鑰的話確認金鑰 |
| 找不到金鑰檔 | 改設定檔的 `api_key_file` 或 `CLAUDE_LOCAL_API_KEY_FILE` |
| 伺服器現在沒有這個模型 | 載入它，或 `claude-local setup --model <名字>` |
| `/v1/models` 回的不是模型清單 | `claude-local setup --model <名字>` 指定模型 |
| 對話來回失敗（HTTP 404） | 伺服器版本太舊或不支援 `/v1/messages` |
| 工具呼叫失敗 | 換會工具呼叫的模型；llama.cpp 要加 `--jinja` |
| 上下文太小 | 把伺服器的上下文開到 80K 以上（80K 是估計值；載連接器要更多） |
| 讀不到上下文大小 | 可以用，但長對話快滿時不會先整理 |

啟動時會看到一行 `[claude-code:unrecognized_model]`，不影響使用。

### 移除

```sh
claude-local uninstall          # 移除正在跑的這一份，把它換掉的東西放回去；設定留著
claude-local uninstall --purge  # 設定也刪
```

裝在好幾個 `--prefix` 時，各自跑各自的 `uninstall`。`agent-reach` 不會被移除（要移除：`agent-reach uninstall`）。

### 測試

```sh
test/run.sh        # 需要 bash、curl、perl、python3（python3 只用來跑假的伺服器）；會在 C、en_US.UTF-8、zh_TW.UTF-8 各跑一次
```

---

## English

`claude-local` points Claude Code at a model server on your own machine. It is one bash script: it finds the server, asks how much the model can read at once, turns off what fails on local models, tells the model who it really is, and starts `claude`.

### Install

```sh
curl -fsSL https://raw.githubusercontent.com/miles990/claude-local/main/install.sh | bash
```

While this repository is private that line cannot fetch anything; with access, install from a clone: `git clone git@github.com:miles990/claude-local.git && cd claude-local && ./install.sh`.

Needs: macOS or Linux, bash 3.2+, curl, and [Claude Code](https://claude.ai/install.sh) already installed. No jq, python or node.

It installs to `~/.local/bin` (`--prefix DIR` to change). Running it again is safe and it never touches your config. What the installer does that you should know:

- If `agent-reach` is missing it installs it (the model searches the web with it; needs `uv`). `--no-skills` skips this.
- If the target was a link into another project, or another program (renamed to `claude-local.before-claude-local`), it is replaced and named in the output; `claude-local uninstall` puts it back.
- Written outside `--prefix`: the install record `~/.local/share/claude-local/install`; unless `--no-skills`, `agent-reach` installed by `uv` (in `uv`'s own directories) and the link `~/.claude/skills/agent-reach`. The config `~/.config/claude-local/config` is written only by `claude-local setup`.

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

Settings, first match wins:

1. environment: `CLAUDE_LOCAL_BASE_URL`, `CLAUDE_LOCAL_API_KEY`, `CLAUDE_LOCAL_API_KEY_FILE`, `CLAUDE_LOCAL_MODEL`, `CLAUDE_LOCAL_TITLE`
2. `~/.config/claude-local/config`
3. on a machine with macmini-setup, its `~/.config/macmini-setup/llm.env`
4. the first of local ports 8080, 1234, 11434 that returns a model list

A key is only sent to the address it was given for: a key in the config file does not follow an address from the environment. An `ANTHROPIC_API_KEY` in your environment is not passed along.

Other commands: `claude-local --help`, `--version`, `update`, `uninstall [--purge]`. Claude Code's own subcommands (`mcp`, `plugin`, …) and everything else go to `claude` unchanged; for its own `doctor` and `update` run `claude doctor`, `claude update`.

Messages are Chinese when your locale starts with `zh`, English otherwise; `CLAUDE_LOCAL_LANG=zh|en` overrides.

### What works, what does not

- **It knows who it is.** Claude Code's prompt says "you are Claude" and a local model repeats that. `claude-local` adds a correction, so asked which model it is, it gives the name the server reports (or the one you set with `setup --title`).
- **No built-in web search.** That tool runs on Anthropic's side and a local server rejects it, so it is off by default. With `agent-reach` installed the model uses that to search and read pages; `WebFetch` and `curl` keep working.
- **Search queries leave the machine.** The model is local; `agent-reach` asks outside search services.
- **Connectors and plugin tools (MCP) are not loaded by default.** They are most of the opening prompt, and a local model re-reads it every turn. To load them: `CLAUDE_LOCAL_MCP=1 claude-local`, or pass your own `--mcp-config`.
- **The context size comes from the server, never hard-coded.** If the server does not report it, Claude Code is given no limit (it assumes 1M) and the first line says so.
- **Your flags win.** With your own `--disallowedTools` or `--append-system-prompt-file`, `claude-local` does not override them and prints one line about what was left out; with your own `--mcp-config`, yours is loaded.
- Server down, model not there, or an answer that is not a model list: one line with the reason, a non-zero exit, and Claude Code is not started.

### How long the first answer takes (measured on the author's machine)

Measured on one machine only: Mac mini M6, 32GB, the recommended setup below, Claude Code 2.1.337, on 2026-12-05. Yours will differ.

| | opening prompt | first answer |
|---|---|---|
| default (no connectors) | about 23K tokens per turn | 1–42 s observed: 1–2 s cached, 8–10 s uncached, 17–42 s on other runs the same day; cause of the variance not investigated |
| `CLAUDE_LOCAL_MCP=1` | depends on what you load and can be much larger (about 115K tokens measured on the author's machine) | 81 s when the 115K is re-read in full |

A small one-file fix: 4–5 turns, 14–86 s observed (cause of the variance not investigated). A weather lookup through `agent-reach`: 2 turns, 7–36 s. A 64K or 128K context with 115K of connectors makes Claude Code compact endlessly and fail.

### Recommended setup: Splash 1.7.6 + Qwen4-35B-A3B OpenUncensored (Mac mini M6, 32GB)

This is what the author runs every day. Every number below was measured on one Mac mini M6 32GB on 2026-12-04/05 with our own prompts; it is not a general claim.

Why this one: prose 46.2 and code 130.8 tokens/s, first token in 0.14–0.44 s, two short requests run at once; on our own 30-prompt set it refused 2, far fewer than the stock model (same machine and settings: Heretic Q4_K_M 41.2/124.4, 14 refusals, one factual miss; the APEX Nano/Mini quants refused 11–16).

```sh
# 1. needs: Apple silicon, macOS 26 or later, about 40GB of free disk, Claude Code and claude-local installed
# 2. install Splash
brew install incoai/tap/splash
# 3. download three things (about 37.7GB in all)
mkdir -p ~/models/qwen4/draft && cd ~/models/qwen4
curl -fL -C - -O https://huggingface.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF/resolve/main/Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf   # the model, 36.0GB
curl -fL -C - -O https://huggingface.co/ggml-org/Qwen4-35B-A3B-GGUF-old/resolve/main/mmproj-Qwen4-35B-A3B-BF16.gguf                    # vision projector, 0.9GB
curl -fL -o draft/config.json https://huggingface.co/RadixArk/Qwen4-35B-A3B-Dflash2/resolve/main/config.json                          # Splash's draft model
curl -fL -C - -o draft/model.safetensors https://huggingface.co/RadixArk/Qwen4-35B-A3B-Dflash2/resolve/main/model.safetensors          # 0.8GB
# 4. make a key and start (leave this window open; the first start prepares the model and takes a while)
mkdir -p ~/.config/claude-local && openssl rand -hex 24 > ~/.config/claude-local/splash.key && chmod 600 ~/.config/claude-local/splash.key
SPLASH_API_KEY="$(cat ~/.config/claude-local/splash.key)" splash serve \
  --model local/main --served-model-name main \
  --model-dir ~/models/qwen4/Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf \
  --mmproj ~/models/qwen4/mmproj-Qwen4-35B-A3B-BF16.gguf \
  --draft-model ~/models/qwen4/draft \
  --host 127.0.0.1 --port 8840 --expert-memory 13G --idle-release off \
  --persistent-cache --max-concurrent-requests 2 --max-cache-disk-writes 100G --no-webui
# 5. in another terminal: connect, check, ask
claude-local setup --base-url http://127.0.0.1:8840 --model main \
  --key-file ~/.config/claude-local/splash.key --title "Qwen4-35B-A3B OpenUncensored"
claude-local doctor
claude-local -p "Which model are you?" </dev/null
```

What was actually run: the `splash serve` line is what the author's launcher passes, with only the file paths changed; the three files are byte-identical to the ones on the author's machine (SHA-256 compared for the model and the projector, size for the draft); step 5 was run directly against the running Splash. Not run from scratch: how long the first start after `brew install` takes, and whether it starts without the projector or the draft (the author always passes all three). Starting it at login is left out because no stand-alone command for that was verified.

**Memory.** 22.3GB resident was measured (`--expert-memory 13G`) with 20–22% of memory free, so on a 32GB machine close other heavy apps. The one knob is `--expert-memory`; measured:

| `--expert-memory` | prose tokens/s | code tokens/s | note |
|---|---|---|---|
| 8G | 35.8 | 58.0 | |
| 12G | 41.7 | 98.9 | |
| 13G | 46.2 | 130.8 | recommended |
| 16G | 44.2 | 136.5 | only 11% of memory free |

What happens when memory runs short (how slow, whether it fails) was not measured; watch Memory Pressure in Activity Monitor and lower the value when it turns yellow.

**How much context you can use.** The model's window is 1,048,576 tokens and Splash runs it at that limit by default, spilling what does not fit in memory to the SSD; `claude-local` reads the limit from the server (shown as 1024K) and passes it to Claude Code. What was actually measured:

- The opening prompt is about 23K tokens (115K with the author's connectors).
- Long prompts were measured on another quant of the same base model (NanoPlus) at the same settings: 63.5K tokens took 46 s for the first read and 105K tokens 82.5 s; both times a sentence buried in the text was recalled, and a follow-up took 0.1–0.2 s.
- **Not measured**: anything above 105K, and long prompts on OpenUncensored itself. Extrapolating at about 1.3K tokens/s, 300K would take about 4 minutes and 1M about 13 minutes; that is an extrapolation, not a measurement.

In practice the first read of a large context is the cost and repeats are cached; Claude Code compacts on its own schedule.

### Supported servers

The server must speak the Anthropic Messages API (`POST /v1/messages`) and the model must do tool calls.

| server | default port | run by me | its docs state `/v1/messages` |
|---|---|---|---|
| Splash 1.7.6 | 8000 (8840 above; not a probed port, use `setup`) | yes, directly | — |
| the macmini-setup gateway (the author's setup) | 8800 | yes | — |
| llama.cpp `llama-server` | 8080 | not directly | yes (server README) |
| LM Studio | 1234 | no (not installed) | yes (Anthropic compatibility docs) |
| Ollama | 11434 | no (not installed) | yes (Anthropic compatibility docs) |

For the "no" rows, `claude-local doctor` tells you whether it works on your machine. The context size is read from the model's own entry in `/v1/models` (`status.context_tokens`, `context_length`, `max_model_len`); when none is there and the list has a single model, llama.cpp's `/props` is asked. Whether Ollama and LM Studio report it is not verified; when it cannot be read, `doctor` says the context size is unknown rather than guessing.

### Troubleshooting

Do what follows `->` on each `claude-local doctor` line. The common ones:

| doctor says | do |
|---|---|
| Claude Code is not installed | `curl -fsSL https://claude.ai/install.sh \| bash` |
| no model server found | start the server, or `claude-local setup --base-url … --model …` |
| server does not answer | check it is running; check the key if it has one |
| the key file does not exist | fix `api_key_file` in the config, or `CLAUDE_LOCAL_API_KEY_FILE` |
| the server has no model "…" | load it, or `claude-local setup --model <id>` |
| `/v1/models` is not a model list | name the model: `claude-local setup --model <id>` |
| message round trip failed (HTTP 404) | the server is too old or has no `/v1/messages` |
| tool call failed | use a model that does tool calls; on llama.cpp add `--jinja` |
| context too small | raise the server context to 80K or more (80K is an estimate; connectors need more) |
| context size unknown | usable, but long sessions will not compact before the limit |

A line `[claude-code:unrecognized_model]` at start is harmless.

### Uninstall

```sh
claude-local uninstall          # removes the copy that is running and puts back what it replaced; config kept
claude-local uninstall --purge  # config too
```

With several `--prefix` installs, run each copy's own `uninstall`. `agent-reach` is left alone (`agent-reach uninstall` removes it).

### Tests

```sh
test/run.sh        # needs bash, curl, perl, python3 (python3 only runs a fake server); runs under C, en_US.UTF-8 and zh_TW.UTF-8
```

## License

MIT
