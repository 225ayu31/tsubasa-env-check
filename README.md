# tsubasa-env-check

![Platform](https://img.shields.io/badge/Platform-Linux%20(amd64%20%7C%20arm64)-blue)
![Shell](https://img.shields.io/badge/Script-Bash-green)
![Protocol](https://img.shields.io/badge/Target-Tsubasa%20(Wire%20v2)-orange)

用于在 Linux 服务器（VPS / 物理机 / 软路由）上快速检测硬件规格与内核环境，评估机器是否满足 **Tsubasa** 协议的部署前置条件，并自动判定 CPU 指令集硬件加速等级。

---

## 检测维度

- **基础环境**：系统发行版、内核版本、系统架构（`x86_64` / `aarch64`）、虚拟化类型、CPU 型号与逻辑核心数
- **CPU 指令集评级**：检测 `avx512f`、`gfni`、`vaes`、`vpclmulqdq`、`avx2`、`aes` 以及 ARM64 `asimd (NEON)`、`aes`、`pmull` 支持情况，自动划分加速梯队
- **内存余量评估**：读取总内存、可用内存与 Swap，结合 Argon2id 密钥派生（64 MiB）与 `-peers` 多用户缓冲评估 OOM 风险
- **TUN 网卡真实可用性检测**：实际校验 `/dev/net/tun` 内核放行状态（决定能否开启 `tsubasa-tun -streams` 网关加速）
- **Fake-TCP 与内核参数检查**：确认 `root` 权限、`iptables`、`net.ipv4.ip_forward` 及 UDP 缓冲区（`rmem_max` / `wmem_max`）状态
- **自动调优与启动建议**：根据硬件结果自动输出 `-workers` / `-streams` / `-transport auto` 参考参数与缺失项的 `sysctl` 调优命令

---

## 快速使用

### 1. 远程一键运行（推荐）

在目标 Linux 服务器终端直接执行：

```bash
curl -fsSL [https://raw.githubusercontent.com/225ayu31/tsubasa-env-check/main/check.sh](https://raw.githubusercontent.com/225ayu31/tsubasa-env-check/main/check.sh) | bash
```

如需关闭终端颜色输出（例如保存日志到文件）：

```bash
curl -fsSL [https://raw.githubusercontent.com/225ayu31/tsubasa-env-check/main/check.sh](https://raw.githubusercontent.com/225ayu31/tsubasa-env-check/main/check.sh) | bash -s -- --no-color
```

### 2. 本地运行

```bash
chmod +x check.sh
./check.sh
```

---

## 输出示例

```text
========================================================
           Tsubasa 协议硬件与运行环境检测报告           
========================================================
操作系统 : Debian GNU/Linux 12 (bookworm)
内核版本 : 6.1.0-28-amd64
系统架构 : x86_64
虚拟化   : kvm
CPU 核心 : 2 核
CPU 型号 : AMD EPYC 9654 96-Core Processor
--------------------------------------------------------
核心指令集检测 (x86_64):
  AVX-512   (avx512f)    : 支持
  GFNI      (gfni)       : 支持
  VAES      (vaes)       : 支持
  VPCLMUL   (vpclmulqdq) : 支持
  AVX2      (avx2)       : 支持
  AES-NI    (aes)        : 支持
--------------------------------------------------------
CPU 评级 : [T0 满血加速] 完全符合官方推荐最高配置
结论     : 可触发 512-bit 宽位 AES-256-GCM + GFNI 并行 FEC，高带宽/重度丢包效率最佳。
--------------------------------------------------------
其他硬件与内核前置条件检测:
  内存状态 : 总计 2048 MiB / 可用 1760 MiB / Swap 0 MiB [充裕 - 支持 -peers 多用户与高丢包大缓冲]
  TUN 网卡 : 可用 (/dev/net/tun 已验证可用，可运行 tsubasa-tun -streams)
  Fake-TCP : 就绪 (root + iptables 已就绪，可启用 -transport faketcp/auto)
  IPv4转发 : 已开启 (net.ipv4.ip_forward = 1，已满足网关转发)
  UDP 缓冲 : 充裕 (rmem_max=7.15 MiB / wmem_max=7.15 MiB)
  多核建议 : 支持多核 (可在服务端启用 -workers 2 通过 SO_REUSEPORT 分摊负载)
--------------------------------------------------------
综合评估与建议:
  部署结论 : 符合 Tsubasa 服务端完整部署条件 (评级: T0 满血加速)
  推荐参数 : -workers 2 -streams -transport auto
========================================================
```

---

## CPU 指令集加速评级说明

Tsubasa 无强制最低指令集门槛，但在开启 FEC 前向纠错与高吞吐 AES-256-GCM 逐包加密时，有无核心扩展指令集的单核效率差距可达 **2～3 倍**：

| 评级 | 指令集组合 | 典型处理器 | 加速路径与性能特征 |
| :--- | :--- | :--- | :--- |
| **T0 满血加速** | `AVX-512` + `GFNI` + `VAES` | Intel Ice Lake+ / AMD Zen 4+ | 启用 512-bit 宽位 AES-256-GCM 与 GFNI 并行 FEC，单包加解密与纠错耗时最低 |
| **T1 次旗舰加速** | 仅 `VAES` 或早期 `AVX-512` | AMD Zen 3 / Intel Skylake-SP | 触发部分宽位指令加速，高吞吐表现优于传统架构 |
| **T2 主流基础加速** | `AVX2` + `AES-NI` | Intel Haswell~Cascade Lake / AMD Zen 1~2 | 走标准硬件 AES-NI + AVX2 路径，同等流量下 CPU 耗时约为 T0 的 2～3 倍 |
| **ARM64 加速** | `NEON (asimd)` + `ARM AES` | Ampere A1 / Apple Silicon / ARM 软路由 | 自动调用 NEON 加速 FEC 纠错，低功耗多核表现稳定 |
| **兜底兼容模式** | 无 `AVX2` | 老旧 Celeron / Pentium / 屏蔽指令集的虚拟机 | 走标量兼容路径（单核 8% 丢包约 75 Mbps），仅建议轻负载使用 |

---

## 非 CPU 硬件与底层环境要求

| 检查项 | 最低 / 推荐标准 | 原因与部署说明 |
| :--- | :--- | :--- |
| **内存（RAM）** | 单人 ≥ `512 MiB`<br>多用户 ≥ `1 GiB` | 握手密钥派生固定使用 Argon2id（`64 MiB`），叠加 `-fec` 滑动窗口、`-streams` 重排缓冲与 `-peers` 多用户并发时，小内存机型易触发 OOM |
| **CPU 核心数** | 推荐 ≥ `2 vCPU` | 服务端可配置 `-workers <核心数>` 利用 `SO_REUSEPORT` 将加解密与 FEC 计算分摊到多核 |
| **虚拟化与 TUN** | 优先 **KVM**，必须具备 `/dev/net/tun` | 服务端发挥高吞吐需运行 `tsubasa-tun -streams`；受限 OpenVZ / 未放行 TUN 的 LXC 容器无法启用网关模式 |
| **Fake-TCP 权限** | `root`（或 `CAP_NET_RAW`）+ `iptables` | Linux 启用 `-transport faketcp` 或 `auto` 需要 Raw Socket 及临时写入 `OUTPUT` 链 RST 丢弃规则 |
| **网络端口与限速** | 放行 UDP/TCP 端口段 | 多路径并发需放行对应端口区间；机房端口有速率限制时建议配置 `-max-rate` 避免超发触发风控 |
| **磁盘存储** | 无特殊要求 | 纯 Go 静态二进制体积仅十几 MB，运行期无高频磁盘读写 |

---

## 常见问题排查

- **拉取脚本时报错 `curl: (22) The requested URL returned error: 404`**
  请确认当前仓库可见性已设置为 **Public**（私有仓库无法免认证通过 `raw.githubusercontent.com` 拉取）。
- **检测提示 `TUN 网卡 : 缺失` 或 `不可用`**
  在 VPS 面板中检查是否有“启用 TUN/TAP”开关；若为宿主机强制禁用的共享容器，则无法开启 `tsubasa-tun` 网关模式，需更换 KVM 机型。
- **检测提示 `Fake-TCP : 缺少依赖`**
  Debian / Ubuntu 系统执行 `apt update && apt install -y iptables` 即可补齐依赖。
- **老旧 CPU 运行第三方内核报 `Illegal instruction`**
  官方预编译的 `tsubasa` / `yamabiko` 二进制默认兼容无 AVX2 的老旧 x86_64 处理器；若使用社区编译的第三方内核报错，通常是因为构建时指定了 `GOAMD64=v3`，需改用 `GOAMD64=v1` 重新编译。
