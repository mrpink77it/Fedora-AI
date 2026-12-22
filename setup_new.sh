#!/usr/bin/env bash
# ==============================================================================
# fedora-ai-stack.sh  v2.2.1-clean
# Gestione e provisioning di servizi AI su Fedora (Unsloth, OpenCode,
# Claude Code, Qdrant, SurrealDB, Tika, SearXNG, Dify, Forge, Dashboard, KB)
# ==============================================================================
set -euo pipefail

SCRIPT_VERSION="2.2.1-clean"
CONFIG_DIR="/etc/fedora-ai-stack"
STATE_CONF="${CONFIG_DIR}/stack.conf"
SECRETS_CONF="${CONFIG_DIR}/secrets.env"
CRED_FILE="${CONFIG_DIR}/CREDENZIALI.md"
COMMON_ENV="/opt/ai-shared/ai-common.env"
LOG_DIR="/var/log/fedora-ai-stack"

if [[ "${EUID}" -eq 0 ]]; then
    mkdir -p "$CONFIG_DIR" "$LOG_DIR"
fi

AI_USER="${AI_USER:-aiuser}"
AI_GROUP="${AI_GROUP:-aigroup}"
LAN_SUBNET="${LAN_SUBNET:-192.168.1.0/24}"
HOST_IP_BIND="${HOST_IP_BIND:-0.0.0.0}"

OLO_REPO="${OLO_REPO:-https://github.com/benmyles/olo.git}"
OLO_DIR="${OLO_DIR:-/opt/olo-desktop}"
OLO_TARGET_USER="${OLO_TARGET_USER:-${SUDO_USER:-$USER}}"
OLO_USER_SERVICES="${OLO_USER_SERVICES:-olo-session.service}"
OLO_ENABLE_LINGER="${OLO_ENABLE_LINGER:-1}"

DASHBOARD_DIR="${DASHBOARD_DIR:-/opt/ai-dashboard}"
DASHBOARD_PORT="${DASHBOARD_PORT:-9001}"
DASHBOARD_BIND="${DASHBOARD_BIND:-0.0.0.0}"

UNSLOTH_REPO="${UNSLOTH_REPO:-https://github.com/unslothai/unsloth.git}"
UNSLOTH_DIR="${UNSLOTH_DIR:-/opt/unsloth}"
UNSLOTH_PORT="${UNSLOTH_PORT:-8888}"
UNSLOTH_API_TOKEN="${UNSLOTH_API_TOKEN:-}"

OPENCODE_CONFIG_DIR="${OPENCODE_CONFIG_DIR:-/opt/ai-shared/opencode}"
OPENCODE_ZEN_API_KEY="${OPENCODE_ZEN_API_KEY:-}"
OPENCODE_ZEN_MODEL="${OPENCODE_ZEN_MODEL:-big-pickle}"
OPENCODE_DEFAULT_CONTEXT="${OPENCODE_DEFAULT_CONTEXT:-32768}"
OPENCODE_DEFAULT_OUTPUT="${OPENCODE_DEFAULT_OUTPUT:-8192}"

TIKA_VERSION="${TIKA_VERSION:-3.3.2}"
TIKA_DIR="${TIKA_DIR:-/opt/tika}"
TIKA_STATE_DIR="${TIKA_STATE_DIR:-/var/lib/tika}"
TIKA_PORT="${TIKA_PORT:-9998}"
TIKA_BIND="${TIKA_BIND:-127.0.0.1}"

CLAUDE_NODE_VER="${CLAUDE_NODE_VER:-v22.24.0}"
CLAUDE_PREFIX="${CLAUDE_PREFIX:-/opt/claude-global}"
CLAUDE_BASE_URL="${CLAUDE_BASE_URL:-}"
CLAUDE_MODEL="${CLAUDE_MODEL:-}"
CLAUDE_MAX_CONTEXT="${CLAUDE_MAX_CONTEXT:-32768}"
CLAUDE_MAX_OUTPUT="${CLAUDE_MAX_OUTPUT:-4096}"

QDRANT_DIR="${QDRANT_DIR:-/opt/qdrant}"
QDRANT_HTTP_PORT="${QDRANT_HTTP_PORT:-6333}"
QDRANT_GRPC_PORT="${QDRANT_GRPC_PORT:-6334}"
QDRANT_KB_COLLECTION="${QDRANT_KB_COLLECTION:-kb_chunks}"
QDRANT_KB_VECTOR_SIZE="${QDRANT_KB_VECTOR_SIZE:-1024}"

SEARXNG_DIR="${SEARXNG_DIR:-/usr/local/searxng}"
SEARXNG_CONF_DIR="${SEARXNG_CONF_DIR:-/etc/searxng}"
SEARXNG_PORT="${SEARXNG_PORT:-8889}"
SEARXNG_BIND="${SEARXNG_BIND:-127.0.0.1}"

SURREAL_DIR="${SURREAL_DIR:-/opt/surrealdb}"
SURREAL_PORT="${SURREAL_PORT:-8000}"
SURREAL_USER="${SURREAL_USER:-stack}"
KB_NS="${KB_NS:-ai_stack}"
KB_DB="${KB_DB:-knowledge}"

DIFY_DIR="${DIFY_DIR:-/opt/dify}"
DIFY_PORT="${DIFY_PORT:-9111}"
DIFY_ADMIN_EMAIL="${DIFY_ADMIN_EMAIL:-admin@ai-stack.local}"

FORGE_DIR="${FORGE_DIR:-/opt/sd-forge}"
FORGE_PORT="${FORGE_PORT:-7860}"

KB_DIR="${KB_DIR:-/opt/ai-shared/knowledge}"
PROJECT_ROOT="${PROJECT_ROOT:-/opt/ai-shared/project}"

PURGE_DATA=0
TARGET_PROG="all"
ACTION=""
PROJECT_NAME=""

PROGRAMS=(dashboard olo unsloth opencode claude tika qdrant searxng surrealdb dify forge kb)

log_info()  { echo -e "\033[36m[INFO]\033[0m $*"; }
log_ok()    { echo -e "\033[32m[OK]\033[0m $*"; }
log_warn()  { echo -e "\033[33m[WARN]\033[0m $*" >&2; }
log_err()   { echo -e "\033[31m[ERR]\033[0m $*" >&2; }

require_root() {
    if [[ "${EUID}" -ne 0 ]]; then
        log_err "Esegui questo script come root o con sudo."
        exit 1
    fi
    mkdir -p "$CONFIG_DIR" "$LOG_DIR"
}

gen_secret() {
    local n="${1:-24}"
    if command -v openssl >/dev/null 2>&1; then
        openssl rand -hex "$n"
    else
        tr -dc 'a-f0-9' < /dev/urandom | head -c "$((n * 2))" || true
        echo
    fi
}

ensure_secrets() {
    mkdir -p "$CONFIG_DIR"
    touch "$SECRETS_CONF"
    chmod 600 "$SECRETS_CONF"
    local changed=0
    grep -qE '^UNSLOTH_PASS='        "$SECRETS_CONF" || { echo "UNSLOTH_PASS=\"$(gen_secret 16)\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^SURREAL_PASS='        "$SECRETS_CONF" || { echo "SURREAL_PASS=\"$(gen_secret 16)\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^SURREAL_USER='        "$SECRETS_CONF" || { echo "SURREAL_USER=\"${SURREAL_USER}\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^DIFY_SECRET_KEY='     "$SECRETS_CONF" || { echo "DIFY_SECRET_KEY=\"$(gen_secret 32)\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^DIFY_ADMIN_PASS='     "$SECRETS_CONF" || { echo "DIFY_ADMIN_PASS=\"$(gen_secret 12)\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^DIFY_ADMIN_EMAIL='    "$SECRETS_CONF" || { echo "DIFY_ADMIN_EMAIL=\"${DIFY_ADMIN_EMAIL}\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^CLAUDE_AUTH_TOKEN='    "$SECRETS_CONF" || { echo "CLAUDE_AUTH_TOKEN=\"sk-local-$(gen_secret 16)\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^SEARXNG_SECRET_KEY='   "$SECRETS_CONF" || { echo "SEARXNG_SECRET_KEY=\"$(gen_secret 32)\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^OPENCODE_ZEN_API_KEY=' "$SECRETS_CONF" || { echo "OPENCODE_ZEN_API_KEY=\"${OPENCODE_ZEN_API_KEY}\"" >> "$SECRETS_CONF"; changed=1; }
    chmod 600 "$SECRETS_CONF"
    # shellcheck disable=SC1090
    source "$SECRETS_CONF"
    [[ "$changed" -eq 1 ]] && log_ok "Segreti verificati/generati in ${SECRETS_CONF} (chmod 600)."
    return 0
}

write_credentials_file() {
    cat > "$CRED_FILE" <<EOF
# Credenziali Fedora AI Stack v${SCRIPT_VERSION}
> FILE GENERATO AUTOMATICAMENTE - accesso limitato a root (chmod 600).

| Componente | Utente | Password/Token |
|---|---|---|
| Unsloth Studio | (web) | ${UNSLOTH_PASS:-} |
| SurrealDB | ${SURREAL_USER} | ${SURREAL_PASS:-} |
| Dify console | ${DIFY_ADMIN_EMAIL} | ${DIFY_ADMIN_PASS:-} |
| Claude Code token | - | ${CLAUDE_AUTH_TOKEN:-} |
| OpenCode Zen key | - | ${OPENCODE_ZEN_API_KEY:-} |
| SearXNG secret_key | - | ${SEARXNG_SECRET_KEY:-} |
| Dify SECRET_KEY (app) | - | ${DIFY_SECRET_KEY:-} |

Endpoint (vedi anche ${COMMON_ENV}):
- Unsloth Studio: http://127.0.0.1:${UNSLOTH_PORT}
- Tika:           http://127.0.0.1:${TIKA_PORT}
- Qdrant:         http://127.0.0.1:${QDRANT_HTTP_PORT}
- SurrealDB:      http://127.0.0.1:${SURREAL_PORT}
- SearXNG:        http://127.0.0.1:${SEARXNG_PORT}
- Dify:           http://127.0.0.1:${DIFY_PORT}
- Forge:          http://127.0.0.1:${FORGE_PORT}
- Dashboard:      http://127.0.0.1:${DASHBOARD_PORT}
EOF
    chmod 600 "$CRED_FILE"
}

