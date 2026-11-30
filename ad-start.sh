#!/bin/sh
# alwaysdata dual-node launcher (VLESS+XHTTP node1 / VLESS+WS node2, one process)
# Front VLESS/TCP inbound on $IP:$PORT (assigned by alwaysdata) routes by path
# via fallbacks to two loopback inbounds. Secrets live in ./secrets.env:
#   UUID, XHTTP_PATH, WS_PATH  (no secrets in this file)
# ./ad-start.sh --check   validate config only
set -eu
cd "$(dirname "$0")"

[ "${1:-}" = "--check" ] && IP=:: PORT=1

. ./secrets.env
: "${UUID:?secrets.env missing UUID}"
: "${XHTTP_PATH:?secrets.env missing XHTTP_PATH}"
: "${WS_PATH:?secrets.env missing WS_PATH}"
: "${IP:?IP not set: must be launched by the alwaysdata site}"
: "${PORT:?PORT not set: must be launched by the alwaysdata site}"

config() {
    cat <<JSON_EOF
{
  "log": { "loglevel": "warning", "access": "none" },
  "inbounds": [
    {
      "listen": "$IP",
      "port": $PORT,
      "protocol": "vless",
      "settings": {
        "users": [{ "id": "$UUID" }],
        "decryption": "none",
        "fallbacks": [
          { "path": "$XHTTP_PATH", "dest": 39101 },
          { "path": "$WS_PATH", "dest": 39102 }
        ]
      },
      "streamSettings": {
        "network": "tcp",
        "security": "none",
        "sockopt": { "trustedXForwardedFor": ["X-Forwarded-For"] }
      }
    },
    {
      "listen": "127.0.0.1",
      "port": 39101,
      "protocol": "vless",
      "settings": { "users": [{ "id": "$UUID" }], "decryption": "none" },
      "streamSettings": {
        "network": "xhttp",
        "xhttpSettings": { "path": "$XHTTP_PATH", "mode": "auto" }
      }
    },
    {
      "listen": "127.0.0.1",
      "port": 39102,
      "protocol": "vless",
      "settings": { "users": [{ "id": "$UUID" }], "decryption": "none" },
      "streamSettings": {
        "network": "ws",
        "wsSettings": { "path": "$WS_PATH" }
      }
    }
  ],
  "outbounds": [{ "protocol": "freedom" }]
}
JSON_EOF
}

if [ "${1:-}" = "--check" ]; then
    config | ./xray run -test -c stdin:
else
    umask 077
    config > config.json
    exec ./xray run -c config.json
fi
