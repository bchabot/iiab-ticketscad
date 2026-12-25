#!/usr/bin/env bash
# ==============================================================================
# iiab-ticketscad uninstaller
# Removes the Tickets CAD role, application files, database, and configuration.
# ==============================================================================

set -euo pipefail

COLOR_GREEN="\033[1;32m"
COLOR_YELLOW="\033[1;33m"
COLOR_RED="\033[1;31m"
COLOR_BLUE="\033[1;34m"
COLOR_RESET="\033[0m"

log_info() { printf "${COLOR_BLUE}[INFO]${COLOR_RESET} %s\n" "$*"; }
log_ok() { printf "${COLOR_GREEN}[OK]${COLOR_RESET} %s\n" "$*"; }
log_warn() { printf "${COLOR_YELLOW}[WARN]${COLOR_RESET} %s\n" "$*"; }
log_error() { printf "${COLOR_RED}[ERROR]${COLOR_RESET} %s\n" "$*" >&2; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IIAB_BASE="/opt/iiab/iiab"
TARGET_ROLE="${IIAB_BASE}/roles/ticketscad"
LOCAL_VARS="/etc/iiab/local_vars.yml"
DOC_ROOT="/library/www/html"
STATE_FILE="/etc/iiab/iiab_state.yml"
INI_FILE="/etc/iiab/iiab.ini"
NGINX_CONF="/etc/nginx/conf.d/ticketscad-nginx.conf"

ASSUME_YES=false
KEEP_DATA=false

usage() {
    cat <<'EOF'
Usage: sudo ./uninstall.sh [options]

Options:
  --yes, -y       Remove Tickets CAD without an interactive confirmation
  --keep-data     Preserve the application directory, database, and credentials
  --help, -h      Show this help

By default, uninstall.sh removes the role, web endpoint, systemd units,
local configuration entries, runtime directories, database, and credentials.
EOF
}

while (($#)); do
    case "$1" in
        --yes|-y)
            ASSUME_YES=true
            ;;
        --keep-data)
            KEEP_DATA=true
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            usage >&2
            exit 2
            ;;
    esac
    shift
done

if [[ $EUID -ne 0 ]] && ! command -v sudo >/dev/null 2>&1; then
    log_error "This script must be run as root or by a user with sudo."
    exit 1
fi

run_privileged() {
    if [[ $EUID -eq 0 ]]; then
        "$@"
    else
        sudo "$@"
    fi
}

yaml_scalar() {
    local key="$1"
    local default="$2"
    local value=""

    if [[ -f "$LOCAL_VARS" ]]; then
        value="$(run_privileged grep -m1 -E "^[[:space:]]*${key}[[:space:]]*:" "$LOCAL_VARS" 2>/dev/null |
            sed -E 's/^[^:]*:[[:space:]]*//' |
            sed -E 's/[[:space:]]+#.*$//' |
            sed -E 's/^["'\''"]//; s/["'\''"]$//' |
            tr -d '\r' || true)"
    fi

    printf '%s' "${value:-$default}"
}

INSTALL_DIR="$(yaml_scalar ticketscad_install_dir /opt/iiab/ticketscad)"
WEB_PATH="$(yaml_scalar ticketscad_web_path /cad)"
DB_NAME="$(yaml_scalar ticketscad_db_name ticketscad)"
DB_USER="$(yaml_scalar ticketscad_db_user ticketscad)"
DB_SOCKET="$(yaml_scalar ticketscad_db_socket /run/mysqld/mysqld.sock)"

case "$INSTALL_DIR" in
    *".."*) log_error "Refusing to remove ticketscad_install_dir containing '..': $INSTALL_DIR"; exit 1 ;;
    /opt/iiab/*) ;;
    *)
        log_error "Refusing to remove ticketscad_install_dir outside /opt/iiab: $INSTALL_DIR"
        exit 1
        ;;
esac
if [[ "$WEB_PATH" != /* ]] || [[ "$WEB_PATH" == *"/../"* ]] || [[ "$WEB_PATH" == */.. ]]; then
    log_error "Refusing to remove an invalid ticketscad_web_path: $WEB_PATH"
    exit 1
fi
if command -v readlink >/dev/null 2>&1; then
    RESOLVED_INSTALL_DIR="$(readlink -m -- "$INSTALL_DIR")"
else
    log_error "readlink is required to validate removal paths safely."
    exit 1
fi
if [[ -L "$INSTALL_DIR" ]]; then
    log_error "Refusing to remove Tickets CAD installation symlink: $INSTALL_DIR"
    exit 1
