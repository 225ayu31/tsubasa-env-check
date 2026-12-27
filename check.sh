#!/usr/bin/env bash
# Tsubasa 协议硬件规格与运行环境检测脚本
# 适用系统: Linux (amd64 / arm64)

set -u

# ---------- 终端配色（重定向到文件或传 --no-color 时自动关闭） ----------
USE_COLOR=1
if [ ! -t 1 ] || [ -n "${NO_COLOR:-}" ]; then
  USE_COLOR=0
fi
for arg in "$@"; do
  case "$arg" in
    --no-color) USE_COLOR=0 ;;
  esac
done

if [ "$USE_COLOR" -eq 1 ]; then
  C_RESET='\033[0m'
  C_BOLD='\033[1m'
  C_DIM='\033[2m'
  C_RED='\033[31m'
  C_GREEN='\033[32m'
  C_YELLOW='\033[33m'
  C_CYAN='\033[36m'
else
  C_RESET='' C_BOLD='' C_DIM='' C_RED='' C_GREEN='' C_YELLOW='' C_CYAN=''
fi

# 统一三色语义：绿=通过，黄=非关键/可优化，红=不支持/严重缺陷
ok()   { printf "%b%s%b" "$C_GREEN" "$1" "$C_RESET"; }
warn() { printf "%b%s%b" "$C_YELLOW" "$1" "$C_RESET"; }
fail() { printf "%b%s%b" "$C_RED" "$1" "$C_RESET"; }

# ---------- 基础信息采集 ----------
OS_NAME="未知 Linux"
if [ -r /etc/os-release ]; then
  OS_NAME=$(awk -F= '/^PRETTY_NAME=/{gsub(/"/,"",$2); print $2; exit}' /etc/os-release 2>/dev/null)
  OS_NAME=${OS_NAME:-未知 Linux}
fi
KERNEL=$(uname -r 2>/dev/null || echo "未知")
ARCH=$(uname -m 2>/dev/null || echo "未知")
CORES=$(nproc 2>/dev/null || grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)
case "$CORES" in ''|*[!0-9]*) CORES=1 ;; esac

detect_virt() {
  if command -v systemd-detect-virt >/dev/null 2>&1; then
    v=$(systemd-detect-virt 2>/dev/null || true)
    [ -n "$v" ] && { echo "$v"; return; }
  fi
  if [ -f /proc/user_beancounters ]; then
    echo "openvz"; return
  elif [ -f /.dockerenv ] || [ -f /run/.containerenv ]; then
    echo "container"; return
  elif [ -r /sys/class/dmi/id/product_name ]; then
    dmi=$(tr '[:upper:]' '[:lower:]' < /sys/class/dmi/id/product_name 2>/dev/null || true)
    case "$dmi" in
      *kvm*|*qemu*)                  echo "kvm"; return ;;
      *vmware*)                      echo "vmware"; return ;;
      *virtualbox*)                  echo "oracle"; return ;;
      *xen*)                         echo "xen"; return ;;
      *hyper-v*|*"virtual machine"*) echo "microsoft"; return ;;
    esac
  fi
  echo "未知"
}
VIRT=$(detect_virt)

case "$VIRT" in
  kvm)        VIRT_DISP="$(ok "kvm")" ;;
  none)       VIRT_DISP="$(ok "none (物理机)")" ;;
  openvz)     VIRT_DISP="$(fail "openvz (严重受限，不推荐)")" ;;
  *)          VIRT_DISP="$(warn "$VIRT")" ;;
esac

MEM_TOTAL=$(awk '/^MemTotal:/{print int($2/1024); exit}' /proc/meminfo 2>/dev/null || true)
MEM_AVAIL=$(awk '/^MemAvailable:/{print int($2/1024); exit}' /proc/meminfo 2>/dev/null || true)
if [ -z "$MEM_AVAIL" ]; then
  MEM_AVAIL=$(awk '/^MemFree:/{print int($2/1024); exit}' /proc/meminfo 2>/dev/null || true)
fi
SWAP_TOTAL=$(awk '/^SwapTotal:/{print int($2/1024); exit}' /proc/meminfo 2>/dev/null || true)
MEM_TOTAL=${MEM_TOTAL:-0}
MEM_AVAIL=${MEM_AVAIL:-0}
SWAP_TOTAL=${SWAP_TOTAL:-0}

