# Fedora 45 Local AI Stack

---

## Avvio Rapido

```bash
wget https://github.com/mrpink77it/homelab-ai-deployer/blob/main/script/fedora/fedora-ai-stack.sh
chmod +x fedora-ai-stack.sh
sudo ./fedora-ai-stack.sh
```

---

## Comandi CLI & Opzioni

```bash
sudo ./fedora-ai-stack.sh [COMANDO] [PROGRAMMA] [OPZIONI]
```

| Comando | Descrizione |
| :--- | :--- |
| `tui` | Avvia l'interfaccia interattiva TUI (comportamento predefinito senza argomenti). |
| `install [PROGRAMMA]` | Installa e configura il servizio indicato oppure `all` (default: `all`). |
| `remove [PROGRAMMA]` | Arresta, disabilita e rimuove unit file `systemd` e regole `firewalld` del componente o `all`. |
| `verify [PROGRAMMA]` | Esegue il rilevamento HW/SW, verifica stato servizi `systemd` (sistema e `--user`) e porte TCP. Alias: `check`, `doctor`. |
| `help`, `-h`, `--help` | Mostra la guida rapida dei comandi, programmi e opzioni disponibili. |

### Programmi Gestiti (`[PROGRAMMA]`)

`all`, `dashboard`, `olo`, `unsloth`, `colibri`, `tika`, `claude`, `qdrant`, `searxng`, `surrealdb`, `dify`, `forge`

### Opzioni

| Opzione | Effetto |
| :--- | :--- |
| `--purge` | Con `remove`, elimina anche le directory applicative (`venv`, repository, container Dify), **mantenendo intatta** la cache modelli in `/opt/ai-shared`. |
| `--subnet CIDR` | Imposta la sottorete IPv4 autorizzata su `firewalld` (default: `192.168.1.0/24`). |

---

## Struttura dei Menu TUI

1. **Menu Principale:**
   * `hw_verify`: Rilevamento completo HW/SW, servizi di sistema e unit utente `systemd --user`.
   * Voci dedicate per ogni singolo componente (`dashboard`, `olo`, `unsloth`, `colibri`, `tika`, `claude`, `qdrant`, `searxng`, `surrealdb`, `dify`, `forge`).
2. **Sottomenu per Singolo Programma:**
   * **Install:** Installa dipendenze, crea utente/directory, genera unit `systemd`, applica contesti SELinux e apre le porte su `firewalld`.
   * **Remove:** Rimuove il servizio e le regole firewall del componente.
   * **Test:** Verifica stato `systemd` (`is-active` / `is-enabled`) e raggiungibilità endpoint HTTP/API.
   * **Customize:** Permette di modificare porte, bind IP, percorsi modelli e indici GPU Vulkan salvandoli in `/etc/fedora-ai-stack/stack.conf`.

---

## Mappa dei Servizi e Porte Predefinite

| Modulo | Unit / Runtime | Porta Default | Percorso Installazione | Funzione |
| :--- | :--- | :--- | :--- | :--- |
| `dashboard` | `fedora-ai-dashboard.service` | `9001` | `/opt/ai-dashboard` | Dashboard Web  |
| `olo` | `systemctl --user` (`olo-*`) | N/A | `/opt/olo-desktop` | Sessione desktop Wayland/Olo e servizi utente |
| `unsloth` | `unsloth-studio.service` | `8888` | `/opt/unsloth` | Unsloth Studio Web UI  |
| `colibri` | `colibri.service` | `8080` | `/opt/colibri` | Motore di inferenza C/Python  |
| `tika` | `tika-service.service` | `9998` | `/opt/tika` | Apache Tika Server per estrazione testo documenti |
| `claude` | CLI globale (`/usr/local/bin`) | N/A | `/opt/claude-global` | Claude Code CLI e wrapper `claude-unsloth` |
| `qdrant` | `qdrant.service` | `6333` / `6334` | `/opt/qdrant` | Vector Database (HTTP / gRPC) |
| `searxng` | `searxng.service` | `8889` | `/usr/local/searxng` | Motore di metaricerca locale  |
| `surrealdb` | `surrealdb.service` | `8000` | `/opt/surrealdb` | Database multi-modello persistente  |
| `dify` | Docker Compose (`dify`) | `9111` | `/opt/dify` | Piattaforma orchestrazione flussi e agenti AI |
| `forge` | `homelab-ai-forge.service` | `7860` | `/opt/sd-forge` | Stable Diffusion WebUI Forge + API |