fi
if [[ "$RESOLVED_INSTALL_DIR" == "/opt/iiab" ]] || [[ "$RESOLVED_INSTALL_DIR" != /opt/iiab/* ]]; then
    log_error "Refusing to remove unsafe Tickets CAD installation directory: $INSTALL_DIR"
    exit 1
fi
WEB_DIR="${DOC_ROOT%/}${WEB_PATH}"
if [[ "$WEB_DIR" != "${DOC_ROOT}"/* ]]; then
    log_error "Refusing to remove unsafe Tickets CAD web directory: $WEB_DIR"
    exit 1
fi
if [[ ! "$DB_NAME" =~ ^[A-Za-z0-9_]+$ ]] || [[ ! "$DB_USER" =~ ^[A-Za-z0-9_]+$ ]]; then
    log_error "Database name and user must contain only letters, digits, and underscores."
    exit 1
fi

if [[ "$ASSUME_YES" != true ]]; then
    log_warn "This will remove Tickets CAD"
    if [[ "$KEEP_DATA" == true ]]; then
        log_warn "  Application data and database will be kept."
    else
        log_warn "  The application directory, database, credentials, and runtime files will be deleted."
    fi
    read -r -p "Continue? [y/N] " response
    case "$response" in
        y|Y|yes|YES) ;;
        *) log_info "Uninstallation cancelled."; exit 0 ;;
    esac
fi

log_info "Stopping Tickets CAD services..."
run_privileged systemctl disable --now ticketscad-jobs.timer 2>/dev/null || true
run_privileged rm -f /etc/systemd/system/ticketscad-jobs.service \
    /etc/systemd/system/ticketscad-jobs.timer
run_privileged systemctl daemon-reload 2>/dev/null || true
log_ok "Systemd units removed."

log_info "Removing NGINX and IIAB web integration..."
run_privileged rm -f "$NGINX_CONF"
run_privileged rm -f "$WEB_DIR"
if command -v systemctl >/dev/null 2>&1; then
    run_privileged systemctl reload nginx 2>/dev/null || true
fi
log_ok "Web endpoint removed."

log_info "Removing Tickets CAD role integration..."
run_privileged rm -f "$TARGET_ROLE"
if [[ -f "${IIAB_BASE}/.git/info/exclude" ]]; then
    run_privileged sed -i '\|^roles/ticketscad$|d' "${IIAB_BASE}/.git/info/exclude"
fi

if [[ -f "$LOCAL_VARS" ]]; then
    run_privileged sed -i -E '/^[[:space:]]*ticketscad_[A-Za-z0-9_]+[[:space:]]*:/d' "$LOCAL_VARS"
fi
if [[ -f "$STATE_FILE" ]]; then
    run_privileged sed -i -E '/^ticketscad_[A-Za-z0-9_]+[[:space:]]*:/d' "$STATE_FILE"
fi
if [[ -f "$INI_FILE" ]]; then
    ini_tmp="$(mktemp)"
    run_privileged awk '
        /^\[ticketscad\][[:space:]]*$/ { skip = 1; next }
        /^\[[^]]+\][[:space:]]*$/ { skip = 0 }
        !skip { print }
    ' "$INI_FILE" > "$ini_tmp"
    run_privileged install -o root -g root -m 0644 "$ini_tmp" "$INI_FILE"
    rm -f "$ini_tmp"
fi
log_ok "Role symlink and IIAB configuration removed."

if [[ "$KEEP_DATA" != true ]]; then
    log_info "Removing Tickets CAD application data..."
    run_privileged rm -rf "$INSTALL_DIR"
    # Remove only empty role-created storage directories. This avoids deleting
    # unrelated IIAB or application data that may share these locations.
    run_privileged rmdir \
        "/opt/iiab/backups" \
        "/opt/iiab/keys" \
        "/opt/iiab/tile-cache" \
        "/opt/iiab/geocode-cache" \
        "/opt/iiab/zello-audio" 2>/dev/null || true
    run_privileged rm -f \
        "/etc/iiab/ticketscad_db_password" \
        "/etc/iiab/ticketscad_admin_password"
    log_ok "Application files and credentials removed."

    log_info "Dropping Tickets CAD MariaDB database and accounts..."
    if command -v mariadb >/dev/null 2>&1; then
        if [[ -S "$DB_SOCKET" ]] || mariadb --protocol=socket --socket="$DB_SOCKET" -u root -e "SELECT 1" >/dev/null 2>&1; then
            if ! run_privileged mariadb --protocol=socket --socket="$DB_SOCKET" -u root -e \
                "DROP DATABASE IF EXISTS \`$DB_NAME\`; \
                 DROP USER IF EXISTS '$DB_USER'@'localhost'; \
                 DROP USER IF EXISTS '$DB_USER'@'127.0.0.1';"; then
                log_warn "MariaDB cleanup could not complete; remove database '$DB_NAME' and user '$DB_USER' manually."
            fi
        else
            log_warn "MariaDB is unavailable; database '$DB_NAME' and user '$DB_USER' were not removed."
        fi
    else
        log_warn "mariadb client is unavailable; database '$DB_NAME' and user '$DB_USER' were not removed."
    fi
else
    log_warn "Keeping application directory, database, and credentials as requested."
fi

log_ok "Tickets CAD uninstallation complete."
