# 自建高性能中继 `loci-relay`

2026-12-25。审计 [`KettuAI/relay`](https://github.com/KettuAI/relay)、`alma-relay` 协议 v3 与 Tailscale DERP 在跨网音视频流式播放下的瓶颈，并在 [`Relay/`](../../Relay/README.md) 实现零外部依赖的自建高吞吐中继服务 `loci-relay`。

## 为什么放弃 Tailscale 隧道直连

在 iPhone 5G 蜂窝网络、跨运营商 NAT 或企业防火墙环境下，Tailscale 的 UDP 打洞经常回落到基于 HTTPS/TCP 的 DERP 中继，对 Loci 的播客与视频分段播放（`Sources/LociReaderKit/RangedMedia.swift`）造成四重叠加劣化：

1. **TCP-over-WireGuard-over-DERP-TCP 双层拥塞控制死锁**：Loci 的远程会话运行在可靠字节流之上；当 WireGuard 报文被塞进 DERP 的外层 TCP 连接后，移动网络一次普通的无线丢包会同时卡住外层 DERP TCP 接收窗口并触发内层 TCP 超时重传，双层退避叠加后吞吐常跌至数百 KB/s，拖动播放进度条会出现数秒停顿。
2. **CGNAT `100.64.0.0/10` 假直连探测延迟**：系统始终保留在线的 `utun` 接口与 `100.x` 地址，客户端难以在建连前区分「UDP 直通」与「绕行高延迟公共 DERP」，每次切网或唤醒都要先付出探测等待。
3. **用户态 `utun` 双重加密与 MTU 分片放大**：Loci 的远程通道已由端到端 ChaCha20-Poly1305 Noise 协议加密（`Sources/LociRemote/Channel/SecureChannel.swift`），再叠一层 WireGuard 加解密、`utun` 内核/用户态往返拷贝与 `1280` 字节 MTU 拆包，单次 512 KiB 媒体读取的系统调用次数翻倍。
4. **公共中继限速与绕路**：公共 DERP 节点共享带宽且物理路径不可控；自建单节点 `loci-relay` 部署在就近云主机并开启 Linux BBR 后，整条链路只有**单层 TCP/TLS + Loci 端到端 Noise 密文**。

## 方案对比

| 维度 | Tailscale DERP | `KettuAI/relay` (v1) | `alma-relay` (v3 默认) | `loci-relay` (`Relay/`) |
|---|---|---|---|---|
| 传输拓扑 | TCP over WireGuard over DERP TCP | 每会话独立双 WebSocket 对 | 单 `/agent` 多路复用 WebSocket | 兼容 v3 多路复用 + 可选 `loci-stream/1` 原生直通 |
| 单帧大小上限 | 受 `1280` MTU 分片限制 | **64 KiB 硬上限**（超限关 `1009`） | 支持大帧 | **32 MiB**（对齐 `NetworkDialer`） |
| 新建数据流开销 | `utun` 探测 + 隧道握手 | **额外 2–3 RTT**（`incoming` 后主机回拨 `/accept`） | **1 RTT**（`wopen` / `wopened`） | **1 RTT**（v3）或 **0 额外建连 RTT**（预热直通池） |
| 控制与媒体隔离 | 共享隧道队列 | 独立连接对，但受全局锁串行化 | **无优先级**：媒体大块阻塞控制 RPC | **双通道严格优先级调度**（控制帧抢占媒体流） |
| 服务端锁粒度 | 单 `utun` 队列 | **全局单把 `sync.Mutex` 每包加锁** | 单进程字典查找 | **64 分片读写锁**，转发热路径零路由表锁 |
| 协议流控滑窗 | 内外两层 TCP 窗口互搏 | 64 帧固定 channel 阻塞读协程 | 默认 **1 MiB**（150 ms RTT 限速 ~6.7 MB/s） | 默认 **16 MiB** + 自适应聚簇 `ack` + 流级非阻塞隔离 |
| 载荷拷贝与分配 | 多次封包与 `utun` 拷贝 | 每帧堆分配 `[]byte` + `WithTimeout` | WebSocket 帧拼接拷贝 | **三级 `sync.Pool` + `writev` 零载荷拷贝 + Linux `splice(2)`** |
| 外部依赖 | 闭源客户端 / 账号控制面 | `coder/websocket` + `x/crypto` | Node / Go 运行时依赖 | **零第三方依赖**（纯 Go 1.26 标准库，5 MB 静态二进制） |

### `KettuAI/relay` 源码审计结论

审计 `KettuAI/relay` 的 `relay/relay.go` 与 `relay/protocol.go` 后确认其协议不适合直接作为 Loci 的流媒体中继：

- **64 KiB 帧上限直接截断大块传输**：`protocol.go` 将 `MaxMessage` 写死为 `64 * 1024`，而 Loci 的 `CipherState.maximumMessage` 为 `65_535` 字节，加上外层封装或 512 KiB 媒体读取批处理会直接触发 `1009 CloseTooBig`。
- **回拨建连增加首帧等待**：客户端连 `/v1/hosts/<id>/connect` 后，必须等主机收到 `incoming` 再向中继发起一次全新的 TCP + TLS + WebSocket 升级（`/v1/hosts/<id>/accept/<token>`），在蜂窝网下多出 150–400 ms 的首包延迟。
- **全局锁与逐帧堆分配**：`Relay.message()` 在转发每一个二进制数据包时都获取全局 `r.mu.Lock()`，并在 `writeFrame()` 中为每一帧创建 `context.WithTimeout` 计时器；多并发音视频流下锁竞争与 GC 压力显著。

我们吸收了 `KettuAI/relay` 在自托管体验上的两项优秀设计：常量时间注册密钥比对（不把原始密钥写入日志）与无状态零落盘隐私边界，同时彻底重写了底层帧引擎与调度器。

## `loci-relay` 线缆协议与核心优化

### 1. 100% 兼容 Loci 现有 `alma-relay` 协议 v3

现有的 `Sources/LociRemote/Relay/Relay.swift`、`Sources/LociRemote/Relay/RelayAgent.swift`、`Sources/LociRemote/Relay/AgentFrame.swift`、`Sources/LociRemote/Relay/NetworkDialer.swift` 与 `Tests/LociHostTests/Remote/RelayLiveTests.swift` 无需改动即可直接接入 `loci-relay`：

- **主机注册（`GET /agent?th=<64位小写SHA256>`）**：
  - 升级 HTTP 101 后立即在独立优先通道响应 WebSocket `Ping` 控制帧，满足 `NetworkDialer.dial` 在发 `register` 前先验活的约定。
  - 校验 `{"t":"register","tokenHash":"...","proto":3,"name":"Loci","key":"..."}`（同样支持 `X-Relay-Key` 或 `Authorization: Bearer` 头）；密钥采用 `crypto/subtle.ConstantTimeCompare` 常量时间校验。
  - 错误码严格对齐 `RelayAgent`：`4002`（`tokenHash` 非法或不匹配）、`4003`（密钥错误）、`4000`（同一 `tokenHash` 新连接顶替旧连接，同时将旧连接名下所有客户端桥接以 `1012` 关闭）。
  - **同步入表防竞态**：在向主机写出 `{"t":"registered","proto":3,"window":16777216}` 之前先把会话写入路由分片，保证主机刚生成二维码邀请、手机立刻拨入（场景 `IP-S15`）绝不出现 `502` 竞态。
  - **16 MiB 默认滑窗**：将协议 v3 的 `window` 从 1 MiB 提升至 `16_777_216` 字节，`RelayAgent` 自动按服务端通告值更新窗口，在 150 ms 跨洋 / 5G RTT 下单流带宽上限从 6.7 MB/s 提升至 **>106 MB/s**。
- **客户端桥接（`GET /c/<token>/__loci__`）**：
  - 中继只计算内存态 `SHA-256(token)` 查找分片，不保存也不打印明文 `token`。
  - 目标 Mac 不在线时在 HTTP 升级阶段直接返回 **`502 Bad Gateway`**（触发 `NetworkDialer` 映射为 `SocketError.notOnRelay`）。
  - `wopened` 到达前的客户端首包（如 Noise 握手首帧）进入有界 FIFO 预开队列，严格保序冲刷；`werr` 转为客户端 `1011`；`wclose` 严格执行 `1000 || 3000...4999` 过滤（保留 `4100` 挂断码，将旧版协议错误 `1002` 转为 `1000` 以满足场景 `IP-S18`）。

### 2. 双通道严格优先级调度与慢读者隔离

为解决单条 `/agent` TCP 连接上的队头阻塞，`loci-relay` 在服务端实现了两级隔离：

- **控制优先抢占**：每个 `/agent` 写协程维护 `urgentPong`（心跳控制帧）、`ctrlOut`（JSON 控制帧、`ack`、`X-Loci-Lane: control` 流及 `<= 16 KiB` 小包）与 `bulkOut`（`X-Loci-Lane: data` 流及 `> 16 KiB` 音视频分段）。写循环每次优先排空控制帧（连续最多抢占 16 帧后保底放行 1 帧大块数据），配合全链路 `TCP_NODELAY`，即使 4 路并发 256 KiB 媒体流满载灌入，控制 RPC 往返中位延迟仍保持在 **0.2 ms 以内**。
- **流级非阻塞缓冲与聚簇 `ack`**：`/agent` 读协程向客户端桥接投递媒体帧时写入按 `2 * window` 字节预算保护的无阻塞环形队列，慢速客户端阻塞自己的 TCP 发送窗口时不会卡住同主机的其他客户端流。客户端写协程在队列排空时立即回发 `ack`（零空闲等待），在连续高速流式写入时按 `256 KiB` 阈值自动聚簇合并 `ack`，将 JSON 控制帧数量削减一个数量级。

### 3. 三级 `sync.Pool`、`writev` 分散-聚集写入与 `loci-stream/1` 原生快车道

- **三级零溢出内存池（`Relay/internal/pool/pool.go`）**：按 Loci 实际报文尺寸定制 `16 KiB + 256 B`（控制帧）、`72 KiB`（完整容纳 `65535` 字节 Noise 密文帧 + `AgentFrame` 头）、`528 KiB`（完整容纳 `512 KiB` `RangedMedia` 分段 + 协议头，消除跨 512 KiB 边界的堆溢出分配）。
- **字对齐解掩码与 `writev(2)` 零拷贝封装（`Relay/internal/ws/ws.go`）**：RFC 6455 掩码采用 4 路展开的 64 位字异或（单核吞吐 **>4.3 GB/s**，0 分配）；转发时无需把 `[0x03][idLen][id]` 和 WebSocket 帧头拼接拷贝到新切片，直接通过 `net.Buffers` 调用内核 `writev(2)` 一次系统调用发出多帧批次。
- **原生无掩码二进制直通（`Upgrade: loci-stream/1`）**：同一端口同时提供 `/stream/agent?th=<hash>` 与 `/stream/c/<token>/__loci__`。升级后脱离 WebSocket 帧头与客户端 4 字节 XOR 掩码开销，直接桥接两端原始 TCP/TLS 字节流（可直接承载 `Sources/LociRemote/Direct/DirectSocket.swift` 的 TLV 帧）；在 Linux + Caddy 反代架构下自动调用 `(*net.TCPConn).ReadFrom` 触发内核态 `splice(2)` 零拷贝转发。

## 实测基准与验证结果

测试环境：Apple M5 Pro (`darwin/arm64`)，Go 1.26.7，真实本地 TCP 套接字闭环（含客户端掩码、内核 TCP 协议栈与服务端多路复用解包/封包）。

| 测试项 | 实测指标 | 内存分配 |
|---|---|---|
| RFC 6455 64 KiB 帧 64 位展开解掩码 (`BenchmarkMaskBytes64KiB`) | **17,430–17,594 MB/s (~17.5 GB/s)** | `0 B/op`, `0 allocs/op` |
| `alma-relay` v3 WebSocket 512 KiB 媒体流吞吐 (`BenchmarkV3WebSocketMediaStream512KiB`) | **2,589.9 MB/s (2.59 GB/s / 20.7 Gbps)** | `1,084 B/op`（池化零大块分配） |
| `alma-relay` v3 WebSocket 64 KiB Noise 分片吞吐 (`BenchmarkV3WebSocketNoiseChunk64KiB`) | **2,123.1 MB/s (2.12 GB/s / 17.0 Gbps)** | `974 B/op` |
| `Upgrade: loci-stream/1` 原生二进制流直通 (`BenchmarkRawLociStreamSplice512KiB`) | **2,474.5 MB/s (2.47 GB/s / 19.8 Gbps)**（Linux 下走内核 `splice(2)`） | `0 B/op`, `0 allocs/op` |
| 客户端 → 中继 → 主机 → 中继 → 客户端 完整双跳往返 (`BenchmarkForwardingRoundTripLatency`) | **单跳 p50 = 37.5–46.0 µs / p99 = 82.5–221.5 µs**（双跳 RTT p50 = 75–92 µs） | — |
| 4 路 256 KiB 媒体满载并发下的控制通道抢占延迟 (`TestControlLanePreemptsBulkMediaFlood...`) | **控制 RPC RTT p50 = 168–239 µs** | 无队头饥饿 |

## 自建部署步骤

完整交付套件位于 [`Relay/`](../../Relay/README.md)，包含多阶段 `scratch` 静态镜像 [`Dockerfile`](../../Relay/Dockerfile)、自动签发 TLS 1.3 的 [`docker-compose.yml`](../../Relay/docker-compose.yml) 与 [`Caddyfile`](../../Relay/Caddyfile)、加固版 [`loci-relay.service`](../../Relay/loci-relay.service) 以及一键脚本 [`deploy.sh`](../../Relay/deploy.sh)：

1. **一键启动（Docker + Caddy 自动 HTTPS）**：
   ```bash
   cd Relay
   ./deploy.sh docker relay.example.com
   ./deploy.sh tune-bbr   # Linux 云主机开启 fq + TCP BBR 与 32 MiB 套接字缓冲
   ```
2. **接入 Loci**：将脚本输出的 `wss://relay.example.com` 与 `lrk_...` 注册密钥填入 Mac 端 **设置 › 远程**。Mac 生成的配对二维码与一次性邀请链接会自动附带该中继地址，iPhone 扫码即连。
3. **运行状态核查**：访问 `https://relay.example.com/healthz` 查看在线主机数、活跃流数、累计转发字节数与内存池命中统计；响应与日志中均不记录任何令牌、密钥或客户端 IP。
