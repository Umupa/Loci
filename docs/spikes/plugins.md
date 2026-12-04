# 插件的验证

2026-12-04，macOS 27.2，uv 0.12.5，Claude Code 2.1.336，Codex 0.172.0，AKShare 1.20.73。插件可以做得很薄：一个文件夹，每次用时现扫，skill 用软链接进项目，MCP 服务器在调用时由应用经 uv 起，空闲退出。原型在 `spike/plugins` 分支跑通了一条完整的路：项目对话里 `loci connector list` 列出插件「invest」，`loci connector call invest fund_nav {"code":"016452"}` 起服务器、取回净值，结果包在 `<external-content>` 里，调用记进调用记录；主对话调同一个连接器被拒；空闲 3 秒后进程退出，下一次调用重新起。现有连接器的 34 个 `LociConnectTests`、四组连接器场景测试和架构规则都照常通过，没有改任何一条架构规则。

## 插件放哪、怎么发现

随应用发布的插件放在 `Loci.app/Contents/Resources/Plugins/<名字>/`，随应用更新整体替换（PL-S9 的前半句不用额外做）。下一期装第三方插件时，再加数据根下的 `plugins/`，同名时数据根的优先；这一期不建这个文件夹。

热插拔不用文件监视。读一个插件只是列 `skills/`、读 `plugin.json` 和 `.mcp.json` 两个小文件，实测扫 20 个插件每次 2–4 毫秒。所以每次 `loci connector list`、每次连接器调用、每轮开始同步 skill 时都现扫一次，放进去下一次就看得到，拿走下一次就没了，没有缓存要作废。

签过名的 app bundle 里的文件不该改，uv 也不往插件文件夹写东西：把插件文件夹整个设成只读后，`uv run --frozen` 照常启动、取数，文件夹里没有多出文件。环境和锁都不落在插件里（见「运行环境」）。

## 按项目启用

**启用状态存在 `project.json`**，加一个 `plugins: [String]`（插件名）。它和名字、置顶面板一样是「只由应用改」的项目状态，批准卡确认后由应用写。实测：老的 `project.json` 没有这个字段，用合成的 `Codable` 加非可选字段会解码失败；正式实现用 `decodeIfPresent … ?? []`，老文件读出空列表。

**skill 用软链接。** 在一个临时项目里把 `.claude/skills/fund` 和 `.agents/skills/fund` 软链接到插件的 `skills/fund/`，用 `claude -p` 和 `codex exec` 各开一轮，问它看得到哪个 skill、描述里的记号是什么：

| 情形 | Claude Code | Codex |
|---|---|---|
| 软链接指向插件里的 skill | 看到，答出 V1 | 看到，答出 V1 |
| 改插件里的 `SKILL.md`（V1→V2），开下一轮 | 答出 V2 | 答出 V2 |
| 插件文件夹拿走，链接悬空，开下一轮 | 看不到，不报错 | 看不到，不报错 |

两家都跟软链接，改了下一轮生效，删了下一轮消失，所以不用复制，也不用每轮比较内容。剩下要做的只有一件事：启用列表变了，或插件文件夹没了，要把链接加上或拿掉。原型里 `HomeFiles.linkSkills(of:from:)` 做这件事：给启用的插件的每个 skill 建链接，删掉指向插件目录、但不再需要的链接，同名的普通文件夹（用户自己的或应用写的 `loci`）不动。它适合放在 [AgentRun.swift](../../Sources/LociHost/Loci/AgentRun.swift) 每轮写 `loci` skill 的同一处（项目对话本来每轮都重写一遍 `loci` skill），开销是几次 `lstat`。

两点要在正式实现里定下来：

- macOS 上 `/var` 与 `/private/var`、`/tmp` 与 `/private/tmp` 是同一处，读回的链接目标可能是另一种写法。原型用去掉 `/private` 前缀来比较，正式实现应在建 `PluginShelf` 时就把插件目录规范成一种写法（`realpath`），比较只认这一种。
- skill 名在项目里是平的：两个插件都有 `review` 会撞名。第一期只有一个插件，先按「先到的赢」；有第三方插件时，链接名改成 `<插件>-<skill>`。

