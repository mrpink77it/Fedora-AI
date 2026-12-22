#!/usr/bin/env bash
# ==============================================================================
# fedora-ai-stack.sh  v2.0.1 "AUTOCONFIG"
# Workstation AI Installer - Fedora 45 + Olo Desktop (BeOS spirit)
# Componenti: Olo Desktop, Unsloth Studio, Colibri, Apache Tika, Claude Code,
#             Qdrant, SearXNG, SurrealDB, Dify, SD WebUI Forge, Web Dashboard
# ==============================================================================
set -euo pipefail

SCRIPT_VERSION="2.1.0"
CONFIG_DIR="/etc/fedora-ai-stack"
STATE_CONF="${CONFIG_DIR}/stack.conf"
SECRETS_CONF="${CONFIG_DIR}/secrets.env"
CRED_FILE="${CONFIG_DIR}/CREDENZIALI.md"
COMMON_ENV="/opt/ai-shared/ai-common.env"
LOG_DIR="/var/log/fedora-ai-stack"
# FIX 1: non creare dir di config se non siamo root (evita errori criptici
# prima del require_root); la creazione vera avviene in require_root.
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

COLIBRI_REPO="${COLIBRI_REPO:-https://github.com/JustVugg/colibri.git}"
COLIBRI_DIR="${COLIBRI_DIR:-/opt/colibri}"
COLIBRI_PORT="${COLIBRI_PORT:-8080}"
COLIBRI_MODEL="${COLIBRI_MODEL:-auto}"
COLIBRI_MODEL_DIR="${COLIBRI_MODEL_DIR:-/opt/ai-shared/colibri-models}"

TIKA_VERSION="${TIKA_VERSION:-3.3.2}"
TIKA_DIR="${TIKA_DIR:-/opt/tika}"
TIKA_STATE_DIR="${TIKA_STATE_DIR:-/var/lib/tika}"
TIKA_PORT="${TIKA_PORT:-9998}"
TIKA_BIND="${TIKA_BIND:-127.0.0.1}"

CLAUDE_NODE_VER="${CLAUDE_NODE_VER:-v22.24.0}"
CLAUDE_PREFIX="${CLAUDE_PREFIX:-/opt/claude-global}"
CLAUDE_BASE_URL="${CLAUDE_BASE_URL:-}"
CLAUDE_MODEL="${CLAUDE_MODEL:-}"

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

PURGE_DATA=0
TARGET_PROG="all"
ACTION=""

PROGRAMS=(dashboard olo unsloth colibri tika claude qdrant searxng surrealdb dify forge kb)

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
    grep -qE '^UNSLOTH_PASS='     "$SECRETS_CONF" || { echo "UNSLOTH_PASS=\"$(gen_secret 16)\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^SURREAL_PASS='     "$SECRETS_CONF" || { echo "SURREAL_PASS=\"$(gen_secret 16)\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^SURREAL_USER='     "$SECRETS_CONF" || { echo "SURREAL_USER=\"${SURREAL_USER}\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^DIFY_SECRET_KEY='  "$SECRETS_CONF" || { echo "DIFY_SECRET_KEY=\"$(gen_secret 32)\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^DIFY_ADMIN_PASS='  "$SECRETS_CONF" || { echo "DIFY_ADMIN_PASS=\"$(gen_secret 12)\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^DIFY_ADMIN_EMAIL=' "$SECRETS_CONF" || { echo "DIFY_ADMIN_EMAIL=\"${DIFY_ADMIN_EMAIL}\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^CLAUDE_AUTH_TOKEN=' "$SECRETS_CONF" || { echo "CLAUDE_AUTH_TOKEN=\"sk-local-$(gen_secret 16)\"" >> "$SECRETS_CONF"; changed=1; }
    grep -qE '^SEARXNG_SECRET_KEY=' "$SECRETS_CONF" || { echo "SEARXNG_SECRET_KEY=\"$(gen_secret 32)\"" >> "$SECRETS_CONF"; changed=1; }
    chmod 600 "$SECRETS_CONF"
    # shellcheck disable=SC1090
    source "$SECRETS_CONF"
    [[ "$changed" -eq 1 ]] && log_ok "Segreti generati automaticamente in ${SECRETS_CONF} (chmod 600)."
    return 0
}

write_credentials_file() {
    cat > "$CRED_FILE" <<EOF
# Credenziali Fedora AI Stack v${SCRIPT_VERSION}
> FILE GENERATO AUTOMATICAMENTE - accesso limitato a root (chmod 600).

| Componente | Utente | Password/Token |
|---|---|---|
| Unsloth Studio | (web) | ${UNSLOTH_PASS} |
| SurrealDB | ${SURREAL_USER} | ${SURREAL_PASS} |
| Dify console | ${DIFY_ADMIN_EMAIL} | ${DIFY_ADMIN_PASS} |
| Claude Code token | - | ${CLAUDE_AUTH_TOKEN} |
| SearXNG secret_key | - | ${SEARXNG_SECRET_KEY} |
| Dify SECRET_KEY (app) | - | ${DIFY_SECRET_KEY} |

Endpoint (vedi anche /opt/ai-shared/ai-common.env):
- Colibri OpenAI:    http://127.0.0.1:${COLIBRI_PORT}/v1
- Colibri Anthropic: http://127.0.0.1:${COLIBRI_PORT}
- Unsloth Studio:    http://127.0.0.1:${UNSLOTH_PORT}
- Tika:              http://127.0.0.1:${TIKA_PORT}
- Qdrant:            http://127.0.0.1:${QDRANT_HTTP_PORT}
- SurrealDB:         http://127.0.0.1:${SURREAL_PORT}
- SearXNG:           http://127.0.0.1:${SEARXNG_PORT}
- Dify:              http://127.0.0.1:${DIFY_PORT}
- Forge:             http://127.0.0.1:${FORGE_PORT}
- Dashboard:         http://127.0.0.1:${DASHBOARD_PORT}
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
COLIBRI_REPO="${COLIBRI_REPO}"
COLIBRI_DIR="${COLIBRI_DIR}"
COLIBRI_PORT="${COLIBRI_PORT}"
COLIBRI_MODEL="${COLIBRI_MODEL}"
COLIBRI_MODEL_DIR="${COLIBRI_MODEL_DIR}"
TIKA_VERSION="${TIKA_VERSION}"
TIKA_DIR="${TIKA_DIR}"
TIKA_STATE_DIR="${TIKA_STATE_DIR}"
TIKA_PORT="${TIKA_PORT}"
TIKA_BIND="${TIKA_BIND}"
CLAUDE_NODE_VER="${CLAUDE_NODE_VER}"
CLAUDE_PREFIX="${CLAUDE_PREFIX}"
CLAUDE_BASE_URL="${CLAUDE_BASE_URL}"
CLAUDE_MODEL="${CLAUDE_MODEL}"
QDRANT_DIR="${QDRANT_DIR}"
QDRANT_HTTP_PORT="${QDRANT_HTTP_PORT}"
QDRANT_GRPC_PORT="${QDRANT_GRPC_PORT}"
QDRANT_KB_COLLECTION="${QDRANT_KB_COLLECTION}"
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
EOF
    chmod 640 "$STATE_CONF"
}

load_config() {
    [[ -f "$STATE_CONF" ]] && source "$STATE_CONF" || true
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
            local joined; joined=$(IFS=,; echo "${indices[*]}")
            echo "$joined"; return 0
        fi
    fi
    echo ""
}

detect_colibri_model() {
    local ram_gb
    ram_gb=$(awk '/MemTotal/ {printf "%d", $2/1048576}' /proc/meminfo 2>/dev/null || echo 8)
    if   [[ "$ram_gb" -ge 28 ]]; then echo "qwen4-35b"
    elif [[ "$ram_gb" -ge 20 ]]; then echo "qwen36-35b"
    elif [[ "$ram_gb" -ge 12 ]]; then echo "bonsai-27b"
    elif [[ "$ram_gb" -ge 6  ]]; then echo "bonsai-9b"
    else                              echo "bonsai-4b"
    fi
}

detect_hw_sw() {
    echo "======================================================================"
    echo " RILEVAMENTO HARDWARE & SOFTWARE (FEDORA 45 + OLO DESKTOP) - v${SCRIPT_VERSION}"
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
    echo "Modello Colibri auto-selezionato: $(detect_colibri_model)"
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

    if [[ ! -f "${KB_DIR}/INDEX.md" ]]; then
        cat > "${KB_DIR}/INDEX.md" <<'KBEOF'
# Knowledge Vault - Indice Generale

Banca dati di file e oggetti condivisa da tutti i componenti dello stack.

| Cartella | Contenuto | Consumers |
|---|---|---|
| projects/ | Un progetto per cartella: docs (.md), pdf/, images/, snippets/ | Dify, Claude Code, agent |
| shared/ | Documenti trasversali, manuali, procedure | tutti |
| inbox/ | Deposito provvisorio (Tika estrae il testo in .md) | Tika -> projects |
| snippets/ | Frammenti di codice riutilizzabili | Claude Code, Dify |
| models/ | Modelli HF/Colibri/Forge condivisi | Unsloth, Colibri, Forge |
| archive/ | Materiale storicizzato | - |

Oggetti strutturati (record) in SurrealDB: namespace ai_stack, database knowledge.
Ricerca semantica: Qdrant collection kb_chunks.
KBEOF
    fi

    for sub in projects shared inbox; do
        local f="${KB_DIR}/${sub}/README.md"
        if [[ ! -f "$f" ]]; then
            cat > "$f" <<EOF
# ${sub^} - Vault Fedora AI Stack

Struttura prevista per ogni progetto:

- docs/      testi in Markdown (.md), versione "pulita" dei documenti
- pdf/       PDF impaginati e puliti esportati dai .md
- images/    immagini, schematiche, screenshot
- snippets/  frammenti di codice (.sh, .py, .json, .yaml)

I record SurrealDB (project, document, snippet, asset) puntano a questi file.
EOF
        fi
    done

    if [[ ! -d "${KB_DIR}/projects/fedora-ai-stack" ]]; then
        mkdir -p "${KB_DIR}/projects/fedora-ai-stack"/{docs,pdf,images,snippets}
        cat > "${KB_DIR}/projects/fedora-ai-stack/docs/00-OVERVIEW.md" <<'KBEOF'
# Progetto: Fedora AI Stack

Stack AI locale autoconfigurante per Fedora 45.

## Componenti
- Colibri: inferenza LLM (API OpenAI + Anthropic) - http://127.0.0.1:8080
- Unsloth Studio: inference/fine-tuning UI - http://127.0.0.1:8888
- Qdrant: ricerca vettoriale - http://127.0.0.1:6333
- SurrealDB: oggetti/progetti/knowledge graph - http://127.0.0.1:8000
- Tika: estrazione testo da PDF/Office - http://127.0.0.1:9998
- SearXNG: ricerca web - http://127.0.0.1:8889
- Dify: orchestrazione workflow RAG - http://127.0.0.1:9111
- SD Forge: generazione immagini - http://127.0.0.1:7860
KBEOF
        printf '#!/usr/bin/env bash\necho "ciao dal vault"\n' > "${KB_DIR}/projects/fedora-ai-stack/snippets/hello.sh"
    fi

    chown -R "${AI_USER}:${AI_GROUP}" "$KB_DIR"
    chmod -R 2775 "$KB_DIR"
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
        usermod -aG "$AI_GROUP" "$SUDO_USER" 2>/dev/null || true
    fi
    usermod -aG video,render "$AI_USER" 2>/dev/null || true

    mkdir -p /opt/ai-shared/huggingface/hub /opt/ai-shared/datasets /opt/ai-shared/telemetry
    chown -R "root:${AI_GROUP}" /opt/ai-shared
    chmod -R 2775 /opt/ai-shared

    ensure_secrets
    ensure_kb_vault

    VULKAN_GPU_LIST="$(detect_vulkan_gpus || true)"
    [[ "${COLIBRI_MODEL}" == "auto" ]] && COLIBRI_MODEL="$(detect_colibri_model)"
    [[ -z "${CLAUDE_BASE_URL}" ]] && CLAUDE_BASE_URL="http://127.0.0.1:${COLIBRI_PORT}"
    [[ -z "${CLAUDE_MODEL}" ]] && CLAUDE_MODEL="${COLIBRI_MODEL}"

    write_common_env
    write_credentials_file
    systemctl enable --now firewalld >/dev/null 2>&1 || true
    save_config
}