# ---------- 输出基础信息 ----------
printf "%b========================================================%b\n" "$C_CYAN" "$C_RESET"
printf "%b           Tsubasa 协议硬件与运行环境检测报告           %b\n" "$C_BOLD" "$C_RESET"
printf "%b========================================================%b\n" "$C_CYAN" "$C_RESET"
printf "操作系统 : %s\n" "$OS_NAME"
printf "内核版本 : %s\n" "$KERNEL"
printf "系统架构 : %s\n" "$ARCH"
printf "虚拟化   : %s\n" "$VIRT_DISP"
printf "CPU 核心 : %s 核\n" "$CORES"

# ---------- CPU 型号与指令集检测 ----------
CPU_TIER="未知"
CPU_PASS=1
CPU_SEVERE=0
FLAGS_NORM=""

has_flag() {
  case " $FLAGS_NORM " in
    *" $1 "*) return 0 ;;
    *)        return 1 ;;
  esac
}

flag_status() {
  if has_flag "$1"; then
    ok "支持"
  else
    fail "不支持"
  fi
}

if [ "$ARCH" = "x86_64" ] || [ "$ARCH" = "amd64" ]; then
  MODEL=$(grep -i '^model name' /proc/cpuinfo 2>/dev/null | head -n1 | cut -d: -f2 | sed 's/^[ \t]*//')
  FLAGS_NORM=$(grep -i '^flags' /proc/cpuinfo 2>/dev/null | head -n1 | cut -d: -f2 | tr '[:upper:]' '[:lower:]')
  printf "CPU 型号 : %s\n" "${MODEL:-未知}"
  printf "%b--------------------------------------------------------%b\n" "$C_DIM" "$C_RESET"
  printf "%b核心指令集检测 (x86_64):%b\n" "$C_BOLD" "$C_RESET"
  printf "  AVX-512   (avx512f)     : %s\n" "$(flag_status avx512f)"
  printf "  GFNI      (gfni)        : %s\n" "$(flag_status gfni)"
  printf "  VAES      (vaes)        : %s\n" "$(flag_status vaes)"
  printf "  VPCLMUL   (vpclmulqdq)  : %s\n" "$(flag_status vpclmulqdq)"
  printf "  AVX2      (avx2)        : %s\n" "$(flag_status avx2)"
  printf "  AES-NI    (aes)         : %s\n" "$(flag_status aes)"
  printf "%b--------------------------------------------------------%b\n" "$C_DIM" "$C_RESET"

  if has_flag avx512f && has_flag gfni && has_flag vaes; then
    CPU_TIER="T0 满血加速"
    printf "CPU 评级 : %s\n" "$(ok "[T0 满血加速] 完全符合官方推荐最高配置")"
    printf "结论     : 可触发 512-bit 宽位 AES-256-GCM + GFNI 并行 FEC，高带宽/重度丢包效率最佳。\n"
  elif has_flag vaes || has_flag avx512f; then
    CPU_TIER="T1 次旗舰加速"
    printf "CPU 评级 : %s\n" "$(ok "[T1 次旗舰加速] 满足高性能运行")"
    printf "结论     : 支持部分宽位扩展，吞吐优于传统架构，但未凑齐 AVX-512+GFNI+VAES 三件套。\n"
  elif has_flag avx2 && has_flag aes; then
    CPU_TIER="T2 主流基础加速"
    printf "CPU 评级 : %s\n" "$(ok "[T2 主流基础加速] 满足运行要求")"
    printf "结论     : 走标准 AVX2 + AES-NI 路径，同等流量下 CPU 耗时约为 T0 机型的 2~3 倍。\n"
  else
    CPU_TIER="兜底兼容模式"
    CPU_SEVERE=1
    printf "CPU 评级 : %s\n" "$(fail "[兜底兼容模式] 缺少 AVX2/AES-NI，高负载性能严重受限")"
    printf "结论     : 仅走标量兼容路径（单核 8%% 丢包约 75 Mbps），仅建议轻负载使用。\n"
  fi