## stdio MCP 放哪个模块

不用改规则。分法是：

- **`LociConnect`**：[MCPClient.swift](../../Sources/LociConnect/MCPClient.swift) 只留 JSON-RPC（initialize、编号、`tools/list` 翻页、`tools/call` 解析、会话丢了重来一次），收发交给一个 `MCPTransport` 协议，只有三个方法：发请求等回复、发通知、忘掉会话。现有 HTTP 的细节（请求头、`Mcp-Session-Id`、事件流、401、404）原样搬进 `HTTPTransport`；新加的 `StdioTransport` 只拿到「程序的标准输出」（`AsyncStream<Data>`）和「写一行」的闭包，自己按行切、按 `id` 配回复，输出结束就让所有等着的请求失败。它不碰 `Process`。只有这两个实现，不为别的预留。
- **`LociAgents`**：不改。用现成的 `ProgramLauncher` / `SystemLauncher` 起程序，`RunningProgram` 的 `output` 和 `write` 正好就是 `StdioTransport` 要的两样。
- **`LociHost`**：新加 `PluginServers`（一个 actor），把两者接起来：调用时用 `ProgramLauncher` 起插件的服务器，交给 `StdioTransport` 和 `MCPClient`；每次用过就排一个「空闲 N 分钟后关」，期间又被用过就不关；进程自己退出就从表里拿掉，下一次调用再起。启动器和等待都从外面传，测试可以换掉。

`ConnectEnvironment.githubRead`（`gh` 由 `LociAgents` 起，`LociConnect` 只看到结果）是同样的思路，只是这里交过去的是管道而不是结果。

## 插件的 MCP 当作项目的连接器

用不进数据库的接法：连接器记录在调用时现做，什么都不存。原型对现有调用链的改动：

- `ConnectorOffer.Kind` 加 `.plugin`；几处 `switch` 各加一行（连接时拒绝「插件是启用的，不是连上的」，`withToken` 不带 token，`callOwn` 走 MCP 的路）。
- [ConnectorCalls.swift](../../Sources/LociHost/Connect/ConnectorCalls.swift) 的 `call` 多一个 `in home: Home`：数据库里没有这个 id 时，看这个 home 启用的插件里有没有它，有就现做一条 `ConnectorRecord`。后面的只读检查、`refreshTools`、调用记录、`ExternalContent.wrap` 全部照旧。`refreshTools` 对插件不写数据库，工具列表留在 `PluginServers` 的内存里（服务器重启时也重新列）。
- `client(for:)`：普通连接器照旧拿 HTTP 的 `MCPClient`，插件从 `PluginServers` 拿（不在跑就起）。
- `ToolGateway`：`connectors.call` 和 `connectors.list` 都已经能算出调用方的 home（`home(of:on:)` 对对话和后台 run 都有），把它传进去；`list` 在已连接的连接器后面接上这个 home 启用的插件。

没有硬伤，几处要在正式实现里补：

- **数据源**：[SourceReader.swift](../../Sources/LociHost/Sources/SourceReader.swift) 调 `call(_:by: .source(…))`，要把数据源所属的 home 一起传进去（PL-S8）。原型没接。
- **列出时会起服务器**：`connector list` 要工具列表，原型对每个启用的插件都 `tools/list` 一次，没在跑的会被起来。实测起进程加列工具 0.03–0.14 秒，可以接受；也可以让插件在 `plugin.json` 旁边带一份工具清单省掉这一步，第一期不必。
- `mark(_:_:)`（标「需要重新连接」）会写数据库，插件永远不该走到那里：`.plugin` 不会抛 `needsReconnecting`，正式实现里用类型挡住，而不是靠这一点。
- 页面上的「连接器」页不列插件；插件的启用和停用在项目里，由批准卡管（PL-S1）。

## 运行环境

**uv 自己就能管好 Python 和依赖。** `.mcp.json` 写：

```json
{ "mcpServers": { "invest": { "command": "uv",
  "args": ["run", "--frozen", "--project", "${CLAUDE_PLUGIN_ROOT}", "python", "${CLAUDE_PLUGIN_ROOT}/server.py"] } } }
```