# ==============================================================================
# SURREALDB: inizializzazione automatica della banca dati del vault
# ==============================================================================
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

DEFINE FIELD IF NOT EXISTS title    ON document TYPE string;
DEFINE FIELD IF NOT EXISTS path     ON document TYPE string;
DEFINE FIELD IF NOT EXISTS mime     ON document OPTION true;
DEFINE FIELD IF NOT EXISTS project  ON document TYPE string;
DEFINE FIELD IF NOT EXISTS tags     ON document FLEXIBLE TYPE array;
DEFINE FIELD IF NOT EXISTS content  ON document OPTION true;
DEFINE FIELD IF NOT EXISTS lang     ON snippet;
DEFINE FIELD IF NOT EXISTS code     ON snippet;
DEFINE FIELD IF NOT EXISTS kind     ON asset;
DEFINE FIELD IF NOT EXISTS status   ON task;
DEFINE FIELD IF NOT EXISTS created  ON table datetime DEFAULT time::now();

UPSERT project:fedora_ai_stack SET
    name = 'Fedora AI Stack',
    description = 'Stack AI locale autoconfigurante (Colibri, Unsloth, Qdrant, SurrealDB, Tika, SearXNG, Dify, Forge)',
    status = 'active';

UPSERT document:kb_readme SET
    title = 'Knowledge Vault INDEX',
    path = '${KB_DIR}/INDEX.md',
    mime = 'text/markdown',
    project = 'fedora_ai_stack',
    tags = ['index','vault'];

UPSERT snippet:hello_sh SET
    lang = 'bash',
    title = 'hello.sh',
    path = '${KB_DIR}/projects/fedora-ai-stack/snippets/hello.sh',
    project = 'fedora_ai_stack';
" >/dev/null 2>&1 || log_warn "Alcune definizioni SurrealDB non applicate (verificare credenziali)."
    log_ok "SurrealDB: tabelle project/document/snippet/asset/task/modelreg pronte."
}

# ==============================================================================
# QDRANT: creazione automatica della collezione per ricerca semantica del vault
# ==============================================================================
init_qdrant_kb() {
    log_info "Inizializzazione collezione Qdrant '${QDRANT_KB_COLLECTION}'..."
    wait_for_port "$QDRANT_HTTP_PORT" 60 || { log_warn "Qdrant non risponde, init collection rinviata."; return 0; }
    curl -sS -m 15 -X PUT "http://127.0.0.1:${QDRANT_HTTP_PORT}/collections/${QDRANT_KB_COLLECTION}" \
        -H 'Content-Type: application/json' \
        -d "{\"vectors\": {\"size\": ${QDRANT_KB_VECTOR_SIZE}, \"distance\": \"Dot\"}}" >/dev/null 2>&1 || true
    log_ok "Qdrant: collection '${QDRANT_KB_COLLECTION}' verificata/creata."
}

# ==============================================================================
# ENV COMUNE: mappa di interconnessione letta da tutti i componenti
# ==============================================================================
write_common_env() {
    local primary_ip
    primary_ip=$(hostname -I 2>/dev/null | awk '{print $1}'); primary_ip="${primary_ip:-127.0.0.1}"
    cat > "$COMMON_ENV" <<EOF
# File generato da fedora-ai-stack.sh v${SCRIPT_VERSION} - NON modificare a mano
# Variabili d'ambiente condivise da tutti i componenti dello stack.

# --- Path e cache condivise ---
AI_SHARED_DIR=/opt/ai-shared
HF_HOME=/opt/ai-shared/huggingface
HF_HUB_CACHE=/opt/ai-shared/huggingface/hub
HF_DATASETS_CACHE=/opt/ai-shared/datasets
KB_DIR=${KB_DIR}
COLIBRI_MODEL_DIR=${COLIBRI_MODEL_DIR}
UNSLOTH_STUDIO_HOME=${UNSLOTH_DIR}/studio-data

# --- Segreti (fonte: secrets.env) ---
UNSLOTH_STUDIO_PASSWORD=${UNSLOTH_PASS}
CLAUDE_AUTH_TOKEN=${CLAUDE_AUTH_TOKEN}
SURREAL_USER=${SURREAL_USER}
SURREAL_PASS=${SURREAL_PASS}
DIFY_SECRET_KEY=${DIFY_SECRET_KEY}
DIFY_ADMIN_EMAIL=${DIFY_ADMIN_EMAIL}
DIFY_ADMIN_PASS=${DIFY_ADMIN_PASS}
SEARXNG_SECRET_KEY=${SEARXNG_SECRET_KEY}

# --- Endpoint dei servizi (interconnessione) ---
UNSLOTH_URL=http://127.0.0.1:${UNSLOTH_PORT}
COLIBRI_URL=http://127.0.0.1:${COLIBRI_PORT}
COLIBRI_OPENAI_URL=http://127.0.0.1:${COLIBRI_PORT}/v1
COLIBRI_ANTHROPIC_URL=http://127.0.0.1:${COLIBRI_PORT}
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

# --- Claude Code (backend: Colibri, API Anthropic-compatible) ---
ANTHROPIC_BASE_URL=${CLAUDE_BASE_URL}
ANTHROPIC_AUTH_TOKEN=${CLAUDE_AUTH_TOKEN}
ANTHROPIC_MODEL=${CLAUDE_MODEL}

# --- Colibri / GPU ---
COLIBRI_MODEL=${COLIBRI_MODEL}
COLIBRI_BACKEND=vulkan
COLIBRI_GPU_LIST=${VULKAN_GPU_LIST:-}
EOF
    chown "${AI_USER}:${AI_GROUP}" "$COMMON_ENV"
    chmod 640 "$COMMON_ENV"
}