elif [ "$ARCH" = "aarch64" ] || [ "$ARCH" = "arm64" ]; then
  MODEL=""
  if command -v lscpu >/dev/null 2>&1; then
    MODEL=$(LC_ALL=C lscpu 2>/dev/null | awk -F: '/Model name/{gsub(/^[ \t]+/,"",$2); print $2; exit}')
  fi
  if [ -z "$MODEL" ] && [ -r /sys/firmware/devicetree/base/model ]; then
    MODEL=$(tr -d '\0' < /sys/firmware/devicetree/base/model 2>/dev/null || true)
  fi
  FLAGS_NORM=$(grep -i '^Features' /proc/cpuinfo 2>/dev/null | head -n1 | cut -d: -f2 | tr '[:upper:]' '[:lower:]')
  printf "CPU 型号 : %s\n" "${MODEL:-ARM64 处理器}"
  printf "%b--------------------------------------------------------%b\n" "$C_DIM" "$C_RESET"
  printf "%b核心指令集检测 (ARM64):%b\n" "$C_BOLD" "$C_RESET"
  printf "  ARM NEON  (asimd)       : %s\n" "$(flag_status asimd)"
  printf "  ARM AES   (aes)         : %s\n" "$(flag_status aes)"
  printf "  ARM PMULL (pmull)       : %s\n" "$(flag_status pmull)"
  printf "%b--------------------------------------------------------%b\n" "$C_DIM" "$C_RESET"

  if has_flag asimd && has_flag aes; then
    CPU_TIER="ARM64 硬件加速"
    printf "CPU 评级 : %s\n" "$(ok "[ARM64 硬件加速] 满足运行要求")"
    printf "结论     : 自动调用 NEON 加速 FEC 纠错与硬件 AES 加密，多核低功耗表现稳定。\n"
  elif has_flag asimd; then
    CPU_TIER="ARM64 基础加速"
    printf "CPU 评级 : %s\n" "$(warn "[ARM64 基础加速] 可运行，缺少 ARM AES 指令")"
    printf "结论     : 支持 NEON 加速 FEC，但加解密无硬件指令辅助，高带宽下 CPU 占用偏高。\n"
  else
    CPU_TIER="ARM64 兼容模式"
    CPU_SEVERE=1
    printf "CPU 评级 : %s\n" "$(fail "[ARM64 兼容模式] 缺少基础向量指令，性能严重受限")"
  fi
else
  CPU_PASS=0
  CPU_SEVERE=1
  printf "%b--------------------------------------------------------%b\n" "$C_DIM" "$C_RESET"
  printf "CPU 评级 : %s\n" "$(fail "[非主流架构] 官方预编译仅提供 amd64 / arm64，无法直接使用")"
fi

# ---------- 其他硬件与内核前置条件检测 ----------
printf "%b--------------------------------------------------------%b\n" "$C_DIM" "$C_RESET"
printf "%b其他硬件与内核前置条件检测:%b\n" "$C_BOLD" "$C_RESET"

# 1. 内存与 Swap
MEM_SEVERE=0
if [ "$MEM_TOTAL" -ge 1024 ]; then
  MEM_MSG="$(ok "[充裕 - 支持 -peers 多用户与高丢包大缓冲]")"
elif [ "$MEM_TOTAL" -ge 512 ]; then
  MEM_MSG="$(ok "[满足 - 适合单人或少量设备，多用户建议 >= 1 GiB]")"
else
  MEM_SEVERE=1
  MEM_MSG="$(fail "[严重偏紧 - 开启 -peers 或重度 FEC 极易触发 OOM]")"
fi
printf "  内存状态 : 总计 %s MiB / 可用 %s MiB / Swap %s MiB %s\n" "$MEM_TOTAL" "$MEM_AVAIL" "$SWAP_TOTAL" "$MEM_MSG"

# 2. TUN 网卡真实可用性检测
TUN_OK=0
if [ -c /dev/net/tun ]; then
  if command -v timeout >/dev/null 2>&1; then
    TUN_ERR=$(LC_ALL=C timeout 2 cat /dev/net/tun 2>&1 || true)
  else
    TUN_ERR=$(LC_ALL=C cat /dev/net/tun 2>&1 || true)
  fi
  case "$TUN_ERR" in
    *"File descriptor in bad state"*)
      TUN_OK=1
      printf "  TUN 网卡 : %s (/dev/net/tun 已验证可用，可运行 tsubasa-tun -streams)\n" "$(ok "可用")"
      ;;
    *"Permission denied"*)
      TUN_OK=1
      printf "  TUN 网卡 : %s (/dev/net/tun 存在，当前非 root 无法验证内核放行状态)\n" "$(warn "待提权验证")"
      ;;
    *)
      printf "  TUN 网卡 : %s (节点存在但内核拒绝开启: %s)\n" "$(fail "不可用")" "$TUN_ERR"
      ;;
  esac
