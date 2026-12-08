# 反代 Google AI Studio 实战：把网页版变 OpenAI 兼容 API

> **不碰 Antigravity（反重力），不用官方 API Key，全靠网页 Playground 通道。**
> 实测账号：Google AI Pro，拉到 52 个模型（含 Gemini 4 Argon / Hydrogen / Nano Banana Pro）。
> 一台 2 核 3.8G 的香港 VPS 跑得动，空闲内存 17MB。

---

## 0. 这东西到底在干什么

```
你的 App / 机器人 / 网站
        │  OpenAI 格式请求
        ▼
  AIStudio2API (Go, 端口 2048)
    ├─ 用进程内 SpiderMonkey 生成 Google 要的 WAA proof
    ├─ 用你的 Cookie 冒充浏览器调 Playground 接口
    └─ 把结果转回 OpenAI / Anthropic / Gemini 三种格式
        │  经 socks5 代理（必须支持地区）
        ▼
  aistudio.google.com
```

**核心卖点**：吃的是**网页端额度**，不是 API key 额度。
2026 年 Google 已经把 API 免费层的 Pro 模型砍掉了（Gemini 3.1 Pro / 4 系列都要付费），
但**网页 Playground 对 AI Pro 订阅用户开放**，还能用 Nano Banana 生图、Lyria 音乐、Omni 视频。

所以这条路的性价比在于：**一份 AI Pro 订阅（$19.99/月），网页端能用最贵的模型，反代出来全都能用。**

---

## 1. 为什么不走反重力、不用 API Key

| 方案 | 能不能用 | 封号风险 | 说明 |
|---|---|---|---|
| **Antigravity2API（反重力）** | 能 | **高** | 模拟官方桌面客户端，TLS/请求信封逐字段模仿，Google 重点打击对象，社区反馈批量封号 |
| **官方 API Key** | 能 | 无 | 完全合规，但 2026 年起免费 tier 只剩 Flash/Flash-Lite，Pro 模型要开计费 |
| **AI Studio 网页反代（本方案）** | 能 | **中低** | 走 Playground 通道，本身就是给开发者用的界面，检测强度远低于反重力；但不是零风险 |

作者在 README 里明确提示：

> 请求方式与官网不同，**可能触发 Google 风控**；用过 `-build` 模型的账户**曾被 Google 成批限制使用 AI Studio**

所以准确说法是：**比反重力温和得多，但不是保险箱**。小号玩、别当生产环境唯一依赖。

---

## 2. 环境要求

| 项目 | 要求 | 实测参考 |
|---|---|---|
| 服务器 | 任意能装 Docker 的 Linux（amd64/arm64） | 香港 2 核 3.8G，负载极低 |
| 内存 | **≥ 512MB 空闲**（SpiderMonkey 模式） | 空号 17MB，单号约 150MB |
| 磁盘 | ≥ 3GB | 镜像 ~600MB，Camoufox 登录时额外 200MB |
| 代理 | **必须**：出口在美国/日本/新加坡等 AI Studio 支持的地区 | Clash / socks5 均可，境内直连和香港出口都会 403 |
| 账号 | Google 账号（有 AI Pro 订阅才能用 Pro 模型） | 免费号只能跑 Flash 系 |

> ⚠️ **代理是硬门槛**。AI Studio 不支持香港和中国大陆出口，直连必报
> `Region not supported`（HTTP 403，协议错误码 7）。这一点没有绕过办法。

---

## 3. 一键部署

### 3.1 拉镜像起容器

```bash
# 数据目录（配置、账号、日志都在这里）
mkdir -p /opt/aistudio2api/data

docker run -d --name aistudio2api \
  --restart unless-stopped \
  --init \
  -p 127.0.0.1:2048:2048 \
  -p 127.0.0.1:2050:2050 \
  -v /opt/aistudio2api/data:/data \
  -e TZ=Asia/Shanghai \
  ghcr.io/mag1cfall/aistudio2api:latest
```

