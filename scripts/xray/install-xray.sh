#!/bin/bash

set -euo pipefail

XRAY_PORT="${XRAY_PORT:-443}"
XRAY_DEST="${XRAY_DEST:-www.cisco.com:443}"
XRAY_SNI="${XRAY_SNI:-www.cisco.com}"
XRAY_VERSION="${XRAY_VERSION:-}"
XRAY_SERVICE_USER="${XRAY_SERVICE_USER:-nobody}"
XRAY_SERVICE_GROUP="${XRAY_SERVICE_GROUP:-nogroup}"

STATE_DIR="${XRAY_STATE_DIR:-/root/xray}"
STATE_FILE="${STATE_DIR}/state.json"
CONFIG_DIR="/usr/local/etc/xray"
CONFIG_FILE="${CONFIG_DIR}/config.json"
BINARY="/usr/local/bin/xray"
SERVICE_FILE="/etc/systemd/system/xray.service"

if [ "$(id -u)" -ne 0 ]; then
    if ! command -v sudo >/dev/null 2>&1; then
        echo "[ERROR] Run this script as root or install sudo."
        exit 1
    fi
    echo "==> [CONFIG] Re-running with sudo..."
    exec sudo --preserve-env=XRAY_PORT,XRAY_DEST,XRAY_SNI,XRAY_VERSION,XRAY_STATE_DIR,XRAY_SERVICE_USER,XRAY_SERVICE_GROUP bash "$0" "$@"
fi

echo "==> [CONFIG] Checking required variables and tools..."
: "${XRAY_PORT:?XRAY_PORT is empty}"
: "${XRAY_DEST:?XRAY_DEST is empty}"
: "${XRAY_SNI:?XRAY_SNI is empty}"

if ! [[ "$XRAY_PORT" =~ ^[0-9]+$ ]] || [ "$XRAY_PORT" -lt 1 ] || [ "$XRAY_PORT" -gt 65535 ]; then
    echo "[ERROR] XRAY_PORT must be an integer between 1 and 65535."
    exit 1
fi

if [[ "$XRAY_DEST" != *:* ]]; then
    echo "[ERROR] XRAY_DEST must be in host:port form (got: ${XRAY_DEST})."
    exit 1
fi

for cmd in curl sha256sum openssl python3 systemctl getent ss; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "[ERROR] Missing required command: ${cmd}"
        exit 1
    fi
done

if ! id "$XRAY_SERVICE_USER" >/dev/null 2>&1; then
    echo "[ERROR] Service user does not exist: ${XRAY_SERVICE_USER}"
    exit 1
fi

if ! getent group "$XRAY_SERVICE_GROUP" >/dev/null 2>&1; then
    echo "[ERROR] Service group does not exist: ${XRAY_SERVICE_GROUP}"
    exit 1
fi

SERVICE_USER_GROUPS="$(id -nG "$XRAY_SERVICE_USER")"
case " ${SERVICE_USER_GROUPS} " in
    *" ${XRAY_SERVICE_GROUP} "*)
        ;;
    *)
        echo "[ERROR] Service user ${XRAY_SERVICE_USER} is not a member of group ${XRAY_SERVICE_GROUP}."
        exit 1
        ;;
esac

case "$(uname -m)" in
    x86_64)
        XRAY_ASSET="Xray-linux-64.zip"
        ;;
    aarch64|arm64)
        XRAY_ASSET="Xray-linux-arm64-v8a.zip"
        ;;
    *)
        echo "[ERROR] Unsupported architecture: $(uname -m)"
        exit 1
        ;;
esac

if [ -n "$XRAY_VERSION" ] && [[ "$XRAY_VERSION" != v* ]]; then
    XRAY_VERSION="v${XRAY_VERSION}"
fi

if [ -n "$XRAY_VERSION" ]; then
    RELEASE_BASE="https://github.com/XTLS/Xray-core/releases/download/${XRAY_VERSION}"
else
    RELEASE_BASE="https://github.com/XTLS/Xray-core/releases/latest/download"
fi

mkdir -p "$STATE_DIR"
chmod 700 "$STATE_DIR"
umask 077

ZIP_FILE="${STATE_DIR}/${XRAY_ASSET}"
DGST_FILE="${ZIP_FILE}.dgst"

