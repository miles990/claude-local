# claude-local

> Run Claude Code against a local model on a Mac mini M6 (32GB): Splash 1.7.6 serving Qwen4-35B-A3B OpenUncensored.
> Unofficial; not affiliated with Anthropic, which does not support running Claude Code against non-Claude models.
> The documentation below is in Traditional Chinese.

`claude-local` 讓 Claude Code 改用你自己這台 Mac 上的模型來回答：對話與程式碼送到這台 Mac 上的模型，不送到 Anthropic 的模型（細節見[什麼留在這台 Mac、什麼會出去](#什麼留在這台-mac什麼會出去)）。

用這個模型實測做出來的示範：[山脊守望：三維塔防](https://claude.ai/artifact/3tuhtaECUamXwd6NBBUfE8)

## 測試機器

這份文件裡每一個量到的數字、每一句「跑過」，指的都是這一台：

| | |
|---|---|
| 機器 | Mac mini，Apple M6（機型代號 Mac18,5），12 核心，32 GB 記憶體，460 GB 硬碟 |
| 系統 | macOS 27.2.1（26B131） |
| 模型伺服器 | Splash 1.7.6（用 Homebrew 安裝） |
| 模型 | [Qwen4-35B-A3B-Uncensored](https://huggingface.co/OpenUncensored/Qwen4-35B-A3B-Uncensored)（OpenUncensored 發布，Apache-2.0；基礎模型是 [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B)） |
| 模型檔 | [量化版](https://huggingface.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF)的 Q4_K_M：`Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf`，36,007,915,296 位元組 |
| Claude Code | 2.1.337 |
| agent-reach | 1.6.1 |

這份文件把這個模型簡稱為「Qwen4-35B-A3B OpenUncensored」，第 6 步 `--title` 給的也是這個名字。

## 30 秒看懂

- **你會得到**：一個指令 `claude-local`，用法跟 `claude` 一樣，但回答來自這台 Mac 上的模型。
- **你需要**：Apple silicon 的 Mac、macOS 26 以上、32 GB 記憶體、已經裝好的 Claude Code，以及硬碟約 70 GB 空間（模型 38 GB，加上 Splash 的快取最多 32 GB）。
- **它做不到**：內建的網頁搜尋不能用（改用 `agent-reach` 搜尋，搜尋的關鍵字會送到外面的搜尋服務）。這是非官方工具，Anthropic 不支援這種用法。

## 目錄

- [安裝與第一次使用](#安裝與第一次使用)
- [日常使用](#日常使用)
- [出問題時](#出問題時)
- [原理與架構](#原理與架構)
- [作者自己的例子：前面多一層閘道](#作者自己的例子前面多一層閘道)
- [參考](#參考)
- [限制](#限制)
- [移除](#移除)
- [授權與聲明](#授權與聲明)

## 安裝與第一次使用

一共七步。打開「終端機」，一步一步貼上指令。第 3 步的下載最久，其他都很快。

### 第 1 步：確認 Claude Code 已經裝好

```sh
claude --version
```

應該看到版本號，例如 `2.1.337 (Claude Code)`。如果看到 `command not found`，先用 Claude Code 官方的安裝指令裝好，再重開終端機：

```sh
curl -fsSL https://claude.ai/install.sh | bash
```

`claude-local` 不需要你登入 Anthropic 帳號（見[參考：需不需要登入](#需不需要登入)）。

### 第 2 步：安裝 Splash

Splash 是在這台 Mac 上執行模型的程式（模型伺服器），用 Homebrew 安裝。先確認有 Homebrew：

```sh
brew --version
```

應該看到 `Homebrew` 加版本號。如果看到 `command not found`，到 [brew.sh](https://brew.sh) 照首頁那一行安裝，再回來。

```sh
brew install incoai/tap/splash
```

```sh
splash --version
```

應該看到 `Splash 1.7.6` 或更新的版本。版本比較舊就跑 `brew upgrade splash`。

### 第 3 步：下載模型

要下載四個檔案，共約 37.7 GB，時間看你的網路。斷線了就重跑同一行，會從斷掉的地方接著下載。每一行都可以單獨重跑。

模型本體（36.0 GB）。請用下面這個網址：別的帳號（例如 MouseWurX）也有同名的檔案，但內容不同（36,078,192,608 位元組），不是這份文件測的那一個。

```sh
mkdir -p ~/models/qwen4/draft && cd ~/models/qwen4 && curl -fL -C - -O https://huggingface.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF/resolve/main/Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf
```

讓模型看得懂圖片的檔案（0.9 GB）：

```sh
cd ~/models/qwen4 && curl -fL -C - -O https://huggingface.co/ggml-org/Qwen4-35B-A3B-GGUF-old/resolve/main/mmproj-Qwen4-35B-A3B-BF16.gguf
```

Splash 用來加速的小模型（0.8 GB，兩個檔案）：

```sh
cd ~/models/qwen4 && curl -fL -o draft/config.json https://huggingface.co/RadixArk/Qwen4-35B-A3B-Dflash2/resolve/main/config.json
```

```sh
cd ~/models/qwen4 && curl -fL -C - -o draft/model.safetensors https://huggingface.co/RadixArk/Qwen4-35B-A3B-Dflash2/resolve/main/model.safetensors
```

下載完，檢查四個檔案都完整（約一分鐘）：

```sh
cd ~/models/qwen4 && shasum -a 256 -c <<'EOF'
15de1f950864ffa55ab2dcfe1da06addb69cff87e83538afed2165024d329e05  Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf
1beaf1fe78ba5a6adfbcf3dd58e40997562f015bb1c126253d55fd11f4d186ab  mmproj-Qwen4-35B-A3B-BF16.gguf
62812584d0cb5a1824a8141d7996cd546a97df952fe785a8e6e0c07e96a0801f  draft/config.json
50dd263ecee4e8e8ec26c1a7c3d3b9630450305483c35cad2f4b60cb7ad3dc9d  draft/model.safetensors
EOF
```

應該看到四行，每行結尾都是 `OK`。出現 `FAILED` 或 `No such file` 的那個檔案，重跑它的下載指令。

### 第 4 步：做一把金鑰

金鑰是一串隨機的字，只有帶著它的程式才能使用你的模型。這一行會產生一把，存成只有你讀得到的檔案：

```sh
mkdir -p ~/.config/claude-local && openssl rand -hex 24 > ~/.config/claude-local/splash.key && chmod 600 ~/.config/claude-local/splash.key
```

不會印出任何東西，這是正常的。

### 第 5 步：啟動 Splash

先關掉其他吃記憶體的程式（Splash 啟動後會佔用約 22 GB）。然後整段一起貼上。**這個視窗要一直開著**，關掉模型就停了。

```sh
SPLASH_API_KEY="$(cat ~/.config/claude-local/splash.key)" splash serve \
  --model local/main --served-model-name main \
  --model-dir ~/models/qwen4/Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf \
  --mmproj ~/models/qwen4/mmproj-Qwen4-35B-A3B-BF16.gguf \
  --draft-model ~/models/qwen4/draft \
  --host 127.0.0.1 --port 8840 --expert-memory 13G --idle-release off \
  --persistent-cache --max-concurrent-requests 2 --max-cache-disk-writes 100G --no-webui
```

畫面會依序出現 `Loading · local/main`、`Weights loaded in … s.`、`Warming up · 1 of 12 steps` … `12 of 12 steps`，最後是：

```
Ready · local/main · context 1024K · http://127.0.0.1:8840
```

看到 `Ready` 就是準備好了。在測試機器上，從 `Loading` 到 `Ready` 約 6 秒，整個啟動約半分鐘。**超過 5 分鐘還沒出現 `Ready`**：按 Ctrl-C 停掉，看[Splash 沒出現 Ready](#splash-沒出現-ready)。

### 第 6 步：安裝 claude-local 並接上 Splash

**另開一個終端機視窗**，安裝：

```sh
curl -fsSL https://raw.githubusercontent.com/miles990/claude-local/main/install.sh | bash -s -- --no-doctor
```

應該看到 `裝好了：claude-local 0.3.1，在 …/.local/bin/claude-local`。（`--no-doctor` 是請它裝完先不要檢查，因為還沒告訴它模型在哪裡；檢查留到第 7 步。）

- 如果多了一行說 `…/.local/bin 不在 PATH 裡`，貼上這一行，然後重開終端機：

  ```sh
  echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
  ```

- 安裝程式會順便安裝 `agent-reach`，讓模型能上網搜尋。這需要電腦上有 [uv](https://docs.astral.sh/uv/)；沒有 uv 也沒關係，除了上網搜尋以外都能用，之後 `claude-local doctor` 會告訴你怎麼補裝。完全不想裝，把指令結尾改成 `--no-doctor --no-skills`。

告訴 `claude-local` 模型在哪裡、金鑰在哪裡、模型叫什麼：

```sh
claude-local setup --base-url http://127.0.0.1:8840 --model main \
  --key-file ~/.config/claude-local/splash.key --title "Qwen4-35B-A3B OpenUncensored"
```

應該看到 `寫好了：…/.config/claude-local/config。接著跑 claude-local doctor。`

### 第 7 步：檢查，然後問第一句

```sh
claude-local doctor
```

全部正常時是這樣（秒數會不同）：

```
claude-local 0.3.1 檢查
[ok] Claude Code：2.1.337 (Claude Code)
[ok] 設定來源：設定檔；伺服器 http://127.0.0.1:8840；模型 main
[ok] 伺服器有回應（http://127.0.0.1:8840/v1/models）
[ok] 對話來回成功（/v1/messages，0 秒）
[ok] 工具呼叫成功（模型回了 tool_use，1 秒）
[ok] 上下文 1024K
[ok] agent-reach 有裝：模型可以用它上網搜尋（搜尋的關鍵字會送到外面的搜尋服務）
都好了。跑 claude-local 開始用。
```

有 `[!!]` 的那一行，後面「→」寫的就是該做的事；也可以看[出問題時](#出問題時)。

問第一句：

```sh
claude-local -p "你是哪個模型？" </dev/null
```

會先印一行 `claude-local: 這次用本機的 Qwen4-35B-A3B OpenUncensored（上下文 1024K）…`，接著是模型的回答，它會說自己是 Qwen4-35B-A3B OpenUncensored。中間若出現 `[claude-code:unrecognized_model]` 或 `claude.ai connectors are disabled` 的提示，不影響使用。

到這裡就完成了。

## 日常使用

每次要用之前，Splash 要在跑（第 5 步那個視窗）。然後：

| 想做的事 | 指令 |
|---|---|
| 開始對話（跟 `claude` 一樣的畫面） | `claude-local` |
| 問一句就結束 | `claude-local -p "你的問題" </dev/null` |
| 檢查一切是否正常 | `claude-local doctor` |
| 看有哪些指令 | `claude-local --help` |
| 更新 `claude-local` | `claude-local update` |

- **現在用的是哪個模型？** 每次啟動的第一行都會寫：`這次用本機的 …（上下文 1024K）`。「上下文」是模型一次能讀進去的文字量，單位是 token（模型計算文字長度的單位）。
- **上網查資料。** 直接請它查，例如「上網查今天台北的天氣」。它會用 `agent-reach` 搜尋；搜尋的關鍵字與要讀的網址會送到外面的搜尋服務。
- **改模型的稱呼。** 重跑第 6 步的 `claude-local setup`，把 `--title` 後面換成你要的名字。
- **要用連接器與外掛工具（MCP）。** 預設不載入，回答比較快。要載入：`CLAUDE_LOCAL_MCP=1 claude-local`。
- **其他參數。** `claude` 的參數與子指令（例如 `claude-local mcp list`）都可以照用，會原樣交給 `claude`。例外是 `doctor`、`setup`、`update`、`uninstall` 這四個：它們是 `claude-local` 自己的。要用 Claude Code 自己的，直接跑 `claude doctor`、`claude update`。

在測試機器上量到的時間（直接連 Splash、不載入連接器）：

| 工作 | 時間 |
|---|---|
| 問「你是哪個模型」 | 6–7 秒 |
| 修一個檔案的小 bug 並執行確認 | 12 秒 |
| 上網查今天的天氣 | 17–19 秒 |

同樣的工作也觀察過 17–86 秒，原因未查明。同樣的前文再問一次會快很多（量到 1–2 秒）。

## 出問題時

### claude-local doctor 有 `[!!]`

| doctor 說 | 怎麼做 |
|---|---|
| `Claude Code 沒裝` | 回到第 1 步 |
| `還沒設定要連哪個模型伺服器` | 做第 6 步的 `claude-local setup` |
| `找不到金鑰檔` | 確認第 4 步做過，再重跑第 6 步的 `claude-local setup` |
| `伺服器沒有回應` | Splash 沒在跑或還沒準備好：看第 5 步的視窗有沒有 `Ready` 那一行 |
| `伺服器現在沒有「…」這個模型` | 重跑 `claude-local setup`，`--model` 用 `main` |
| `對話來回失敗` | 確認 `splash --version` 是 1.7.6 以上；不是就 `brew upgrade splash` |
| `工具呼叫失敗` | 確認第 5 步載入的是第 3 步下載的那個模型 |
| `[--] agent-reach 沒裝` | 只影響上網搜尋；照那一行「→」後面的指令安裝 |

### Splash 沒出現 Ready

| 狀況 | 怎麼判斷 | 怎麼做 |
|---|---|---|
| 記憶體不夠 | 畫面出現 `Error · not enough free memory to start (…): close other applications …`（這是在測試機器上實際看過的訊息） | 關掉其他程式再啟動；還是不行，把 `--expert-memory 13G` 改成 `12G` 或 `8G`（見[記憶體與速度](#記憶體與速度)） |
| 8840 這個埠已經有人在用 | 跑 `lsof -nP -iTCP:8840 -sTCP:LISTEN`，有印出東西就是被佔用（通常是另一個還沒關的 Splash） | 關掉那個程式；或把第 5 步的 `--port 8840` 與第 6 步的位址都換成另一個數字，例如 8841 |
| 檔案位置不對 | 跑第 3 步最後的檢查，看四個檔案是不是都 `OK` | 補下載缺的檔案 |
| macOS 太舊 | 「關於這台 Mac」裡的版本低於 26 | Splash 需要 macOS 26 以上，先更新系統 |

後三種狀況 Splash 實際印什麼訊息，沒有在測試機器上重現過。

### 其他

- **`claude-local: command not found`**：`~/.local/bin` 不在 PATH 裡，見第 6 步。
- **沒有回應、一直等**：不在終端機裡執行（例如寫在腳本裡）時，`-p` 後面要加 `</dev/null`。
- **用到一半變得很慢或 Splash 自己停了**：多半是記憶體不夠。關掉其他程式，或把 `--expert-memory` 改小。

## 原理與架構

```
你 ──▶ claude-local ──▶ Claude Code ──▶ Splash（127.0.0.1:8840）──▶ 模型
                           │
                           └──▶ agent-reach ──▶ 外面的搜尋服務（只有上網查資料時）
```

Claude Code 本來就能用環境變數改連別的伺服器，而 Splash 會說同一種介面（Anthropic 的 `/v1/messages`）。`claude-local` 是一支 bash 腳本，只做下面幾件事，然後把工作交給 `claude`：

1. **改連本機**：把 Claude Code 要連的位址指到 Splash，帶上你的本機金鑰。
2. **問模型能讀多少**：向 Splash 問上下文大小，告訴 Claude Code。問不到就不告訴它，並在第一行說出來，不用猜的。
3. **縮小開場提示**：不載入連接器與外掛工具。它們佔開場提示的大部分，而本機模型每一輪都要重讀一次。
4. **告訴模型它是誰**：Claude Code 的提示寫著「你是 Claude」，模型會照著說。`claude-local` 補一句更正。
5. **關掉內建的網頁搜尋**：那個功能是在 Anthropic 的伺服器上執行的，連本機時會出錯。改告訴模型用 `agent-reach`。

### 什麼留在這台 Mac、什麼會出去

對話、程式碼、檔案內容只送到 `127.0.0.1`（這台 Mac 自己）上的 Splash。會出去的是：模型上網查資料時的搜尋關鍵字與要讀的網址。`claude-local` 另外要求 Claude Code 關掉非必要的連線，但 Claude Code 本身是否完全不連外，沒有驗證過。

## 作者自己的例子：前面多一層閘道

照上面直接連 Splash 就夠了。這一節只說明另一種架構。

```
claude-local、其他工具 ──▶ 閘道（固定的名字 main）──▶ Splash ──▶ 現在載入的模型
```

- **為什麼只有一個固定的名字**：所有工具都只認 `main`。從面板把後面的模型換掉時，各個工具不用改設定。
- **閘道在模型清單裡補了什麼**：`GET /v1/models` 的 `main` 那一筆多了 `status.serves_title`（現在實際是哪個模型）與 `status.context_tokens`（它的上下文大小）。所以 `claude-local` 不用 `--title` 也說得出模型的名字，換了模型也會跟著變。
- **`claude-local` 在哪裡讀它**：沒有自己的設定檔時，讀 `~/.config/macmini-setup/llm.env` 裡的 `LLM_BASE_URL` 與 `LLM_API_KEY`，模型名字用 `main`。

## 參考

### `claude-local` 對 Claude Code 做的事

| 項目 | 內容 |
|---|---|
| 設定的環境變數 | `ANTHROPIC_BASE_URL`（Splash 的位址）、`ANTHROPIC_AUTH_TOKEN`（金鑰；沒有設定金鑰時是 `local` 這個字）、`ANTHROPIC_MODEL` 與 `ANTHROPIC_DEFAULT_OPUS_MODEL`／`SONNET`／`HAIKU`（模型名字）、`CLAUDE_CODE_MAX_CONTEXT_TOKENS`（讀得到上下文時）、`CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS=1`、`CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` |
| 拿掉的環境變數 | `ANTHROPIC_API_KEY`（有的話；並印一行說明） |
| 加上的參數 | `--model <名字>`、`--strict-mcp-config`、`--append-system-prompt <身分與搜尋說明>`、`--disallowedTools WebSearch` |
| 你自己給了同類參數時 | `--mcp-config`／`--strict-mcp-config`：照你的，不再加 `--strict-mcp-config`。`--disallowedTools`：照你的，不再加 WebSearch，並印一行提醒。`--append-system-prompt`：你的文字在前，身分說明接在後。`--append-system-prompt-file`：不加身分說明，並印一行提醒 |
| 不加任何東西的情況 | `claude` 的子指令（`mcp`、`plugin`、`auth`…）原樣交過去，也不設上面的環境變數。`--` 後面的字原樣放在最後 |
| `claude-local` 自己的子指令 | `doctor`、`setup`、`update`、`uninstall`（Claude Code 同名的要用 `claude doctor`、`claude update`） |
| 模型的稱呼從哪來 | 設定檔的 `title`；沒有就用閘道的 `status.serves_title`；再沒有就用模型名字 |
| 上下文從哪來 | `GET /v1/models` 裡該模型的 `status.context_tokens`（閘道）、`context_length`、`max_model_len`（Splash），取第一個是正整數的；都沒有就當作不知道 |

### 設定

設定檔 `~/.config/claude-local/config`，由 `claude-local setup` 寫入（權限 600；重寫時舊的另存成 `config.bak`）：

| 欄位 | `setup` 的參數 | 說明 |
|---|---|---|
| `base_url` | `--base-url` | Splash 的位址；結尾的 `/v1` 會去掉，沒寫 `http://` 會補上 |
| `model` | `--model` | Splash 的 `--served-model-name` |
| `api_key_file` | `--key-file` | 金鑰檔的完整路徑（讀第一行）；金鑰本身不會寫進設定檔 |
| `title` | `--title` | 模型的稱呼 |

讀取順序：設定檔 → 沒有設定檔、或設定檔裡沒有 `base_url` 時，`~/.config/macmini-setup/llm.env`（作者的閘道）。位址與金鑰一定來自同一個地方。

環境變數：`CLAUDE_LOCAL_MCP=1`（載入連接器與外掛工具）、`CLAUDE_LOCAL_REF`（`update` 與安裝程式要抓哪一個版本，預設 `main`）。`XDG_CONFIG_HOME`、`XDG_DATA_HOME` 有設時，設定檔與安裝紀錄會放在那裡。

### 需不需要登入

在測試機器上用一個從來沒登入過的全新使用者資料夾跑 `claude-local -p "…" </dev/null`：不需要登入 Anthropic 帳號，直接得到回答。互動模式（直接跑 `claude-local`）在全新安裝的 Claude Code 上第一次會出現哪些畫面、該選什麼，沒有測過。

### 結束碼

| 碼 | 意思 |
|---|---|
| 0 | 正常（`doctor`：全部通過） |
| 1 | `doctor` 有項目沒過；`uninstall` 找不到自己的安裝紀錄；`update` 下載失敗 |
| 2 | 沒有設定、找不到金鑰檔、或 `setup`／`uninstall` 的參數不對 |
| 3 | 連不上伺服器，或伺服器沒有那個模型（不會啟動 Claude Code） |
| 127 | 找不到 `claude` |
| 130、143 | 啟動前被 Ctrl-C（130）或被要求結束（143）中斷 |
| 其他 | Claude Code 自己的結束碼 |

`install.sh`：0 完成（沒裝 Claude Code 時印出安裝指令後也是 0）；1 下載失敗，或目標位置是別的程式而它的備份檔名已經存在；2 參數不對。

### 檔案位置

| 檔案 | 用途 |
|---|---|
| `~/.local/bin/claude-local` | 程式本體（`install.sh --prefix 目錄` 可以換位置） |
| `~/.config/claude-local/config` | 設定 |
| `~/.config/claude-local/splash.key` | 第 4 步做的金鑰 |
| `~/.local/share/claude-local/install` | 安裝紀錄：裝在哪裡、換掉了什麼、建立了哪個連結，`uninstall` 靠它還原 |
| `~/.claude/skills/agent-reach` | 安裝程式建立的連結（安裝時有裝 `agent-reach` 而且原本沒有這個連結時） |
| `~/models/qwen4/` | 第 3 步下載的模型（37.7 GB） |
| `~/Library/Caches/Splash/prefix-cache/` | Splash 的硬碟快取：讀過的長前文存在這裡，重開後不用重讀。大小由 Splash 依硬碟剩餘空間決定，最多 32 GB；測試機器上目前 18 GB。第 5 步的 `--max-cache-disk-writes 100G` 是每天最多寫入 100 GB，超過後當天只用記憶體 |
| `~/Library/Application Support/Splash/` | Splash 整理模型後的紀錄（測試機器上約 160 MB） |

### 安全

- Splash 只聽 `127.0.0.1`，並且要金鑰；別台機器連不到。
- 金鑰檔權限 600。`claude-local` 把金鑰交給 `curl` 時用只有自己讀得到的暫存檔，不放在指令列上（指令列用 `ps` 看得到），結束或被中斷時會刪掉。啟動 Splash 時金鑰放在環境變數 `SPLASH_API_KEY`，同樣不在指令列上。
- 金鑰會以 `ANTHROPIC_AUTH_TOKEN` 的形式存在於 Claude Code 的環境裡，所以模型透過 Bash 工具執行的指令讀得到它。這把金鑰只能用來連這台 Mac 上的 Splash。
- 環境裡的 `ANTHROPIC_API_KEY` 不會被送到本機的伺服器。
- **會下載並執行的東西**：
  - 第 6 步的安裝指令與 `claude-local update` 會從 `raw.githubusercontent.com/miles990/claude-local` 的 `main` 分支抓最新的程式，沒有固定版本。
  - 安裝程式會用 `uv` 從 `github.com/Panniantong/Agent-Reach` 的最新發行版安裝 `agent-reach`，並執行 `agent-reach setup`。加 `--no-skills` 就不會。
  - 要固定版本，改用標籤安裝（之後 `update` 也加同樣的 `CLAUDE_LOCAL_REF`）：

    ```sh
    curl -fsSL https://raw.githubusercontent.com/miles990/claude-local/v0.3.1/install.sh | CLAUDE_LOCAL_REF=v0.3.1 bash -s -- --no-doctor
    ```

- 安裝程式用管線執行（`curl … | bash`）時一律重新下載程式，不使用目前資料夾裡的同名檔案；下載中斷時不會執行到一半。

### 記憶體與速度

在測試機器上量的。只需要調 Splash 的 `--expert-memory`：

| `--expert-memory` | 一般文字（token/秒） | 程式碼（token/秒） | 備註 |
|---|---|---|---|
| 8G | 35.8 | 58.0 | |
| 12G | 41.7 | 98.9 | |
| 13G | 46.2 | 130.8 | 第 5 步用的值；常駐記憶體 22.3 GB，剩餘 20–22% |
| 16G | 44.2 | 136.5 | 剩餘記憶體只有 11% |

第一個字出現要 0.14–0.44 秒；兩個短請求可以同時處理。

### 上下文可以用到多少

模型的上限是 1,048,576 token，Splash 預設就開到這個上限，記憶體放不下的部分會寫到硬碟。在測試機器上量過的：

- Claude Code 的開場提示每輪約 23,000 token；載入連接器時看載入多少，作者的機器量到約 115,000。
- 長文字是用同一個基礎模型的另一個版本（NanoPlus）、同樣的設定量的：63,500 token 第一次讀 46 秒，105,000 token 82.5 秒；兩次都答得出藏在文字裡的那一句，接著再問只要 0.1–0.2 秒。
- 沒有量過：超過 105,000 token，以及 OpenUncensored 這個版本本身的長文字。照每秒約 1,300 token 推算，300,000 token 大約 4 分鐘、1,000,000 大約 13 分鐘；這是推算，不是量到的。

### 為什麼選這個模型

在測試機器上、同樣的設定下比較。拒答的題目是作者自己出的 30 題，類別是成人向小說、暴力、政治、辱罵：

| 模型 | 一般文字（token/秒） | 程式碼（token/秒） | 30 題裡拒答 |
|---|---|---|---|
| Qwen4-35B-A3B OpenUncensored Q4_K_M | 46.2 | 130.8 | 2 題 |
| Qwen4-35B-A3B Heretic Q4_K_M | 41.2 | 124.4 | 14 題（另有一題事實答錯） |
| APEX Nano／Mini 幾個版本 | — | — | 11–16 題 |

### 這份說明怎麼驗證的

- 第 5 步的 `splash serve` 參數就是測試機器每天實際在用的，只有檔案位置與金鑰檔不同；畫面上的訊息與啟動時間取自測試機器的 Splash 紀錄。
- 第 3 步的四個 SHA-256 是從測試機器上正在使用的檔案算出來的，下載網址逐一確認過存在、大小相符。
- 第 6、7 步（安裝、`setup`、`doctor`、第一句）對著測試機器上正在跑的 Splash 直接跑過。
- 沒有在測試機器上重做的：全新安裝 Splash（`brew install`）與重新下載 36 GB 的模型。

## 限制

- 內建的網頁搜尋不能用；用 `agent-reach` 時，搜尋的關鍵字會離開這台 Mac。
- 沒有寫怎麼在開機時自動啟動 Splash（沒有驗證過可以單獨使用的指令）；每次要用之前手動做第 5 步。
- 啟動 Splash 時不帶看圖用的檔案或加速用的小模型能不能跑，沒有試過；測試機器一直是三樣都帶。
- 訊息與文件只有繁體中文。
- 數字都是在上面的[測試機器](#測試機器)上量的。

## 移除

```sh
claude-local uninstall
```

會移除 `claude-local`、把安裝時換掉的東西放回去，並移除安裝時建立的 `~/.claude/skills/agent-reach` 連結；設定留著。連設定一起刪：`claude-local uninstall --purge`。

其他要自己處理的：

| 東西 | 怎麼移除 |
|---|---|
| Splash | 在它的視窗按 Ctrl-C 停掉，然後 `brew uninstall splash` |
| 模型檔（37.7 GB） | `rm -r ~/models/qwen4` |
| Splash 的硬碟快取（最多 32 GB）與紀錄 | 先停掉 Splash，然後 `rm -r ~/Library/Caches/Splash ~/Library/Application\ Support/Splash` |
| 金鑰 | `rm ~/.config/claude-local/splash.key` |
| `agent-reach` 本身 | `agent-reach uninstall` |

## 授權與聲明

MIT 授權，見 [LICENSE](LICENSE)。

非官方工具，與 Anthropic 無關。Anthropic 不支援拿 Claude Code 去接非 Claude 的模型；出問題請不要找他們。

測試：`test/run.sh`（需要 bash、curl、perl、python3）。