# ==============================================================================
# 0A. WEB DASHBOARD (stile Olo/Haiku - telemetria HW + stato servizi + KB)
# ==============================================================================
install_dashboard() {
    require_root
    ensure_base_stack
    log_info "Installazione Web Dashboard in ${DASHBOARD_DIR}..."
    systemctl stop fedora-ai-dashboard.service 2>/dev/null || true
    mkdir -p "$DASHBOARD_DIR"

    cat > "${DASHBOARD_DIR}/server.py" <<'PYEOF'
#!/usr/bin/env python3
import json, os, re, socket, subprocess, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

STATE_CONF = "/etc/fedora-ai-stack/stack.conf"
AI_SHARED_DIR = "/opt/ai-shared"

def load_stack_conf():
    cfg = {"DASHBOARD_PORT": "9001", "UNSLOTH_PORT": "8888", "COLIBRI_PORT": "8080",
           "TIKA_PORT": "9998", "QDRANT_HTTP_PORT": "6333", "QDRANT_GRPC_PORT": "6334",
           "SEARXNG_PORT": "8889", "SURREAL_PORT": "8000", "DIFY_PORT": "9111",
           "FORGE_PORT": "7860", "OLO_TARGET_USER": "root",
           "OLO_USER_SERVICES": "olo-session.service"}
    try:
        for line in open(STATE_CONF, encoding="utf-8", errors="ignore"):
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                cfg[k.strip()] = v.strip().strip('"').strip("'")
    except OSError:
        pass
    return cfg

def check_tcp_port(port):
    try:
        with socket.create_connection(("127.0.0.1", int(port)), timeout=0.35):
            return True
    except Exception:
        return False

def get_host_ips():
    ips = ["127.0.0.1"]
    try:
        for ip in subprocess.check_output(["hostname", "-I"], text=True, timeout=2).split():
            if ":" not in ip and ip not in ips:
                ips.append(ip)
    except Exception:
        pass
    return ips

def get_cpu_metrics():
    def rd():
        p = open("/proc/stat").readline().split()[1:9]
        v = [int(x) for x in p]
        return v[3] + v[4], sum(v)
    i1, t1 = rd(); time.sleep(0.12); i2, t2 = rd()
    dt = max(1, t2 - t1); usage = round(100.0 * (1 - max(0, i2 - i1) / dt), 1)
    l1, l5, l15 = os.getloadavg()
    return {"usage_pct": usage, "cores": os.cpu_count() or 1, "load": [round(l1,2), round(l5,2), round(l15,2)]}

def get_ram_metrics():
    info = {}
    for line in open("/proc/meminfo"):
        p = line.split()
        if len(p) >= 2: info[p[0].rstrip(":")] = int(p[1]) * 1024
    total = info.get("MemTotal", 1); avail = info.get("MemAvailable", 0)
    used = max(0, total - avail)
    return {"total_gb": round(total/1024**3, 2), "used_gb": round(used/1024**3, 2),
            "avail_gb": round(avail/1024**3, 2), "usage_pct": round(used/total*100, 1)}

def get_disk_metrics():
    disks = []
    for label, path in [("Root /", "/"), ("AI Shared", AI_SHARED_DIR)]:
        try:
            st = os.statvfs(path if os.path.exists(path) else "/")
            total = st.f_blocks * st.f_frsize; free = st.f_bavail * st.f_frsize
            disks.append({"label": label, "total_gb": round(total/1024**3,1),
                          "used_gb": round((total-free)/1024**3,1), "free_gb": round(free/1024**3,1),
                          "usage_pct": round((total-free)/total*100,1) if total else 0.0})
        except Exception: pass
    return disks

def get_gpu_metrics():
    gpus = []
    drm = "/sys/class/drm"
    if os.path.isdir(drm):
        for e in sorted(os.listdir(drm)):
            if not re.match(r"^card[0-9]+$", e): continue
            dev = os.path.join(drm, e, "device")
            vt = os.path.join(dev, "mem_info_vram_total")
            vu = os.path.join(dev, "mem_info_vram_used")
            busy = os.path.join(dev, "gpu_busy_percent")
            if os.path.exists(vt):
                try:
                    gpus.append({"id": e, "name": "DRM GPU (" + e + ")", "backend": "sysfs/vulkan",
                                 "vram_total_mb": round(int(open(vt).read())/1024**2,1),
                                 "vram_used_mb": round(int(open(vu).read())/1024**2,1) if os.path.exists(vu) else 0.0,
                                 "util_pct": int(open(busy).read()) if os.path.exists(busy) else 0})
                except Exception: pass
    return gpus

def get_kb_stats(cfg):
    kb = cfg.get("KB_DIR", os.path.join(AI_SHARED_DIR, "knowledge"))
    stats = {"path": kb, "projects": [], "counts": {}}
    proj = os.path.join(kb, "projects")
    if os.path.isdir(proj):
        for d in sorted(os.listdir(proj)):
            if os.path.isdir(os.path.join(proj, d)): stats["projects"].append(d)
    n = 0
    if os.path.isdir(kb):
        for _, _, files in os.walk(kb):
            n += len(files)
            if n > 5000: break
    stats["counts"]["files_total"] = n
    return stats

def query_systemd_unit(unit, user_mode=None):
    cmd = ["systemctl"]; env = os.environ.copy()
    if user_mode:
        try:
            uid = subprocess.check_output(["id","-u",user_mode], text=True, timeout=2).strip()
            env["XDG_RUNTIME_DIR"] = "/run/user/" + uid
            env["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=/run/user/" + uid + "/bus"
            cmd += ["--user"]
        except Exception:
            return {"alive": False, "active": "no-session", "sub": "n/a", "pid": "0", "mem_mb": 0.0, "since": "-"}
    cmd += ["show", unit, "--property=ActiveState,SubState,MainPID,MemoryCurrent,ActiveEnterTimestamp"]
    try:
        out = subprocess.check_output(cmd, text=True, env=env, timeout=2, stderr=subprocess.DEVNULL)
        props = dict(l.split("=",1) for l in out.strip().splitlines() if "=" in l)
        active = props.get("ActiveState","inactive"); mem = props.get("MemoryCurrent","0")
        mem_mb = round(int(mem)/1024**2,1) if mem.isdigit() and int(mem) < (1<<60) else 0.0
        return {"alive": active=="active", "active": active, "sub": props.get("SubState","dead"),
                "pid": props.get("MainPID","0"), "mem_mb": mem_mb, "since": props.get("ActiveEnterTimestamp","-") or "-"}
    except Exception:
        return {"alive": False, "active": "unknown", "sub": "n/a", "pid": "0", "mem_mb": 0.0, "since": "-"}

def get_services_status():
    cfg = load_stack_conf(); ips = get_host_ips()
    primary = ips[1] if len(ips) > 1 else ips[0]
    catalog = [
        ("dashboard","Olo/Haiku Web Dashboard","fedora-ai-dashboard.service",cfg["DASHBOARD_PORT"],"/","system"),
        ("unsloth","Unsloth Studio","unsloth-studio.service",cfg["UNSLOTH_PORT"],"/","system"),
        ("colibri","Colibri Inference (Vulkan)","colibri.service",cfg["COLIBRI_PORT"],"/v1/models","system"),
        ("tika","Apache Tika Parser","tika-service.service",cfg["TIKA_PORT"],"/","system"),
        ("qdrant","Qdrant Vector DB","qdrant.service",cfg["QDRANT_HTTP_PORT"],"/dashboard","system"),
        ("searxng","SearXNG Metasearch","searxng.service",cfg["SEARXNG_PORT"],"/","system"),
        ("surrealdb","SurrealDB Knowledge","surrealdb.service",cfg["SURREAL_PORT"],"/health","system"),
        ("forge","SD WebUI Forge","homelab-ai-forge.service",cfg["FORGE_PORT"],"/","system"),
        ("dify","Dify Workflow Platform","docker:dify",cfg["DIFY_PORT"],"/","docker"),
    ]
    results = []
    for i, name, unit, port, path, kind in catalog:
        if kind == "system":
            st = query_systemd_unit(unit)
        else:
            up = check_tcp_port(port)
            st = {"alive": up, "active": "active" if up else "inactive", "sub": "docker", "pid": "-", "mem_mb": 0.0, "since": "-"}
        results.append({"id": i, "name": name, "unit": unit, "port": port, "kind": kind,
                        "url": "http://" + str(primary) + ":" + str(port) + path, **st})
    for usvc in cfg.get("OLO_USER_SERVICES","").split():
        st = query_systemd_unit(usvc, user_mode=cfg.get("OLO_TARGET_USER","root"))
        results.append({"id": "olo-" + usvc, "name": "Olo User (" + usvc + ")", "unit": usvc,
                        "port": "-", "kind": "user", "url": "", **st})
    return {"ips": ips, "primary_ip": primary, "services": results, "kb": get_kb_stats(cfg)}

def get_service_logs(unit, kind="system", user_name="root", lines=80):
    if kind == "docker":
        try:
            return subprocess.check_output(["docker","ps","--filter","name=dify","--format","{{.Names}}\t{{.Status}}\t{{.Ports}}"], text=True, timeout=3)
        except Exception as e:
            return "Docker non disponibile: " + str(e)
    cmd = ["journalctl","-u",unit,"-n",str(lines),"--no-pager"]; env = os.environ.copy()
    if kind == "user":
        try:
            uid = subprocess.check_output(["id","-u",user_name], text=True, timeout=2).strip()
            env["XDG_RUNTIME_DIR"] = "/run/user/" + uid
            env["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=/run/user/" + uid + "/bus"
            cmd = ["journalctl","--user","-u",unit,"-n",str(lines),"--no-pager"]
        except Exception as e:
            return "Sessione utente non disponibile: " + str(e)
    try:
        return subprocess.check_output(cmd, text=True, env=env, timeout=3, stderr=subprocess.STDOUT)
    except Exception as e:
        return "Nessun log per " + unit + ": " + str(e)

HTML_PAGE = """<!DOCTYPE html><html lang="it"><head><meta charset="utf-8">
<title>Fedora AI Stack - Dashboard API</title>
<style>body{font-family:sans-serif;background:#336699;color:#eee;padding:2em}
a{color:#ffcb05}</style></head><body>
<h1>Fedora AI Stack v2</h1>
<p>API: <a href="/api/metrics">/api/metrics</a> - <a href="/api/services">/api/services</a>
- <a href="/api/kb">/api/kb</a> - <a href="/api/logs?unit=colibri.service">/api/logs</a></p>
<p>La pagina One-Page BeOS completa e' distribuita a parte (stack-beos.html).</p>
</body></html>"""

class DashboardHandler(BaseHTTPRequestHandler):
    def log_message(self, *a): return
    def _send(self, payload, ctype="application/json", code=200):
        raw = payload if isinstance(payload, bytes) else json.dumps(payload).encode()
        self.send_response(code); self.send_header("Content-Type", ctype + "; charset=utf-8")
        self.send_header("Content-Length", str(len(raw))); self.end_headers(); self.wfile.write(raw)
    def do_GET(self):
        p = urlparse(self.path)
        if p.path in ("/", "/index.html"):
            self._send(HTML_PAGE.encode(), "text/html")
        elif p.path == "/api/metrics":
            self._send({"cpu": get_cpu_metrics(), "ram": get_ram_metrics(),
                        "disks": get_disk_metrics(), "gpus": get_gpu_metrics()})
        elif p.path == "/api/services":
            self._send(get_services_status())
        elif p.path == "/api/kb":
            self._send(get_kb_stats(load_stack_conf()))
        elif p.path == "/api/logs":
            q = parse_qs(p.query)
            self._send({"logs": get_service_logs(q.get("unit",["fedora-ai-dashboard.service"])[0],
                        kind=q.get("kind",["system"])[0], user_name=q.get("user",["root"])[0])})
        else:
            self._send({"error": "not found"}, code=404)

def main():
    cfg = load_stack_conf()
    bind = os.environ.get("DASHBOARD_BIND", "0.0.0.0")
    port = int(os.environ.get("DASHBOARD_PORT", cfg.get("DASHBOARD_PORT", "9001")))
    print("AI Dashboard su http://" + bind + ":" + str(port))
    ThreadingHTTPServer((bind, port), DashboardHandler).serve_forever()

if __name__ == "__main__":
    main()
PYEOF

    chmod +x "${DASHBOARD_DIR}/server.py"
    chown -R "root:${AI_GROUP}" "$DASHBOARD_DIR"

    cat > /etc/systemd/system/fedora-ai-dashboard.service <<EOF
[Unit]
Description=Fedora AI Workstation Web Dashboard
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
Group=${AI_GROUP}
WorkingDirectory=${DASHBOARD_DIR}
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
    log_ok "Dashboard attiva: http://127.0.0.1:${DASHBOARD_PORT} (API: /api/metrics /api/services /api/kb /api/logs)"
}

remove_dashboard() {
    require_root
    systemctl disable --now fedora-ai-dashboard.service 2>/dev/null || true
    rm -f /etc/systemd/system/fedora-ai-dashboard.service
    close_firewall_port "$DASHBOARD_PORT"
    [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$DASHBOARD_DIR"
    systemctl daemon-reload
    log_ok "Web Dashboard rimossa."
}

test_dashboard() {
    systemctl is-active --quiet fedora-ai-dashboard.service && echo "[OK] fedora-ai-dashboard.service attivo" || echo "[FAIL] dashboard non attiva"
    curl -fsS -m 5 "http://127.0.0.1:${DASHBOARD_PORT}/api/services" >/dev/null && echo "[OK] API dashboard raggiungibile" || echo "[WARN] porta ${DASHBOARD_PORT} non risponde"
}

# ==============================================================================
# 0B. OLO DESKTOP (repo: benmyles/olo) + servizi utente systemd
# ==============================================================================
install_olo() {
    require_root
    ensure_base_stack
    local target_u="${OLO_TARGET_USER:-${SUDO_USER:-root}}"
    local target_home
    target_home=$(getent passwd "$target_u" | cut -d: -f6)
    [[ -z "$target_home" ]] && { log_err "Home non trovata per '$target_u'."; return 1; }

    log_info "Installazione Olo Desktop (${OLO_REPO}) per '${target_u}'..."
    dnf install -y git rust cargo wayland-devel libxkbcommon-devel mesa-vulkan-drivers vulkan-tools >/dev/null 2>&1 || true

    mkdir -p "$OLO_DIR" "${target_home}/.config/systemd/user"
    if [[ ! -d "${OLO_DIR}/.git" ]]; then
        if ! git clone --depth 1 "$OLO_REPO" "$OLO_DIR"; then
            log_warn "Clone Olo fallito: verificare repo (${OLO_REPO}). Continuo senza binario."
        fi
    fi
    if [[ -f "${OLO_DIR}/Cargo.toml" ]] && command -v cargo >/dev/null 2>&1 && ! command -v olo-desktop >/dev/null 2>&1; then
        log_info "Build Rust Olo (puo' richiedere tempo)..."
        sudo -u "$target_u" cargo build --release --manifest-path "${OLO_DIR}/Cargo.toml" 2>/dev/null || log_warn "Build Olo fallita (componente desktop opzionale)."
    fi
    local olo_bin=""
    for cand in "${OLO_DIR}/target/release/olo-desktop" "${OLO_DIR}/target/release/olo" "$(command -v olo-desktop 2>/dev/null || true)"; do
        [[ -n "$cand" && -x "$cand" ]] && { olo_bin="$cand"; break; }
    done
    [[ -n "$olo_bin" ]] && ln -sf "$olo_bin" /usr/local/bin/olo-desktop

    for svc in $OLO_USER_SERVICES; do
        local unit_path="${target_home}/.config/systemd/user/${svc}"
        if [[ ! -f "$unit_path" ]]; then
            cat > "$unit_path" <<EOF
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
        fi
    done

    chown -R "${target_u}:$(id -gn "$target_u")" "${target_home}/.config/systemd/user" 2>/dev/null || true
    [[ "$OLO_ENABLE_LINGER" -eq 1 ]] && loginctl enable-linger "$target_u" >/dev/null 2>&1 || true
    run_user_systemctl "$target_u" daemon-reload || true
    for svc in $OLO_USER_SERVICES; do
        run_user_systemctl "$target_u" enable --now "$svc" || log_warn "Servizio utente '${svc}' non avviabile senza sessione grafica attiva."
    done
    save_config
    log_ok "Olo Desktop configurato per '${target_u}' (servizi: ${OLO_USER_SERVICES})."
}

remove_olo() {
    require_root
    local target_u="${OLO_TARGET_USER:-${SUDO_USER:-root}}"
    local target_home; target_home=$(getent passwd "$target_u" | cut -d: -f6)
    for svc in $OLO_USER_SERVICES; do
        run_user_systemctl "$target_u" stop "$svc" 2>/dev/null || true
        run_user_systemctl "$target_u" disable "$svc" 2>/dev/null || true
        [[ -n "$target_home" ]] && rm -f "${target_home}/.config/systemd/user/${svc}"
    done
    rm -f /usr/local/bin/olo-desktop
    [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$OLO_DIR"
    systemctl daemon-reload
    log_ok "Olo Desktop rimosso."
}

test_olo() {
    local target_u="${OLO_TARGET_USER:-${SUDO_USER:-root}}"
    command -v olo-desktop >/dev/null 2>&1 && echo "[OK] olo-desktop -> $(command -v olo-desktop)" || echo "[WARN] binario olo-desktop assente"
    for svc in $OLO_USER_SERVICES; do
        run_user_systemctl "$target_u" is-active --quiet "$svc" 2>/dev/null \
            && echo "[OK] user unit ${svc} attiva" || echo "[WARN] ${svc} non attiva (sessione utente?)"
    done
}

customize_dashboard() { log_warn "v2: configurazione via /etc/fedora-ai-stack/stack.conf e variabili d'ambiente."; }
customize_olo() { customize_dashboard; }

# ==============================================================================
# 1. UNSLOTH STUDIO — installazione silenziosa (env ufficiali dell'installer)
# ==============================================================================
install_unsloth() {
    require_root
    ensure_base_stack
    log_info "Installazione Unsloth Studio in ${UNSLOTH_DIR} (silenziosa)..."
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
        UNSLOTH_STUDIO_PASSWORD="${UNSLOTH_PASS}" \
        UNSLOTH_SKIP_AUTOSTART=1 \
        HF_HOME="/opt/ai-shared/huggingface" \
        HF_HUB_CACHE="/opt/ai-shared/huggingface/hub" \
        bash -c "cd '${UNSLOTH_DIR}/app' && sh ./install.sh --local" \
        || log_warn "install.sh Unsloth ha restituito errore; verifico l'eseguibile comunque."

    local unsloth_bin=""
    for cand in \
        "${UNSLOTH_DIR}/studio-data/bin/unsloth" \
        "${UNSLOTH_DIR}/studio-data/unsloth_studio/bin/unsloth"; do
        if [[ -x "$cand" ]]; then
            unsloth_bin="$cand"
            break
        fi
    done
    if [[ -z "$unsloth_bin" ]]; then
        unsloth_bin=$(find "${UNSLOTH_DIR}/studio-data" /opt/ai-shared -maxdepth 5 -type f -name "unsloth" -executable 2>/dev/null | head -n 1 || true)
    fi
    [[ -z "$unsloth_bin" ]] && { log_err "Eseguibile unsloth non trovato."; return 1; }

    cat > /usr/local/bin/unsloth <<EOF
#!/usr/bin/env bash
set -euo pipefail
if [[ -f "${COMMON_ENV}" ]]; then
    set -a
    source "${COMMON_ENV}"
    unset UNSLOTH_STUDIO_PASSWORD
    set +a
fi
export HOME="/opt/ai-shared"
export UNSLOTH_STUDIO_HOME="${UNSLOTH_DIR}/studio-data"
UNSLOTH_BIN="${unsloth_bin}"
exec "\$UNSLOTH_BIN" "\$@"
EOF
    chmod 755 /usr/local/bin/unsloth

    cat > /etc/systemd/system/unsloth-studio.service <<EOF
[Unit]
Description=Unsloth Studio Web UI
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=${AI_USER}
Group=${AI_GROUP}
UMask=0002
WorkingDirectory=${UNSLOTH_DIR}/studio-data
EnvironmentFile=${COMMON_ENV}
Environment="HOME=/opt/ai-shared"
Environment="UNSLOTH_STUDIO_HOME=${UNSLOTH_DIR}/studio-data"
UnsetEnvironment=UNSLOTH_STUDIO_PASSWORD
ExecStart=/usr/local/bin/unsloth studio -H ${HOST_IP_BIND} -p ${UNSLOTH_PORT}
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

    apply_selinux_bin_context "/usr/local/bin/unsloth"
    apply_selinux_bin_context "${UNSLOTH_DIR}/studio-data(/.*)?"
    open_firewall_port "$UNSLOTH_PORT"
    systemctl daemon-reload
    systemctl enable --now unsloth-studio.service
    wait_for_http "http://127.0.0.1:${UNSLOTH_PORT}/" 30 \
        && log_ok "Unsloth Studio attivo su http://127.0.0.1:${UNSLOTH_PORT} — password iniziale in ${SECRETS_CONF} (UNSLOTH_PASS)." \
        || log_warn "Unsloth Studio avviato ma porta ${UNSLOTH_PORT} non risponde ancora (verificare con: journalctl -u unsloth-studio.service -n 50)."
}

remove_unsloth() {
    require_root
    systemctl disable --now unsloth-studio.service 2>/dev/null || true
    rm -f /etc/systemd/system/unsloth-studio.service /usr/local/bin/unsloth
    close_firewall_port "$UNSLOTH_PORT"
    [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$UNSLOTH_DIR"
    systemctl daemon-reload
    log_ok "Unsloth Studio rimosso."
}

test_unsloth() {
    systemctl is-active --quiet unsloth-studio.service && echo "[OK] unsloth-studio attivo" || echo "[FAIL] non attivo"
    command -v unsloth >/dev/null 2>&1 && echo "[OK] wrapper globale" || echo "[FAIL] wrapper mancante"
    wait_for_http "http://127.0.0.1:${UNSLOTH_PORT}/" 5 && echo "[OK] HTTP ${UNSLOTH_PORT}" || echo "[WARN] porta ${UNSLOTH_PORT} non risponde"
}

customize_unsloth() { customize_dashboard; }

# ==============================================================================
# 2. COLIBRI — setup ONE-STEP automatico (start-here.sh --yes) + serve systemd
# ==============================================================================
install_colibri() {
    require_root
    ensure_base_stack
    log_info "Installazione Colibri in ${COLIBRI_DIR} (setup automatico --yes)..."
    systemctl stop colibri.service 2>/dev/null || true
    mkdir -p "${COLIBRI_DIR}/app" "$COLIBRI_MODEL_DIR"
    if [[ ! -d "${COLIBRI_DIR}/app/.git" ]]; then
        rm -rf "${COLIBRI_DIR}/app"/*
        git clone --depth 1 "$COLIBRI_REPO" "${COLIBRI_DIR}/app"
    fi
    chown -R "${AI_USER}:${AI_GROUP}" "$COLIBRI_DIR" "$COLIBRI_MODEL_DIR"
    dnf install -y git python3 gcc gcc-c++ make cmake >/dev/null 2>&1 || true

    local model="$COLIBRI_MODEL" backend_flag=""
    if [[ -z "${VULKAN_GPU_LIST:-}" ]]; then
        backend_flag="--no-gpu"
        log_warn "Nessuna GPU Vulkan rilevata: fallback CPU."
    fi

    if [[ -x "${COLIBRI_DIR}/app/start-here.sh" ]]; then
        log_info "Setup Colibri (modello '${model}', ${COLIBRI_MODEL_DIR}): il download puo' richiedere ore."
        sudo -u "$AI_USER" env HOME="/opt/ai-shared" XDG_CACHE_HOME="/opt/ai-shared/.cache" \
            bash -c "cd '${COLIBRI_DIR}/app' && nohup ./start-here.sh --yes --model '${model}' --dir '${COLIBRI_MODEL_DIR}' ${backend_flag} > '${LOG_DIR}/colibri-setup.log' 2>&1 &"
        local i=0
        until grep -qE 'Starting colibri|OpenAI base URL|ready' "${LOG_DIR}/colibri-setup.log" 2>/dev/null; do
            sleep 15; i=$((i + 1))
            (( i % 8 == 0 )) && log_info "  ...setup in corso (${i}x15s), log: ${LOG_DIR}/colibri-setup.log"
            (( i > 480 )) && { log_warn "Timeout setup Colibri (2h): verificare log."; break; }
        done
        sudo -u "$AI_USER" "${COLIBRI_DIR}/app/c/coli" stop >/dev/null 2>&1 || true
    else
        log_warn "start-here.sh non trovato nel repo: provo setup classico."
        sudo -u "$AI_USER" bash -c "cd '${COLIBRI_DIR}/app/c' && ./setup.sh" 2>/dev/null || true
    fi

    cat > /usr/local/bin/colibri-service-runner <<EOF
#!/usr/bin/env bash
set -euo pipefail
source "${COMMON_ENV}"
export HOME=/opt/ai-shared
[[ -n "${COLIBRI_GPU_LIST:-}" ]] && export GGML_VK_VISIBLE_DEVICES="${COLIBRI_GPU_LIST}"
exec "${COLIBRI_DIR}/app/c/coli" serve --host "${HOST_IP_BIND}" --port "${COLIBRI_PORT}" --model-dir "${COLIBRI_MODEL_DIR}"
EOF
    chmod +x /usr/local/bin/colibri-service-runner

    cat > /etc/systemd/system/colibri.service <<EOF
[Unit]
Description=Colibri Hierarchical Inference Engine (OpenAI + Anthropic API)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=${AI_USER}
Group=${AI_GROUP}
UMask=0002
WorkingDirectory=${COLIBRI_DIR}/app
EnvironmentFile=${COMMON_ENV}
ExecStart=/usr/local/bin/colibri-service-runner
Restart=on-failure
RestartSec=10
TimeoutStartSec=600

[Install]
WantedBy=multi-user.target
EOF

    apply_selinux_bin_context "${COLIBRI_DIR}/app/c/coli"
    ln -sf "${COLIBRI_DIR}/app/c/coli" /usr/local/bin/coli
    open_firewall_port "$COLIBRI_PORT"
    systemctl daemon-reload
    systemctl enable --now colibri.service
    wait_for_http "http://127.0.0.1:${COLIBRI_PORT}/v1/models" 90 \
        && log_ok "Colibri OK: OpenAI http://127.0.0.1:${COLIBRI_PORT}/v1 | Anthropic http://127.0.0.1:${COLIBRI_PORT} (modello: ${model})." \
        || log_warn "Colibri avviato ma /v1/models non risponde ancora."
}

remove_colibri() {
    require_root
    systemctl disable --now colibri.service 2>/dev/null || true
    rm -f /etc/systemd/system/colibri.service /usr/local/bin/colibri-service-runner /usr/local/bin/coli
    close_firewall_port "$COLIBRI_PORT"
    [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$COLIBRI_DIR" "$COLIBRI_MODEL_DIR"
    systemctl daemon-reload
    log_ok "Colibri rimosso."
}

test_colibri() {
    systemctl is-active --quiet colibri.service && echo "[OK] colibri.service attivo" || echo "[WARN] colibri fermo"
    wait_for_http "http://127.0.0.1:${COLIBRI_PORT}/v1/models" 5 && echo "[OK] API OpenAI su ${COLIBRI_PORT}/v1" || echo "[WARN] ${COLIBRI_PORT} non risponde"
}

customize_colibri() { customize_dashboard; }

# ==============================================================================
# 3. APACHE TIKA
# ==============================================================================
install_tika() {
    require_root
    log_info "Installazione Apache Tika v${TIKA_VERSION}..."
    dnf install -y java-21-openjdk-headless curl >/dev/null
    mkdir -p "$TIKA_DIR" "$TIKA_STATE_DIR"
    local jar_path="${TIKA_DIR}/tika-server.jar"
    [[ ! -f "$jar_path" ]] && curl -fSL -o "$jar_path" "https://archive.apache.org/dist/tika/${TIKA_VERSION}/tika-server-standard-${TIKA_VERSION}.jar"
    id tika >/dev/null 2>&1 || useradd -r -s /sbin/nologin -d "$TIKA_STATE_DIR" tika
    usermod -aG "$AI_GROUP" tika 2>/dev/null || true
    chown -R tika:tika "$TIKA_DIR" "$TIKA_STATE_DIR"

    cat > /etc/systemd/system/tika-service.service <<EOF
[Unit]
Description=Apache Tika Full-Text Extraction Service
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=tika
Group=tika
ExecStart=/usr/bin/java -jar ${jar_path} -h ${TIKA_BIND} -p ${TIKA_PORT}
StandardOutput=append:${TIKA_STATE_DIR}/tika.log
StandardError=append:${TIKA_STATE_DIR}/tika.log
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

    apply_selinux_bin_context "${TIKA_DIR}(/.*)?"
    open_firewall_port "$TIKA_PORT"
    systemctl daemon-reload
    systemctl enable --now tika-service.service
    log_ok "Tika attivo su http://${TIKA_BIND}:${TIKA_PORT}."
}

remove_tika() {
    require_root
    systemctl disable --now tika-service.service 2>/dev/null || true
    rm -f /etc/systemd/system/tika-service.service
    close_firewall_port "$TIKA_PORT"
    [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$TIKA_DIR" "$TIKA_STATE_DIR"
    systemctl daemon-reload
    log_ok "Tika rimosso."
}

test_tika() {
    systemctl is-active --quiet tika-service.service && echo "[OK] tika-service attivo" || echo "[FAIL] tika non attivo"
    local code; code=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${TIKA_PORT}/about" || echo "000")
    echo "HTTP /about: ${code}"
}

customize_tika() { customize_dashboard; }

# ==============================================================================
# 4. CLAUDE CODE CLI (backend: Colibri Anthropic-compatible)
# ==============================================================================
install_claude() {
    require_root
    ensure_base_stack
    log_info "Installazione Claude Code CLI (endpoint: ${CLAUDE_BASE_URL})..."
    dnf install -y git gh curl wget tar xz nodejs npm >/dev/null 2>&1 || true
    if ! command -v node >/dev/null 2>&1; then
        local node_base="/usr/local/node-${CLAUDE_NODE_VER}-linux-x64"
        if [[ ! -d "$node_base" ]]; then
            curl -fsSL "https://nodejs.org/dist/${CLAUDE_NODE_VER}/node-${CLAUDE_NODE_VER}-linux-x64.tar.xz" -o /tmp/node.tar.xz
            tar -xJf /tmp/node.tar.xz -C /usr/local && rm -f /tmp/node.tar.xz
        fi
        ln -sfn "$node_base" /usr/local/node
    fi
    export PATH="/usr/local/node/bin:${PATH}"
    mkdir -p "$CLAUDE_PREFIX"
    npm config set prefix "$CLAUDE_PREFIX" >/dev/null 2>&1 || true
    [[ -x "${CLAUDE_PREFIX}/bin/claude" ]] || npm install -g @anthropic-ai/claude-code --loglevel=error
    ln -sfn "${CLAUDE_PREFIX}/bin/claude" /usr/local/bin/claude

    local u home_dir uid
    while IFS=: read -r u _ _ _ _ home_dir _; do
        uid=$(id -u "$u" 2>/dev/null || echo 0)
        [[ "$uid" -lt 1000 || -z "$home_dir" || ! -d "$home_dir" ]] && continue
        # FIX 5: merge nel settings.json esistente invece di sovrascriverlo
        # (preserva permissions, MCP, modello custom, ecc. dell'utente).
        mkdir -p "${home_dir}/.claude"
        CLAUDE_BASE_URL="$CLAUDE_BASE_URL" CLAUDE_AUTH_TOKEN="$CLAUDE_AUTH_TOKEN" \
        CLAUDE_MODEL="$CLAUDE_MODEL" SETTINGS="${home_dir}/.claude/settings.json" python3 - <<'PYEOF'
import json, os
path = os.environ["SETTINGS"]
data = {}
if os.path.exists(path):
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (ValueError, OSError):
        data = {}
if not isinstance(data, dict):
    data = {}
env = data.get("env")
if not isinstance(env, dict):
    env = {}
env.update({
    "ANTHROPIC_BASE_URL": os.environ["CLAUDE_BASE_URL"],
    "ANTHROPIC_AUTH_TOKEN": os.environ["CLAUDE_AUTH_TOKEN"],
    "ANTHROPIC_MODEL": os.environ["CLAUDE_MODEL"],
})
data["env"] = env
perms = data.get("permissions")
if not isinstance(perms, dict):
    perms = {}
perms.setdefault("defaultMode", "auto")
data["permissions"] = perms
data.setdefault("autoUpdates", False)
with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
PYEOF
        chown -R "${u}:$(id -gn "$u")" "${home_dir}/.claude" 2>/dev/null || true
    done < /etc/passwd

    cat > /usr/local/bin/claude-local <<EOF
#!/usr/bin/env bash
export ANTHROPIC_BASE_URL="${CLAUDE_BASE_URL}"
export ANTHROPIC_AUTH_TOKEN="${CLAUDE_AUTH_TOKEN}"
export ANTHROPIC_MODEL="${CLAUDE_MODEL}"
exec claude "\$@"
EOF
    chmod +x /usr/local/bin/claude-local
    write_credentials_file
    log_ok "Claude Code CLI pronto: usa 'claude' o 'claude-local' (endpoint ${CLAUDE_BASE_URL})."
}

remove_claude() {
    require_root
    rm -f /usr/local/bin/claude /usr/local/bin/claude-local
    [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$CLAUDE_PREFIX"
    log_ok "Claude Code CLI rimosso."
}

test_claude() {
    command -v claude >/dev/null 2>&1 && echo "[OK] claude -> $(command -v claude)" || echo "[FAIL] claude non trovato"
    command -v claude-local >/dev/null 2>&1 && echo "[OK] wrapper claude-local presente" || echo "[WARN] wrapper mancante"
}

customize_claude() {
    log_info "Per cambiare endpoint: modifica ${COMMON_ENV} e re-installa (nessuna domanda: variabili via env)."
}

# ==============================================================================
# 5. QDRANT + banca dati vettoriale del vault
# ==============================================================================
install_qdrant() {
    require_root
    ensure_base_stack
    log_info "Installazione Qdrant in ${QDRANT_DIR}..."
    mkdir -p "${QDRANT_DIR}/config" "${QDRANT_DIR}/data"
    if [[ ! -x "${QDRANT_DIR}/qdrant" ]]; then
        local url
        url=$(curl -fsSL https://api.github.com/repos/qdrant/qdrant/releases/latest \
              | grep "browser_download_url" | grep "x86_64-unknown-linux-gnu.tar.gz" \
              | cut -d '"' -f 4 | head -n 1 || true)
        [[ -z "$url" ]] && { log_err "Impossibile recuperare URL Qdrant."; return 1; }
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
Description=Qdrant Vector Database (vault KB - ${QDRANT_KB_COLLECTION})
After=network-online.target
Wants=network-online.target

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
    open_firewall_port "$QDRANT_HTTP_PORT"
    open_firewall_port "$QDRANT_GRPC_PORT"
    systemctl daemon-reload
    systemctl enable --now qdrant.service
    wait_for_port "$QDRANT_HTTP_PORT" 60 || log_warn "Qdrant non ancora pronto."
    init_qdrant_kb
    log_ok "Qdrant attivo su http://127.0.0.1:${QDRANT_HTTP_PORT} (collezione KB: ${QDRANT_KB_COLLECTION})."
}

remove_qdrant() {
    require_root
    systemctl stop qdrant.service 2>/dev/null || true
    systemctl disable qdrant.service 2>/dev/null || true
    rm -f /etc/systemd/system/qdrant.service
    close_firewall_port "$QDRANT_HTTP_PORT"
    close_firewall_port "$QDRANT_GRPC_PORT"
    [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$QDRANT_DIR"
    systemctl daemon-reload
    log_ok "Qdrant rimosso."
}

test_qdrant() {
    systemctl is-active --quiet qdrant.service && echo "[OK] qdrant.service attivo" || echo "[FAIL] qdrant non attivo"
    curl -fsS -m 5 "http://127.0.0.1:${QDRANT_HTTP_PORT}/collections/${QDRANT_KB_COLLECTION}" >/dev/null \
        && echo "[OK] Collezione KB '${QDRANT_KB_COLLECTION}' presente" \
        || echo "[WARN] Collezione KB assente (rieseguire: install qdrant)"
}

customize_qdrant() { log_warn "customize: modificare ${COMMON_ENV} / stack.conf e re-installare."; }

# ==============================================================================
# 6. SEARXNG (con formato JSON per l'uso da parte di Dify/agenti)
# ==============================================================================
install_searxng() {
    require_root
    ensure_base_stack
    log_info "Installazione SearXNG..."
    dnf install -y python3 python3-devel python3-pip python3-babel git gcc \
        libxslt-devel zlib-ng-compat-devel libffi-devel openssl-devel valkey >/dev/null || \
    dnf install -y python3 python3-devel python3-pip python3-babel git gcc \
        libxslt-devel zlib-devel libffi-devel openssl-devel valkey >/dev/null

    id "searxng" >/dev/null 2>&1 || useradd --shell /sbin/nologin --system --home-dir "$SEARXNG_DIR" searxng
    mkdir -p "$SEARXNG_DIR" "$SEARXNG_CONF_DIR"
    chown -R searxng:searxng "$SEARXNG_DIR" "$SEARXNG_CONF_DIR"

    su -s /bin/bash searxng -c "
        set -e
        SRC_DIR='${SEARXNG_DIR}/searxng-src'
        VENV_DIR='${SEARXNG_DIR}/searx-pyenv'
        if [[ ! -d \"\$SRC_DIR\" ]]; then
            git clone https://github.com/searxng/searxng.git \"\$SRC_DIR\"
        else
            git -C \"\$SRC_DIR\" pull
        fi
        [[ -d \"\$VENV_DIR\" ]] || python3 -m venv \"\$VENV_DIR\"
        source \"\$VENV_DIR/bin/activate\"
        pip install -U --quiet pip setuptools wheel pyyaml msgspec typing-extensions pybind11
        cd \"\$SRC_DIR\"
        pip install --use-pep517 --no-build-isolation -e .
    "

    cat > "${SEARXNG_CONF_DIR}/settings.yml" <<EOF
use_default_settings: true
general:
  debug: false
  instance_name: "SearXNG (Fedora AI Stack)"
search:
  safe_search: 2
  autocomplete: 'duckduckgo'
  formats:
    - html
    - json
server:
  secret_key: "${SEARXNG_SECRET_KEY}"
  limiter: false
  image_proxy: true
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
Wants=network-online.target valkey.service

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

    apply_selinux_bin_context "${SEARXNG_DIR}/searx-pyenv/bin(/.*)?"
    systemctl enable --now valkey.service 2>/dev/null || true
    systemctl daemon-reload
    systemctl enable --now searxng.service
    wait_for_http "http://${SEARXNG_BIND}:${SEARXNG_PORT}/" 60 || log_warn "SearXNG non ancora pronto."
    log_ok "SearXNG attivo su http://${SEARXNG_BIND}:${SEARXNG_PORT} (API JSON: /search?q=...&format=json)."
}

remove_searxng() {
    require_root
    systemctl stop searxng.service 2>/dev/null || true
    systemctl disable searxng.service 2>/dev/null || true
    rm -f /etc/systemd/system/searxng.service
    [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$SEARXNG_DIR" "$SEARXNG_CONF_DIR"
    systemctl daemon-reload
    log_ok "SearXNG rimosso."
}

test_searxng() {
    systemctl is-active --quiet searxng.service && echo "[OK] searxng.service attivo" || echo "[FAIL] searxng non attivo"
    curl -fsS -m 5 "http://${SEARXNG_BIND}:${SEARXNG_PORT}/search?q=test&format=json" >/dev/null \
        && echo "[OK] API JSON raggiungibile" || echo "[WARN] API JSON non risponde"
}

customize_searxng() { log_warn "customize: modificare settings.yml e re-installare."; }

# ==============================================================================
# 7. SURREALDB + schema banca dati vault
# ==============================================================================
install_surrealdb() {
    require_root
    ensure_base_stack
    log_info "Installazione SurrealDB in ${SURREAL_DIR}..."
    mkdir -p "${SURREAL_DIR}/data" "${SURREAL_DIR}/bin"
    if [[ ! -x "${SURREAL_DIR}/bin/surreal" ]]; then
        curl -sSf https://install.surrealdb.com | sh >/dev/null 2>&1 || true
        local found=""
        for cand in /usr/local/bin/surreal "${HOME}/.surrealdb/surreal"; do
            [[ -f "$cand" ]] && { found="$cand"; break; }
        done
        [[ -z "$found" ]] && found=$(find /opt /usr/local -name "surreal" -type f 2>/dev/null | head -n 1 || true)
        [[ -z "$found" ]] && { log_err "Binario surreal non trovato."; return 1; }
        cp "$found" "${SURREAL_DIR}/bin/surreal"
        chmod +x "${SURREAL_DIR}/bin/surreal"
    fi
    chown -R "${AI_USER}:${AI_GROUP}" "$SURREAL_DIR"

    cat > /etc/systemd/system/surrealdb.service <<EOF
[Unit]
Description=SurrealDB (vault KB ns=${KB_NS} db=${KB_DB})
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=${AI_USER}
Group=${AI_GROUP}
WorkingDirectory=${SURREAL_DIR}
ExecStart=${SURREAL_DIR}/bin/surreal start --log info --user ${SURREAL_USER} --pass ${SURREAL_PASS} --bind 127.0.0.1:${SURREAL_PORT} surrealkv://${SURREAL_DIR}/data/surreal.db
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

    apply_selinux_bin_context "${SURREAL_DIR}/bin(/.*)?"
    systemctl daemon-reload
    systemctl enable --now surrealdb.service
    wait_for_port "$SURREAL_PORT" 90 || log_warn "SurrealDB non ancora pronto."
    init_surreal_kb
    log_ok "SurrealDB attivo su http://127.0.0.1:${SURREAL_PORT} (KB: ns=${KB_NS} db=${KB_DB}, utente ${SURREAL_USER})."
}

remove_surrealdb() {
    require_root
    systemctl stop surrealdb.service 2>/dev/null || true
    systemctl disable surrealdb.service 2>/dev/null || true
    rm -f /etc/systemd/system/surrealdb.service
    [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$SURREAL_DIR"
    systemctl daemon-reload
    log_ok "SurrealDB rimosso."
}

test_surrealdb() {
    systemctl is-active --quiet surrealdb.service && echo "[OK] surrealdb.service attivo" || echo "[FAIL] surrealdb non attivo"
    local tables
    tables=$(surreal_sql "USE NS ${KB_NS} DB ${KB_DB}; INFO FOR DB;" 2>/dev/null || true)
    echo "$tables" | grep -q "project" && echo "[OK] Tabelle KB presenti (project, document, snippet, asset, task)" || echo "[WARN] Tabelle KB assenti (rieseguire: install surrealdb)"
}

customize_surrealdb() { log_warn "customize: credenziali in ${SECRETS_CONF} (rigenerare e re-installare per cambiare)."; }

# ==============================================================================
# 8. DIFY (autoconfigurazione: SECRET_KEY + bootstrap admin via API)
# ==============================================================================
install_dify() {
    require_root
    ensure_base_stack
    # FIX 2: calcola l'IP LAN qui (LAN_HOST_IP e' solo nel file generato,
    # non nello script): il sed su CONSOLE_API_URL usava sempre il fallback.
    local primary_ip
    primary_ip=$(hostname -I 2>/dev/null | awk '{print $1}'); primary_ip="${primary_ip:-127.0.0.1}"
    log_info "Installazione Dify in ${DIFY_DIR}..."
    if ! command -v docker >/dev/null 2>&1; then
        dnf install -y docker docker-compose-plugin python3-pyyaml >/dev/null || \
        dnf install -y moby-engine docker-compose python3-pyyaml >/dev/null
    fi
    systemctl enable --now docker >/dev/null 2>&1 || true
    usermod -aG docker "${SUDO_USER:-root}" 2>/dev/null || true

    if [[ -d "$DIFY_DIR" ]]; then
        (cd "$DIFY_DIR" && docker compose down --remove-orphans >/dev/null 2>&1 || true)
        rm -rf "$DIFY_DIR"
    fi
    mkdir -p "$DIFY_DIR"
    curl -fsSL https://raw.githubusercontent.com/langgenius/dify/main/docker/docker-compose.yaml -o "${DIFY_DIR}/docker-compose.yml"
    curl -fsSL https://raw.githubusercontent.com/langgenius/dify/main/docker/.env.example -o "${DIFY_DIR}/.env"

    sed -i "s/^EXPOSE_NGINX_PORT=.*/EXPOSE_NGINX_PORT=${DIFY_PORT}/" "${DIFY_DIR}/.env"
    grep -q "^EXPOSE_NGINX_PORT=" "${DIFY_DIR}/.env" || echo "EXPOSE_NGINX_PORT=${DIFY_PORT}" >> "${DIFY_DIR}/.env"
    sed -i "s/^SECRET_KEY=.*/SECRET_KEY=${DIFY_SECRET_KEY}/" "${DIFY_DIR}/.env"
    grep -q "^SECRET_KEY=" "${DIFY_DIR}/.env" || echo "SECRET_KEY=${DIFY_SECRET_KEY}" >> "${DIFY_DIR}/.env"
    sed -i "s|^CONSOLE_API_URL=.*|CONSOLE_API_URL=http://${primary_ip}:${DIFY_PORT}|" "${DIFY_DIR}/.env" 2>/dev/null || true

    DIFY_DIR="$DIFY_DIR" python3 - <<'PYEOF'
import os, yaml
p = os.environ["DIFY_DIR"] + "/docker-compose.yml"
with open(p) as f:
    d = yaml.safe_load(f)
for svc in ("api", "worker"):
    if svc in d.get("services", {}):
        eh = d["services"][svc].setdefault("extra_hosts", [])
        if "host.docker.internal:host-gateway" not in eh:
            eh.append("host.docker.internal:host-gateway")
with open(p, "w") as f:
    yaml.safe_dump(d, f, sort_keys=False)
PYEOF

    open_firewall_port "$DIFY_PORT"
    (cd "$DIFY_DIR" && DIFY_DIR="$DIFY_DIR" docker compose up -d)

    wait_for_http "http://127.0.0.1:${DIFY_PORT}/apps" 240 || log_warn "Dify web non ancora pronto."
    # FIX 3: il vecchio 'until code=$(curl ...)' usciva subito a qualsiasi
    # risposta HTTP (anche 404/502): ora ritenta su connessione fallita o
    # 5xx e classifica il codice finale.
    local i=0 code="000"
    while [[ "$code" == "000" || "$code" =~ ^5 ]]; do
        code=$(curl -s -o /dev/null -w "%{http_code}" -m 10 \
            -X POST "http://127.0.0.1:${DIFY_PORT}/console/api/setup" \
            -H 'Content-Type: application/json' \
            -d "{\"email\": \"${DIFY_ADMIN_EMAIL}\", \"name\": \"AI Stack Admin\", \"password\": \"${DIFY_ADMIN_PASS}\", \"interface_language\": \"it-IT\"}" || echo "000")
        [[ "$code" == "200" || "$code" == "201" ]] && break
        sleep 5; i=$((i+1)); (( i > 60 )) && break
    done
    case "$code" in
        200|201)     log_ok "Admin Dify creato automaticamente (${DIFY_ADMIN_EMAIL})." ;;
        400|403|409) log_warn "Admin Dify gia' configurato o richiesta rifiutata (HTTP ${code}): ignora se il setup era gia' fatto." ;;
        *)           log_warn "Bootstrap admin Dify: HTTP ${code} - verifica con: cd ${DIFY_DIR} && docker compose logs api" ;;
    esac
    write_credentials_file
    log_ok "Dify attivo su http://${primary_ip}:${DIFY_PORT}."
}

remove_dify() {
    require_root
    if [[ -d "$DIFY_DIR" ]]; then
        if [[ "$PURGE_DATA" -eq 1 ]]; then
            (cd "$DIFY_DIR" && docker compose down -v --remove-orphans >/dev/null 2>&1 || true)
            rm -rf "$DIFY_DIR"
        else
            (cd "$DIFY_DIR" && docker compose down --remove-orphans >/dev/null 2>&1 || true)
        fi
    fi
    close_firewall_port "$DIFY_PORT"
    log_ok "Dify rimosso."
}

test_dify() {
    command -v docker >/dev/null 2>&1 && docker ps --filter "name=dify" --format "{{.Names}}: {{.Status}}" || echo "[WARN] Docker non disponibile"
    curl -fsS -m 5 "http://127.0.0.1:${DIFY_PORT}/" >/dev/null && echo "[OK] Dify web raggiungibile" || echo "[WARN] Porta ${DIFY_PORT} non risponde"
}

customize_dify() { log_warn "customize: variabili in ${DIFY_DIR}/.env (SECRET_KEY in ${SECRETS_CONF})."; }

# ==============================================================================
# 9. STABLE DIFFUSION WEBUI FORGE
# ==============================================================================
install_forge() {
    require_root
    ensure_base_stack
    log_info "Installazione Stable Diffusion WebUI Forge in ${FORGE_DIR}..."
    systemctl stop homelab-ai-forge.service 2>/dev/null || true
    dnf install -y wget git mesa-libGL glib2 bc curl psmisc gperftools-libs python3 >/dev/null
    command -v uv >/dev/null 2>&1 || curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR="/usr/local/bin" sh >/dev/null
    id "forge" >/dev/null 2>&1 || useradd -r -m -s /sbin/nologin forge
    mkdir -p "$FORGE_DIR" "${FORGE_DIR}/models/Stable-diffusion"
    chown -R forge:forge "$FORGE_DIR" "/home/forge"

    if [[ ! -d "${FORGE_DIR}/.git" ]]; then
        su -s /bin/bash forge -c "git clone -q https://github.com/lllyasviel/stable-diffusion-webui-forge.git '${FORGE_DIR}'"
    fi
    su -s /bin/bash forge -c "
        set -e
        cd '${FORGE_DIR}'
        [[ -d venv ]] || uv venv --python 3.10.14 venv
        venv/bin/python -m ensurepip --upgrade >/dev/null 2>&1 || true
        venv/bin/python -m pip install --disable-pip-version-check -q --upgrade pip 'setuptools<70' wheel
        venv/bin/python -m pip install --disable-pip-version-check -q -r requirements_versions.txt
        venv/bin/python -m pip install --disable-pip-version-check -q 'numpy==1.26.4' triton joblib
    "
    if [[ ! -f "/opt/ai-shared/models/sd-turbo.safetensors" ]]; then
        mkdir -p /opt/ai-shared/models
        log_info "Download modello di default sd-turbo (una tantum)..."
        curl -fSL -o "/opt/ai-shared/models/sd-turbo.safetensors" \
            "https://huggingface.co/stabilityai/sd-turbo/resolve/main/sd-turbo.safetensors" 2>/dev/null \
            && ln -sf /opt/ai-shared/models/sd-turbo.safetensors "${FORGE_DIR}/models/Stable-diffusion/sd-turbo.safetensors" \
            || log_warn "Download sd-turbo fallito: caricare un modello manualmente in ${FORGE_DIR}/models/Stable-diffusion."
    else
        ln -sf /opt/ai-shared/models/sd-turbo.safetensors "${FORGE_DIR}/models/Stable-diffusion/sd-turbo.safetensors" 2>/dev/null || true
    fi

    cat > /etc/systemd/system/homelab-ai-forge.service <<EOF
[Unit]
Description=Stable Diffusion WebUI Forge (Fedora AI Stack v${SCRIPT_VERSION})
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=forge
WorkingDirectory=${FORGE_DIR}
Environment="PYTHON=${FORGE_DIR}/venv/bin/python"
Environment="PIP_NO_BUILD_ISOLATION=1"
ExecStart=/bin/bash ${FORGE_DIR}/webui.sh --api --listen --port ${FORGE_PORT} --skip-install --theme dark
Restart=on-failure
RestartSec=10
TimeoutStartSec=600

[Install]
WantedBy=multi-user.target
EOF

    apply_selinux_bin_context "${FORGE_DIR}/venv/bin(/.*)?"
    open_firewall_port "$FORGE_PORT"
    systemctl daemon-reload
    systemctl enable --now homelab-ai-forge.service
    wait_for_http "http://127.0.0.1:${FORGE_PORT}/sdapi/v1/sd-models" 180 || log_warn "Forge API non ancora pronta (primo avvio lungo)."
    log_ok "Forge attivo su http://${LAN_HOST_IP:-127.0.0.1}:${FORGE_PORT}."
}

remove_forge() {
    require_root
    systemctl stop homelab-ai-forge.service 2>/dev/null || true
    systemctl disable homelab-ai-forge.service 2>/dev/null || true
    rm -f /etc/systemd/system/homelab-ai-forge.service
    close_firewall_port "$FORGE_PORT"
    [[ "$PURGE_DATA" -eq 1 ]] && rm -rf "$FORGE_DIR"
    systemctl daemon-reload
    log_ok "Forge rimosso."
}

test_forge() {
    systemctl is-active --quiet homelab-ai-forge.service && echo "[OK] homelab-ai-forge attivo" || echo "[FAIL] homelab-ai-forge non attivo"
    curl -fsS -m 5 "http://127.0.0.1:${FORGE_PORT}/sdapi/v1/sd-models" >/dev/null && echo "[OK] API Forge attiva" || echo "[WARN] API Forge non ancora pronta"
}

customize_forge() { log_warn "customize: modificare stack.conf e re-installare."; }

# ==============================================================================
# VERIFICA BANCA DATI DEL VAULT (SurrealDB + Qdrant + vault cartelle)
# ==============================================================================
test_kb() {
    echo ">>> vault cartelle ${KB_DIR}"
    [[ -f "${KB_DIR}/INDEX.md" ]] && echo "[OK] INDEX.md presente" || echo "[FAIL] vault non inizializzato (install <componente>)"
    for d in projects shared inbox archive; do
        [[ -d "${KB_DIR}/${d}" ]] || echo "[WARN] cartella ${d} assente"
    done
    echo ">>> SurrealDB KB"
    surreal_sql "USE NS ${KB_NS} DB ${KB_DB}; SELECT count() FROM project;" 2>/dev/null | grep -q "name" \
        && echo "[OK] tabella project interrogabile" || echo "[WARN] SurrealDB KB non interrogabile"
    echo ">>> Qdrant KB"
    curl -fsS -m 5 "http://127.0.0.1:${QDRANT_HTTP_PORT}/collections/${QDRANT_KB_COLLECTION}" 2>/dev/null | grep -q "result" \
        && echo "[OK] collezione ${QDRANT_KB_COLLECTION} presente" || echo "[WARN] collezione Qdrant assente"
}

install_kb() {
    require_root
    ensure_base_stack
    ensure_kb_vault
    init_surreal_kb
    init_qdrant_kb
    write_common_env
    log_ok "Banca dati del vault pronta: ${KB_DIR} + SurrealDB(${KB_NS}/${KB_DB}) + Qdrant(${QDRANT_KB_COLLECTION})."
}
remove_kb() { log_warn "Il vault non si rimuove: usare 'remove --purge' sui singoli componenti o cancellare ${KB_DIR} a mano."; }
test_kb_action() { test_kb; }
customize_kb() { log_warn "customize: parametri KB in stack.conf (KB_NS, KB_DB, QDRANT_KB_COLLECTION, QDRANT_KB_VECTOR_SIZE)."; }

# --- Verifica servizi utente systemd ---
verify_user_systemd_services() {
    echo ""
    echo "======================================================================"
    echo " VERIFICA SERVIZI UTENTE SYSTEMD (systemctl --user)"
    echo "======================================================================"
    local checked_users=()
    for u in "${OLO_TARGET_USER:-}" "${SUDO_USER:-}" "$AI_USER"; do
        [[ -z "$u" ]] && continue
        id "$u" >/dev/null 2>&1 || continue
        local dup=0 c
        for c in "${checked_users[@]:-}"; do [[ "$c" == "$u" ]] && dup=1; done
        [[ "$dup" -eq 0 ]] && checked_users+=("$u")
    done

    for u in "${checked_users[@]}"; do
        local u_home uid linger_val
        u_home=$(getent passwd "$u" | cut -d: -f6)
        uid=$(id -u "$u")
        linger_val=$(loginctl show-user "$u" -p Linger --value 2>/dev/null || echo "N/A")
        echo ">>> Utente: ${u} (UID=${uid}, Linger=${linger_val})"
        local found_units=()
        if [[ -d "${u_home}/.config/systemd/user" ]]; then
            while IFS= read -r -d '' f; do
                found_units+=("$(basename "$f")")
            done < <(find "${u_home}/.config/systemd/user" -maxdepth 1 -type f -name "*.service" -print0 2>/dev/null || true)
        fi
        for extra_svc in $OLO_USER_SERVICES; do
            [[ -z "$extra_svc" ]] && continue
            local seen=0 f2
            for f2 in "${found_units[@]:-}"; do [[ "$f2" == "$extra_svc" ]] && seen=1; done
            [[ "$seen" -eq 0 ]] && found_units+=("$extra_svc")
        done
        if [[ "${#found_units[@]}" -eq 0 ]]; then
            echo "  [INFO] Nessuna unit utente in ${u_home}/.config/systemd/user"
            continue
        fi
        for unit in "${found_units[@]}"; do
            if [[ -S "/run/user/${uid}/bus" ]]; then
                local st en
                st=$(sudo -u "$u" env XDG_RUNTIME_DIR="/run/user/${uid}" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${uid}/bus" systemctl --user is-active "$unit" 2>/dev/null || echo "inactive")
                en=$(sudo -u "$u" env XDG_RUNTIME_DIR="/run/user/${uid}" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${uid}/bus" systemctl --user is-enabled "$unit" 2>/dev/null || echo "unknown")
                echo "  - ${unit}: active=${st}, enabled=${en}"
            else
                echo "  - ${unit}: [WARN] sessione utente /run/user/${uid}/bus non attiva"
            fi
        done
    done
}

# --- Dispatch azioni ---
run_program_action() {
    local prog="$1" act="$2"
    if [[ "$prog" == "kb" && "$act" == "test" ]]; then act="test_kb_action"; fi
    case "$prog" in
        dashboard|olo|unsloth|colibri|tika|claude|qdrant|searxng|surrealdb|dify|forge|kb)
            "${act}_${prog}"
            ;;
        all)
            local p
            for p in dashboard olo unsloth colibri tika claude qdrant searxng surrealdb dify forge; do
                echo "--- [$act] $p ---"
                "${act}_${p}"
            done
            ;;
        *) log_err "Programma sconosciuto: $prog"; exit 1 ;;
    esac
}

verify_stack() {
    detect_hw_sw
    echo ""
    echo "======================================================================"
    echo " VERIFICA SERVIZI & COMPONENTI"
    echo "======================================================================"
    local p
    for p in dashboard olo unsloth colibri tika claude qdrant searxng surrealdb dify forge; do
        echo ">>> $p"
        "test_${p}" || true
    done
    echo ">>> kb (vault)"
    test_kb || true
    verify_user_systemd_services
    echo ""
    echo "Credenziali generate: ${CRED_FILE}"
    echo "Env condivisa:        ${COMMON_ENV}"
    echo "VaultKB:              ${KB_DIR}"
}

# --- Menu TUI ---
has_tui_backend() {
    [[ -t 0 && -t 1 ]] && command -v whiptail >/dev/null 2>&1
}

program_menu_tui() {
    local prog="$1"
    while true; do
        if has_tui_backend; then
            local choice
            choice=$(whiptail --title "Fedora AI Stack - ${prog^^}" \
                --menu "Seleziona un'azione per ${prog} (tutte non interattive):" 15 68 5 \
                "install"   "Install + autoconfigurazione completa" \
                "remove"    "Rimuove servizio e unita' associate" \
                "test"      "Test di funzionamento" \
                "customize" "Info su come personalizzare (senza prompt)" \
                "back"      "Torna al menu principale" 3>&1 1>&2 2>&3) || break
        else
            echo ""
            echo "=== Menu ${prog^^} ==="
            echo "1) Install   2) Remove   3) Test   4) Customize   5) Indietro"
            read -r -p "Scelta [1-5]: " choice
            case "$choice" in 1) choice=install;; 2) choice=remove;; 3) choice=test;; 4) choice=customize;; 5) choice=back;; *) continue;; esac
        fi
        case "$choice" in
            install|remove|test|customize)
                clear 2>/dev/null || true
                run_program_action "$prog" "$choice"
                echo ""
                read -r -p "Premi Invio per continuare..." _
                ;;
            back) break ;;
        esac
    done
}