应用起它时给这几个环境变量，让 uv 的东西都落在应用自己的地方、不碰用户的 uv：

| 变量 | 指向 | 实测大小 |
|---|---|---|
| `UV_PYTHON_INSTALL_DIR` | Application Support 下的 `uv/python/` | 71 MB（CPython 3.12） |
| `UV_CACHE_DIR` | Application Support 下的 `uv/cache/` | 174 MB |
| `UV_PROJECT_ENVIRONMENT` | Application Support 下的 `plugins/<名字>/env/` | 192 MB（AKShare 与 pandas、numpy、lxml 等 27 个包） |
| `UV_PYTHON_PREFERENCE=only-managed` | 不用系统和 Homebrew 的 Python | |

这些是可以随时删掉重建的东西，所以放 Application Support，不放数据根。`--frozen` 只按 `uv.lock` 装，不改锁也不解析；锁文件随插件发布。改了 `uv.lock`（PL-S9，依赖版本变了）后 `uv run --frozen` 自己同步环境：实测加一个小依赖 0.67 秒，换回原来的锁 0.39 秒。

**uv 本身**：Homebrew 的 0.12.5 是 43 MB 的单个 arm64 文件，ad hoc 签名，只链系统库。官方最新 0.13.12 的发布物 arm64 14.6 MB、x86_64 17.7 MB（压缩后），MIT/Apache-2.0 双许可。建议作为组件，照 `yt-dlp`、`ffmpeg` 的做法走 [Equipment.swift](../../Sources/LociHost/Library/Equipment.swift) 和 `LociMedia` 的 `ComponentLocator`：先找 PATH 上已有的 uv，没有就下载固定版本、校验 SHA-256 到组件文件夹。理由：插件环境本来就要在第一次启用时下载 Python 和依赖（PL-S2 的「在准备」状态是一定要有的），uv 跟着一起下，不让每个用户都多背 43–90 MB 的应用体积；uv 版本对结果没有影响，结果由 `uv.lock` 锁定。签名和公证同自带 Pi 的结论（[pi-bundled.md](pi-bundled.md)）。

**首次准备要分两步，第二步很容易漏。** 全新的 uv 目录下：

| 步骤 | 实测 |
|---|---|
| `uv sync --frozen`（下 Python 和 27 个包） | 35–100 秒，随网络 |
| 之后第一次 `import akshare` | 33–39 秒 |
| 第二次 `import akshare` | 0.3–0.5 秒 |
| 删掉环境，从缓存重建 | 0.12 秒；之后第一次 import 又是 38 秒 |
| 加 `--compile-bytecode` | 第一次 import 仍是 38 秒 |

`python -X importtime` 显示时间几乎都花在第一次加载新写下的原生扩展上（numpy 的 `_multiarray_umath` 2.5 秒，pandas 的各个 `_libs` 各 1 秒左右，共 75 个 `.so`），Python 自己的执行很少。像是系统在第一次加载新文件时做的检查，原因没有进一步确认。不管原因，结论一样：**准备环境 = `uv sync --frozen` + 跑一次 `python -c "import <主依赖>"` 预热**，两步都算在「在准备投资插件」里，准备好之后伙伴的第一次调用不再吃这 35 秒。第一期只有一个插件，准备时直接跑 `python -c "import akshare"`；有第二个 Python 插件时，再约定一个统一的预热入口。

## 启动延迟

最小的服务器（手写 JSON-RPC，40 行，不用 `mcp` SDK，少一个依赖）把 `import akshare` 放进工具函数里，`initialize` 和 `tools/list` 不用等 pandas。环境准备好之后，进程每次都新起：

| 指标 | 实测 |
|---|---|
| 起进程到 `initialize` 回复 | 0.03–0.12 秒 |
| Loci 里 `connector list`（起服务器加 `tools/list`） | 0.03–0.14 秒 |
| 新进程第一次 `fund_nav`（import 0.3–0.5 秒 + 东财接口） | 0.7–4.7 秒，经 Loci 三次为 1.7、1.8、2.2 秒 |
| 同一进程第二次 `fund_nav` | 0.25–4 秒，几乎全是网络 |
| 空闲退出后再调 | 0.6–2.8 秒 |
| 关掉标准输入到进程退出 | 0.10 秒 |

