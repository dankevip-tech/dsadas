#!/bin/sh

# ========================================
# V2bX 一键安装脚本
# 面板: XBoard | 协议: VLESS+REALITY
# 内核: sing-box | 系统: Debian/Ubuntu/Alpine
# ========================================

API_HOST="https://01d.dklineo.top"
API_KEY="DUxkfXbXZyr6DaF3qaZsVBev"
NODE_ID=21

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

log() { echo -e "${GREEN}[$(date '+%H:%M:%S')] $1${NC}"; }
warn() { echo -e "${YELLOW}[$(date '+%H:%M:%S')] $1${NC}"; }
err() { echo -e "${RED}[$(date '+%H:%M:%S')] $1${NC}"; exit 1; }

[ "$(id -u)" -ne 0 ] && err "请用root权限运行此脚本"

log "========== 开始安装 V2bX =========="

# 1. 检测系统
log "检测系统类型..."
if [ -f /etc/alpine-release ]; then
    OS="alpine"
    log "检测到 Alpine Linux"
    apk update
    apk add --no-cache curl wget unzip bash openrc
elif [ -f /etc/debian_version ]; then
    OS="debian"
    log "检测到 Debian/Ubuntu"
    apt-get update -y && apt-get install -y curl wget unzip
elif [ -f /etc/redhat-release ]; then
    OS="centos"
    log "检测到 CentOS"
    yum install -y curl wget unzip
else
    err "不支持的操作系统"
fi

# 2. 禁用IPv6
log "禁用IPv6..."
grep -q "disable_ipv6" /etc/sysctl.conf || {
    echo "net.ipv6.conf.all.disable_ipv6 = 1" >> /etc/sysctl.conf
    echo "net.ipv6.conf.default.disable_ipv6 = 1" >> /etc/sysctl.conf
}
sysctl -p 2>/dev/null || true

# 3. 下载V2bX二进制
log "获取V2bX最新版本..."
ARCH=$(uname -m)
case $ARCH in
    x86_64)  ARCH_NAME="64" ;;
    aarch64) ARCH_NAME="arm64-v8a" ;;
    armv7l)  ARCH_NAME="arm32-v7a" ;;
    *) err "不支持的架构: $ARCH" ;;
esac

LATEST=$(curl -s https://api.github.com/repos/InazumaV/V2bX/releases/latest | grep '"tag_name"' | cut -d'"' -f4)
[ -z "$LATEST" ] && err "获取版本号失败"
log "最新版本: $LATEST"

DOWNLOAD_URL="https://github.com/InazumaV/V2bX/releases/download/${LATEST}/V2bX-linux-${ARCH_NAME}.zip"
log "下载: $DOWNLOAD_URL"
wget -O /tmp/V2bX.zip "$DOWNLOAD_URL" || err "下载失败"

mkdir -p /etc/V2bX
unzip -o /tmp/V2bX.zip -d /tmp/V2bX_extract || err "解压失败"
BIN=$(find /tmp/V2bX_extract -maxdepth 2 -name "V2bX" -type f | head -1)
[ -z "$BIN" ] && BIN=$(find /tmp/V2bX_extract -maxdepth 2 -type f ! -name "*.zip" ! -name "*.dgst" | head -1)
[ -z "$BIN" ] && err "找不到V2bX二进制"
mv "$BIN" /usr/bin/V2bX
chmod +x /usr/bin/V2bX
rm -rf /tmp/V2bX.zip /tmp/V2bX_extract
log "V2bX 安装完成"

# 4. 创建系统服务
log "创建系统服务..."
if [ "$OS" = "alpine" ]; then
    cat > /etc/init.d/V2bX << 'SVCEOF'
#!/sbin/openrc-run
name="V2bX"
description="V2bX Service"
command="/usr/bin/V2bX"
command_args="server --config /etc/V2bX/config.json"
command_background=true
pidfile="/run/V2bX.pid"
output_log="/var/log/V2bX.log"
error_log="/var/log/V2bX.log"
depend() { need net; }
SVCEOF
    chmod +x /etc/init.d/V2bX
    rc-update add V2bX default 2>/dev/null || true
else
    cat > /etc/systemd/system/V2bX.service << 'SVCEOF'
[Unit]
Description=V2bX Service
After=network.target
[Service]
ExecStart=/usr/bin/V2bX server --config /etc/V2bX/config.json
Restart=on-failure
RestartSec=5s
[Install]
WantedBy=multi-user.target
SVCEOF
    systemctl daemon-reload
    systemctl enable V2bX
fi

# 5. 写入config.json
log "写入 config.json..."
cat > /etc/V2bX/config.json << CFGEOF
{
    "Log": {"Level": "error", "Output": ""},
    "Cores": [{
        "Type": "sing",
        "Log": {"Level": "error", "Timestamp": true},
        "NTP": {"Enable": false, "Server": "time.apple.com", "ServerPort": 0},
        "OriginalPath": "/etc/V2bX/sing_origin.json"
    }],
    "Nodes": [{
        "Core": "sing",
        "ApiHost": "${API_HOST}",
        "ApiKey": "${API_KEY}",
        "NodeID": ${NODE_ID},
        "NodeType": "vless",
        "Timeout": 30,
        "ListenIP": "0.0.0.0",
        "SendIP": "0.0.0.0",
        "DeviceOnlineMinTraffic": 200,
        "MinReportTraffic": 0,
        "TCPFastOpen": true,
        "SniffEnabled": true,
        "CertConfig": {
            "CertMode": "none",
            "RejectUnknownSni": false,
            "CertDomain": "example.com",
            "CertFile": "/etc/V2bX/fullchain.cer",
            "KeyFile": "/etc/V2bX/cert.key",
            "Email": "v2bx@github.com",
            "Provider": "cloudflare",
            "DNSEnv": {"EnvName": "env1"}
        }
    }]
}
CFGEOF

# 6. 写入sing_origin.json
log "写入 sing_origin.json..."
cat > /etc/V2bX/sing_origin.json << 'SINGEOF'
{
  "dns": {
    "servers": [{"tag": "cf", "address": "1.1.1.1"}],
    "strategy": "ipv4_only"
  },
  "outbounds": [
    {
      "tag": "direct",
      "type": "direct",
      "domain_resolver": {"server": "cf", "strategy": "ipv4_only"}
    },
    {"type": "block", "tag": "block"}
  ],
  "route": {
    "rules": [
      {"ip_is_private": true, "outbound": "block"},
      {
        "domain_regex": [
          "(torrent|peer_id=|info_hash|get_peers|find_node|BitTorrent|announce_peer)",
          "(ed2k|magnet:|xunlei|sandai|Thunder|XLLiveUD)",
          "(.*.||)(taobao|pincong).(com|rocks)",
          "(flows|miaoko).(pages).(dev)"
        ],
        "outbound": "block"
      },
      {"outbound": "direct", "network": ["udp", "tcp"]}
    ]
  },
  "experimental": {"cache_file": {"enabled": true}}
}
SINGEOF

# 7. 启动服务
log "启动 V2bX..."
if [ "$OS" = "alpine" ]; then
    rc-service V2bX start 2>/dev/null || true
else
    systemctl restart V2bX
fi

sleep 3
if pgrep -f "V2bX" > /dev/null; then
    log "========== 安装完成 =========="
    log "V2bX 运行正常 ✓"
    log "面板: ${API_HOST} | 节点ID: ${NODE_ID}"
    warn "查看日志: tail -f /var/log/V2bX.log"
else
    err "V2bX 启动失败，请检查: cat /var/log/V2bX.log"
fi
