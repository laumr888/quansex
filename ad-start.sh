#!/bin/sh
# Alwaysdata dual-node launcher v2.
# One site program, two parts supervised together:
#   - Xray with two loopback backends: VLESS+XHTTP on 127.0.0.1:39101,
#     VLESS+WS on 127.0.0.1:39102 (paths and UUID from ./secrets.env)
#   - ad-router.js (Node) owning the platform $IP:$PORT, routing by path.
# If either part dies the script exits so the platform restarts the program.
# Usage: start.sh [--check]   (--check only validates the generated config)
set -u
cd "$(dirname "$0")"
set -a
. ./secrets.env
set +a
: "${UUID:?UUID missing in secrets.env}"
: "${XHTTP_PATH:?XHTTP_PATH missing in secrets.env}"
: "${WS_PATH:?WS_PATH missing in secrets.env}"
IP="${IP:-127.0.0.1}"
PORT="${PORT:-8080}"
export IP PORT

gen_config() {
cat <<EOF
{
  "log": {"loglevel": "warning", "access": "none", "error": "./error.log"},
  "inbounds": [
    {
      "listen": "127.0.0.1",
      "port": 39101,
      "protocol": "vless",
      "settings": {"clients": [{"id": "$UUID"}], "decryption": "none"},
      "streamSettings": {"network": "xhttp", "xhttpSettings": {"path": "$XHTTP_PATH", "mode": "auto"}}
    },
    {
      "listen": "127.0.0.1",
      "port": 39102,
      "protocol": "vless",
      "settings": {"clients": [{"id": "$UUID"}], "decryption": "none"},
      "streamSettings": {"network": "ws", "wsSettings": {"path": "$WS_PATH"}}
    }
  ],
  "outbounds": [{"protocol": "freedom"}]
}
EOF
}

if [ "${1:-}" = "--check" ]; then
  gen_config | ./xray run -test -format json -config stdin:
  exit $?
fi

gen_config > ./config.json
./xray run -config ./config.json &
XPID=$!
node ./ad-router.js &
NPID=$!
while kill -0 "$XPID" 2>/dev/null && kill -0 "$NPID" 2>/dev/null; do
  sleep 5
done
kill "$XPID" "$NPID" 2>/dev/null
exit 1
