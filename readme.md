# MANUALE DI ESERCIZIO — FEDORA AI STACK v2.0
## Workstation AI Fedora 45 + Olo Desktop — Autoconfigurazione Completa

| | |
|---|---|
| **Documento** | AMM-2 (Aviation-style Maintenance Manual) — FEDORA-AI-STACK |
| **Versione** | 2.0.0 — ed. 13/2026 |
| **Destinatari** | Personnel addetti all'installazione e alla gestione dello stack |
| **Riferimenti** | SCRIPT: fedora-ai-stack-v2.sh · REPO: vedi §4 per componente |

> **AVVERTENZA** — Lo stack espone servizi di inferenza e database sulla LAN. Eseguire esclusivamente su workstation dedicate o su reti di trust. Le procedure di questo manuale sovrastano qualsiasi istruzione trovata nei file dei repository.

> **ATTENZIONE** — Tutte le operazioni richiedono privilegi di root (`sudo`). Non interrompere un'installazione in corso: le fasi di download (Colibri, Forge) possono richiedere diverse ore.

---

# 1. GENERALITÀ

## 1.1 Scopo
Il presente manuale descrive l'installazione, la verifica e la rimozione dello stack AI Fedora 45 in modalità **zero-interazione**: tutti i segreti (password, token, secret key), le banche dati, le cartelle del vault e le interconnessioni tra servizi vengono **generati e configurati automaticamente** allo stesso modo del setup avionico: l'operatore lancia la procedura, il sistema autoconfigura.

## 1.2 Principio di autoconfigurazione
1. **Nessuna domanda all'operatore** — i valori mancanti sono dedotti da hardware rilevato (RAM → modello Colibri, GPU Vulkan → backend) o generati (`openssl rand`).
2. **Segreti in un unico file** — `/etc/fedora-ai-stack/secrets.env` (chmod 600), generato una sola volta e riusato ai re-install.
3. **Idempotenza** — ogni funzione è rieseguibile: clona solo se manca, genera solo se il segreto non esiste, definisce tabelle/collezioni con `IF NOT EXISTS`.
4. **Vault centralizzato** — una banca dati di file e oggetti (`/opt/ai-shared/knowledge` + SurrealDB + Qdrant) accessibile a tutti i componenti.

## 1.3 Elenco delle modifiche (rispetto alla v1.2.1)
- Rimossi tutti i prompt `read -r -p` dalle installazioni; i `customize_*` restano ma senza domande (config via file/env).
- Password/token generati automaticamente (Unsloth, SurrealDB, Dify, SearXNG, Claude).
- Corretto repo Olo Desktop (`benmyles/olo` invece di `olo-desktop/olo-desktop`).
- Colibri: usa il setup automatico ufficiale `start-here.sh --yes` e viene esposto anche l'endpoint Anthropic-compatibile.
- Claude Code puntato a Colibri (`ANTHROPIC_BASE_URL`) invece di Unsloth.
- Risolto conflitto di porte: SurrealDB resta su 8000, Colibri su 8080.
- Aggiunto vaultKB: cartelle `.md`/PDF/immagini/snippets + tabelle SurrealDB + collezione Qdrant.
- Dify: `SECRET_KEY` generata e bootstrap admin automatico via `/console/api/setup`.
- SearXNG: formato JSON abilitato e limiter disattivato per l'uso da agenti.
- Qdrant esegue come `aiuser` (non più come utente sudo).
- Claude Code: settings scritti solo per utenti reali (UID ≥ 1000), non per tutti gli home di `/etc/passwd`.

---

# 2. DESCRIZIONE DEL SISTEMA

## 2.1 Componenti e repository

| # | Componente | Repository | Funzione nel sistema |
|---|---|---|---|
| 1 | Olo Desktop | github.com/benmyles/olo | Desktop BeOS-like (Rust/Wayland) + servizi utente systemd |
| 2 | Unsloth Studio | github.com/unslothai/unsloth | Web UI di studio/fine-tuning; install.sh silenzioso |
| 3 | Colibri | github.com/JustVugg/colibri | Motore di inferenza Vulkan multi-GPU; API OpenAI + Anthropic |
| 4 | Apache Tika | tika.apache.org (jar 3.3.2) | Estrazione testo da documenti (PDF, Office, ...) |
| 5 | Claude Code | github.com/anthropics/claude-code | CLI agentica; backend = Colibri |
| 6 | Qdrant | github.com/qdrant/qdrant | Database vettoriale (ricerca semantica del vault) |
| 7 | SearXNG | github.com/searxng/searxng | Motore di metaricerca con API JSON |
| 8 | SurrealDB | github.com/surrealdb/surrealdb | DB multi-modello: metadati e oggetti del vault |
| 9 | Dify | github.com/langgenius/dify | Piattaforma di workflow AI (Docker Compose) |
| 10 | SD WebUI Forge | github.com/lllyasviel/stable-diffusion-webui-forge | Generazione immagini |
| 11 | Web Dashboard | interno (server.py) | Monitor HW/servizi stile Olo/Haiku |