else
  printf "  TUN 网卡 : %s (/dev/net/tun 缺失，无法运行 tsubasa-tun 网关模式)\n" "$(fail "缺失")"
fi

# 3. Fake-TCP 依赖与权限检测
FAKETCP_OK=0
HAS_IPTABLES=0
command -v iptables >/dev/null 2>&1 && HAS_IPTABLES=1
IS_ROOT=0
[ "$(id -u)" -eq 0 ] && IS_ROOT=1

if [ "$HAS_IPTABLES" -eq 1 ] && [ "$IS_ROOT" -eq 1 ]; then
  FAKETCP_OK=1
  printf "  Fake-TCP : %s (root + iptables 已就绪，可启用 -transport faketcp/auto)\n" "$(ok "就绪")"
elif [ "$HAS_IPTABLES" -eq 1 ] && [ "$IS_ROOT" -eq 0 ]; then
  printf "  Fake-TCP : %s (iptables 已安装，但运行时需 root 或 CAP_NET_RAW 权限)\n" "$(warn "需提权")"
else
  printf "  Fake-TCP : %s (未检测到 iptables；默认 UDP 不受影响，用 Fake-TCP 时需安装)\n" "$(warn "缺少依赖")"
fi

# 4. IPv4 转发检测（tsubasa-tun -gateway 必需）
IP_FWD=$(cat /proc/sys/net/ipv4/ip_forward 2>/dev/null || echo "未知")
if [ "$IP_FWD" = "1" ]; then
  printf "  IPv4转发 : %s (net.ipv4.ip_forward = 1，已满足网关转发)\n" "$(ok "已开启")"
else
  printf "  IPv4转发 : %s (当前值: %s；启用 -gateway 时需设为 1)\n" "$(warn "未开启")" "$IP_FWD"
fi

# 5. UDP 缓冲区检测
RMEM_MAX=$(cat /proc/sys/net/core/rmem_max 2>/dev/null || echo 0)
WMEM_MAX=$(cat /proc/sys/net/core/wmem_max 2>/dev/null || echo 0)
case "$RMEM_MAX" in ''|*[!0-9]*) RMEM_MAX=0 ;; esac
case "$WMEM_MAX" in ''|*[!0-9]*) WMEM_MAX=0 ;; esac
RMEM_MB=$(awk "BEGIN{printf \"%.2f\", $RMEM_MAX/1048576}")
WMEM_MB=$(awk "BEGIN{printf \"%.2f\", $WMEM_MAX/1048576}")
if [ "$RMEM_MAX" -ge 4194304 ] && [ "$WMEM_MAX" -ge 4194304 ]; then
  printf "  UDP 缓冲 : %s (rmem_max=%s MiB / wmem_max=%s MiB)\n" "$(ok "充裕")" "$RMEM_MB" "$WMEM_MB"
else
  printf "  UDP 缓冲 : %s (rmem_max=%s MiB / wmem_max=%s MiB；大带宽建议 >= 4 MiB)\n" "$(warn "偏小")" "$RMEM_MB" "$WMEM_MB"
fi

# 6. BBR 拥塞控制检测（新增）
TCP_CC=$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null || echo "未知")
if [ "$TCP_CC" = "bbr" ]; then
  printf "  BBR 加速 : %s (当前拥塞控制: %s)\n" "$(ok "已开启")" "$TCP_CC"
else
  printf "  BBR 加速 : %s (当前: %s；非硬性要求，开启可改善常规 TCP 表现)\n" "$(warn "未开启")" "$TCP_CC"
fi

# 7. 文件句柄上限检测（新增）
NOFILE=$(ulimit -n 2>/dev/null || echo 0)
case "$NOFILE" in ''|*[!0-9]*) NOFILE=0 ;; esac
if [ "$NOFILE" -ge 65535 ]; then
  printf "  文件句柄 : %s (ulimit -n = %s，满足高并发需求)\n" "$(ok "充裕")" "$NOFILE"
