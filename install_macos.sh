#!/usr/bin/env bash
set -euo pipefail

HELPER_LABEL="io.github.obgnail.typora-plugin-helper"
DEFAULT_APP="/Applications/Typora.app"
TYPEMARK_REL="Contents/Resources/TypeMark"
INSTALL_ROOT="${HOME}/Library/Application Support/abnerworks.Typora/plugins/typora_plugin"
CONFIG_DIR="${HOME}/.config/typora_plugin"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TYPORA_APP="$DEFAULT_APP"
TYPEMARK_DIR=""
INJECTOR="${SCRIPT_DIR}/plugin/macos/inject-loader.js"
INSTALL_SUCCEEDED=0
HELPER_LOADED=0

info() { printf '\033[36m[INFO]\033[0m %s\n' "$*"; }
ok() { printf '\033[32m[OK]\033[0m %s\n' "$*"; }
warn() { printf '\033[33m[WARN]\033[0m %s\n' "$*"; }
err() { printf '\033[31m[ERROR]\033[0m %s\n' "$*" >&2; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app)
      TYPORA_APP="$2"
      shift 2
      ;;
    --root)
      TYPEMARK_DIR="$2"
      shift 2
      ;;
    *)
      err "Unknown option: $1"
      echo "Usage: $0 [--app /Applications/Typora.app] [--root TypeMark-dir]"
      exit 1
      ;;
  esac
done

if [[ -z "$TYPEMARK_DIR" ]]; then
  TYPEMARK_DIR="${TYPORA_APP}/${TYPEMARK_REL}"
fi

INDEX_FILE="${TYPEMARK_DIR}/index.html"
if [[ ! -f "$INDEX_FILE" ]]; then
  err "Typora TypeMark index.html not found: $INDEX_FILE"
  exit 1
fi

if [[ ! -f "$INJECTOR" ]]; then
  err "macOS loader injector not found: $INJECTOR"
  exit 1
fi

NODE_BIN="$(command -v node || true)"
for candidate in "$NODE_BIN" /opt/homebrew/bin/node /usr/local/bin/node; do
  if [[ -n "$candidate" && -x "$candidate" ]]; then
    NODE_BIN="$candidate"
    break
  fi
done
if [[ -z "$NODE_BIN" || ! -x "$NODE_BIN" ]]; then
  err "Node.js >= 22 is required"
  exit 1
fi

NODE_VERSION="$($NODE_BIN -p 'process.versions.node' 2>/dev/null || true)"
NODE_MAJOR="${NODE_VERSION%%.*}"
if [[ ! "$NODE_MAJOR" =~ ^[0-9]+$ ]] || (( NODE_MAJOR < 22 )); then
  err "Node.js >= 22 is required; found ${NODE_VERSION:-unknown} at $NODE_BIN"
  exit 1
fi

if [[ ! -f "${SCRIPT_DIR}/plugin/macos/entry.bundle.js" ]]; then
  NPM_BIN="$(dirname "$NODE_BIN")/npm"
  if [[ ! -x "$NPM_BIN" ]]; then
    NPM_BIN="$(command -v npm || true)"
  fi
  if [[ -z "$NPM_BIN" || ! -x "$NPM_BIN" ]]; then
    err "npm is required to build the missing macOS bundle"
    exit 1
  fi
  info "macOS bundle not found; building it first"
  (cd "${SCRIPT_DIR}/develop" && "$NPM_BIN" run build:macos)
fi

cleanup_on_exit() {
  local status=$?
  if (( status != 0 && HELPER_LOADED == 1 && INSTALL_SUCCEEDED == 0 )); then
    warn "Installation failed; stopping the newly loaded helper"
    launchctl unload "$PLIST_FILE" 2>/dev/null || true
  fi
  trap - EXIT
  exit "$status"
}
trap cleanup_on_exit EXIT

preserve_setting() {
  local name="$1"
  local home_file="${CONFIG_DIR}/${name}"
  local installed_file="${INSTALL_ROOT}/plugin/global/settings/${name}"
  local source_file="${SCRIPT_DIR}/plugin/global/settings/${name}"

  if [[ ! -e "$home_file" ]]; then
    if [[ -e "$installed_file" ]]; then
      cp -p "$installed_file" "$home_file"
    elif [[ -e "$source_file" ]]; then
      cp -p "$source_file" "$home_file"
    else
      touch "$home_file"
    fi
  fi
  chmod 600 "$home_file"
}

info "Installing plugin files to: $INSTALL_ROOT"
mkdir -p "$INSTALL_ROOT" "$CONFIG_DIR"
preserve_setting "settings.user.toml"
preserve_setting "custom_plugin.user.toml"
rsync -a \
  --delete \
  --exclude='.git' \
  --exclude='.DS_Store' \
  --exclude='node_modules' \
  --exclude='*.log' \
  --exclude='/custom/plugins/***' \
  --exclude='/global/user_styles/***' \
  --exclude='/global/user_space/***' \
  "${SCRIPT_DIR}/plugin/" "${INSTALL_ROOT}/plugin/"

