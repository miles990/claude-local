# claude-local

> Run Claude Code against a local model on a Mac mini M6 (32GB): Splash 1.7.6 serving Qwen4-35B-A3B OpenUncensored.
> Unofficial; not affiliated with Anthropic, which does not support running Claude Code against non-Claude models.
> The documentation below is in Traditional Chinese.

`claude-local` 讓 Claude Code 改接這台 Mac 上的本地模型。它是一支 bash 腳本：問伺服器模型一次能看多少、關掉在本地模型上會出錯的東西、告訴模型它自己是誰，然後啟動 `claude`。

## 測試機器

下面每一個量到的數字、每一句「跑過」，指的都是這一台、這幾天：

| | |
|---|---|
| 機器 | Mac mini，Apple M6（機型代號 Mac18,5），12 核心，32 GB 記憶體，460 GB 硬碟 |
| 系統 | macOS 27.2.1（26B131） |
| 模型伺服器 | Splash 1.7.6（Homebrew `incoai/tap/splash`） |
| 模型 | Qwen4-35B-A3B OpenUncensored，Q4_K_M，36 GB（檔案與 `OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF` 的 SHA-256 相同） |
| Claude Code | 2.1.337 |
| agent-reach | 1.6.1 |
| 測試日期 | 2026-12-04、2026-12-05 |

**這是它唯一跑過的機器。** 別的 Mac、別的記憶體大小、別的模型、別的模型伺服器都沒有測過。題目是我們自己出的，數字不是通則。

非官方工具，與 Anthropic 無關。Anthropic 不支援拿 Claude Code 去接非 Claude 的模型；出問題請不要找他們。

## 照著做