echo "==> [DOWNLOAD] Fetching ${XRAY_ASSET}..."
if ! curl -fsSL --retry 3 --max-time 180 -o "$ZIP_FILE" "${RELEASE_BASE}/${XRAY_ASSET}"; then
    echo "[ERROR] Failed to download ${XRAY_ASSET} from ${RELEASE_BASE}."
    exit 1
fi

if ! curl -fsSL --retry 3 --max-time 60 -o "$DGST_FILE" "${RELEASE_BASE}/${XRAY_ASSET}.dgst"; then
    echo "[ERROR] Failed to download the checksum file."
    exit 1
fi

EXPECTED_SHA256="$(awk -F'= ' '/^SHA2-256=/{print $2}' "$DGST_FILE")"
if [ -z "$EXPECTED_SHA256" ]; then
    echo "[ERROR] SHA2-256 checksum not found in ${DGST_FILE}."
    exit 1
fi

echo "==> [VERIFY] Checking SHA-256..."
echo "${EXPECTED_SHA256}  ${ZIP_FILE}" | sha256sum -c -

echo "==> [INSTALL] Installing the Xray binary..."
if command -v unzip >/dev/null 2>&1; then
    unzip -o "$ZIP_FILE" xray -d "$(dirname "$BINARY")" >/dev/null
else
    python3 -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extract("xray", sys.argv[2])' \
        "$ZIP_FILE" "$(dirname "$BINARY")"
fi
chmod 755 "$BINARY"

INSTALLED_VERSION="$("$BINARY" version | awk 'NR==1{print $2}')"
echo "==> [INSTALL] Xray ${INSTALLED_VERSION} installed."

echo "==> [STATE] Loading or generating server secrets..."
if [ -f "$STATE_FILE" ]; then
    echo "    Reusing existing state: ${STATE_FILE}"
    UUID="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["uuid"])' "$STATE_FILE")"
    PRIVATE_KEY="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["privateKey"])' "$STATE_FILE")"
    PUBLIC_KEY="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["publicKey"])' "$STATE_FILE")"
    SHORT_ID="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["shortId"])' "$STATE_FILE")"

    if [ -z "$UUID" ] || [ -z "$PRIVATE_KEY" ] || [ -z "$PUBLIC_KEY" ] || [ -z "$SHORT_ID" ]; then
        echo "[ERROR] Existing state file is missing one or more required fields."
        exit 1
    fi
else
    echo "    Generating UUID, x25519 keypair, and shortId."
    UUID="$("$BINARY" uuid)"
    KEY_OUTPUT="$("$BINARY" x25519)"
    PRIVATE_KEY="$(echo "$KEY_OUTPUT" | awk -F': ' '/^PrivateKey:/{print $2}')"
    PUBLIC_KEY="$(echo "$KEY_OUTPUT" | awk -F': ' '/^Password \(PublicKey\):/{print $2}')"
    SHORT_ID="$(openssl rand -hex 8)"

    if [ -z "$UUID" ] || [ -z "$PRIVATE_KEY" ] || [ -z "$PUBLIC_KEY" ] || [ -z "$SHORT_ID" ]; then
        echo "[ERROR] Failed to generate one or more server secrets."
        exit 1
    fi
fi

python3 - "$STATE_FILE" "$UUID" "$PRIVATE_KEY" "$PUBLIC_KEY" "$SHORT_ID" \
    "$XRAY_PORT" "$XRAY_DEST" "$XRAY_SNI" "$INSTALLED_VERSION" <<'PY'
import json
import sys

path, uuid, private_key, public_key, short_id, port, dest, sni, version = sys.argv[1:]

with open(path, "w") as state_file:
    json.dump(
        {
            "uuid": uuid,
            "privateKey": private_key,
            "publicKey": public_key,
            "shortId": short_id,
            "port": int(port),
            "dest": dest,
            "sni": sni,
            "version": version,
        },
        state_file,
        indent=2,
    )
    state_file.write("\n")
PY
chmod 600 "$STATE_FILE"