for relative in custom/plugins global/user_styles global/user_space; do
  mkdir -p "${INSTALL_ROOT}/plugin/${relative}"
  rsync -a --ignore-existing "${SCRIPT_DIR}/plugin/${relative}/" "${INSTALL_ROOT}/plugin/${relative}/"
done

HELPER_PORT="$($NODE_BIN -e '
  const net = require("node:net")
  const server = net.createServer()
  server.listen(0, "127.0.0.1", () => {
    console.log(server.address().port)
    server.close()
  })
')"
HELPER_TOKEN="$(openssl rand -hex 32)"
CONNECTION_FILE="${INSTALL_ROOT}/plugin/macos/helper/connection.json"
mkdir -p "$(dirname "$CONNECTION_FILE")"
cat > "$CONNECTION_FILE" <<EOF
{
  "port": ${HELPER_PORT},
  "token": "${HELPER_TOKEN}",
  "pid": null,
  "startedAt": null
}
EOF
chmod 600 "$CONNECTION_FILE"

CONNECTION_SCRIPT="${INSTALL_ROOT}/plugin/macos/helper/connection.js"
cat > "$CONNECTION_SCRIPT" <<EOF
;globalThis.__TP_MACOS_CONNECTION__ = {
  port: ${HELPER_PORT},
  token: "${HELPER_TOKEN}",
  pluginRoot: "${INSTALL_ROOT}"
};
EOF
chmod 600 "$CONNECTION_SCRIPT"

PLIST_DIR="${HOME}/Library/LaunchAgents"
PLIST_FILE="${PLIST_DIR}/${HELPER_LABEL}.plist"
mkdir -p "$PLIST_DIR"
cat > "$PLIST_FILE" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${HELPER_LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${NODE_BIN}</string>
    <string>${INSTALL_ROOT}/plugin/macos/helper/server.js</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>TYPORA_PLUGIN_ROOT</key>
    <string>${INSTALL_ROOT}</string>
    <key>TYPORA_TYPEMARK_ROOT</key>
    <string>${TYPEMARK_DIR}</string>
    <key>TYPORA_HELPER_PORT</key>
    <string>${HELPER_PORT}</string>
    <key>TYPORA_HELPER_TOKEN</key>
    <string>${HELPER_TOKEN}</string>
    <key>TYPORA_HELPER_CONNECTION_FILE</key>
    <string>${CONNECTION_FILE}</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${CONFIG_DIR}/helper-stdout.log</string>
  <key>StandardErrorPath</key>
  <string>${CONFIG_DIR}/helper-stderr.log</string>
  <key>WorkingDirectory</key>
  <string>${INSTALL_ROOT}</string>
</dict>
</plist>
EOF

info "Loading helper LaunchAgent"
launchctl unload "$PLIST_FILE" 2>/dev/null || true
launchctl load "$PLIST_FILE"
HELPER_LOADED=1

info "Waiting for helper health check"
HELPER_READY=0
for _ in {1..50}; do
  HEALTH_RESPONSE="$(curl -fsS --max-time 1 \
    -H 'Content-Type: application/json' \
    -H "Authorization: Bearer ${HELPER_TOKEN}" \
    --data '{"jsonrpc":"2.0","id":1,"method":"health","params":{}}' \
    "http://127.0.0.1:${HELPER_PORT}/rpc" 2>/dev/null || true)"
  if [[ "$HEALTH_RESPONSE" == *'"ok":true'* ]]; then
    HELPER_READY=1
    break
  fi
  sleep 0.1
done
if (( HELPER_READY == 0 )); then
  err "Typora Plugin helper did not become ready; inspect ${CONFIG_DIR}/helper-stderr.log"
  exit 1
fi

TYPEMARK_LINK="${TYPEMARK_DIR}/typora-plugin-macos"
if [[ -e "$TYPEMARK_LINK" && ! -L "$TYPEMARK_LINK" ]]; then
  err "Cannot create Typora plugin symlink because path already exists: $TYPEMARK_LINK"
  exit 1
fi
ln -sfn "${INSTALL_ROOT}/plugin/macos" "$TYPEMARK_LINK"
LOADER_FILE="${TYPEMARK_LINK}/loader.js"

info "Injecting loader into Typora index.html"
INJECTION_TARGETS=("$INDEX_FILE")
CONTENT_FILE="${TYPEMARK_DIR}/html/content.html"
if [[ -f "$CONTENT_FILE" ]]; then
  INJECTION_TARGETS+=("$CONTENT_FILE")
fi

"$NODE_BIN" "$INJECTOR" install --loader "$LOADER_FILE" "${INJECTION_TARGETS[@]}"

INSTALL_SUCCEEDED=1
ok "macOS Typora Plugin installed"
echo "Plugin root: $INSTALL_ROOT"
echo "Helper:      127.0.0.1:${HELPER_PORT}"
echo "Logs:        ${CONFIG_DIR}/helper-stderr.log"
