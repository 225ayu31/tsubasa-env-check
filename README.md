# tsubasa-env-check

A lightweight Bash script to inspect Linux server hardware specifications and kernel environments (VPS / Bare Metal / Soft Router). It evaluates whether a host meets the deployment prerequisites for the **Tsubasa** protocol and classifies its CPU hardware acceleration tier.

## What It Checks

- **System & Virtualization**: OS distribution, kernel version, CPU architecture (`x86_64` / `aarch64`), virtualization type (KVM / LXC / OpenVZ, etc.), CPU model, and logical core count.
- **CPU Instruction Set Tiering**: Detects `avx512f`, `gfni`, `vaes`, `vpclmulqdq`, `avx2`, `aes` (x86_64) as well as `asimd (NEON)`, `aes`, and `pmull` (ARM64) to determine the hardware acceleration tier.
- **Memory & Swap**: Checks total/available RAM and Swap to evaluate OOM risks for Argon2id key derivation (64 MiB), FEC sliding windows, and multi-user (`-peers`) buffers.
- **TUN Device Verification**: Performs an actual kernel-level check on `/dev/net/tun` (determines whether `tsubasa-tun -streams` gateway mode can run).
- **Fake-TCP & Kernel Parameters**: Verifies `root` privileges, `iptables` availability, `net.ipv4.ip_forward`, UDP socket buffers (`rmem_max` / `wmem_max`), TCP BBR congestion control, file descriptor limits (`ulimit -n`), and NTP time synchronization.
- **Actionable Recommendations**: Outputs a color-coded summary (Green = Pass, Yellow = Optional/Tunable, Red = Unsupported/Critical), recommended startup flags (`-workers`, `-streams`, `-transport auto`), and one-liner `sysctl` tuning commands if needed.

## Quick Start

### 1. Remote One-Liner (Recommended)

Run directly on your target Linux server:

```
curl -fsSL https://raw.githubusercontent.com/225ayu31/tsubasa-env-check/main/check.sh | bash
```

### 2. Local Execution

```
chmod +x check.sh
./check.sh
```

## CPU Acceleration Tiers

Tsubasa has no hard minimum instruction set requirement, but single-core efficiency under heavy FEC and AES-256-GCM encryption can vary by **2x–3x** depending on available CPU extensions:

| Tier | Required Extensions | Typical Processors | Acceleration Path & Performance |
| --- | --- | --- | --- |
| **T0 (Full Acceleration)** | `AVX-512` + `GFNI` + `VAES` | Intel Ice Lake+ / AMD Zen 4+ | Enables 512-bit wide AES-256-GCM and GFNI parallel FEC; lowest per-packet CPU overhead. |
| **T1 (Sub-Flagship)** | `VAES` only or early `AVX-512` | AMD Zen 3 / Intel Skylake-SP | Triggers partial wide-vector acceleration; significantly faster than legacy architectures. |
| **T2 (Standard Hardware)** | `AVX2` + `AES-NI` | Intel Haswell–Cascade Lake / AMD Zen 1–2 | Uses standard hardware AES-NI + AVX2; roughly 2x–3x the CPU cost of T0 at equal throughput. |
| **ARM64 Acceleration** | `NEON (asimd)` + `ARM AES` | Ampere A1 / Apple Silicon / ARM Routers | Uses NEON for FEC and hardware ARM AES; stable, power-efficient multi-core scaling. |
| **Fallback Mode** | No `AVX2` | Legacy Celeron / Pentium / Restricted VMs | Scalar fallback (~75 Mbps single-core at 8% packet loss); suitable for light workloads only. |

## Non-CPU Hardware & System Requirements

| Component | Minimum / Recommended | Notes |
| --- | --- | --- |
| **Memory (RAM)** | Single user: `>= 512 MiB` Multi-user (`-peers`): `>= 1 GiB` | Argon2id uses 64 MiB per derivation; combined with FEC and stream reordering buffers, low-RAM hosts risk OOM. |
| **CPU Cores** | Recommended `>= 2 vCPU` | Linux servers can pass `-workers <cores>` to distribute packet processing via `SO_REUSEPORT`. |
| **Virtualization & TUN** | **KVM** preferred; `/dev/net/tun` required | High-throughput `tsubasa-tun -streams` requires a working TUN device; restricted OpenVZ/LXC containers often block it. |
| **Fake-TCP Privileges** | `root` (or `CAP_NET_RAW`) + `iptables` | Required only for `-transport faketcp` or `auto` to open raw sockets and drop kernel RST packets. |
| **Network & Firewall** | Open UDP (and TCP if Fake-TCP) port range | Ensure your cloud security group allows the listening ports; use `-max-rate` if your provider enforces strict rate limits. |
| **Storage** | No special requirement | Static Go binary (~10–20 MB) with minimal disk I/O during runtime. |

## Troubleshooting

- **`curl: (22) The requested URL returned error: 404`** Ensure the repository visibility is set to **Public** and the filename in the root directory is lowercase `check.sh`.
- **TUN device reported as missing or unavailable** Check your VPS control panel for a "TUN/TAP" toggle. If the host kernel strictly disables TUN in a shared container, switch to a KVM instance.
- **Fake-TCP reports missing `iptables`** Install it on Debian/Ubuntu via `apt-get update && apt-get install -y iptables`.
- **`Illegal instruction` on older CPUs** Official `tsubasa` / `yamabiko` binaries support legacy x86_64 CPUs without AVX2. If a third-party build crashes, it was likely compiled with `GOAMD64=v3`; recompile with `GOAMD64=v1`.
