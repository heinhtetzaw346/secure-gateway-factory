#!/bin/bash

set -euo pipefail

: "${KEY_NAME:?Missing KEY_NAME}"

if [[ ! "$KEY_NAME" =~ ^[A-Za-z0-9._-]+$ ]]; then
    echo "[ERROR] KEY_NAME may only contain letters, numbers, dots, dashes, and underscores."
    exit 1
fi

if [ "$(id -u)" -ne 0 ]; then
    if ! command -v sudo >/dev/null 2>&1; then
        echo "[ERROR] Run this script as root or install sudo."
        exit 1
    fi
    echo "==> [CONFIG] Re-running with sudo..."
    exec sudo --preserve-env=KEY_NAME,XRAY_SERVER_IP,XRAY_STATE_DIR,XRAY_KEY_DIR bash "$0" "$@"
fi

XRAY_STATE_DIR="${XRAY_STATE_DIR:-/root/xray}"
STATE_FILE="${XRAY_STATE_DIR}/state.json"
if [ -z "${XRAY_KEY_DIR:-}" ] && [ -n "${SUDO_USER:-}" ] && [ "${SUDO_USER}" != "root" ]; then
    XRAY_KEY_DIR="/home/${SUDO_USER}/keys/xray"
fi
KEY_DIR="${XRAY_KEY_DIR:-/root/keys/xray}"
XRAY_SERVER_IP="${XRAY_SERVER_IP:-}"

echo "==> [CONFIG] Checking state file..."
if [ ! -f "$STATE_FILE" ]; then
    echo "[ERROR] Xray state file not found: ${STATE_FILE}"
    exit 1
fi

echo "==> [STATE] Reading client parameters..."
read_state() {
    python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2], ""))' \
        "$STATE_FILE" "$1"
}

UUID="$(read_state uuid)"
PUBLIC_KEY="$(read_state publicKey)"
SHORT_ID="$(read_state shortId)"
PORT="$(read_state port)"
SNI="$(read_state sni)"

for value in UUID PUBLIC_KEY SHORT_ID PORT SNI; do
    if [ -z "${!value}" ]; then
        echo "[ERROR] State file is missing ${value}."
        exit 1
    fi
done

if ! [[ "$PORT" =~ ^[0-9]+$ ]]; then
    echo "[ERROR] Invalid port in state file: ${PORT}"
    exit 1
fi

if [ -z "$XRAY_SERVER_IP" ]; then
    echo "==> [NETWORK] Detecting the server's public IPv4 address..."
    XRAY_SERVER_IP="$(curl -4 -fsS --max-time 10 https://api.ipify.org || true)"
fi

if [ -z "$XRAY_SERVER_IP" ]; then
    echo "[ERROR] Could not determine server IP. Pass XRAY_SERVER_IP explicitly."
    exit 1
fi

mkdir -p "$KEY_DIR"
chmod 700 "$KEY_DIR"
umask 077

KEY_JSON="${KEY_DIR}/${KEY_NAME}.json"
KEY_LINK="${KEY_DIR}/${KEY_NAME}.txt"
KEY_PNG="${KEY_DIR}/${KEY_NAME}.png"

echo "==> [GENERATE] Writing Xray client config..."
cat > "$KEY_JSON" <<EOF
{
  "log": {
    "loglevel": "warning"
  },
  "inbounds": [
    {
      "tag": "socks-in",
      "listen": "127.0.0.1",
      "port": 10808,
      "protocol": "socks",
      "settings": {
        "udp": true
      }
    }
  ],
  "outbounds": [
    {
      "tag": "proxy",
      "protocol": "vless",
      "settings": {
        "vnext": [
          {
            "address": "${XRAY_SERVER_IP}",
            "port": ${PORT},
            "users": [
              {
                "id": "${UUID}",
                "encryption": "none",
                "flow": "xtls-rprx-vision"
              }
            ]
          }
        ]
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "serverName": "${SNI}",
          "fingerprint": "chrome",
          "publicKey": "${PUBLIC_KEY}",
          "shortId": "${SHORT_ID}",
          "spiderX": "/"
        }
      }
    }
  ]
}
EOF
chmod 600 "$KEY_JSON"

echo "==> [GENERATE] Writing VLESS share link..."
LINK="vless://${UUID}@${XRAY_SERVER_IP}:${PORT}?encryption=none&flow=xtls-rprx-vision&security=reality&sni=${SNI}&fp=chrome&pbk=${PUBLIC_KEY}&sid=${SHORT_ID}&type=tcp&headerType=none#${KEY_NAME}"
printf '%s\n' "$LINK" > "$KEY_LINK"
chmod 600 "$KEY_LINK"

if command -v qrencode >/dev/null 2>&1; then
    echo "==> [GENERATE] Writing QR code..."
    qrencode -o "$KEY_PNG" "$LINK"
    chmod 600 "$KEY_PNG"
else
    echo "==> [SKIP] qrencode is not installed; skipping QR generation."
fi

if [ -n "${SUDO_USER:-}" ] && [ "${SUDO_USER}" != "root" ]; then
    KEY_OWNER_GROUP="$(id -gn "$SUDO_USER")"
    chown "$SUDO_USER:$KEY_OWNER_GROUP" "$KEY_DIR" "$KEY_JSON" "$KEY_LINK"
    if [ -f "$KEY_PNG" ]; then
        chown "$SUDO_USER:$KEY_OWNER_GROUP" "$KEY_PNG"
    fi

    # The first sudo run creates the shared keys/ parent as root. Hand it back
    # to the SSH user so other key scripts can create their own subdirectories.
    case "$KEY_DIR" in
        "/home/${SUDO_USER}/"*)
            chown "$SUDO_USER:$KEY_OWNER_GROUP" "$(dirname "$KEY_DIR")"
            ;;
    esac
fi

echo "==> [SUCCESS] Xray client key generated."
echo "    client config: ${KEY_JSON}"
echo "    share link:    ${KEY_LINK}"
if [ -f "$KEY_PNG" ]; then
    echo "    QR code:       ${KEY_PNG}"
fi
