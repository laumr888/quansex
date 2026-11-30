#!/usr/bin/env bash
# Sydney-2 node bootstrap: sing-box with 4 inbounds
#   VLESS+Reality (TCP 38916) / VMess+WS (TCP 2086) / TUIC (UDP 39245) / AnyTLS (TCP 53761)
# Generates all credentials on the server and prints them at the end.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

SINGBOX_VER="1.14.4"
case "$(uname -m)" in
  x86_64) ARCH="amd64" ;;
  aarch64|arm64) ARCH="arm64" ;;
  *) echo "unsupported arch: $(uname -m)" >&2; exit 1 ;;
esac

apt-get update -qq
apt-get install -y -qq curl tar openssl >/dev/null

cd /tmp
curl -fsSL -o sing-box.tar.gz "https://github.com/SagerNet/sing-box/releases/download/v${SINGBOX_VER}/sing-box-${SINGBOX_VER}-linux-${ARCH}.tar.gz"
tar -xzf sing-box.tar.gz
install -m 0755 "sing-box-${SINGBOX_VER}-linux-${ARCH}/sing-box" /usr/local/bin/sing-box

mkdir -p /usr/local/etc/sing-box
UUID="$(/usr/local/bin/sing-box generate uuid)"
KEYS="$(/usr/local/bin/sing-box generate reality-keypair)"
PRIV="$(echo "$KEYS" | awk '/PrivateKey/{print $2}')"
PUB="$(echo "$KEYS" | awk '/PublicKey/{print $2}')"
SHORT_ID="$(openssl rand -hex 8)"
TUIC_PW="$(/usr/local/bin/sing-box generate uuid)"
ANYTLS_PW="$(openssl rand -hex 16)"

openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout /usr/local/etc/sing-box/key.pem \
  -out /usr/local/etc/sing-box/cert.pem \
  -days 3650 -subj "/CN=www.microsoft.com" >/dev/null 2>&1

cat > /usr/local/etc/sing-box/config.json <<EOF
{
  "log": { "level": "info", "timestamp": true },
  "inbounds": [
    {
      "type": "vless",
      "tag": "vless-reality",
      "listen": "::",
      "listen_port": 38916,
      "users": [ { "uuid": "${UUID}", "flow": "xtls-rprx-vision" } ],
      "tls": {
        "enabled": true,
        "server_name": "www.microsoft.com",
        "reality": {
          "enabled": true,
          "handshake": { "server": "www.microsoft.com", "server_port": 443 },
          "private_key": "${PRIV}",
          "short_id": [ "${SHORT_ID}" ]
        }
      }
    },
    {
      "type": "vmess",
      "tag": "vmess-ws",
      "listen": "::",
      "listen_port": 2086,
      "users": [ { "uuid": "${UUID}", "alterId": 0 } ],
      "transport": { "type": "ws", "path": "/vmess" }
    },
    {
      "type": "tuic",
      "tag": "tuic",
      "listen": "::",
      "listen_port": 39245,
      "users": [ { "uuid": "${UUID}", "password": "${TUIC_PW}" } ],
      "congestion_control": "bbr",
      "tls": {
        "enabled": true,
        "alpn": [ "h3" ],
        "certificate_path": "/usr/local/etc/sing-box/cert.pem",
        "key_path": "/usr/local/etc/sing-box/key.pem"
      }
    },
    {
      "type": "anytls",
      "tag": "anytls",
      "listen": "::",
      "listen_port": 53761,
      "users": [ { "password": "${ANYTLS_PW}" } ],
      "tls": {
        "enabled": true,
        "certificate_path": "/usr/local/etc/sing-box/cert.pem",
        "key_path": "/usr/local/etc/sing-box/key.pem"
      }
    }
  ],
  "outbounds": [ { "type": "direct", "tag": "direct" } ]
}
EOF

cat > /etc/systemd/system/sing-box.service <<'EOF'
[Unit]
Description=sing-box service
After=network.target

[Service]
ExecStart=/usr/local/bin/sing-box run -c /usr/local/etc/sing-box/config.json
Restart=on-failure
RestartSec=3
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF

/usr/local/bin/sing-box check -c /usr/local/etc/sing-box/config.json
systemctl daemon-reload
systemctl enable --now sing-box
sleep 2
systemctl is-active sing-box
ss -tulnp | grep -E '38916|2086|39245|53761' || true

echo "===== NODE PARAMS ====="
echo "UUID: ${UUID}"
echo "REALITY_PUBLIC: ${PUB}"
echo "REALITY_PRIVATE: ${PRIV}"
echo "SHORT_ID: ${SHORT_ID}"
echo "TUIC_PASSWORD: ${TUIC_PW}"
echo "ANYTLS_PASSWORD: ${ANYTLS_PW}"
echo "======================="