elif [ "$NOFILE" -ge 1024 ]; then
  printf "  文件句柄 : %s (ulimit -n = %s；单人够用，多用户建议 systemd 配 LimitNOFILE=65535)\n" "$(warn "默认偏小")" "$NOFILE"
else
  printf "  文件句柄 : %s (ulimit -n = %s；上限过低，极易报错 too many open files)\n" "$(fail "严重过低")" "$NOFILE"
fi

# 8. 系统时间同步检测（新增：防握手重放窗口报错）
NTP_SYNC="no"
if command -v timedatectl >/dev/null 2>&1; then
  if timedatectl show -p NTPSynchronized --value 2>/dev/null | grep -qi '^yes$'; then
    NTP_SYNC="yes"
  elif timedatectl status 2>/dev/null | grep -qiE 'System clock synchronized:[[:space:]]*yes|NTP synchronized:[[:space:]]*yes'; then
    NTP_SYNC="yes"
  fi
elif command -v chronyc >/dev/null 2>&1 && chronyc tracking >/dev/null 2>&1; then
  NTP_SYNC="yes"
fi
if [ "$NTP_SYNC" = "yes" ]; then
  printf "  时间同步 : %s (NTP 已同步，避免握手防重放时间差报错)\n" "$(ok "正常")"
else
  printf "  时间同步 : %s (未检测到 NTP 同步，请确认系统时间与标准时间一致)\n" "$(warn "未确认")"
fi

# 9. 核心参考（单核/多核均按非关键参考项标黄）
if [ "$CORES" -ge 2 ]; then
  printf "  核心参考 : %s (共 %s 核，服务端可加 -workers %s 分摊负载)\n" "$(warn "多核")" "$CORES" "$CORES"
else
  printf "  核心参考 : %s (仅 1 核，高丢包重度 FEC 下容易跑满单核上限)\n" "$(warn "单核")"
fi

# ---------- 综合评估与启动参考 ----------
printf "%b--------------------------------------------------------%b\n" "$C_DIM" "$C_RESET"
printf "%b综合评估与建议:%b\n" "$C_BOLD" "$C_RESET"
if [ "$CPU_PASS" -eq 0 ]; then
  printf "  部署结论 : %s\n" "$(fail "架构不匹配官方预编译包，建议更换 amd64/arm64 机型")"
elif [ "$TUN_OK" -eq 0 ] || [ "$MEM_SEVERE" -eq 1 ] || [ "$CPU_SEVERE" -eq 1 ]; then
  printf "  部署结论 : %s (评级: %s，存在硬件或内核短板，请重点查看上方红字项)\n" "$(fail "存在明显缺陷，不建议作为主力节点")" "$CPU_TIER"
else
  printf "  部署结论 : %s (评级: %s)\n" "$(ok "符合 Tsubasa 服务端完整部署条件")" "$CPU_TIER"
fi

REC_FLAGS=""
[ "$CORES" -ge 2 ] && REC_FLAGS="$REC_FLAGS -workers $CORES"
[ "$TUN_OK" -eq 1 ] && REC_FLAGS="$REC_FLAGS -streams"
[ "$FAKETCP_OK" -eq 1 ] && REC_FLAGS="$REC_FLAGS -transport auto"
if [ -n "$REC_FLAGS" ]; then
  printf "  推荐参数 :%s\n" "$REC_FLAGS"
fi

if [ "$IP_FWD" != "1" ] || [ "$RMEM_MAX" -lt 4194304 ] || [ "$WMEM_MAX" -lt 4194304 ] || [ "$TCP_CC" != "bbr" ]; then
  printf "  内核调优 : 可按需执行以下命令一键优化：\n"
  [ "$IP_FWD" != "1" ] && printf "             sysctl -w net.ipv4.ip_forward=1\n"
  if [ "$RMEM_MAX" -lt 4194304 ] || [ "$WMEM_MAX" -lt 4194304 ]; then
    printf "             sysctl -w net.core.rmem_max=7500000 net.core.wmem_max=7500000\n"
  fi
  if [ "$TCP_CC" != "bbr" ]; then
    printf "             sysctl -w net.core.default_qdisc=fq net.ipv4.tcp_congestion_control=bbr\n"
  fi
fi
printf "%b========================================================%b\n" "$C_CYAN" "$C_RESET"