save_config() {
    cat > "$STATE_CONF" <<EOF
AI_USER="${AI_USER}"
AI_GROUP="${AI_GROUP}"
LAN_SUBNET="${LAN_SUBNET}"
HOST_IP_BIND="${HOST_IP_BIND}"
OLO_REPO="${OLO_REPO}"
OLO_DIR="${OLO_DIR}"
OLO_TARGET_USER="${OLO_TARGET_USER}"
OLO_USER_SERVICES="${OLO_USER_SERVICES}"
OLO_ENABLE_LINGER="${OLO_ENABLE_LINGER}"
DASHBOARD_DIR="${DASHBOARD_DIR}"
DASHBOARD_PORT="${DASHBOARD_PORT}"
DASHBOARD_BIND="${DASHBOARD_BIND}"
UNSLOTH_REPO="${UNSLOTH_REPO}"
UNSLOTH_DIR="${UNSLOTH_DIR}"
UNSLOTH_PORT="${UNSLOTH_PORT}"
UNSLOTH_API_TOKEN="${UNSLOTH_API_TOKEN}"
OPENCODE_CONFIG_DIR="${OPENCODE_CONFIG_DIR}"
OPENCODE_ZEN_MODEL="${OPENCODE_ZEN_MODEL}"
OPENCODE_DEFAULT_CONTEXT="${OPENCODE_DEFAULT_CONTEXT}"
OPENCODE_DEFAULT_OUTPUT="${OPENCODE_DEFAULT_OUTPUT}"
TIKA_VERSION="${TIKA_VERSION}"
TIKA_DIR="${TIKA_DIR}"
TIKA_STATE_DIR="${TIKA_STATE_DIR}"
TIKA_PORT="${TIKA_PORT}"
TIKA_BIND="${TIKA_BIND}"
CLAUDE_NODE_VER="${CLAUDE_NODE_VER}"
CLAUDE_PREFIX="${CLAUDE_PREFIX}"
CLAUDE_BASE_URL="${CLAUDE_BASE_URL}"
CLAUDE_MODEL="${CLAUDE_MODEL}"
CLAUDE_MAX_CONTEXT="${CLAUDE_MAX_CONTEXT}"
CLAUDE_MAX_OUTPUT="${CLAUDE_MAX_OUTPUT}"
QDRANT_DIR="${QDRANT_DIR}"
QDRANT_HTTP_PORT="${QDRANT_HTTP_PORT}"
QDRANT_GRPC_PORT="${QDRANT_GRPC_PORT}"
QDRANT_KB_COLLECTION="${QDRANT_KB_COLLECTION}"
QDRANT_KB_VECTOR_SIZE="${QDRANT_KB_VECTOR_SIZE}"
SEARXNG_DIR="${SEARXNG_DIR}"
SEARXNG_CONF_DIR="${SEARXNG_CONF_DIR}"
SEARXNG_PORT="${SEARXNG_PORT}"
SEARXNG_BIND="${SEARXNG_BIND}"
SURREAL_DIR="${SURREAL_DIR}"
SURREAL_PORT="${SURREAL_PORT}"
SURREAL_USER="${SURREAL_USER}"
KB_NS="${KB_NS}"
KB_DB="${KB_DB}"
DIFY_DIR="${DIFY_DIR}"
DIFY_PORT="${DIFY_PORT}"
DIFY_ADMIN_EMAIL="${DIFY_ADMIN_EMAIL}"
FORGE_DIR="${FORGE_DIR}"
FORGE_PORT="${FORGE_PORT}"
KB_DIR="${KB_DIR}"
PROJECT_ROOT="${PROJECT_ROOT}"
EOF
    chmod 640 "$STATE_CONF"
}

load_config() {
    # shellcheck disable=SC1090
    [[ -f "$STATE_CONF" ]] && source "$STATE_CONF" || true
    # shellcheck disable=SC1090
    [[ -f "$SECRETS_CONF" ]] && source "$SECRETS_CONF" || true
}

detect_vulkan_gpus() {
    if command -v vulkaninfo >/dev/null 2>&1; then
        local indices=() idx=0 name
        while IFS= read -r line; do
            name=$(echo "$line" | sed -E 's/.*deviceName[[:space:]]*=[[:space:]]*//')
            if ! echo "$name" | grep -qiE 'llvmpipe|lavapipe|swiftshader|softpipe'; then
                indices+=("$idx")
            fi
            idx=$((idx + 1))
        done < <(vulkaninfo --summary 2>/dev/null | grep -E 'deviceName[[:space:]]*=' || true)
        if [[ "${#indices[@]}" -gt 0 ]]; then
            local joined
            joined=$(IFS=,; echo "${indices[*]}")
            echo "$joined"
            return 0
        fi
    fi
    echo ""
}

detect_hw_sw() {
    echo "======================================================================"
    echo " RILEVAMENTO HARDWARE & SOFTWARE (FEDORA) - v${SCRIPT_VERSION}"
    echo "======================================================================"
    local cpu_model cpu_cores ram_total
    cpu_model=$(lscpu 2>/dev/null | awk -F: '/Model name/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')
    cpu_cores=$(nproc 2>/dev/null || echo "N/A")
    ram_total=$(free -h 2>/dev/null | awk '/^Mem:/ {print $2 " (disponibile: " $7 ")"}')
    echo "CPU:        ${cpu_model:-N/A} (${cpu_cores} core/thread)"
    echo "RAM:        ${ram_total:-N/A}"
    echo "GPU PCI:"
    lspci 2>/dev/null | grep -E 'VGA compatible controller|3D controller|Display controller' || echo "  Nessuna GPU PCI rilevata"
    if command -v vulkaninfo >/dev/null 2>&1; then
        echo "Vulkan HW:"
        vulkaninfo --summary 2>/dev/null | grep -E 'deviceName|driverName' | head -n 12 || true
    fi
    echo "Indici GPU Vulkan: $(detect_vulkan_gpus || true) (vuoto = fallback CPU)"
    echo "Kernel: $(uname -r) | SELinux: $(getenforce 2>/dev/null || echo N/A) | Firewalld: $(systemctl is-active firewalld 2>/dev/null || echo inactive)"
    echo "======================================================================"
}

open_firewall_port() {
    local port="$1"
    if systemctl is-active --quiet firewalld 2>/dev/null; then
        firewall-cmd --permanent --add-rich-rule="rule family=\"ipv4\" source address=\"${LAN_SUBNET}\" port protocol=\"tcp\" port=\"${port}\" accept" >/dev/null 2>&1 || true
        firewall-cmd --reload >/dev/null 2>&1 || true
    fi
}

close_firewall_port() {
    local port="$1"
    if systemctl is-active --quiet firewalld 2>/dev/null; then
        firewall-cmd --permanent --remove-rich-rule="rule family=\"ipv4\" source address=\"${LAN_SUBNET}\" port protocol=\"tcp\" port=\"${port}\" accept" >/dev/null 2>&1 || true
        firewall-cmd --reload >/dev/null 2>&1 || true
    fi
}

apply_selinux_bin_context() {
    local path_pattern="$1"
    if command -v getenforce >/dev/null 2>&1 && [[ "$(getenforce)" != "Disabled" ]]; then
        if command -v semanage >/dev/null 2>&1; then
            semanage fcontext -a -t bin_t "$path_pattern" 2>/dev/null || semanage fcontext -m -t bin_t "$path_pattern" 2>/dev/null || true
        fi
        restorecon -R "${path_pattern%%(*}" >/dev/null 2>&1 || true
    fi
}

run_user_systemctl() {
    local target_u="$1"; shift
    id "$target_u" >/dev/null 2>&1 || { log_warn "Utente target '$target_u' non trovato."; return 1; }
    local uid runtime_dir
    uid=$(id -u "$target_u"); runtime_dir="/run/user/${uid}"
    if [[ ! -d "$runtime_dir" ]] && command -v loginctl >/dev/null 2>&1; then
        loginctl enable-linger "$target_u" >/dev/null 2>&1 || true
        systemctl start "user@${uid}.service" >/dev/null 2>&1 || true
    fi
    if [[ -S "${runtime_dir}/bus" ]]; then
        sudo -u "$target_u" env XDG_RUNTIME_DIR="$runtime_dir" \
            DBUS_SESSION_BUS_ADDRESS="unix:path=${runtime_dir}/bus" \
            systemctl --user "$@"
    else
        log_warn "Sessione systemd --user non attiva per '${target_u}'."
        return 1
    fi
}

wait_for_port() {
    local port="$1" max="${2:-60}" i=0
    while (( i < max )); do
        if (exec 3<>"/dev/tcp/127.0.0.1/${port}") 2>/dev/null; then exec 3>&- 3<&-; return 0; fi
        sleep 1; i=$((i + 1))
    done
    return 1
}