echo "==> [CONFIG] Rendering the server config..."
mkdir -p "$CONFIG_DIR"
cat > "$CONFIG_FILE" <<EOF
{
  "log": {
    "loglevel": "warning",
    "access": "none",
    "error": "/var/log/xray/error.log"
  },
  "inbounds": [
    {
      "tag": "reality-in",
      "listen": "0.0.0.0",
      "port": ${XRAY_PORT},
      "protocol": "vless",
      "settings": {
        "clients": [
          {
            "id": "${UUID}",
            "flow": "xtls-rprx-vision"
          }
        ],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "dest": "${XRAY_DEST}",
          "xver": 0,
          "serverNames": [
            "${XRAY_SNI}"
          ],
          "privateKey": "${PRIVATE_KEY}",
          "shortIds": [
            "${SHORT_ID}"
          ]
        }
      },
      "sniffing": {
        "enabled": true,
        "destOverride": [
          "http",
          "tls",
          "quic"
        ]
      }
    }
  ],
  "outbounds": [
    {
      "tag": "direct",
      "protocol": "freedom"
    },
    {
      "tag": "block",
      "protocol": "blackhole"
    }
  ],
  "routing": {
    "rules": [
      {
        "type": "field",
        "protocol": [
          "bittorrent"
        ],
        "outboundTag": "block"
      }
    ]
  }
}
EOF

# The service drops privileges to nobody; let it read the config through the
# service group without making the private key world-readable.
chown root:"$XRAY_SERVICE_GROUP" "$CONFIG_DIR" "$CONFIG_FILE"
chmod 750 "$CONFIG_DIR"
chmod 640 "$CONFIG_FILE"

echo "==> [SERVICE] Preparing the log directory..."
install -d -m 0755 -o "$XRAY_SERVICE_USER" -g "$XRAY_SERVICE_GROUP" /var/log/xray

echo "==> [VERIFY] Testing the Xray configuration..."
"$BINARY" -test -c "$CONFIG_FILE"

# xray -test runs as root and may create error.log as root. Restore ownership
# after the test so the unprivileged systemd service can write to it.
echo "==> [SERVICE] Restoring log ownership after config test..."
install -d -m 0755 -o "$XRAY_SERVICE_USER" -g "$XRAY_SERVICE_GROUP" /var/log/xray
touch /var/log/xray/error.log
chown "$XRAY_SERVICE_USER:$XRAY_SERVICE_GROUP" /var/log/xray/error.log
chmod 640 /var/log/xray/error.log

if [ -f "${STATE_DIR}/xray.pid" ]; then
    LEGACY_PID="$(cat "${STATE_DIR}/xray.pid" 2>/dev/null || true)"
    if [ -n "$LEGACY_PID" ] && kill -0 "$LEGACY_PID" 2>/dev/null; then
        echo "==> [SERVICE] Stopping legacy manual Xray process (PID ${LEGACY_PID})..."
        kill "$LEGACY_PID" || true
        sleep 1
    fi
    rm -f "${STATE_DIR}/xray.pid"
fi

echo "==> [SERVICE] Installing and starting xray.service..."
cat > "$SERVICE_FILE" <<EOF
[Unit]
Description=Xray Service
After=network-online.target nss-lookup.target
Wants=network-online.target

[Service]
User=${XRAY_SERVICE_USER}
Group=${XRAY_SERVICE_GROUP}
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
NoNewPrivileges=true
ExecStart=${BINARY} run -config ${CONFIG_FILE}
Restart=on-failure
RestartPreventExitStatus=23
LimitNPROC=10000
LimitNOFILE=1000000
ProtectSystem=full
ProtectHome=true
PrivateTmp=true
PrivateDevices=true
LogsDirectory=xray

[Install]
WantedBy=multi-user.target
EOF
chmod 644 "$SERVICE_FILE"

systemctl daemon-reload
systemctl enable xray
systemctl restart xray

sleep 1
if ! systemctl is-active --quiet xray; then
    echo "[ERROR] xray.service is not active. Check: journalctl -u xray -n 50 --no-pager"
    exit 1
fi

LISTENERS="$(ss -tlnp)"
if ! grep -q ":${XRAY_PORT} " <<< "$LISTENERS"; then
    echo "[ERROR] xray.service is active but not listening on ${XRAY_PORT}."
    exit 1
fi

rm -f "$ZIP_FILE" "$DGST_FILE"

echo "==> [SUCCESS] Xray REALITY is installed and running."
echo "    version: ${INSTALLED_VERSION}"
echo "    port:    ${XRAY_PORT}"
echo "    dest:    ${XRAY_DEST}"
echo "    sni:     ${XRAY_SNI}"
echo "    state:   ${STATE_FILE} (600)"
echo "    config:  ${CONFIG_FILE} (640 root:${XRAY_SERVICE_GROUP})"
echo "    service: xray.service"