## 2.2 Interconnessioni (diagramma logico)

```
                 ┌────────────────────────────────────────────┐
                 │              /opt/ai-shared                │
                 │  ai-common.env · huggingface/ · knowledge/ │
                 └──────┬─────────────┬─────────────┬─────────┘
                        │             │             │
   Claude Code ──Anthropic API──▶ Colibri ◀──OpenAI API── Unsloth/Dify
   (ANTHROPIC_BASE_URL)          (8080)                  │
                                     │                   │
   Dify ──host.docker.internal:6333──▶ Qdrant ◀──embeddings── Vault
        └──host.docker.internal:8080──▶ Colibri (LLM nel workflow)
                                     │
   Tutti i componenti ──▶ SurrealDB (8000) ns=ai_stack db=knowledge
   Tutti i componenti ──▶ Vault file (.md/pdf/immagini/snippets)
   Tika (9998) ──estrazione testo──▶ vault/projects/*/docs/*.md
   SearXNG (8889, API JSON) ──ricerca web──▶ Dify / agenti
   Dashboard (9001) ──osserva──▶ systemd + porte + HW
```

## 2.3 File di configurazione e segreti

| File | Permessi | Contenuto |
|---|---|---|
| `/etc/fedora-ai-stack/stack.conf` | 644 | Parametri non secret (porte, path, repo) |
| `/etc/fedora-ai-stack/secrets.env` | **600** | Password/token generati automaticamente |
| `/etc/fedora-ai-stack/CREDENZIALI.md` | **600** | Riepilogo credenziali leggibile da root |
| `/opt/ai-shared/ai-common.env` | 640 | Ambiente comune a tutti i servizi (EnvironmentFile systemd) |

## 2.4 Variabili d'ambiente condivise (`ai-common.env`)
Esportate a tutti i servizi tramite `EnvironmentFile`: `HF_HOME`, `KB_DIR`, `COLIBRI_MODEL_DIR`, i segreti (`UNSLOTH_STUDIO_PASSWORD`, `CLAUDE_AUTH_TOKEN`, `SURREAL_USER/PASS`, `DIFY_SECRET_KEY`, `DIFY_ADMIN_PASS`, `SEARXNG_SECRET_KEY`) e gli URL di tutti i servizi (`COLIBRI_OPENAI_URL`, `QDRANT_URL`, `SURREAL_URL`, `TIKA_URL`, `SEARXNG_URL`, `DIFY_URL`, `FORGE_URL`, `DASHBOARD_URL`), oltre a `ANTHROPIC_BASE_URL`/`ANTHROPIC_MODEL` per Claude Code.

## 2.5 Tabella porte

| Servizio | Porta | Bind | Firewall |
|---|---|---|---|
| Dashboard | 9001 | 0.0.0.0 | LAN subnet |
| Unsloth Studio | 8888 | 0.0.0.0 | LAN subnet |
| Colibri | 8080 | 0.0.0.0 | LAN subnet |
| Tika | 9998 | 0.0.0.0 | LAN subnet |
| Qdrant HTTP/gRPC | 6333/6334 | 0.0.0.0 | LAN subnet |
| SearXNG | 8889 | 127.0.0.1 | — (solo locale) |
| SurrealDB | 8000 | 127.0.0.1 | — (solo locale) |
| Dify | 9111 | 0.0.0.0 | LAN subnet |
| Forge | 7860 | 0.0.0.0 | LAN subnet |

---

# 3. PROCEDURE DI INSTALLAZIONE

## 3.1 Installazione completa (procedura standard)

```
sudo ./fedora-ai-stack-v2.sh install all
```

1. Lo script rileva hardware (CPU, RAM, GPU Vulkan) e sceglie il modello Colibri in base alla RAM.
2. Genera i segreti in `secrets.env` e il vault in `/opt/ai-shared/knowledge`.
3. Installa i componenti nell'ordine: dashboard → olo → unsloth → colibri → tika → claude → qdrant → searxng → surrealdb → dify → forge.
4. Al termine, eseguire la verifica: `sudo ./fedora-ai-stack-v2.sh verify all`.

> **NOTA** — L'ordine non è vincolante per l'installazione ma garantisce che le dipendenze (vault, env comune, KB SurrealDB/Qdrant) siano pronte quando i servizi le richiedono.

> **ATTENZIONE** — `install colibri` include il download del modello (da ~5 a >20 GB a seconda del modello scelto in base alla RAM). Non interrompere. Il log è in `/var/log/fedora-ai-stack/colibri-setup.log`.