wait_for_http() {
    local url="$1" max="${2:-120}" i=0
    while (( i < max )); do
        curl -fsS -m 3 -o /dev/null "$url" 2>/dev/null && return 0
        sleep 2; i=$((i + 2))
    done
    return 1
}

ensure_kb_vault() {
    local sub
    for sub in projects shared inbox snippets images pdf models datasets archive; do
        mkdir -p "${KB_DIR}/${sub}"
    done
    for sub in projects shared inbox; do
        mkdir -p "${KB_DIR}/${sub}/docs" "${KB_DIR}/${sub}/images" "${KB_DIR}/${sub}/snippets" "${KB_DIR}/${sub}/pdf"
    done
    mkdir -p "$PROJECT_ROOT"
    if [[ ! -e "/opt/ai-shared/know" ]]; then
        ln -sfn "$KB_DIR" "/opt/ai-shared/know"
    fi

    if [[ ! -f "${KB_DIR}/INDEX.md" ]]; then
        cat > "${KB_DIR}/INDEX.md" <<'KBEOF'
# Knowledge Vault - Indice Generale

- `know/` (symlink a `knowledge/`): documentazione, wiki, PDF convertiti.
- `project/<nome>/`: metadati locali per progetto (`target.env` SSH, `AGENTS.md`, note), mentre il codice gira sul container remoto via SSH.
- SurrealDB: namespace `ai_stack`, database `knowledge`.
- Qdrant: collection `kb_chunks`.
KBEOF
    fi

    chown -R "${AI_USER}:${AI_GROUP}" "$KB_DIR" "$PROJECT_ROOT"
    chmod -R 2775 "$KB_DIR" "$PROJECT_ROOT"
}