**端口说明**：
- `2048` = 管理页 + 公开 API（对外 Base URL 就是 `http://你的IP:2048/v1`）
- `2050` = API 试用页的 HTML 预览

**只绑 `127.0.0.1`** 是刻意的：管理页里有你的 Google Cookie，不能裸奔在公网。
需要远程操作时用 SSH 隧道，或加反代 + 鉴权。

### 3.2 写配置 `data/.env`

```ini
LISTEN_ADDR=0.0.0.0:2048
PREVIEW_LISTEN_ADDR=0.0.0.0:2050

# 对外 API 的 key（给下游客户端用，随便生成一串）
PROXY_API_KEY=sk-aistudio-你的随机串

# 管理页登录（从本机回环访问可免密，远程访问必须开）
ADMIN_AUTH_ENABLED=true
ADMIN_USERNAME=admin
ADMIN_PASSWORD=换成长密码

# 关键：进程内 SpiderMonkey 生成 proof，不下载也不启动浏览器
WAA_BACKEND=spidermonkey

# 启动时自动拉起生成服务
AUTO_START=true

TZ=Asia/Shanghai
LOG_FILE=true
```

改完重启：

```bash
docker restart aistudio2api
```

> 内存对比：`spidermonkey` 单号约 150MB；`camoufox` 单号 **0.7GB**，2 核小机器别碰。

### 3.3 配代理（必须）

从你的 Clash 订阅里挑一个**美国或日本**节点，用 mihomo 起一个只给容器用的 socks5。

最小配置 `/etc/mihomo/config.yaml`：

```yaml
mixed-port: 7891
bind-address: 172.17.0.1      # 只让 Docker 网桥访问，不暴露到公网
mode: rule
log-level: warning

proxies:
  - name: "US-Node"
    type: ss                   # 按你订阅里的实际类型填 ss / trojan / vmess / hysteria2
    server: us1.example.com
    port: 443
    cipher: aes-256-gcm
    password: "你的密码"
    udp: true

proxy-groups:
  - name: PROXY
    type: select
    proxies: ["US-Node", "DIRECT"]

rules:
  - MATCH,PROXY
```

启动 mihomo 后，把代理写进容器的 `.env`：

```ini
# 注意：容器内不能用 127.0.0.1（那是容器自己），要用 docker0 网桥 IP
PROXY=socks5://172.17.0.1:7891
```

> 如果你的 mihomo 配了认证，写成 `socks5://user:pass@172.17.0.1:7891`。

验证出口：

```bash
curl -s --max-time 15 -x http://127.0.0.1:7891 https://ipinfo.io/json | grep -E 'country|city'
# 应该返回 US / JP / SG
```

### 3.4 登录（两种方式，推荐 B）

#### A. 管理页「浏览器登录」

打开管理页 → 账户 → 添加账户 → 浏览器登录。
它会下载 Camoufox（约 200MB）并弹出嵌入式浏览器窗口，你在里面输 Google 账号密码。

> ⚠️ 实测坑位：**程序经常检测不到登录态**（尤其页面停在文档页时），会一直显示
> `Waiting for sign-in`，关掉窗口就报 `Account addition failed: context canceled`。
> 如果卡住，直接换 B。

#### B. API 导入 Cookie（推荐，稳定）

**第 1 步**：拿管理页会话

```bash
curl -s -D- -X POST http://127.0.0.1:2048/api/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"username":"admin","password":"你的密码","remember":true}' \
  | grep -i set-cookie
# 复制 aistudio_admin=xxxxx 这串
```

**第 2 步**：准备 Cookie 字符串（**一行**，用 `; ` 分隔）

在你本机 Chrome 装 Cookie-Editor → 打开 `https://aistudio.google.com/` → Export → JSON，
或者直接从浏览器的 cookies 表导出。关键 cookie 是 `SID` / `SAPISID` / `HSID` / `SSID` / `LSID` / `APISID`。

**第 3 步**：先探测（确认 Cookie 有效、识别出邮箱）

