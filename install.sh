#!/usr/bin/env bash
# ==============================================================================
# iiab-ticketscad installer
# Out-of-tree extension installer for Internet-in-a-Box (IIAB)
# Installs Tickets CAD alongside NGINX, PHP-FPM, and MariaDB
# ==============================================================================

set -euo pipefail

# ANSI color codes for terminal logging
COLOR_GREEN="\033[1;32m"
COLOR_YELLOW="\033[1;33m"
COLOR_RED="\033[1;31m"
COLOR_BLUE="\033[1;34m"
COLOR_RESET="\033[0m"

log_info() {
    printf "${COLOR_BLUE}[INFO]${COLOR_RESET} %s\n" "$*"
}

log_ok() {
    printf "${COLOR_GREEN}[OK]${COLOR_RESET} %s\n" "$*"
}

log_warn() {
    printf "${COLOR_YELLOW}[WARN]${COLOR_RESET} %s\n" "$*"
}

log_error() {
    printf "${COLOR_RED}[ERROR]${COLOR_RESET} %s\n" "$*" >&2
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_ROLE="${SCRIPT_DIR}/roles/ticketscad"
IIAB_BASE="/opt/iiab/iiab"
RUNROLE_BIN="${IIAB_BASE}/runrole"
TARGET_ROLE="${IIAB_BASE}/roles/ticketscad"
LOCAL_VARS="/etc/iiab/local_vars.yml"
GIT_DIR="${IIAB_BASE}/.git"
EXCLUDE_FILE="${GIT_DIR}/info/exclude"

log_info "Starting iiab-ticketscad extension installer..."

# ------------------------------------------------------------------------------
# 1. Verification of IIAB environment prerequisites
# ------------------------------------------------------------------------------
if [[ ! -f "${RUNROLE_BIN}" ]]; then
    log_error "IIAB runrole script not found at: ${RUNROLE_BIN}"
    log_error "Internet-in-a-Box (IIAB) must be installed on this host before deploying Tickets CAD."
    exit 1
fi

if [[ ! -f "${LOCAL_VARS}" ]]; then
    log_error "IIAB local configuration not found at: ${LOCAL_VARS}"
    log_error "Please run IIAB initialization to generate /etc/iiab/local_vars.yml first."
    exit 1
fi

if [[ ! -d "${SOURCE_ROLE}" ]]; then
    log_error "Source role directory not found at: ${SOURCE_ROLE}"
    exit 1
fi

log_ok "IIAB environment verified (/opt/iiab/iiab/runrole and /etc/iiab/local_vars.yml present)."

# ------------------------------------------------------------------------------
# 2. Link role into IIAB without modifying upstream tracked files
# ------------------------------------------------------------------------------
log_info "Integrating 'ticketscad' role into IIAB roles directory..."
sudo mkdir -p "${IIAB_BASE}/roles"
sudo ln -sfn "${SOURCE_ROLE}" "${TARGET_ROLE}"
log_ok "Role linked: ${SOURCE_ROLE} -> ${TARGET_ROLE}"

# Protect upstream IIAB git worktree from being dirtied
if [[ -d "${GIT_DIR}" ]]; then
    log_info "Adding 'roles/ticketscad' to ${EXCLUDE_FILE}..."
    sudo mkdir -p "${GIT_DIR}/info"
    sudo touch "${EXCLUDE_FILE}"
    if ! sudo grep -qxF "roles/ticketscad" "${EXCLUDE_FILE}"; then
        echo "roles/ticketscad" | sudo tee -a "${EXCLUDE_FILE}" >/dev/null
    fi
    log_ok "Upstream IIAB git tree protected ('git status' and 'git pull' remain clean)."
fi

# ------------------------------------------------------------------------------
# 3. Idempotently configure /etc/iiab/local_vars.yml
# ------------------------------------------------------------------------------
log_info "Configuring ${LOCAL_VARS}..."

if sudo grep -qE '^[[:space:]]*ticketscad_install:' "${LOCAL_VARS}"; then
    sudo sed -i -E 's/^[[:space:]]*ticketscad_install:.*/ticketscad_install: True/' "${LOCAL_VARS}"
    log_info "Updated 'ticketscad_install: True' in ${LOCAL_VARS}"
else
    echo "ticketscad_install: True" | sudo tee -a "${LOCAL_VARS}" >/dev/null
    log_info "Appended 'ticketscad_install: True' to ${LOCAL_VARS}"
fi

if sudo grep -qE '^[[:space:]]*ticketscad_enabled:' "${LOCAL_VARS}"; then
    sudo sed -i -E 's/^[[:space:]]*ticketscad_enabled:.*/ticketscad_enabled: True/' "${LOCAL_VARS}"
    log_info "Updated 'ticketscad_enabled: True' in ${LOCAL_VARS}"
else
    echo "ticketscad_enabled: True" | sudo tee -a "${LOCAL_VARS}" >/dev/null
    log_info "Appended 'ticketscad_enabled: True' to ${LOCAL_VARS}"
fi
log_ok "Local variables configured for Tickets CAD."

# ------------------------------------------------------------------------------
# 4. Execute IIAB runrole
# ------------------------------------------------------------------------------
log_info "Running: cd ${IIAB_BASE} && sudo ./runrole ticketscad $*"
cd "${IIAB_BASE}"
sudo ./runrole ticketscad "$@"

log_ok "Tickets CAD deployment completed successfully!"
log_info "You can access Tickets CAD at http://box/cad/ (or http://<your-iiab-ip>/cad/)."