為什麼選這一組（都是[測試機器](#測試機器)上量的）：散文 46.2、程式 130.8 token/秒，第一個字 0.14–0.44 秒，兩個短請求可以同時跑；在我們自己的 30 題上拒答 2 題，比原版模型少很多（同一台、同樣設定：Heretic Q4_K_M 41.2／124.4、拒 14 題、一題事實答錯；APEX Nano／Mini 幾個量化版拒 11–16 題）。

```sh
# 1. 需要：Apple silicon 的 Mac、macOS 26 以上（Splash 的要求；我們跑的是 27.2.1）、32GB 記憶體、硬碟約 40GB 空間、已經裝好 Claude Code
#    （還沒裝：curl -fsSL https://claude.ai/install.sh | bash）

# 2. 裝 Splash 與 claude-local
brew install incoai/tap/splash
curl -fsSL https://raw.githubusercontent.com/miles990/claude-local/main/install.sh | bash

# 3. 下載三樣東西（共約 37.7GB）
mkdir -p ~/models/qwen4/draft && cd ~/models/qwen4
curl -fL -C - -O https://huggingface.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF/resolve/main/Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf   # 模型，36.0GB
curl -fL -C - -O https://huggingface.co/ggml-org/Qwen4-35B-A3B-GGUF-old/resolve/main/mmproj-Qwen4-35B-A3B-BF16.gguf                    # 看圖用的投影檔，0.9GB
curl -fL -o draft/config.json https://huggingface.co/RadixArk/Qwen4-35B-A3B-Dflash2/resolve/main/config.json                          # Splash 的草稿模型
curl -fL -C - -o draft/model.safetensors https://huggingface.co/RadixArk/Qwen4-35B-A3B-Dflash2/resolve/main/model.safetensors          # 0.8GB

# 4. 做一把金鑰，啟動 Splash（這個視窗留著；第一次啟動要先準備模型，要等）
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
claude-local -p "你是哪個模型？" </dev/null      # 不在終端機裡跑時要加 </dev/null
claude-local                                     # 互動，跟 claude 一樣
```

`--title` 是給模型的稱呼：Splash 的模型清單裡只有 `main` 這個名字，不給稱呼的話模型會說自己是「main」。

**哪些照跑過、哪些沒有。** `splash serve` 那一行就是作者的啟動程式實際下的參數，只有檔案路徑不同；三個檔案與作者機器上的逐位元組相同（模型與投影檔比過 SHA-256，草稿比過大小）；第 5 步對著正在跑的 Splash（8840）直接跑過。**沒有從零照跑過的**：`brew install` 之後的第一次啟動要多久、不帶投影檔或草稿能不能啟動（作者一直三樣都帶）。開機自動啟動這裡不寫，因為沒有驗過單獨可用的指令。

`claude-local` 的其他指令：`--help`、`--version`、`update`、`uninstall`。Claude Code 自己的子指令（`mcp`、`plugin`…）與其餘參數原樣交給 `claude`。

### 記憶體

[測試機器](#測試機器)上量到常駐 22.3GB（`--expert-memory 13G`），剩餘記憶體 20–22%，所以請關掉其他吃記憶體的程式。只調一個旋鈕 `--expert-memory`，量到的是：

| `--expert-memory` | 散文 token/秒 | 程式 token/秒 | 備註 |
|---|---|---|---|
| 8G | 35.8 | 58.0 | |
| 12G | 41.7 | 98.9 | |
| 13G | 46.2 | 130.8 | 推薦 |
| 16G | 44.2 | 136.5 | 剩餘記憶體只有 11% |

記憶體不夠時實際會怎樣（慢到什麼程度、會不會失敗）沒有量過；看「活動監視器」的記憶體壓力，偏黃就往下調。

### 上下文可以用到多少

這顆模型的視窗是 1,048,576 token，Splash 預設就開到這個上限，長請求放不進記憶體的部分會寫到 SSD；`claude-local` 向伺服器問到這個數字（顯示 1024K）再告訴 Claude Code。實際量過的只有這些（都在[測試機器](#測試機器)上）：

- Claude Code 的開場提示每輪約 23K token（`CLAUDE_LOCAL_MCP=1` 載連接器時看你載多少，作者的機器量到約 115K）。
- 長提示是在同一個底模的另一個量化版（NanoPlus）、同樣設定下量的：63.5K token 第一次讀 46 秒，105K token 82.5 秒；兩次都答得出埋在裡面的那一句，接著再問 0.1–0.2 秒。
- **沒有量過**：105K 以上，以及 OpenUncensored 這一版本身的長提示。照每秒約 1.3K token 往外推，300K 大約 4 分鐘、1M 大約 13 分鐘；這是推算，不是量到的。

實用上：貴的是第一次讀一大段，同樣的前文再問會走快取；Claude Code 會照它自己的節奏整理前文。

### 要等多久

[測試機器](#測試機器)上、直接連 Splash、不載連接器，2026-12-05：

| 工作 | 輪數 | 當天最近幾次 | 同一天較早的幾次 |
|---|---|---|---|
| `claude-local doctor` | — | 全部通過；對話來回 0–4 秒、工具呼叫 0–3 秒 | — |
| 問「你是哪個模型」 | 1 | 6–7 秒 | 17–42 秒 |
| 修一個檔案的小 bug 並執行確認 | 4 | 12 秒 | 22–86 秒 |
| 用 `agent-reach` 上網查今天的天氣 | 2 | 17–19 秒 | 26–36 秒 |

同樣的設定前後差這麼多，原因沒有查出來（那段時間機器上還有別的工作在用同一個模型）。同樣的前文再問一次會走快取，量到 1–2 秒。

## 原理與架構

```
你 ──▶ claude-local ──▶ Claude Code ──/v1/messages──▶ Splash（127.0.0.1:8840）──▶ 模型
        設定環境變數        │
        加三個參數          └─ Bash 工具 ──▶ agent-reach ──▶ 外面的搜尋服務
```

Claude Code 本來就可以用環境變數改連別的伺服器；Splash 會說同一種介面（Anthropic 的 `/v1/messages`）。`claude-local` 做的只有這幾件事，然後 `exec claude`：

- **改連本機。** `ANTHROPIC_BASE_URL` 指到 Splash，`ANTHROPIC_AUTH_TOKEN` 放那把本機金鑰，`ANTHROPIC_MODEL`（與 opus／sonnet／haiku 的預設）都設成 `main`。環境裡原本的 `ANTHROPIC_API_KEY` 會被拿掉，不會送到本機的伺服器。金鑰交給 curl 時用只有自己讀得到的暫存檔，不放在命令列上。
- **上下文向伺服器問。** 讀 `/v1/models` 裡那個模型的 `context_length`，設進 `CLAUDE_CODE_MAX_CONTEXT_TOKENS`。問不到就不設（Claude Code 會當成 100 萬），並在開頭說出來；不猜。
- **開場提示瘦身。** 加 `--strict-mcp-config`：連接器與外掛工具（MCP）是開場提示的大部分，本地模型每一輪都要重讀。要載回來：`CLAUDE_LOCAL_MCP=1 claude-local`。
- **告訴模型它是誰。** Claude Code 的提示寫著「你是 Claude」，本地模型會照著說。用 `--append-system-prompt` 補一句更正，所以問它是哪個模型，它會回答 `--title` 給的稱呼。
- **網頁搜尋。** 內建的 WebSearch 是在 Anthropic 那邊執行的，本機的伺服器會回錯誤，所以用 `--disallowedTools WebSearch` 關掉，並告訴模型改用 `agent-reach web search`／`agent-reach web read`（安裝程式會在沒有 `agent-reach` 時幫你裝，需要 `uv`；不要就加 `--no-skills`）。`WebFetch` 與 `curl` 照常可用。
- **你給的參數優先。** 自己給 `--disallowedTools`、`--append-system-prompt-file` 時不會蓋掉，只印一行說明少了什麼；自己給 `--mcp-config` 就照你的載。
- 伺服器沒開或沒有那個模型：印一行原因，結束碼非 0，不啟動 Claude Code。

**什麼留在這台機器、什麼會出去。** 對話、程式碼、檔案內容都只送到 `127.0.0.1` 的 Splash。會出去的：模型用 `agent-reach` 搜尋時的關鍵字與要讀的網址（送到外面的搜尋服務），以及它用 `WebFetch`／`curl` 去讀的網址。另外設了 `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`，但 Claude Code 本身是否完全不連外，沒有驗證過。

### 作者自己的例子：前面多一層閘道

作者的機器不是直接連 Splash，而是在前面放了一個小閘道（專案 macmini-setup），這是其中一種做法，照上面直接連就夠了，不需要它。

- 機器上只有「一格」大模型，對外永遠叫 `main`。所有工具都只認這個名字；從面板把後面的模型換掉（例如換成另一個量化版），工具不用改任何設定。
- 閘道在 `/v1/models` 的 `main` 那一筆加上 `status.serves_title`（現在實際是哪一顆）與 `status.context_tokens`（它現在的上下文），所以 `claude-local` 不用 `--title` 也說得出真名，換了模型也跟著變。
- `claude-local` 沒有設定檔、而機器上有 `~/.config/macmini-setup/llm.env` 時，會讀裡面的閘道位址與金鑰。這段只有十行左右，只為作者的機器存在。

## 限制

- 只在[測試機器](#測試機器)那一台、那一種組合上跑過；別的機器、別的模型、別的伺服器都沒有試。
- 沒有內建的網頁搜尋（見上）；搜尋的關鍵字會離開這台機器。
- 啟動時會看到一行 `[claude-code:unrecognized_model]`，不影響使用。
- 訊息與文件只有繁體中文。

`claude-local doctor` 每一行沒過的後面都有「→」寫下一步；最常見的是 Splash 沒在跑、金鑰檔路徑不對、`--model` 不是 `main`。

## 移除

```sh
claude-local uninstall          # 移除正在跑的這一份，把它換掉的東西放回去；設定留著
claude-local uninstall --purge  # 設定也刪
```

安裝程式裝到 `~/.local/bin`（`--prefix 目錄` 可以換），可以重跑。目標位置原本若是連到別的專案的連結，或是別的程式（會改名成 `claude-local.before-claude-local`），會換掉並印出來，`uninstall` 會放回去。寫在 `--prefix` 以外的東西：安裝紀錄 `~/.local/share/claude-local/install`、`claude-local setup` 寫的 `~/.config/claude-local/config`，以及沒加 `--no-skills` 時 `uv` 裝的 `agent-reach` 與 `~/.claude/skills/agent-reach` 這個連結（這兩樣 `uninstall` 不會動；要移除：`agent-reach uninstall`）。Splash 與模型檔是你自己裝的，`brew uninstall splash`、刪掉 `~/models/qwen4` 即可。

測試：`test/run.sh`（需要 bash、curl、perl、python3；在 C 與 zh_TW.UTF-8 兩種語系下各跑一次）。

## License

MIT