```bash
curl -s -X POST http://127.0.0.1:2048/api/accounts/import/cookies/discover \
  -H "Cookie: aistudio_admin=你的会话" \
  -H 'Content-Type: application/json' \
  -d '{"cookies":"SID=xxx; SAPISID=xxx; HSID=xxx; SSID=xxx; LSID=xxx"}'
```

返回里出现 `"email":"你的邮箱","signed_out":false` 就对了。

**第 4 步**：正式导入（注意字段名是 **items**，不是 accounts）

```bash
curl -s -X POST http://127.0.0.1:2048/api/accounts/import/cookies \
  -H "Cookie: aistudio_admin=你的会话" \
  -H 'Content-Type: application/json' \
  -d '{
    "items":[{"email":"你的邮箱@gmail.com","cookies":"SID=xxx; SAPISID=xxx; ...","cdp":"","auth_user":0}],
    "proxy":"","locale":"","timezone":""
  }'
```

### 3.5 启动生成服务

```bash
curl -s -X POST http://127.0.0.1:2048/api/control/start \
  -H "Cookie: aistudio_admin=你的会话"
```

等 20~40 秒拉模型目录，然后检查账号：

```bash
curl -s http://127.0.0.1:2048/api/accounts -H "Cookie: aistudio_admin=你的会话"
```

期望看到：`benefit_tier: "Pro"`、`models` 数量 > 0（Pro 号实测 52 个）。

如果报 `Region not supported`，回 3.3 检查代理出口。

### 3.6 验证 API

```bash
# 模型列表
curl -s -H "Authorization: Bearer sk-aistudio-你的key" http://127.0.0.1:2048/v1/models

# 对话
curl -s -X POST http://127.0.0.1:2048/v1/chat/completions \
  -H "Authorization: Bearer sk-aistudio-你的key" \
  -H 'Content-Type: application/json' \
  -d '{"model":"gemini-3.8-flash","messages":[{"role":"user","content":"1+1=?只回答数字"}],"max_tokens":2000,"thinking_level":"minimal"}'
```

---

## 4. 下游接入示例（AstrBot 机器人）

新增一个 provider_source 指向反代：

```json
{
  "id": "aistudio",
  "enable": true,
  "type": "openai_chat_completion",
  "provider_type": "chat_completion",
  "key": ["sk-aistudio-你的key"],
  "api_base": "http://127.0.0.1:2048/v1",
  "timeout": 600,
  "custom_extra_body": {}
}
```

再注册 provider：

```json
{
  "id": "aistudio/Gemini-3.8-Flash",
  "enable": true,
  "provider_source_id": "aistudio",
  "model": "gemini-3.8-flash",
  "modalities": ["text", "tool_use", "image"],
  "custom_extra_body": {"thinking_level": "minimal", "max_tokens": 8192},
  "max_context_tokens": 1000000
}
```

**改完一定要重启下游**（运行中改配置会被内存态覆盖）：

```bash
systemctl restart astrbot
```

---

## 5. 踩过的坑（照抄即可避开）

| 现象 | 原因 | 解法 |
|---|---|---|
| `Region not supported` / HTTP 403 / 错误码 7 | 出口 IP 不在 AI Studio 支持地区 | 配代理，出口走美/日/新；香港和大陆都不行 |
| 管理页「浏览器登录」一直 `Waiting for sign-in` | 程序只在主页面识别登录态，停在 docs 页不算；关窗口会 `context canceled` | 别纠结 UI，用第 3.4 节的 API 导入 Cookie |
| 导入账号后 `accounts` 还是空 | 请求体字段名写成了 `accounts` | 正确字段是 **`items`**，每项 `{email, cookies, cdp, auth_user}` |
| 容器里连不上宿主机代理 | 容器内 `127.0.0.1` 指的是容器自己 | 用 docker0 网桥 IP **`172.17.0.1`** |
| 复杂题返回**空字符串**、`reasoning_tokens` 吃满 | Gemini 的思考 token **计入 `max_tokens`** | `max_tokens` 给到 4000~16384，别用默认小值 |
| 想彻底关掉 Gemini 思考 | `thinking_budget:0` / `reasoning_effort:none` 都无效 | 只能压低：`thinking_level: "minimal"`（3.8-flash 思考仅 ~95-265 tok） |
| `gemini-4-hydrogen` 频繁 503 | 上游高峰限流（`This model is currently experiencing high demand`） | 换 `gemini-3.8-flash` 做主力，Hydrogen 闲时再用 |
| 容器里没有 `sh` / `ps` / `strings` | distroless 类镜像 | 排查用宿主机 `docker logs` / `docker cp` / `/proc/*/cmdline` |
| `docker compose` 报 unknown command | 没装 compose 插件 | 直接用 `docker run`，或用镜像自带的 compose 文件 |
| 内存吃太狠 | 误用了 `WAA_BACKEND=camoufox` | 改回 `spidermonkey`，单号 150MB vs 700MB |