main_tui() {
    require_root
    load_config
    ensure_secrets
    while true; do
        if has_tui_backend; then
            local sel
            sel=$(whiptail --title "Fedora 45 AI Stack v${SCRIPT_VERSION} (autoconfig)" \
                --menu "Scegli un programma o un'azione globale:" 22 76 15 \
                "hw_verify" "Rileva HW/SW, verifica servizi e vault KB" \
                "install_all" "INSTALLA TUTTO in modo non interattivo" \
                "dashboard" "Web Dashboard stile Olo/Haiku (porta ${DASHBOARD_PORT})" \
                "olo"       "Olo Desktop (benmyles/olo) + servizi utente" \
                "unsloth"   "Unsloth Studio (porta ${UNSLOTH_PORT})" \
                "colibri"   "Colibri Inference Vulkan (porta ${COLIBRI_PORT})" \
                "tika"      "Apache Tika Parser (porta ${TIKA_PORT})" \
                "claude"    "Claude Code CLI -> Colibri (Anthropic API)" \
                "qdrant"    "Qdrant Vector DB (KB: ${QDRANT_KB_COLLECTION})" \
                "searxng"   "SearXNG Metasearch (porta ${SEARXNG_PORT})" \
                "surrealdb" "SurrealDB + banca dati vault (porta ${SURREAL_PORT})" \
                "dify"      "Dify Workflow Platform (porta ${DIFY_PORT})" \
                "forge"     "SD WebUI Forge (porta ${FORGE_PORT})" \
                "kb"        "Vault: cartelle + SurrealDB + Qdrant KB" \
                "exit"      "Esci" 3>&1 1>&2 2>&3) || break
        else
            echo ""
            echo "=== Fedora 45 AI Stack TUI (autoconfig) ==="
            echo "0) Rileva HW/SW e Verifica Tutto"
            echo "a) Installa tutto (non interattivo)"
            local idx=1
            for p in "${PROGRAMS[@]}"; do
                echo "${idx}) ${p}"
                idx=$((idx + 1))
            done
            echo "q) Esci"
            read -r -p "Selezione: " sel
            [[ "$sel" == "q" ]] && break
            if [[ "$sel" == "0" ]]; then verify_stack; continue; fi
            if [[ "$sel" == "a" ]]; then run_program_action all install; continue; fi
            if [[ "$sel" =~ ^[0-9]+$ && "$sel" -ge 1 && "$sel" -le "${#PROGRAMS[@]}" ]]; then
                program_menu_tui "${PROGRAMS[$((sel - 1))]}"
            fi
            continue
        fi
        case "$sel" in
            hw_verify)
                clear 2>/dev/null || true
                verify_stack
                echo ""
                read -r -p "Premi Invio per continuare..." _
                ;;
            install_all)
                clear 2>/dev/null || true
                run_program_action all install
                echo ""
                read -r -p "Premi Invio per continuare..." _
                ;;
            dashboard|olo|unsloth|colibri|tika|claude|qdrant|searxng|surrealdb|dify|forge|kb)
                program_menu_tui "$sel"
                ;;
            exit) break ;;
        esac
    done
}