起进程多花的只有 import 的 0.3–0.5 秒，远小于网络的抖动。按需启动、空闲退出够快，不需要常驻或预启动。空闲时长建议 5 分钟：伙伴一轮里连着几次调用都落在同一个进程里，一轮结束后不留进程。

还有一点：服务器在跑时改了插件的脚本，要等它空闲退出才生效。要满足 PL-S10「改了脚本下一轮生效」，`PluginServers` 起进程时记下插件文件夹里文件的最新修改时间，每次调用前比一下，新了就先关掉重起。原型没做这一步。

## 推荐的最简设计

| 部分 | 做法 |
|---|---|
| 插件 | 一个文件夹：`.claude-plugin/plugin.json`、`skills/<名字>/SKILL.md`、`.mcp.json`（第一个 stdio 服务器），Python 插件另带 `pyproject.toml` 和 `uv.lock`；其余忽略 |
| 位置 | `Contents/Resources/Plugins/`；下一期加数据根 `plugins/` |
| 发现 | 每次用时现扫（`LociStore` 的 `PluginShelf`），不监视、不缓存 |
| 启用 | `project.json` 的 `plugins`，批准卡确认后由应用写 |
| skill | 每轮在写 `loci` skill 的地方同步软链接 |
| 连接器 | 不存数据库；调用和列出时按调用方 home 的启用列表现做记录，走现有的只读检查、记录和包装 |
| 进程 | `LociHost` 的 `PluginServers`：调用时经 `LociAgents` 起，`LociConnect` 的 `StdioTransport` 说 MCP，空闲 5 分钟关，脚本改了重起 |
| 环境 | uv 作为组件；Python、缓存、每个插件的环境在 Application Support；准备 = `uv sync --frozen` + 预热 import；坏了删环境重建 |

## 正式开发怎么拆

三个任务改的模块基本不重叠，第一个和第二个可以并行，第三个接在第一个后面：

1. **本机 MCP 连接器**（`LociConnect`、`LociHost/Connect`、`LociModel`、`LociHost/Tool`）：`MCPTransport` 与两个实现；`.plugin` 连接器类型；`PluginServers`（起进程、空闲退出、脚本改了重起）；`call` 与 `list` 按 home 接入插件，数据源也传 home（PL-S3、PL-S8、PL-S10 的服务器部分）。测试用假的 `ProgramLauncher` 回放，不起真进程。
2. **插件与按项目启用**（`LociStore`、`LociModel` 的 `Project`、`LociHost/Loci`、`LociHost/NextUp`、规则与 `loci help`）：`PluginShelf`；`project.json` 的 `plugins`；每轮同步 skill 软链接；「启用 / 停用插件」的批准卡；插件拿走后伙伴被告知（PL-S1、PL-S10 的 skill 部分）。
3. **运行环境与「投资」插件**（`LociMedia` 的组件、`LociHost/Library`、`Resources/Plugins/invest`）：uv 组件；准备环境与预热、在忙的事、准备好之前调用被告知还在准备、锁变了重建（PL-S2、PL-S9）；插件本体：数据和计算工具、两个 skill 与规矩（PL-S4–PL-S7）。插件本体是 Python，可以再拆给另一个人。

## 没有验证的

- uv 组件的下载、签名和公证；Intel Mac。
- 第一次加载原生扩展慢的确切原因，以及预热之后换一个 Loci 版本（应用路径变了）会不会再慢一次。
- 「准备好之前调用」「准备失败」「锁变了重建」在 Loci 里的状态与提示，只测了 uv 自己的行为。
- 数据源经插件调用（PL-S8）、后台 run 经插件调用（home 已能算出，未跑）。
- 真实应用里伙伴自己调用，以及从 iPhone 远程打开时的调用。
- 服务器跑着时改脚本的重起。