---

## 6. 实测数据（香港 2 核 3.8G，代理走美国）

**模型目录（AI Pro 号，52 个）** 部分：

```
gemini-4-hydrogen / argon / carbon / neon      ← Gemini 4 系列（Hydrogen 高峰易 503）
gemini-3.8-flash / 3.8-flash-lite              ← 日常主力，4-5 秒
gemini-3.1-pro-preview                          ← Pro 系列
gemini-3-pro-image / gemini-nano-banana-2.1     ← Nano Banana 生图
gemini-3.1-flash-lite-image                     ← 轻量生图
gemini-omni-1.2-flash                           ← 视频生成
lyria-3.5 / lyria-3-pro-preview                 ← 音乐生成
gemini-3.8-flash-tts / 3.5-transcribe           ← TTS / 转录
deep-research-preview-04-2026                   ← 深度研究
gemma-4-31b-it                                  ← 开源 Gemma
```

**速度（实测）**：

| 场景 | 耗时 |
|---|---|
| 简单问答（1+1） | 1.4~2.0s |
| 数学题（极限/导数） | 4~5s（`gemini-3.8-flash` + `thinking_level:minimal`） |
| 复杂数学题（数列不等式） | 8~15s |
| 识图（含矩阵的选择题） | 5.6~7.2s，抄题 3/3 全对 |
| 完整 PDF 答疑（识图+求解+xelatex 编译） | 32~35s |
| `gemini-4-hydrogen` 复杂题 | 34~40s，且有 503 风险 |

**资源占用**：

```
空闲（无账号）：17MB
单账号运行：约 150~170MB，CPU < 1%
```

---

## 7. 风险与边界

1. **不是零风险**。虽然比 Antigravity 温和，但请求方式毕竟与官网不同，项目作者自己也提示可能触发风控。
2. **别用主号**。建议用小号 / 备用 Google 账号玩，主力 Google 账号（有邮箱、YouTube、Drive 的）慎重。
3. **额度是按模型算的**，网页端每日次数在 `aistudio.google.com/rate-limit` 可以查（只对你可见）。
4. **代理流量要算成本**。反代结果全部经代理出去，Clash 订阅流量消耗会明显增加。
5. **上游接口会变**。这项目更新很勤（2026-12 仍在活跃提交），接口挂了先 `docker pull` 换新镜像。

---

## 8. 快速清理

```bash
docker rm -f aistudio2api
rm -rf /opt/aistudio2api            # 含 Cookie、日志、Camoufox 缓存
systemctl stop mihomo && systemctl disable mihomo
rm -rf /etc/mihomo /usr/local/bin/mihomo
```

---

## 9. 参考

- 项目仓库：<https://github.com/Mag1cFall/AIStudio2API>
- AI Studio 价格/限额：<https://aistudio.google.com/docs/pricing>
- 同作者另外两个反代（**不推荐反重力那个**）：
  - Gemini-Web2API（反 gemini.google.com 网页版，纯 HTTP 不启浏览器）
  - Antigravity2API（模拟官方客户端，封号风险最高）