show_help() {
    cat <<EOF
Fedora 45 AI Stack & Olo Desktop Manager v${SCRIPT_VERSION} (EDIZIONE AUTOCONFIG)

Uso:
  sudo ./fedora-ai-stack.sh [COMANDO] [PROGRAMMA] [OPZIONI]

Comandi:
  tui                     Avvia l'installer TUI (default senza argomenti)
  install [PROGRAMMA]     Installa il programma o 'all' - ZERO domande: segreti,
                          database, cartelle e interconnessioni sono generati
                          e configurati automaticamente
  remove  [PROGRAMMA]     Rimuove servizio e unita' del programma o 'all'
  verify  [PROGRAMMA]     Rileva HW/SW, verifica stato, porte, servizi utente e KB
  help, -h, --help        Mostra questo messaggio

Programmi:
  all, dashboard, olo, unsloth, colibri, tika, claude, qdrant, searxng,
  surrealdb, dify, forge, kb

Opzioni:
  --purge                 Con 'remove', elimina anche dati/repository/venv
  --subnet CIDR           Sottorete firewalld consentita (default ${LAN_SUBNET})

Autoconfigurazione (nessun prompt):
  - Segreti generati in /etc/fedora-ai-stack/secrets.env (chmod 600)
  - Riepilogo credenziali in /etc/fedora-ai-stack/CREDENZIALI.md (chmod 600)
  - Vault documentale in ${KB_DIR} (.md, PDF, immagini, snippet)
  - Banca dati SurrealDB ns=${KB_NS} db=${KB_DB} (tabelle project/document/
    snippet/asset/task/modelreg) - schema creato al primo avvio
  - Collezione Qdrant '${QDRANT_KB_COLLECTION}' (vettori ${QDRANT_KB_VECTOR_SIZE}d)
  - Claude Code puntato su Colibri (API Anthropic-compatible)
  - Dify: SECRET_KEY + admin bootstrap via API
  - Colibri: modello scelto in base alla RAM, --yes, backend Vulkan

Configurazione senza domande: esporta le variabili (AI_USER, COLIBRI_PORT,
UNSLOTH_PASS, ecc.) oppure modifica /etc/fedora-ai-stack/stack.conf.

Dashboard (no-auth, solo LAN): http://<IP>:${DASHBOARD_PORT}
EOF
}

# --- Parsing argomenti CLI ---
if [[ "$#" -eq 0 ]]; then
    main_tui
    exit 0
fi

case "$1" in
    help|-h|--help)
        show_help
        exit 0
        ;;
    tui|install|remove|verify|check|doctor)
        ACTION="$1"
        [[ "$ACTION" == "check" || "$ACTION" == "doctor" ]] && ACTION="verify"
        shift
        ;;
    *)
        log_err "Comando non riconosciuto: $1"
        show_help
        exit 1
        ;;
esac

if [[ "$#" -gt 0 && ! "$1" =~ ^-- ]]; then
    TARGET_PROG="$1"
    shift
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
    tui)
        main_tui
        ;;
    install)
        require_root
        run_program_action "$TARGET_PROG" "install"
        ;;
    remove)
        require_root
        run_program_action "$TARGET_PROG" "remove"
        ;;
    verify)
        detect_hw_sw
        echo ""
        if [[ "$TARGET_PROG" == "all" ]]; then
            verify_stack
        else
            "test_${TARGET_PROG}" 2>/dev/null || true
            [[ "$TARGET_PROG" == "olo" ]] && verify_user_systemd_services
        fi
        ;;
esac