init_project_ssh() {
    local name="${1:-${PROJECT_NAME:-}}"
    [[ -z "$name" ]] && { log_err "Specifica il nome del progetto."; return 1; }
    local pdir="${PROJECT_ROOT}/${name}"
    mkdir -p "$pdir"

    local ssh_host="192.168.1.xxx" ssh_port="22" ssh_user="root" ssh_key="~/.ssh/id_ed25519" remote_wd="/opt/${name}"
    if [[ -t 0 ]]; then
        read -r -p "SSH_HOST [${ssh_host}]: " inp; ssh_host="${inp:-$ssh_host}"
        read -r -p "SSH_PORT [${ssh_port}]: " inp; ssh_port="${inp:-$ssh_port}"
        read -r -p "SSH_USER [${ssh_user}]: " inp; ssh_user="${inp:-$ssh_user}"
        read -r -p "SSH_KEY [${ssh_key}]: " inp; ssh_key="${inp:-$ssh_key}"
        read -r -p "REMOTE_WORKDIR [${remote_wd}]: " inp; remote_wd="${inp:-$remote_wd}"
    fi

    cat > "${pdir}/target.env" <<EOF
PROJECT_NAME=${name}
SSH_HOST=${ssh_host}
SSH_PORT=${ssh_port}
SSH_USER=${ssh_user}
SSH_KEY=${ssh_key}
REMOTE_WORKDIR=${remote_wd}
EOF
    chmod 600 "${pdir}/target.env"

    cat > "${pdir}/AGENTS.md" <<EOF
# Progetto: ${name}
- Leggi \`target.env\` in questa cartella per i parametri SSH del container remoto.
- Esegui build, edit e test sul container remoto tramite SSH (\`ssh -p \$SSH_PORT -i \$SSH_KEY \$SSH_USER@\$SSH_HOST "cd \$REMOTE_WORKDIR && ..."\`).
- Non duplicare repository completi in locale; usa \`/opt/ai-shared/know\` e il Memory Gatekeeper con estratti sintetici.
- Chiedi conferma prima di operazioni distruttive.
EOF
    chown -R "${AI_USER}:${AI_GROUP}" "$pdir"
    chmod 2775 "$pdir"
    chmod 600 "${pdir}/target.env"
    log_ok "Progetto SSH inizializzato in ${pdir} (target.env chmod 600)."
}

ensure_base_stack() {
    log_info "Preparazione base: dipendenze, utente/gruppo, vault, segreti, env comune..."
    dnf install -y git curl wget tar unzip gcc gcc-c++ make cmake ninja-build \
        python3 python3-pip python3-devel policycoreutils-python-utils \
        firewalld pciutils vulkan-tools glslc mesa-vulkan-drivers vulkan-loader-devel \
        openssl jq >/dev/null

    groupadd -f "$AI_GROUP"
    if ! id "$AI_USER" >/dev/null 2>&1; then
        useradd -r -s /sbin/nologin -d /opt/ai-shared -g "$AI_GROUP" "$AI_USER"
    fi
    if [[ -n "${SUDO_USER:-}" ]] && id "${SUDO_USER}" >/dev/null 2>&1; then
        usermod -aG "$AI_GROUP" "${SUDO_USER}" 2>/dev/null || true
    fi
    usermod -aG video,render "$AI_USER" 2>/dev/null || true

    mkdir -p /opt/ai-shared/huggingface/hub /opt/ai-shared/datasets /opt/ai-shared/telemetry "$OPENCODE_CONFIG_DIR"
    chown -R "root:${AI_GROUP}" /opt/ai-shared
    chmod -R 2775 /opt/ai-shared

    ensure_secrets
    ensure_kb_vault

    VULKAN_GPU_LIST="$(detect_vulkan_gpus || true)"
    [[ -z "${CLAUDE_BASE_URL}" ]] && CLAUDE_BASE_URL="http://127.0.0.1:${UNSLOTH_PORT}"

    write_common_env
    write_credentials_file
    systemctl enable --now firewalld >/dev/null 2>&1 || true
    save_config
}

surreal_sql() {
    curl -sS -m 20 \
        -u "${SURREAL_USER}:${SURREAL_PASS}" \
        -H "Accept: application/json" \
        -H "Surreal-NS: ${KB_NS}" -H "Surreal-DB: ${KB_DB}" \
        --data-binary "$1" \
        "http://127.0.0.1:${SURREAL_PORT}/sql"
}

init_surreal_kb() {
    log_info "Inizializzazione banca dati SurrealDB (ns=${KB_NS}, db=${KB_DB})..."
    wait_for_port "$SURREAL_PORT" 90 || { log_warn "SurrealDB non risponde, init rinviata."; return 0; }
    local i=0
    until surreal_sql "INFO FOR DB;" 2>/dev/null | grep -q .; do
        i=$((i+1)); (( i > 30 )) && { log_warn "SurrealDB non raggiungibile: init KB saltata."; return 0; }
        sleep 2
    done
    surreal_sql "
USE NS ${KB_NS} DB ${KB_DB};
DEFINE TABLE IF NOT EXISTS project  PERMISSIONS FULL;
DEFINE TABLE IF NOT EXISTS document PERMISSIONS FULL;
DEFINE TABLE IF NOT EXISTS snippet  PERMISSIONS FULL;
DEFINE TABLE IF NOT EXISTS asset    PERMISSIONS FULL;
DEFINE TABLE IF NOT EXISTS task     PERMISSIONS FULL;
DEFINE TABLE IF NOT EXISTS modelreg PERMISSIONS FULL;
" >/dev/null 2>&1 || log_warn "Alcune definizioni SurrealDB non applicate."
    log_ok "SurrealDB: tabelle pronte."
}

init_qdrant_kb() {
    log_info "Inizializzazione collezione Qdrant '${QDRANT_KB_COLLECTION}'..."
    wait_for_port "$QDRANT_HTTP_PORT" 60 || { log_warn "Qdrant non risponde, init collection rinviata."; return 0; }
    curl -sS -m 15 -X PUT "http://127.0.0.1:${QDRANT_HTTP_PORT}/collections/${QDRANT_KB_COLLECTION}" \
        -H 'Content-Type: application/json' \
        -d "{\"vectors\": {\"size\": ${QDRANT_KB_VECTOR_SIZE}, \"distance\": \"Dot\"}}" >/dev/null 2>&1 || true
    log_ok "Qdrant: collection '${QDRANT_KB_COLLECTION}' verificata/creata."
}

write_common_env() {
    local primary_ip
    primary_ip=$(hostname -I 2>/dev/null | awk '{print $1}'); primary_ip="${primary_ip:-127.0.0.1}"
    cat > "$COMMON_ENV" <<EOF
# File generato da fedora-ai-stack.sh v${SCRIPT_VERSION} - NON modificare a mano
AI_SHARED_DIR=/opt/ai-shared
HF_HOME=/opt/ai-shared/huggingface
HF_HUB_CACHE=/opt/ai-shared/huggingface/hub
HF_DATASETS_CACHE=/opt/ai-shared/datasets
KB_DIR=${KB_DIR}
KNOW_DIR=/opt/ai-shared/know
PROJECT_ROOT=${PROJECT_ROOT}
OPENCODE_CONFIG_DIR=${OPENCODE_CONFIG_DIR}
UNSLOTH_STUDIO_HOME=${UNSLOTH_DIR}/studio-data

UNSLOTH_STUDIO_PASSWORD=${UNSLOTH_PASS:-}
UNSLOTH_API_TOKEN=${UNSLOTH_API_TOKEN:-}
CLAUDE_AUTH_TOKEN=${CLAUDE_AUTH_TOKEN:-}
OPENCODE_ZEN_API_KEY=${OPENCODE_ZEN_API_KEY:-}
SURREAL_USER=${SURREAL_USER}
SURREAL_PASS=${SURREAL_PASS:-}
DIFY_SECRET_KEY=${DIFY_SECRET_KEY:-}
DIFY_ADMIN_EMAIL=${DIFY_ADMIN_EMAIL}
DIFY_ADMIN_PASS=${DIFY_ADMIN_PASS:-}
SEARXNG_SECRET_KEY=${SEARXNG_SECRET_KEY:-}

UNSLOTH_URL=http://127.0.0.1:${UNSLOTH_PORT}
UNSLOTH_OPENAI_URL=http://127.0.0.1:${UNSLOTH_PORT}/v1
TIKA_URL=http://127.0.0.1:${TIKA_PORT}
QDRANT_URL=http://127.0.0.1:${QDRANT_HTTP_PORT}
QDRANT_GRPC_URL=grpc://127.0.0.1:${QDRANT_GRPC_PORT}
QDRANT_KB_COLLECTION=${QDRANT_KB_COLLECTION}
SURREAL_URL=http://127.0.0.1:${SURREAL_PORT}
SURREAL_NS=${KB_NS}
SURREAL_DB=${KB_DB}
SEARXNG_URL=http://127.0.0.1:${SEARXNG_PORT}
DIFY_URL=http://127.0.0.1:${DIFY_PORT}
FORGE_URL=http://127.0.0.1:${FORGE_PORT}
DASHBOARD_URL=http://127.0.0.1:${DASHBOARD_PORT}
LAN_HOST_IP=${primary_ip}

ANTHROPIC_BASE_URL=${CLAUDE_BASE_URL}
ANTHROPIC_AUTH_TOKEN=${CLAUDE_AUTH_TOKEN:-}
ANTHROPIC_MODEL=${CLAUDE_MODEL:-}
CLAUDE_CODE_MAX_CONTEXT_TOKENS=${CLAUDE_MAX_CONTEXT}
CLAUDE_CODE_MAX_OUTPUT_TOKENS=${CLAUDE_MAX_OUTPUT}

VULKAN_GPU_LIST=${VULKAN_GPU_LIST:-}
EOF
    chown "${AI_USER}:${AI_GROUP}" "$COMMON_ENV"
    chmod 640 "$COMMON_ENV"
}

# ==============================================================================
# DASHBOARD
# ==============================================================================
install_dashboard() {
    require_root; ensure_base_stack
    systemctl stop fedora-ai-dashboard.service 2>/dev/null || true
    mkdir -p "$DASHBOARD_DIR"
    cat > "${DASHBOARD_DIR}/server.py" <<'PYEOF'
#!/usr/bin/env python3
import json, os, socket
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse

STATE_CONF = "/etc/fedora-ai-stack/stack.conf"
AI_SHARED_DIR = "/opt/ai-shared"

def load_cfg():
    cfg = {"DASHBOARD_PORT": "9001", "UNSLOTH_PORT": "8888", "QDRANT_HTTP_PORT": "6333",
           "SURREAL_PORT": "8000", "TIKA_PORT": "9998", "SEARXNG_PORT": "8889",
           "DIFY_PORT": "9111", "FORGE_PORT": "7860"}
    try:
        for line in open(STATE_CONF, encoding="utf-8", errors="ignore"):
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                cfg[k.strip()] = v.strip().strip('"').strip("'")
    except OSError:
        pass
    return cfg

def tcp_up(port):
    try:
        with socket.create_connection(("127.0.0.1", int(port)), timeout=0.35):
            return True
    except Exception:
        return False

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a): return
    def _json(self, obj, code=200):
        raw = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers(); self.wfile.write(raw)
    def do_GET(self):
        p = urlparse(self.path).path
        cfg = load_cfg()
        if p == "/api/services":
            keys = [("unsloth","UNSLOTH_PORT"),("tika","TIKA_PORT"),("qdrant","QDRANT_HTTP_PORT"),
                    ("surrealdb","SURREAL_PORT"),("searxng","SEARXNG_PORT"),("dify","DIFY_PORT"),("forge","FORGE_PORT")]
            self._json({k: {"port": cfg[ek], "up": tcp_up(cfg[ek])} for k, ek in keys})
        elif p == "/api/kb":
            proj_dir = os.path.join(AI_SHARED_DIR, "project")
            projs = sorted(os.listdir(proj_dir)) if os.path.isdir(proj_dir) else []
            self._json({"projects": projs})
        else:
            self._json({"status": "ok"})

def main():
    cfg = load_cfg()
    bind = os.environ.get("DASHBOARD_BIND", "0.0.0.0")
    port = int(os.environ.get("DASHBOARD_PORT", cfg.get("DASHBOARD_PORT", "9001")))
    ThreadingHTTPServer((bind, port), Handler).serve_forever()

if __name__ == "__main__":
    main()
PYEOF
    chmod +x "${DASHBOARD_DIR}/server.py"
    cat > /etc/systemd/system/fedora-ai-dashboard.service <<EOF
[Unit]
Description=Fedora AI Workstation Web Dashboard
After=network-online.target
[Service]
Type=simple
User=root
Group=${AI_GROUP}
EnvironmentFile=-${COMMON_ENV}
Environment="DASHBOARD_BIND=${DASHBOARD_BIND}"
Environment="DASHBOARD_PORT=${DASHBOARD_PORT}"
ExecStart=/usr/bin/python3 ${DASHBOARD_DIR}/server.py
Restart=always
RestartSec=3
[Install]
WantedBy=multi-user.target
EOF
    apply_selinux_bin_context "${DASHBOARD_DIR}/server.py"
    open_firewall_port "$DASHBOARD_PORT"
    systemctl daemon-reload
    systemctl enable --now fedora-ai-dashboard.service
    log_ok "Dashboard attiva su http://127.0.0.1:${DASHBOARD_PORT}"
}
remove_dashboard() { require_root; systemctl disable --now fedora-ai-dashboard.service 2>/dev/null || true; rm -f /etc/systemd/system/fedora-ai-dashboard.service; close_firewall_port "$DASHBOARD_PORT"; [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$DASHBOARD_DIR"; systemctl daemon-reload; }
test_dashboard() { systemctl is-active --quiet fedora-ai-dashboard.service && echo "[OK] dashboard attiva" || echo "[WARN] dashboard non attiva"; }
customize_dashboard() { log_warn "Modifica /etc/fedora-ai-stack/stack.conf e reinstalla."; }

# ==============================================================================
# OLO DESKTOP
# ==============================================================================
install_olo() {
    require_root; ensure_base_stack
    local target_u="${OLO_TARGET_USER:-${SUDO_USER:-root}}"
    local target_home; target_home=$(getent passwd "$target_u" | cut -d: -f6)
    [[ -z "$target_home" ]] && { log_err "Home non trovata per '$target_u'."; return 1; }
    mkdir -p "$OLO_DIR" "${target_home}/.config/systemd/user"
    if [[ ! -d "${OLO_DIR}/.git" ]]; then
        git clone --depth 1 "$OLO_REPO" "$OLO_DIR" || log_warn "Clone Olo fallito."
    fi
    for svc in $OLO_USER_SERVICES; do
        local unit_path="${target_home}/.config/systemd/user/${svc}"
        [[ -f "$unit_path" ]] || cat > "$unit_path" <<EOF
[Unit]
Description=Olo Desktop User Service (${svc})
After=graphical-session.target default.target
[Service]
Type=simple
EnvironmentFile=-${COMMON_ENV}
ExecStart=/usr/bin/env bash -lc 'command -v olo-desktop >/dev/null 2>&1 && exec olo-desktop || sleep infinity'
Restart=on-failure
RestartSec=5
[Install]
WantedBy=default.target
EOF
    done
    chown -R "${target_u}:$(id -gn "$target_u")" "${target_home}/.config/systemd/user" 2>/dev/null || true
    [[ "$OLO_ENABLE_LINGER" -eq 1 ]] && loginctl enable-linger "$target_u" >/dev/null 2>&1 || true
    run_user_systemctl "$target_u" daemon-reload || true
    save_config
}
remove_olo() { require_root; local target_u="${OLO_TARGET_USER:-${SUDO_USER:-root}}"; local target_home; target_home=$(getent passwd "$target_u" | cut -d: -f6); for svc in $OLO_USER_SERVICES; do run_user_systemctl "$target_u" stop "$svc" 2>/dev/null || true; [[ -n "$target_home" ]] && rm -f "${target_home}/.config/systemd/user/${svc}"; done; [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$OLO_DIR"; }
test_olo() { command -v olo-desktop >/dev/null 2>&1 && echo "[OK] olo-desktop presente" || echo "[WARN] olo-desktop assente"; }
customize_olo() { customize_dashboard; }

# ==============================================================================
# UNSLOTH STUDIO
# ==============================================================================
install_unsloth() {
    require_root; ensure_base_stack
    systemctl stop unsloth-studio.service 2>/dev/null || true
    mkdir -p "${UNSLOTH_DIR}/app" "${UNSLOTH_DIR}/studio-data"
    if [[ ! -d "${UNSLOTH_DIR}/app/.git" ]]; then
        rm -rf "${UNSLOTH_DIR}/app"/*
        git clone --depth 1 "$UNSLOTH_REPO" "${UNSLOTH_DIR}/app"
    fi
    chown -R "${AI_USER}:${AI_GROUP}" "$UNSLOTH_DIR"
    chmod -R 2775 "${UNSLOTH_DIR}/studio-data"

    sudo -u "$AI_USER" env \
        HOME="/opt/ai-shared" \
        UNSLOTH_STUDIO_HOME="${UNSLOTH_DIR}/studio-data" \
        UNSLOTH_STUDIO_PASSWORD="${UNSLOTH_PASS:-}" \
        UNSLOTH_SKIP_AUTOSTART=1 \
        HF_HOME="/opt/ai-shared/huggingface" \
        HF_HUB_CACHE="/opt/ai-shared/huggingface/hub" \
        bash -c "cd '${UNSLOTH_DIR}/app' && sh ./install.sh --local" \
        || log_warn "install.sh Unsloth ha restituito errore; verifico l'eseguibile."

    local unsloth_bin=""
    for cand in "${UNSLOTH_DIR}/studio-data/bin/unsloth" "${UNSLOTH_DIR}/studio-data/unsloth_studio/bin/unsloth"; do
        [[ -x "$cand" ]] && { unsloth_bin="$cand"; break; }
    done
    if [[ -z "$unsloth_bin" ]]; then
        unsloth_bin=$(find "${UNSLOTH_DIR}/studio-data" /opt/ai-shared -maxdepth 5 -type f -name "unsloth" -executable 2>/dev/null | head -n 1 || true)
    fi
    [[ -z "$unsloth_bin" ]] && { log_err "Eseguibile unsloth non trovato."; return 1; }

    cat > /usr/local/bin/unsloth <<EOF
#!/usr/bin/env bash
set -euo pipefail
if [[ -f "${COMMON_ENV}" ]]; then
    set -a; source "${COMMON_ENV}"; unset UNSLOTH_STUDIO_PASSWORD; set +a
fi
export HOME="/opt/ai-shared"
export UNSLOTH_STUDIO_HOME="${UNSLOTH_DIR}/studio-data"
exec "${unsloth_bin}" "\$@"
EOF
    chmod 755 /usr/local/bin/unsloth

    cat > /etc/systemd/system/unsloth-studio.service <<EOF
[Unit]
Description=Unsloth Studio Web UI
After=network-online.target
[Service]
Type=simple
User=${AI_USER}
Group=${AI_GROUP}
UMask=0002
WorkingDirectory=${UNSLOTH_DIR}/studio-data
EnvironmentFile=${COMMON_ENV}
Environment="HOME=/opt/ai-shared"
Environment="UNSLOTH_STUDIO_HOME=${UNSLOTH_DIR}/studio-data"
ExecStart=/usr/local/bin/unsloth studio -H ${HOST_IP_BIND} -p ${UNSLOTH_PORT}
Restart=on-failure
RestartSec=5
[Install]
WantedBy=multi-user.target
EOF
    apply_selinux_bin_context "/usr/local/bin/unsloth"
    open_firewall_port "$UNSLOTH_PORT"
    systemctl daemon-reload
    systemctl enable --now unsloth-studio.service
    wait_for_http "http://127.0.0.1:${UNSLOTH_PORT}/" 30 && log_ok "Unsloth attivo su :${UNSLOTH_PORT}" || log_warn "Unsloth non ancora pronto su :${UNSLOTH_PORT}"
}
remove_unsloth() { require_root; systemctl disable --now unsloth-studio.service 2>/dev/null || true; rm -f /etc/systemd/system/unsloth-studio.service /usr/local/bin/unsloth; close_firewall_port "$UNSLOTH_PORT"; [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$UNSLOTH_DIR"; systemctl daemon-reload; }
test_unsloth() { systemctl is-active --quiet unsloth-studio.service && echo "[OK] unsloth-studio attivo" || echo "[WARN] unsloth-studio non attivo"; curl -fsS -m 5 "http://127.0.0.1:${UNSLOTH_PORT}/v1/models" >/dev/null && echo "[OK] /v1/models raggiungibile" || echo "[WARN] /v1/models non risponde"; }
customize_unsloth() { customize_dashboard; }

# Rimozione residua di Colibri (se presente da vecchie installazioni)
remove_colibri() {
    require_root
    systemctl disable --now colibri.service 2>/dev/null || true
    rm -f /etc/systemd/system/colibri.service /usr/local/bin/colibri-service-runner /usr/local/bin/coli
    [[ "$PURGE_DATA" -eq 1 ]] && rm -rf /opt/colibri /opt/ai-shared/colibri-models
    systemctl daemon-reload
    log_ok "Colibri rimosso."
}

# ==============================================================================
# OPENCODE (discovery dinamica su Unsloth /v1/models + Zen free fallback)
# ==============================================================================
configure_opencode_interactive() {
    local base_url="http://127.0.0.1:${UNSLOTH_PORT}/v1"
    local token="${UNSLOTH_API_TOKEN:-${CLAUDE_AUTH_TOKEN:-}}"
    local zen_key="${OPENCODE_ZEN_API_KEY:-}"
    local zen_model="${OPENCODE_ZEN_MODEL}"
    local ctx="${OPENCODE_DEFAULT_CONTEXT}"
    local out_tok="${OPENCODE_DEFAULT_OUTPUT}"
    local sel_coder="" sel_reason="" sel_fast=""
    local zen_enabled="true"

    if [[ -t 0 ]]; then
        echo ""
        echo "=== Configurazione OpenCode (Unsloth + OpenCode Zen) ==="
        read -r -p "Endpoint Unsloth [/v1] [${base_url}]: " inp; base_url="${inp:-$base_url}"
        read -r -s -p "Token API Unsloth (invio = usa esistente): " inp_tok; echo ""
        [[ -n "$inp_tok" ]] && token="$inp_tok"

        read -r -p "Abilitare OpenCode Zen (modelli free fino a esaurimento)? [S/n]: " use_zen
        use_zen="${use_zen:-S}"
        if [[ "$use_zen" =~ ^[Nn]$ ]]; then
            zen_enabled="false"
        else
            read -r -s -p "OpenCode Zen API key (invio = riusa esistente): " inp_zen; echo ""
            [[ -n "$inp_zen" ]] && zen_key="$inp_zen"
            read -r -p "Modello Zen free [${zen_model}]: " inp_zm; zen_model="${inp_zm:-$zen_model}"
        fi

        read -r -p "Context limit modelli locali [${ctx}]: " inp_ctx; ctx="${inp_ctx:-$ctx}"
        read -r -p "Max output tokens [${out_tok}]: " inp_out; out_tok="${inp_out:-$out_tok}"

        local models_file="/tmp/unsloth_models_$$.json"
        if curl -fsS -m 5 ${token:+-H "Authorization: Bearer ${token}"} "${base_url}/models" > "$models_file" 2>/dev/null; then
            python3 - "$models_file" <<'PYEOF'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
items = data.get("data", data if isinstance(data, list) else [])
skip = ("bge", "embed", "asr", "ocr", "whisper")
idx = 0
for m in items:
    mid = m.get("id", "")
    if any(k in mid.lower() for k in skip):
        continue
    print(f"[{idx}] {mid} (loaded={m.get('loaded', False)})")
    idx += 1
PYEOF
            read -r -p "Indice o Model ID per 'coder': " sel_coder
            read -r -p "Indice o Model ID per 'reasoning' [invio=coder]: " sel_reason
            read -r -p "Indice o Model ID per 'fast' [invio=coder]: " sel_fast
            resolve_idx() {
                local val="$1"
                if [[ "$val" =~ ^[0-9]+$ ]]; then
                    python3 - "$models_file" "$val" <<'PYEOF'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
items = [m for m in data.get("data", []) if not any(k in m.get("id","").lower() for k in ("bge","embed","asr","ocr","whisper"))]
i = int(sys.argv[2])
print(items[i]["id"] if 0 <= i < len(items) else "")
PYEOF
                else
                    echo "$val"
                fi
            }
            sel_coder="$(resolve_idx "$sel_coder")"
            sel_reason="${sel_reason:+$(resolve_idx "$sel_reason")}"; sel_reason="${sel_reason:-$sel_coder}"
            sel_fast="${sel_fast:+$(resolve_idx "$sel_fast")}"; sel_fast="${sel_fast:-$sel_coder}"
            rm -f "$models_file"
        else
            log_warn "Impossibile interrogare ${base_url}/models: inserimento manuale."
            read -r -p "Model ID per 'coder': " sel_coder
            read -r -p "Model ID per 'reasoning' [${sel_coder}]: " sel_reason; sel_reason="${sel_reason:-$sel_coder}"
            read -r -p "Model ID per 'fast' [${sel_coder}]: " sel_fast; sel_fast="${sel_fast:-$sel_coder}"
        fi
    fi

    sel_coder="${sel_coder:-unsloth/Qwen3-Coder-30B-A3B-Instruct-GGUF}"
    sel_reason="${sel_reason:-$sel_coder}"
    sel_fast="${sel_fast:-$sel_coder}"

    OPENCODE_ZEN_API_KEY="$zen_key"
    OPENCODE_ZEN_MODEL="$zen_model"
    OPENCODE_DEFAULT_CONTEXT="$ctx"
    OPENCODE_DEFAULT_OUTPUT="$out_tok"
    UNSLOTH_API_TOKEN="$token"

    if grep -qE '^OPENCODE_ZEN_API_KEY=' "$SECRETS_CONF" 2>/dev/null; then
        sed -i "s|^OPENCODE_ZEN_API_KEY=.*|OPENCODE_ZEN_API_KEY=\"${zen_key}\"|" "$SECRETS_CONF"
    else
        echo "OPENCODE_ZEN_API_KEY=\"${zen_key}\"" >> "$SECRETS_CONF"
    fi
    chmod 600 "$SECRETS_CONF"

    local target_u="${OLO_TARGET_USER:-${SUDO_USER:-root}}"
    local target_home; target_home=$(getent passwd "$target_u" | cut -d: -f6)
    [[ -z "$target_home" ]] && target_home="/root"
    mkdir -p "${target_home}/.config/opencode" "$OPENCODE_CONFIG_DIR"

    local enabled_json='["unsloth"]'
    local zen_block=""
    local default_model="unsloth/coder"
    if [[ "$zen_enabled" == "true" && -n "$zen_key" ]]; then
        enabled_json='["zen", "unsloth"]'
        default_model="zen/${zen_model}"
        zen_block=$(cat <<ZENEOF
,
    "zen": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "OpenCode Zen",
      "options": {
        "baseURL": "https://opencode.ai/zen/v1",
        "apiKey": "${zen_key}"
      },
      "models": {
        "${zen_model}": {
          "id": "${zen_model}",
          "name": "OpenCode Zen (${zen_model})",
          "limit": { "context": 65535, "output": 16384 }
        }
      }
    }
ZENEOF
)
    fi

    cat > "${target_home}/.config/opencode/opencode.json" <<EOF
{
  "\$schema": "https://opencode.ai/config.json",
  "autoupdate": false,
  "enabled_providers": ${enabled_json},
  "provider": {
    "unsloth": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "Unsloth Local",
      "options": {
        "baseURL": "${base_url}",
        "apiKey": "${token:-sk-local-token}"
      },
      "models": {
        "coder": { "id": "${sel_coder}", "name": "Unsloth Coder", "limit": { "context": ${ctx}, "output": ${out_tok} } },
        "reasoning": { "id": "${sel_reason}", "name": "Unsloth Reasoning", "limit": { "context": ${ctx}, "output": ${out_tok} } },
        "fast": { "id": "${sel_fast}", "name": "Unsloth Fast", "limit": { "context": ${ctx}, "output": ${out_tok} } }
      }
    }${zen_block}
  },
  "model": "${default_model}",
  "small_model": "unsloth/fast",
  "permission": {
    "bash": "allow",
    "edit": "allow",
    "web": "allow",
    "skill": "allow"
  }
}
EOF
    chown -R "${target_u}:$(id -gn "$target_u")" "${target_home}/.config/opencode" 2>/dev/null || true
    chmod 600 "${target_home}/.config/opencode/opencode.json"
    save_config
    write_common_env
}

install_opencode() {
    require_root; ensure_base_stack
    command -v npm >/dev/null 2>&1 || dnf install -y nodejs npm >/dev/null 2>&1 || true
    command -v opencode >/dev/null 2>&1 || npm install -g opencode-ai >/dev/null 2>&1 || true
    configure_opencode_interactive

    cat > /usr/local/bin/opencode-smart <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
CFG="${HOME}/.config/opencode/opencode.json"
if [[ -f "$CFG" ]] && grep -q '"zen"' "$CFG" && [[ -n "${OPENCODE_ZEN_API_KEY:-}" ]]; then
    if curl -fsS -m 3 -H "Authorization: Bearer ${OPENCODE_ZEN_API_KEY}" "https://opencode.ai/zen/v1/models" >/dev/null 2>&1; then
        exec opencode "$@"
    fi
fi
exec opencode --model unsloth/coder "$@"
EOF
    chmod 755 /usr/local/bin/opencode-smart
    log_ok "OpenCode configurato (opencode + opencode-smart)."
}
remove_opencode() { require_root; rm -f /usr/local/bin/opencode-smart; log_ok "Wrapper opencode-smart rimosso."; }
test_opencode() { command -v opencode >/dev/null 2>&1 && echo "[OK] opencode presente" || echo "[WARN] opencode assente"; command -v opencode-smart >/dev/null 2>&1 && echo "[OK] opencode-smart presente" || echo "[WARN] opencode-smart assente"; }
customize_opencode() { require_root; configure_opencode_interactive; }

# ==============================================================================
# CLAUDE CODE CLI (puntato su Unsloth locale di default)
# ==============================================================================
install_claude() {
    require_root; ensure_base_stack
    dnf install -y git gh curl wget tar xz nodejs npm >/dev/null 2>&1 || true
    export PATH="/usr/local/node/bin:${PATH}"
    mkdir -p "$CLAUDE_PREFIX"
    npm config set prefix "$CLAUDE_PREFIX" >/dev/null 2>&1 || true
    [[ -x "${CLAUDE_PREFIX}/bin/claude" ]] || npm install -g @anthropic-ai/claude-code --loglevel=error
    ln -sfn "${CLAUDE_PREFIX}/bin/claude" /usr/local/bin/claude

    local base_url="${CLAUDE_BASE_URL:-http://127.0.0.1:${UNSLOTH_PORT}}"
    local u home_dir uid
    while IFS=: read -r u _ _ _ _ home_dir _; do
        uid=$(id -u "$u" 2>/dev/null || echo 0)
        [[ "$uid" -lt 1000 || -z "$home_dir" || ! -d "$home_dir" ]] && continue
        mkdir -p "${home_dir}/.claude"
        CLAUDE_BASE_URL="$base_url" CLAUDE_AUTH_TOKEN="${CLAUDE_AUTH_TOKEN:-}" \
        CLAUDE_MODEL="${CLAUDE_MODEL:-}" CLAUDE_MAX_CONTEXT="$CLAUDE_MAX_CONTEXT" \
        CLAUDE_MAX_OUTPUT="$CLAUDE_MAX_OUTPUT" SETTINGS="${home_dir}/.claude/settings.json" python3 - <<'PYEOF'
import json, os
path = os.environ["SETTINGS"]
data = {}
if os.path.exists(path):
    try:
        with open(path, encoding="utf-8") as f: data = json.load(f)
    except Exception: data = {}
env = data.get("env") if isinstance(data.get("env"), dict) else {}
env.update({
    "ANTHROPIC_BASE_URL": os.environ["CLAUDE_BASE_URL"],
    "ANTHROPIC_AUTH_TOKEN": os.environ["CLAUDE_AUTH_TOKEN"],
    "CLAUDE_CODE_MAX_CONTEXT_TOKENS": os.environ["CLAUDE_MAX_CONTEXT"],
    "CLAUDE_CODE_MAX_OUTPUT_TOKENS": os.environ["CLAUDE_MAX_OUTPUT"],
})
if os.environ.get("CLAUDE_MODEL"):
    env["ANTHROPIC_MODEL"] = os.environ["CLAUDE_MODEL"]
data["env"] = env
data.setdefault("autoUpdates", False)
with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
PYEOF
        chown -R "${u}:$(id -gn "$u")" "${home_dir}/.claude" 2>/dev/null || true
    done < /etc/passwd
    log_ok "Claude Code configurato su ${base_url}."
}
remove_claude() { require_root; rm -f /usr/local/bin/claude /usr/local/bin/claude-local; [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$CLAUDE_PREFIX"; }
test_claude() { command -v claude >/dev/null 2>&1 && echo "[OK] claude -> $(command -v claude)" || echo "[FAIL] claude assente"; }
customize_claude() { customize_dashboard; }

# ==============================================================================
# TIKA / QDRANT / SEARXNG / SURREALDB / DIFY / FORGE / KB
# ==============================================================================
install_tika() {
    require_root
    dnf install -y java-21-openjdk-headless curl >/dev/null
    mkdir -p "$TIKA_DIR" "$TIKA_STATE_DIR"
    local jar_path="${TIKA_DIR}/tika-server.jar"
    [[ ! -f "$jar_path" ]] && curl -fSL -o "$jar_path" "https://archive.apache.org/dist/tika/${TIKA_VERSION}/tika-server-standard-${TIKA_VERSION}.jar"
    id tika >/dev/null 2>&1 || useradd -r -s /sbin/nologin -d "$TIKA_STATE_DIR" tika
    chown -R tika:tika "$TIKA_DIR" "$TIKA_STATE_DIR"
    cat > /etc/systemd/system/tika-service.service <<EOF
[Unit]
Description=Apache Tika Full-Text Extraction Service
After=network-online.target
[Service]
Type=simple
User=tika
Group=tika
ExecStart=/usr/bin/java -jar ${jar_path} -h ${TIKA_BIND} -p ${TIKA_PORT}
Restart=on-failure
RestartSec=10
[Install]
WantedBy=multi-user.target
EOF
    apply_selinux_bin_context "${TIKA_DIR}(/.*)?"
    open_firewall_port "$TIKA_PORT"
    systemctl daemon-reload; systemctl enable --now tika-service.service
}
remove_tika() { require_root; systemctl disable --now tika-service.service 2>/dev/null || true; rm -f /etc/systemd/system/tika-service.service; close_firewall_port "$TIKA_PORT"; [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$TIKA_DIR" "$TIKA_STATE_DIR"; systemctl daemon-reload; }
test_tika() { systemctl is-active --quiet tika-service.service && echo "[OK] tika attivo" || echo "[WARN] tika non attivo"; }
customize_tika() { customize_dashboard; }

install_qdrant() {
    require_root; ensure_base_stack
    mkdir -p "${QDRANT_DIR}/config" "${QDRANT_DIR}/data"
    if [[ ! -x "${QDRANT_DIR}/qdrant" ]]; then
        local url
        url=$(curl -fsSL https://api.github.com/repos/qdrant/qdrant/releases/latest | grep "browser_download_url" | grep "x86_64-unknown-linux-gnu.tar.gz" | cut -d '"' -f 4 | head -n 1 || true)
        [[ -z "$url" ]] && { log_err "URL Qdrant non trovato."; return 1; }
        curl -fSL "$url" -o /tmp/qdrant.tar.gz
        tar -xzf /tmp/qdrant.tar.gz -C "$QDRANT_DIR" && rm -f /tmp/qdrant.tar.gz
        chmod +x "${QDRANT_DIR}/qdrant"
    fi
    cat > "${QDRANT_DIR}/config/config.yaml" <<EOF
storage:
  storage_path: ${QDRANT_DIR}/data
  on_disk_payload: true
service:
  http_port: ${QDRANT_HTTP_PORT}
  grpc_port: ${QDRANT_GRPC_PORT}
log_level: INFO
EOF
    chown -R "${AI_USER}:${AI_GROUP}" "$QDRANT_DIR"
    cat > /etc/systemd/system/qdrant.service <<EOF
[Unit]
Description=Qdrant Vector Database
After=network-online.target
[Service]
Type=simple
User=${AI_USER}
Group=${AI_GROUP}
WorkingDirectory=${QDRANT_DIR}
ExecStart=${QDRANT_DIR}/qdrant --config-path ${QDRANT_DIR}/config/config.yaml
Restart=always
RestartSec=5
LimitNOFILE=65535
[Install]
WantedBy=multi-user.target
EOF
    apply_selinux_bin_context "${QDRANT_DIR}/qdrant"
    open_firewall_port "$QDRANT_HTTP_PORT"; open_firewall_port "$QDRANT_GRPC_PORT"
    systemctl daemon-reload; systemctl enable --now qdrant.service
    wait_for_port "$QDRANT_HTTP_PORT" 60 || true
    init_qdrant_kb
}
remove_qdrant() { require_root; systemctl disable --now qdrant.service 2>/dev/null || true; rm -f /etc/systemd/system/qdrant.service; close_firewall_port "$QDRANT_HTTP_PORT"; close_firewall_port "$QDRANT_GRPC_PORT"; [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$QDRANT_DIR"; systemctl daemon-reload; }
test_qdrant() { curl -fsS -m 5 "http://127.0.0.1:${QDRANT_HTTP_PORT}/collections/${QDRANT_KB_COLLECTION}" >/dev/null && echo "[OK] qdrant KB presente" || echo "[WARN] qdrant KB assente"; }
customize_qdrant() { customize_dashboard; }

install_searxng() {
    require_root; ensure_base_stack
    dnf install -y python3 python3-devel python3-pip python3-babel git gcc libxslt-devel zlib-devel libffi-devel openssl-devel valkey >/dev/null
    id searxng >/dev/null 2>&1 || useradd --shell /sbin/nologin --system --home-dir "$SEARXNG_DIR" searxng
    mkdir -p "$SEARXNG_DIR" "$SEARXNG_CONF_DIR"
    chown -R searxng:searxng "$SEARXNG_DIR" "$SEARXNG_CONF_DIR"
    su -s /bin/bash searxng -c "set -e; SRC='${SEARXNG_DIR}/searxng-src'; VENV='${SEARXNG_DIR}/searx-pyenv'; [[ -d \"\$SRC\" ]] || git clone --depth 1 https://github.com/searxng/searxng.git \"\$SRC\"; [[ -d \"\$VENV\" ]] || python3 -m venv \"\$VENV\"; source \"\$VENV/bin/activate\"; pip install -U --quiet pip setuptools wheel pyyaml msgspec typing-extensions pybind11; cd \"\$SRC\" && pip install --use-pep517 --no-build-isolation -e ."
    cat > "${SEARXNG_CONF_DIR}/settings.yml" <<EOF
use_default_settings: true
general:
  debug: false
  instance_name: "SearXNG"
search:
  safe_search: 2
  autocomplete: 'duckduckgo'
  formats: [html, json]
server:
  secret_key: "${SEARXNG_SECRET_KEY:-}"
  limiter: false
  port: ${SEARXNG_PORT}
  bind_address: "${SEARXNG_BIND}"
valkey:
  url: valkey://localhost:6379/0
EOF
    chown -R searxng:searxng "$SEARXNG_CONF_DIR"
    cat > /etc/systemd/system/searxng.service <<EOF
[Unit]
Description=SearXNG Metasearch Engine
After=network-online.target valkey.service
[Service]
Type=simple
User=searxng
Group=searxng
WorkingDirectory=${SEARXNG_DIR}/searxng-src
Environment="SEARXNG_SETTINGS_PATH=${SEARXNG_CONF_DIR}/settings.yml"
ExecStart=${SEARXNG_DIR}/searx-pyenv/bin/python searx/webapp.py
Restart=always
RestartSec=5
[Install]
WantedBy=multi-user.target
EOF
    systemctl enable --now valkey.service 2>/dev/null || true
    systemctl daemon-reload; systemctl enable --now searxng.service
}
remove_searxng() { require_root; systemctl disable --now searxng.service 2>/dev/null || true; rm -f /etc/systemd/system/searxng.service; [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$SEARXNG_DIR" "$SEARXNG_CONF_DIR"; systemctl daemon-reload; }
test_searxng() { systemctl is-active --quiet searxng.service && echo "[OK] searxng attivo" || echo "[WARN] searxng non attivo"; }
customize_searxng() { customize_dashboard; }

install_surrealdb() {
    require_root; ensure_base_stack
    mkdir -p "${SURREAL_DIR}/data" "${SURREAL_DIR}/bin"
    if [[ ! -x "${SURREAL_DIR}/bin/surreal" ]]; then
        curl -sSf https://install.surrealdb.com | sh >/dev/null 2>&1 || true
        local found=""
        for cand in /usr/local/bin/surreal "${HOME}/.surrealdb/surreal"; do [[ -f "$cand" ]] && { found="$cand"; break; }; done
        [[ -z "$found" ]] && { log_err "Binario surreal non trovato."; return 1; }
        cp "$found" "${SURREAL_DIR}/bin/surreal"; chmod +x "${SURREAL_DIR}/bin/surreal"
    fi
    chown -R "${AI_USER}:${AI_GROUP}" "$SURREAL_DIR"
    cat > /etc/systemd/system/surrealdb.service <<EOF
[Unit]
Description=SurrealDB
After=network-online.target
[Service]
Type=simple
User=${AI_USER}
Group=${AI_GROUP}
WorkingDirectory=${SURREAL_DIR}
ExecStart=${SURREAL_DIR}/bin/surreal start --log info --user ${SURREAL_USER} --pass ${SURREAL_PASS:-} --bind 127.0.0.1:${SURREAL_PORT} surrealkv://${SURREAL_DIR}/data/surreal.db
Restart=always
RestartSec=5
[Install]
WantedBy=multi-user.target
EOF
    apply_selinux_bin_context "${SURREAL_DIR}/bin(/.*)?"
    systemctl daemon-reload; systemctl enable --now surrealdb.service
    wait_for_port "$SURREAL_PORT" 90 || true
    init_surreal_kb
}
remove_surrealdb() { require_root; systemctl disable --now surrealdb.service 2>/dev/null || true; rm -f /etc/systemd/system/surrealdb.service; [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$SURREAL_DIR"; systemctl daemon-reload; }
test_surrealdb() { systemctl is-active --quiet surrealdb.service && echo "[OK] surrealdb attivo" || echo "[WARN] surrealdb non attivo"; }
customize_surrealdb() { customize_dashboard; }

install_dify() {
    require_root; ensure_base_stack
    local primary_ip
    primary_ip=$(hostname -I 2>/dev/null | awk '{print $1}'); primary_ip="${primary_ip:-127.0.0.1}"
    command -v docker >/dev/null 2>&1 || dnf install -y docker docker-compose-plugin python3-pyyaml >/dev/null
    systemctl enable --now docker >/dev/null 2>&1 || true
    mkdir -p "$DIFY_DIR"
    curl -fsSL https://raw.githubusercontent.com/langgenius/dify/main/docker/docker-compose.yaml -o "${DIFY_DIR}/docker-compose.yml"
    curl -fsSL https://raw.githubusercontent.com/langgenius/dify/main/docker/.env.example -o "${DIFY_DIR}/.env"
    sed -i "s/^EXPOSE_NGINX_PORT=.*/EXPOSE_NGINX_PORT=${DIFY_PORT}/" "${DIFY_DIR}/.env"
    sed -i "s/^SECRET_KEY=.*/SECRET_KEY=${DIFY_SECRET_KEY:-}/" "${DIFY_DIR}/.env"
    open_firewall_port "$DIFY_PORT"
    (cd "$DIFY_DIR" && docker compose up -d)
    log_ok "Dify avviato su http://${primary_ip}:${DIFY_PORT}"
}
remove_dify() { require_root; [[ -d "$DIFY_DIR" ]] && (cd "$DIFY_DIR" && docker compose down --remove-orphans >/dev/null 2>&1 || true); close_firewall_port "$DIFY_PORT"; [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$DIFY_DIR"; }
test_dify() { curl -fsS -m 5 "http://127.0.0.1:${DIFY_PORT}/" >/dev/null && echo "[OK] dify raggiungibile" || echo "[WARN] dify non risponde"; }
customize_dify() { customize_dashboard; }

install_forge() {
    require_root; ensure_base_stack
    local primary_ip
    primary_ip=$(hostname -I 2>/dev/null | awk '{print $1}'); primary_ip="${primary_ip:-127.0.0.1}"
    systemctl stop homelab-ai-forge.service 2>/dev/null || true
    dnf install -y wget git mesa-libGL glib2 bc curl psmisc gperftools-libs python3 >/dev/null
    command -v uv >/dev/null 2>&1 || curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR="/usr/local/bin" sh >/dev/null
    id forge >/dev/null 2>&1 || useradd -r -m -s /sbin/nologin forge
    mkdir -p "$FORGE_DIR" "${FORGE_DIR}/models/Stable-diffusion"
    chown -R forge:forge "$FORGE_DIR" "/home/forge"
    [[ -d "${FORGE_DIR}/.git" ]] || su -s /bin/bash forge -c "git clone -q https://github.com/lllyasviel/stable-diffusion-webui-forge.git '${FORGE_DIR}'"
    cat > /etc/systemd/system/homelab-ai-forge.service <<EOF
[Unit]
Description=Stable Diffusion WebUI Forge
After=network-online.target
[Service]
Type=simple
User=forge
Group=forge
WorkingDirectory=${FORGE_DIR}
ExecStart=/bin/bash ${FORGE_DIR}/webui.sh --api --listen --port ${FORGE_PORT} --skip-install --theme dark
Restart=on-failure
RestartSec=10
[Install]
WantedBy=multi-user.target
EOF
    open_firewall_port "$FORGE_PORT"
    systemctl daemon-reload; systemctl enable --now homelab-ai-forge.service
    log_ok "Forge avviato su http://${primary_ip}:${FORGE_PORT}"
}
remove_forge() { require_root; systemctl disable --now homelab-ai-forge.service 2>/dev/null || true; rm -f /etc/systemd/system/homelab-ai-forge.service; close_firewall_port "$FORGE_PORT"; [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$FORGE_DIR"; systemctl daemon-reload; }
test_forge() { systemctl is-active --quiet homelab-ai-forge.service && echo "[OK] forge attivo" || echo "[WARN] forge non attivo"; }
customize_forge() { customize_dashboard; }

install_kb() { require_root; ensure_base_stack; init_surreal_kb; init_qdrant_kb; write_common_env; log_ok "KB pronta."; }
remove_kb() { log_warn "Il vault non si rimuove con remove."; }
test_kb() { [[ -f "${KB_DIR}/INDEX.md" ]] && echo "[OK] vault KB presente" || echo "[WARN] vault KB assente"; }
test_kb_action() { test_kb; }
customize_kb() { customize_dashboard; }

# ==============================================================================
# DISPATCH, HELP GERARCHICO & CLI
# ==============================================================================
run_program_action() {
    local prog="$1" act="$2"
    [[ "$prog" == "kb" && "$act" == "test" ]] && act="test_kb_action"
    case "$prog" in
        dashboard|olo|unsloth|opencode|claude|tika|qdrant|searxng|surrealdb|dify|forge|kb)
            "${act}_${prog}"
            ;;
        all)
            local p
            for p in dashboard olo unsloth opencode claude tika qdrant searxng surrealdb dify forge kb; do
                echo "--- [$act] $p ---"
                "${act}_${p}"
            done
            ;;
        *) log_err "Programma sconosciuto: $prog"; exit 1 ;;
    esac
}

verify_stack() {
    detect_hw_sw
    local p
    for p in dashboard olo unsloth opencode claude tika qdrant searxng surrealdb dify forge kb; do
        echo ">>> $p"
        "test_${p}" || true
    done
}

show_help() {
    local topic="${1:-}"
    local subtopic="${2:-}"

    case "$topic" in
        "")
            cat <<EOF
Fedora AI Stack v${SCRIPT_VERSION} — CLI Gerarchica (senza Colibri, OpenCode + SSH project init)

Uso:
  sudo ./fedora-ai-stack.sh help [COMANDO|PROGRAMMA] [AZIONE]
  sudo ./fedora-ai-stack.sh [COMANDO] [PROGRAMMA|all] [OPZIONI]
  sudo ./fedora-ai-stack.sh project-init <nome-progetto>

Comandi principali:
  install       Installa o configura un componente o 'all'
  remove        Rimuove servizio, unit systemd e wrapper (supporta --purge)
  verify        Verifica HW/SW, servizi e KB (alias: check, doctor)
  project-init  Crea /opt/ai-shared/project/<nome>/target.env (0600) + AGENTS.md
  help          Mostra questo aiuto o il dettaglio di un comando/programma

Programmi:
  all, dashboard, olo, unsloth, opencode, claude, tika, qdrant, searxng,
  surrealdb, dify, forge, kb

Opzioni globali:
  --purge       Elimina anche dati, repository o venv con 'remove'
  --subnet CIDR Sottorete firewalld consentita (default ${LAN_SUBNET})

Approfondimenti:
  ./fedora-ai-stack.sh help install
  ./fedora-ai-stack.sh help opencode
  ./fedora-ai-stack.sh help project-init
  ./fedora-ai-stack.sh help kb
EOF
            ;;

        install|remove|verify|check|doctor)
            case "$topic" in
                install)
                    cat <<EOF
Comando: install [PROGRAMMA|all]
  Installa o configura uno o tutti i componenti in modo idempotente.
  - 'opencode': interroga /v1/models di Unsloth, configura coder/reasoning/fast,
    OpenCode Zen (free) e wrapper /usr/local/bin/opencode-smart.
  - 'claude': aggiorna ~/.claude/settings.json puntando a Unsloth (senza Colibri).
  - 'kb': inizializza /opt/ai-shared/knowledge (symlink /opt/ai-shared/know), Qdrant e SurrealDB.
EOF
                    ;;
                remove)
                    cat <<EOF
Comando: remove [PROGRAMMA|all] [--purge]
  Ferma e disabilita il servizio systemd, rimuove unit e wrapper.
  Con --purge elimina anche directory dati, repository o venv del componente.
  Nota legacy: per residui di vecchie installazioni esiste la funzione interna remove_colibri.
EOF
                    ;;
                verify|check|doctor)
                    cat <<EOF
Comando: verify [PROGRAMMA|all]
  Rileva HW/SW (CPU, RAM, GPU Vulkan, firewalld, SELinux) e verifica porte,
  unit systemd, collezione Qdrant e tabelle SurrealDB.
EOF
                    ;;
            esac
            ;;

        project-init)
            cat <<EOF
Comando: project-init <nome-progetto>
  Prepara la cartella locale /opt/ai-shared/project/<nome-progetto>/ senza container locali:
  - target.env (chmod 600): SSH_HOST, SSH_PORT, SSH_USER, SSH_KEY, REMOTE_WORKDIR
  - AGENTS.md: regole per eseguire build/edit/test sul container remoto via SSH
    e consultare /opt/ai-shared/know tramite Memory Gatekeeper.
EOF
            ;;

        opencode)
            cat <<EOF
Programma: opencode
  Azioni: install | remove | verify
  Variabili: OPENCODE_ZEN_API_KEY, OPENCODE_ZEN_MODEL, OPENCODE_DEFAULT_CONTEXT,
             OPENCODE_DEFAULT_OUTPUT, UNSLOTH_API_TOKEN
  File: ~/.config/opencode/opencode.json (0600), /usr/local/bin/opencode-smart
EOF
            ;;

        unsloth)
            cat <<EOF
Programma: unsloth
  Azioni: install | remove | verify
  Endpoint: http://127.0.0.1:${UNSLOTH_PORT}/v1/models
  Dati/env: ${UNSLOTH_DIR}/studio-data, ${COMMON_ENV}
EOF
            ;;

        claude)
            cat <<EOF
Programma: claude
  Azioni: install | remove | verify
  Configura ANTHROPIC_BASE_URL (Unsloth), CLAUDE_CODE_MAX_CONTEXT_TOKENS e
  CLAUDE_CODE_MAX_OUTPUT_TOKENS preservando MCP e permessi esistenti.
EOF
            ;;

        kb|qdrant|surrealdb)
            cat <<EOF
Programma: ${topic}
  Vault: ${KB_DIR} (symlink /opt/ai-shared/know)
  Qdrant: http://127.0.0.1:${QDRANT_HTTP_PORT} (collection: ${QDRANT_KB_COLLECTION}, dim: ${QDRANT_KB_VECTOR_SIZE})
  SurrealDB: http://127.0.0.1:${SURREAL_PORT} (ns: ${KB_NS}, db: ${KB_DB})
EOF
            ;;

        dashboard|olo|tika|searxng|dify|forge)
            cat <<EOF
Programma: ${topic}
  Azioni: install | remove | verify
  Dettagli in ${STATE_CONF} e ${COMMON_ENV} (subtopic: ${subtopic:-default}).
EOF
            ;;

        *)
            log_warn "Argomento help sconosciuto: '${topic}' (usa './fedora-ai-stack.sh help')."
            ;;
    esac
}

[[ "$#" -eq 0 ]] && { show_help; exit 0; }

case "$1" in
    help|-h|--help)
        shift
        show_help "${1:-}" "${2:-}"
        exit 0
        ;;
    project-init)
        require_root; load_config; ensure_base_stack
        init_project_ssh "${2:-}"
        exit 0
        ;;
    install|remove|verify|check|doctor)
        ACTION="$1"
        [[ "$ACTION" == "check" || "$ACTION" == "doctor" ]] && ACTION="verify"
        shift
        ;;
    *) log_err "Comando non riconosciuto: $1"; show_help; exit 1 ;;
esac

if [[ "$#" -gt 0 && ! "$1" =~ ^-- ]]; then
    TARGET_PROG="$1"; shift
fi

while [[ "$#" -gt 0 ]]; do
    case "$1" in
        --purge) PURGE_DATA=1; shift ;;
        --subnet) LAN_SUBNET="${2:-$LAN_SUBNET}"; shift 2 ;;
        *) log_warn "Opzione ignorata: $1"; shift ;;
    esac
done

load_config

case "$ACTION" in
    install) require_root; run_program_action "$TARGET_PROG" "install" ;;
    remove)  require_root; run_program_action "$TARGET_PROG" "remove" ;;
    verify)
        if [[ "$TARGET_PROG" == "all" ]]; then verify_stack
        else "test_${TARGET_PROG}" || true; fi
        ;;
esac