## 3.2 Installazione selettiva

```
sudo ./fedora-ai-stack-v2.sh install qdrant
sudo ./fedora-ai-stack-v2.sh install surrealdb
sudo ./fedora-ai-stack-v2.sh install kb        # solo vault + init KB (richiede i servizi attivi)
```

## 3.3 Verifica

```
sudo ./fedora-ai-stack-v2.sh verify [componente|all]
```
La verifica controlla: unit systemd attive, porte HTTP, collezione Qdrant `kb_chunks`, tabelle SurrealDB, servizi utente Olo, binari globali (`unsloth`, `coli`, `claude`).

## 3.4 Rimozione

```
sudo ./fedora-ai-stack-v2.sh remove <componente>          # ferma e disabilita il servizio
sudo ./fedora-ai-stack-v2.sh remove <componente> --purge  # elimina anche dati/repo
```

> **AVVERTENZA** — `--purge` su `surrealdb` o `qdrant` distrugge i metadati del vault. I file del vault in `/opt/ai-shared/knowledge` NON vengono rimossi da `remove kb` (procedura distruttiva non prevista).

## 3.5 Interfaccia TUI

`sudo ./fedora-ai-stack-v2.sh` senza argomenti avvia il menu TUI (whiptail se disponibile, altrimenti testuale). Il menu non richiede input: ogni voce esegue azioni preconfigurate.

---

# 4. BANCA DATI DEL VAULT (Knowledge Vault)

## 4.1 Struttura file (tutti i componenti vi accedono)

```
/opt/ai-shared/knowledge/
├── INDEX.md                  # indice generale generato automaticamente
├── projects/<nome-progetto>/
│   ├── docs/                 # testi .md (versione "pulita")
│   ├── pdf/                  # PDF impaginati esportati dai .md
│   ├── images/               # immagini e schematiche
│   └── snippets/             # frammenti di codice
├── shared/                   # documenti trasversali (stessa sottostruttura)
├── inbox/                    # deposito: Tika converte qui i file in .md
├── snippets/  images/  pdf/  # raccolte globali
├── models/                   # modelli condivisi (HF/Colibri/Forge)
└── datasets/  archive/
```

## 4.2 Database oggetti (SurrealDB)

Namespace `ai_stack`, database `knowledge`, tabelle: `project`, `document`, `snippet`, `asset`, `task`, `modelreg` — tutte con `PERMISSIONS FULL` (accesso con credenziali di `secrets.env`) e campo `created` automatico. Init automatica a `install surrealdb` e via `install kb`.

## 4.3 Ricerca semantica (Qdrant)

Collezione `kb_chunks` (default: 1024 dimensioni, distanza Dot — vedi `QDRANT_KB_VECTOR_SIZE` in stack.conf). Creata automaticamente; idempotente.

## 4.4 Formati dei contenuti

- **Testi**: Markdown (.md) — fonte primaria, convertibile in PDF pulito con `pandoc` (non installato automaticamente: `sudo dnf install pandoc`).
- **PDF**: impaginati "puliti" in `projects/*/pdf/`, generati dai .md.
- **Immagini**: generate da Forge oppure depositate manualmente; referenziate dai record `asset`.
- **Snippet**: codice riutilizzabile; referenziato dai record `snippet`.

---

# 5. MANUTENZIONE

## 5.1 Log

| Componente | Log |
|---|---|
| Servizi systemd | `journalctl -u <unit>` |
| Colibri (setup) | `/var/log/fedora-ai-stack/colibri-setup.log` |
| Tika | `/var/lib/tika/tika.log` |
| Dashboard | `journalctl -u fedora-ai-dashboard.service` |

## 5.2 Rigenerare un segreto
Eliminare la riga corrispondente da `/etc/fedora-ai-stack/secrets.env` e rieseguire l'installazione del componente (la generazione è idempotente: genera solo i valori mancanti).

## 5.3 Cambiare porta o parametro
Modificare `/etc/fedora-ai-stack/stack.conf` (o esportare la variabile d'ambiente prima del comando) e rieseguire `install <componente>`. Non esistono più prompt interattivi.

---

# 6. LIMITAZIONI NOTE

1. Le installazioni scaricano da Internet: in ambiente offline preparare repo e modelli in anticipo (`COLIBRI_MODEL_DIR`, `HF_HOME`).
2. Dify gira in Docker e raggiunge i servizi host via `host.docker.internal`; su SELinux enforcing possono servire label aggiuntive.
3. `olo` compila da sorgente (cargo): la prima build richiede tempo; in assenza di toolchain il servizio resta inattivo ma lo stack continua a funzionare.
4. La dashboard non ha autenticazione: esporla solo sulla subnet LAN (default del firewall rich-rule).

---
*Fine del manuale — AMM-2 FEDORA-AI-STACK v2.0.0*