---

## Funzioni dello Script

### Infrastruttura, Configurazione e Diagnostica
* `require_root()`: Verifica che lo script sia avviato con privilegi di superutente (`EUID == 0`).
* `save_config()` / `load_config()`: Salva e ricarica le variabili personalizzate in `/etc/fedora-ai-stack/stack.conf`.
* `detect_vulkan_gpus()`: Interroga `vulkaninfo` (e fallback `lspci`) restituendo gli indici `0..N` delle sole GPU fisiche, escludendo renderer software.
* `detect_hw_sw()`: Stampa il report di CPU, RAM, storage, GPU Vulkan, release Fedora, SELinux, `firewalld` e strumenti installati.
* `ensure_base_stack()`: Installa i pacchetti di base via `dnf`, crea utente/gruppo condiviso (`aiuser:aigroup`), prepara `/opt/ai-shared` con bit SGID (`2775`) e genera `/opt/ai-shared/ai-common.env`.

### Sicurezza, Rete e Gestione `systemd`
* `open_firewall_port()` / `close_firewall_port()`: Aggiunge o rimuove regole `firewalld` limitate alla sottorete `LAN_SUBNET`.
* `apply_selinux_bin_context()`: Assegna il contesto SELinux `bin_t` tramite `semanage fcontext` e `restorecon` agli eseguibili in `/opt` e `/usr/local`.
* `run_user_systemctl()`: Esegue comandi `systemctl --user` per l'utente target impostando `XDG_RUNTIME_DIR`, `DBUS_SESSION_BUS_ADDRESS` e `loginctl enable-linger`.
* `verify_user_systemd_services()`: Controlla stato `active`/`enabled` e stato *linger* delle unit utente in `~/.config/systemd/user`.

### Moduli Applicativi (`install_<prog>`, `remove_<prog>`, `test_<prog>`, `customize_<prog>`)
* `*_dashboard`: Deploy del server Python standard-library (`server.py`) con API `/api/metrics`, `/api/services`, `/api/logs` e UI stile Haiku/Olo senza autenticazione.
* `*_olo`: Clona/compila Olo Desktop, genera le unit utente in `~/.config/systemd/user` e abilita il linger dell'utente.
* `*_unsloth`: Installa Unsloth Studio in `/opt/unsloth` collegandolo alla cache condivisa `/opt/ai-shared/huggingface`.
* `*_colibri`: Compila il motore C di Colibrì, crea il virtualenv Python e il wrapper `colibri-service-runner` con variabili Vulkan Multi-GPU.
* `*_tika`: Installa `java-21-openjdk-headless`, scarica Apache Tika Server JAR e avvia il demone sotto utente dedicato `tika`.
* `*_claude`: Installa Node.js LTS, `@anthropic-ai/claude-code`, configura `~/.claude/settings.json` per tutti gli utenti e crea il comando `claude-unsloth`.
* `*_qdrant`: Scarica l'ultima release binaria di Qdrant, genera `config.yaml` e attiva il servizio sulle porte `6333`/`6334`.
* `*_searxng`: Configura utente `searxng`, virtualenv Python, chiave segreta in `/etc/searxng/settings.yml` e servizio `valkey`.
* `*_surrealdb`: Installa il binario `surreal` in `/opt/surrealdb/bin` con storage persistente `surrealkv://`.
* `*_dify`: Scarica `docker-compose.yml` e `.env` di Dify, imposta la porta `9111` e inietta `host.docker.internal:host-gateway` nei container `api` e `worker`.
* `*_forge`: Clona Stable Diffusion WebUI Forge, crea il virtualenv Python 3.10 tramite `uv`, applica i fix per `numpy`/`triton`/`joblib` e avvia il servizio con `--api --listen`.

### Interfaccia Utente
* `run_program_action()`: Smista dinamicamente le azioni (`install`, `remove`, `test`, `customize`) sul singolo programma o su `all`.
* `verify_stack()`: Esegue in sequenza `detect_hw_sw()`, tutti i `test_<prog>()` e `verify_user_systemd_services()`.
* `has_tui_backend()` / `program_menu_tui()` / `main_tui()`: Gestiscono i menu grafici da terminale tramite `whiptail` con fallback automatico a prompt numerico Bash.
* `show_help()`: Stampa la documentazione integrata da riga di comando.
