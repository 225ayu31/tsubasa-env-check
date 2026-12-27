# tsubasa-env-check

![Platform](https://img.shields.io/badge/Platform-Linux%20(amd64%20%7C%20arm64)-blue)
![Shell](https://img.shields.io/badge/Script-Bash-green)
![Protocol](https://img.shields.io/badge/Target-Tsubasa%20(Wire%20v2)-orange)

用于在 Linux 服务器（VPS / 物理机 / 软路由）上快速检测硬件规格与内核环境，评估机器是否满足 **Tsubasa** 协议的部署前置条件，并自动判定 CPU 指令集硬件加速等级。

---

## 检测维度

- **基础环境**：系统架构（`x86_64` / `aarch64`）、虚拟化类型（KVM / LXC / OpenVZ 等）、CPU 型号与逻辑核心数
- **CPU 指令集评级**：检测 `avx512f`、`gfni`、`vaes`、`vpclmulqdq`、`avx2`、`aes` 以及 ARM64 `asimd (NEON)`、`aes` 支持情况，自动划分加速梯队
- **内存余量评估**：读取总内存与可用内存，结合 Argon2id 密钥派生（64 MiB）与 `-peers` 多用户缓冲评估 OOM 风险
- **TUN 网卡检测**：校验 `/dev/net/tun` 是否可用（决定能否开启 `tsubasa-tun -streams` 网关加速）
- **Fake-TCP 依赖检查**：确认 `iptables` 是否已安装（用于 `-transport faketcp` / `auto` 下发临时 RST 丢弃规则）
- **多核并发建议**：根据核心数给出服务端 `-workers`（`SO_REUSEPORT`）启动参数建议

---

## 快速使用

### 1. 生成最小权限 Token（仅首次需要）

由于本仓库为 **Private（私有）**，直接拉取会返回 `404`。请先在 GitHub 生成专用只读 Token：

1. 进入 GitHub **Settings** → 左侧底部 **Developer settings** → **Personal access tokens** → **Fine-grained tokens** → **Generate new token**
2. **Repository access** 选择 **Only select repositories**，仅勾选 `tsubasa-env-check`
3. **Repository permissions** 中仅将 **Contents** 设为 **Read-only**，其余权限保持默认无权限
4. 生成后妥善保存该 `github_pat_...` 密钥

### 2. 远程一键运行（推荐）

在目标 Linux 服务器终端执行（将 `<你的Token>` 替换为上一步生成的密钥）：

```bash
curl -fsSL -H "Authorization: Bearer <你的Token>" \
  [https://raw.githubusercontent.com/225ayu31/tsubasa-env-check/main/check.sh](https://raw.githubusercontent.com/225ayu31/tsubasa-env-check/main/check.sh) | bash
```

### 3. 本地运行

若已将脚本克隆或下载至服务器本地：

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
系统架构 : x86_64
虚拟化   : kvm
CPU 核心 : 2 核
CPU 型号 : AMD EPYC 9654 96-Core Processor
--------------------------------------------------------
核心指令集检测:
  AVX-512   (avx512f)   : 支持
  GFNI      (gfni)      : 支持
  VAES      (vaes)      : 支持
  VPCLMUL   (vpclmulqdq): 支持
  AVX2      (avx2)      : 支持
  AES-NI    (aes)       : 支持
--------------------------------------------------------
CPU 评级 : [T0 满血加速] 完全符合官方推荐最高配置
结论     : 可触发 512-bit 宽位 AES-256-GCM + GFNI 并行 FEC，高带宽/重度丢包效率最佳。
--------------------------------------------------------
其他硬件与内核前置条件检测:
  内存状态 : 总计 2048 MiB / 可用 1760 MiB [满足]
  TUN 网卡 : 可用 (/dev/net/tun 存在，可运行 tsubasa-tun -streams)
  Fake-TCP : iptables 已就绪 (需 root 或 CAP_NET_RAW 权限配合 raw socket)
  多核建议 : 可在服务端启用 -workers 2 通过 SO_REUSEPORT 分摊负载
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
  检查 Token 是否过期、是否已授权 `tsubasa-env-check` 仓库的 `Contents: Read-only` 权限，以及请求头格式是否为 `Authorization: Bearer <Token>`。
- **检测提示 `TUN 网卡 : 缺失!`**
  在 VPS 面板中检查是否有“启用 TUN/TAP”开关；若为宿主机强制禁用的共享容器，则只能放弃 `tsubasa-tun` 网关模式或更换 KVM 机型。
- **检测提示 `Fake-TCP : 未检测到 iptables`**
  Debian / Ubuntu 系统执行 `apt update && apt install -y iptables` 即可补齐依赖。
- **老旧 CPU 运行第三方内核报 `Illegal instruction`**
  官方预编译的 `tsubasa` / `yamabiko` 二进制默认兼容无 AVX2 的老旧 x86_64 处理器；若使用社区编译的第三方内核报错，通常是因为构建时指定了 `GOAMD64=v3`，需改用 `GOAMD64=v1` 重新编译。

---

## 安全提示

- 请勿将真实的 GitHub Personal Access Token 直接写入本仓库的 `README.md` 或任何脚本文件中提交。
- 建议为该 Token 设置合理的有效期，如在公用或临时测试机器上执行过命令，结束后及时清理终端历史记录（`history -c`）。
