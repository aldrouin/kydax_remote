#!/usr/bin/with-contenv bashio
# Render frpc.toml from the add-on options and run frpc. When portal_url is
# set, poll for a rotated venue token and restart frpc with the new value.
set -e

SERVER_ADDR=$(bashio::config 'server_addr')
SERVER_PORT=$(bashio::config 'server_port')
USER=$(bashio::config 'user')
TOKEN=$(bashio::config 'token')
SUBDOMAIN=$(bashio::config 'subdomain')
LOCAL_HOST=$(bashio::config 'local_host')
LOCAL_PORT=$(bashio::config 'local_port')
USE_WSS=$(bashio::config 'use_wss')
PORTAL_URL=$(bashio::config 'portal_url')

if bashio::var.is_empty "${SERVER_ADDR}" || bashio::var.is_empty "${TOKEN}" \
   || bashio::var.is_empty "${SUBDOMAIN}" || bashio::var.is_empty "${USER}"; then
  bashio::exit.nok "server_addr, user, token and subdomain are required — copy them from the portal."
fi

TOKEN_FILE=/data/kydax-token
if [ -s "${TOKEN_FILE}" ]; then
  TOKEN=$(tr -d '\r\n' < "${TOKEN_FILE}")
else
  umask 077
  printf '%s\n' "${TOKEN}" > "${TOKEN_FILE}"
fi

valid_token() {
  printf '%s' "$1" | grep -Eq '^[A-Za-z0-9_-]+$'
}

valid_host() {
  printf '%s' "$1" | grep -Eq '^[A-Za-z0-9.-]+$'
}

if ! valid_token "${TOKEN}" || ! valid_token "${USER}" || ! valid_host "${SERVER_ADDR}" \
   || ! valid_host "${SUBDOMAIN}" || ! valid_host "${LOCAL_HOST}"; then
  bashio::exit.nok "server_addr, user, token, subdomain or local_host contains invalid characters."
fi

write_config() {
  CONFIG=/tmp/frpc.toml
  umask 077
  {
    echo "serverAddr = \"${SERVER_ADDR}\""
    echo "serverPort = ${SERVER_PORT}"
    echo "user = \"${USER}\""
    echo "metadatas.token = \"${TOKEN}\""
    echo "loginFailExit = false"
    echo "transport.tls.enable = true"
    if bashio::var.true "${USE_WSS}"; then
      echo "transport.protocol = \"wss\""
    fi
    echo ""
    echo "[[proxies]]"
    echo "name = \"ha\""
    echo "type = \"http\""
    echo "subdomain = \"${SUBDOMAIN}\""
    echo "localIP = \"${LOCAL_HOST}\""
    echo "localPort = ${LOCAL_PORT}"
  } > "${CONFIG}"
}

# shellcheck source=/dev/null
. /rotate.sh

bashio::log.info "Kydax Tunnel: connecting to ${SERVER_ADDR}:${SERVER_PORT} as ${SUBDOMAIN}"

if bashio::var.is_empty "${PORTAL_URL}"; then
  write_config
  exec frpc -c "${CONFIG}"
fi

while true; do
  write_config
  frpc -c "${CONFIG}" &
  FRPC_PID=$!
  while kill -0 "${FRPC_PID}" 2>/dev/null; do
    sleep 60
    NEW_TOKEN=$(rotate_token_if_needed "${PORTAL_URL}" "${USER}" "${TOKEN}" "${TOKEN_FILE}" || true)
    if [ -n "${NEW_TOKEN}" ] && [ "${NEW_TOKEN}" != "${TOKEN}" ]; then
      bashio::log.info "Kydax Tunnel: venue token rotated, reconnecting"
      TOKEN="${NEW_TOKEN}"
      kill "${FRPC_PID}" 2>/dev/null || true
      wait "${FRPC_PID}" 2>/dev/null || true
      break
    fi
  done
  wait "${FRPC_PID}" 2>/dev/null || true
  sleep 2
done
