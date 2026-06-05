#!/usr/bin/env bash
set -o nounset
set -o errexit
set -o pipefail

readonly SCRIPT_VERSION="v1.0.0"
readonly EXIT_MISSING_ENV_VAR=10
readonly EXIT_DIR_NOT_FOUND=41
readonly EXIT_DIR_CREATION_FAILED=42
readonly EXIT_UNSUPPORTED_ACTION=21
readonly EXIT_DECRYPT_FAILED=51
readonly EXIT_FILE_CREATION_FAILED=52
readonly EXIT_INVALID_UNIT_COUNT=61

log() {
  local level="$1"
  local function_name="$2"
  shift 2
  local timestamp
  timestamp="$(date +"%Y-%m-%d %T %N")"
  echo "[${timestamp}] ${level}| (${SCRIPT_VERSION})[${function_name}]: $* ;"
}

die() {
  local exit_code="$1"
  local function_name="$2"
  shift 2
  log "ERR " "$function_name" "$*"
  exit "$exit_code"
}

require_env() {
  local name="$1"
  local function_name="$2"
  [[ -n "${!name:-}" ]] || die "$EXIT_MISSING_ENV_VAR" "$function_name" "${name} environment variable not set"
}

decrypt_secret() {
  local function_name="decrypt_secret"
  local secret_key="$1"

  require_env SECRET_MOUNT "$function_name"
  require_env AES_SECRET_KEY "$function_name"
  [[ -d "${SECRET_MOUNT}" ]] || die "$EXIT_DIR_NOT_FOUND" "$function_name" "secret mount ${SECRET_MOUNT} not found"

  local secret_file="${SECRET_MOUNT}/${secret_key}"
  [[ -f "${secret_file}" ]] || die "$EXIT_DIR_NOT_FOUND" "$function_name" "secret file ${secret_file} not found"

  local enc_key
  enc_key="$(echo -n "${AES_SECRET_KEY}" | od -t x1 -An -v | tr -d ' \n')"
  local enc_iv
  enc_iv="$(head -c 16 "${secret_file}" | od -t x1 -An -v | tr -d ' \n')"
  [[ -n "${enc_iv}" ]] || die "$EXIT_DECRYPT_FAILED" "$function_name" "secret ${secret_key} IV is empty"

  tail -c +17 "${secret_file}" | openssl enc -d -aes-256-ctr -iv "${enc_iv}" -K "${enc_key}" 2>/dev/null || {
    die "$EXIT_DECRYPT_FAILED" "$function_name" "failed to decrypt secret ${secret_key}"
  }
}

admin_password() {
  local password_key="${CLICKHOUSE_ADMIN_PASSWORD_KEY:-CLICKHOUSE_ADMIN_PASSWORD}"
  decrypt_secret "$password_key"
}

xml_escape() {
  local value="$1"
  value="${value//&/&amp;}"
  value="${value//</&lt;}"
  value="${value//>/&gt;}"
  printf "%s" "$value"
}

write_client_config() {
  local function_name="write_client_config"
  local config_file="$1"
  local admin_user="$2"
  local password="$3"
  local tcp_port="${CLICKHOUSE_TCP_PORT:-9000}"

  umask 077
  {
    printf "<config>\n"
    printf "  <host>127.0.0.1</host>\n"
    printf "  <port>%s</port>\n" "$(xml_escape "$tcp_port")"
    printf "  <user>%s</user>\n" "$(xml_escape "$admin_user")"
    printf "  <password>%s</password>\n" "$(xml_escape "$password")"
    printf "</config>\n"
  } >"$config_file" || {
    die "$EXIT_FILE_CREATION_FAILED" "$function_name" "failed to write temporary clickhouse-client config"
  }
}

initialize() {
  local function_name="initialize"
  require_env CLICKHOUSE_DATA_DIR "$function_name"
  require_env CLICKHOUSE_CONF_DIR "$function_name"
  require_env UNIT_COUNT "$function_name"
  case "$UNIT_COUNT" in
    ''|0|*[!0-9]*) die "$EXIT_INVALID_UNIT_COUNT" "$function_name" "ClickHouse UNIT_COUNT must be a positive integer, got ${UNIT_COUNT}" ;;
  esac
  mkdir -p \
    "$CLICKHOUSE_DATA_DIR" \
    "$CLICKHOUSE_CONF_DIR" \
    "$CLICKHOUSE_DATA_DIR/tmp" \
    "$CLICKHOUSE_DATA_DIR/user_files" \
    "$CLICKHOUSE_DATA_DIR/format_schemas" \
    "$CLICKHOUSE_DATA_DIR/backups" || {
    die "$EXIT_DIR_CREATION_FAILED" "$function_name" "failed to create ClickHouse directories"
  }
  log "INFO" "$function_name" "ClickHouse initialization complete"
}

health() {
  local admin_user="${CLICKHOUSE_ADMIN_USER:-admin}"
  local password
  local client_config
  local rc=0
  password="$(admin_password)"
  client_config="$(mktemp /tmp/clickhouse-client.XXXXXX.xml)" || {
    die "$EXIT_FILE_CREATION_FAILED" health "failed to create temporary clickhouse-client config"
  }
  write_client_config "$client_config" "$admin_user" "$password"
  clickhouse-client --config-file "$client_config" --query "SELECT 1" >/dev/null || rc=$?
  rm -f "$client_config"
  return "$rc"
}

login() {
  local admin_user="${CLICKHOUSE_ADMIN_USER:-admin}"
  local password
  local client_config
  local rc=0
  password="$(admin_password)"
  client_config="$(mktemp /tmp/clickhouse-client.XXXXXX.xml)" || {
    die "$EXIT_FILE_CREATION_FAILED" login "failed to create temporary clickhouse-client config"
  }
  write_client_config "$client_config" "$admin_user" "$password"
  clickhouse-client --config-file "$client_config" "$@" || rc=$?
  rm -f "$client_config"
  return "$rc"
}

main() {
  local action="${1:-}"
  case "$action" in
    initialize) initialize ;;
    health) health ;;
    login) shift; login "$@" ;;
    *) die "$EXIT_UNSUPPORTED_ACTION" main "service action(${action}) nonsupport" ;;
  esac
}

main "$@"
