# Local Deep Research

<div align="center">

[![Docker](https://img.shields.io/badge/runtime-Docker-blue?style=for-the-badge&logo=docker)](docker-compose.yml)
[![Python](https://img.shields.io/badge/Python-3.12+-3776AB?style=for-the-badge&logo=python&logoColor=white)](pyproject.toml)
[![Node](https://img.shields.io/badge/Node.js-24+-339933?style=for-the-badge&logo=node.js&logoColor=white)](package.json)
[![Vite](https://img.shields.io/badge/frontend-Vite-646CFF?style=for-the-badge&logo=vite&logoColor=white)](vite.config.js)

**AI-powered research assistant for deep, agentic research.**

Run web research, document/library search, citations, reports, and embedding-backed collection search from one local-first stack.

</div>

## Quick Navigation

| Section | Purpose |
|---|---|
| [1. Source Breakdown and Customization](#1-source-breakdown-and-customization) | Repo map and main customization points |
| [2. System Startup Guide](#2-system-startup-guide) | Fresh clone setup, env, run/stop/clean |
| [3. UI Usage Guide](#3-ui-usage-guide) | Main user workflow and library/RAG flow |
| [4. Logs and Troubleshooting](#4-logs-and-troubleshooting) | Logs, ports, common failure modes |
| [5. Core Flow Summary](#5-core-flow-summary) | Runtime pipeline and components |
| [Provider Readiness Checklist](#provider-readiness-checklist) | AI Hub source readiness contract |

---

## 1. Source Breakdown and Customization

### Overall structure

| Path | Role |
|---|---|
| `src/local_deep_research` | Backend app, research pipeline, LLM/search providers, settings, DB, scheduler |
| `src/local_deep_research/web` | Flask app, routes, Socket.IO, templates, UI/API integration |
| `src/local_deep_research/web/static` | Frontend JS/CSS served through Vite/static assets |
| `src/local_deep_research/defaults` | Default app settings and built-in setting metadata |
| `scripts` | Container entrypoint helpers |
| `docker-compose.yml` | Runtime stack: backend, Ollama, SearXNG |
| `Dockerfile` | Source-built backend image |
| `setup.sh` | Unified lifecycle script: `--up`, `--down`, `--clean` |
| `.env.example` | Safe publishable env template |

### Key customization points

| Area | Files |
|---|---|
| Settings/defaults | `src/local_deep_research/defaults/default_settings.json` |
| LLM routing | `src/local_deep_research/llm/providers/openai_base.py`, `src/local_deep_research/llm/providers/implementations/custom_openai_endpoint.py`, `src/local_deep_research/llm/providers/implementations/ollama.py` |
| Embeddings | `src/local_deep_research/embeddings/embeddings_config.py`, `src/local_deep_research/embeddings/providers/implementations/openai.py`, `src/local_deep_research/embeddings/providers/implementations/ollama.py` |
| Web/UI | `src/local_deep_research/web/utils/vite_helper.py`, `src/local_deep_research/web/templates`, `src/local_deep_research/web/static`, `vite.config.js` |
| Runtime lifecycle | `setup.sh`, `docker-compose.yml`, `.env.example` |

### Runtime architecture

```mermaid
flowchart LR
    Browser[Browser UI] --> Flask[Flask backend]
    Flask --> Settings[(User settings DB)]
    Flask --> Research[Research pipeline]
    Research --> Search[Search engines / SearXNG / Library]
    Research --> LLM[LLM provider]
    Research --> Report[Report + citations]
    Flask --> Library[(Encrypted user library)]
    Library --> Embeddings[Embedding providers]
    Embeddings --> Ollama[Ollama embedding model]
    Embeddings --> Cloud[OpenAI-compatible embedding API]
```

---

## 2. System Startup Guide

Run commands from the repository root.

### Prerequisites

| Tool | Minimum |
|---|---:|
| Docker | Installed and running |
| Docker Compose | 1.29+ or Docker Compose plugin |
| Python | 3.12+ |
| Node.js | 24+ |
| npm | Lockfile-compatible npm |
| Bash | Native bash, Git Bash, or WSL |

`setup.sh` checks required tools and versions before startup.

### Environment

Create `.env` from `.env.example`, or let the script create it on first run:

```bash
cp .env.example .env
```

Rules:

| Env behavior | Meaning |
|---|---|
| `.env` exists | Runtime loads `.env` |
| `.env` missing + `.env.template` exists | Script copies `.env.template` to `.env` |
| `.env` missing + `.env.example` exists | Script copies `.env.example` to `.env` |
| `LDR_*` variables | Override DB/UI settings and lock those settings |
| `.env` | Never commit; it may contain secrets |

Important variables:

| Variable | Purpose |
|---|---|
| `LDR_BACKEND_PORT` | Host port mapped to backend container. Default: `5000` |
| `LDR_DEV_MOUNT` | `1` enables source bind mount debug mode; any other value disables it |
| `LDR_APP_ALLOW_REGISTRATIONS` | Enables/disables new account registration |
| `LDR_LLM_OPENAI_ENDPOINT_CLOUD_URL` | Cloud OpenAI-compatible LLM endpoint |
| `LDR_LLM_OPENAI_ENDPOINT_CLOUD_API_KEY` | Cloud LLM API key placeholder in `.env.example`; real value only in `.env` |
| `LDR_LLM_OPENAI_ENDPOINT_CLOUD_MODEL` | Cloud LLM model ID |
| `LDR_LLM_OPENAI_ENDPOINT_LOCAL_URL` | Local OpenAI-compatible endpoint URL |
| `LDR_LLM_OPENAI_ENDPOINT_LOCAL_MODEL` | Local model ID |
| `LDR_EMBEDDINGS_PROVIDER` | Embedding provider key |
| `LDR_EMBEDDINGS_OLLAMA_MODEL` | Ollama embedding model auto-pulled by `setup.sh --up` |

### Windows PowerShell

```powershell
# Start
bash ./setup.sh --up

# Stop containers/frontend
bash ./setup.sh --down

# Full reset: containers, volumes, images, runtime deps/artifacts
bash ./setup.sh --clean
```

### Linux / macOS / WSL bash

```bash
# Start
./setup.sh --up

# Stop containers/frontend
./setup.sh --down

# Full reset: containers, volumes, images, runtime deps/artifacts
./setup.sh --clean
```

### What startup does

```mermaid
flowchart TD
    A[setup.sh --up] --> B[Check Docker/Python/Node/Compose]
    B --> C[Load or create .env]
    C --> D[Create/reuse .venv]
    D --> E[Install Python deps if lock hash changed]
    E --> F[Install Node deps if lock hash changed]
    F --> G[Find free backend/frontend ports]
    G --> H[Generate .runtime/docker-compose.runtime.yml]
    H --> I[Build/reuse backend image]
    I --> J[Start backend + SearXNG + Ollama]
    J --> K[Pull Ollama embedding model if configured]
    K --> L[Start Vite asset server]
    L --> M[Write .runtime/ports.env]
```

### Lifecycle semantics

| Command | Behavior |
|---|---|
| `./setup.sh --up` | Starts runtime stack, installs missing deps, rebuilds backend image only when source hash changes |
| `./setup.sh --down` | Stops provider-owned Compose services and tracked frontend process |
| `./setup.sh --clean` | Runs Compose cleanup with volumes/images/orphans removed, then deletes `.runtime`, `.venv`, `node_modules`, `.pdm-python` |

Important: `--clean` removes Docker volumes. User DB/auth/library data stored in provider volumes is reset.

---

## 3. UI Usage Guide

### Open UI

1. Run `./setup.sh --up`.
2. Read the printed backend URL, usually `http://localhost:5000`.
3. Open the backend URL in the browser.

The Vite URL is for assets only, not the main app URL.

### Login / Register

1. Open `/auth/login` or let the app redirect there.
2. Register if `LDR_APP_ALLOW_REGISTRATIONS=true`.
3. Log in with username/password.
4. Each user gets a password-protected encrypted database. Forgotten passwords cannot recover old encrypted data.

### Quick research path

1. Open New Research.
2. Enter a question.
3. Confirm LLM provider/model and search engine.
4. Start research.
5. Watch realtime progress.
6. Open the report, citations, and export if needed.

Expected result:

| Output | Expected |
|---|---|
| Progress | Realtime updates through Socket.IO |
| Report | Structured answer with citations |
| History | Saved in user storage |
| Export | Available for supported formats |

### Library / Collection search path

Use this flow when searching private documents:

1. Add/download/import documents into Library.
2. Run Sync Library.
3. Index the target collection.
4. Return to New Research.
5. Pick the collection search engine.
6. Run research.

Correct collection usage indicators:

| Signal | Meaning |
|---|---|
| `collection_<uuid>` in progress/logs | Collection engine resolved correctly |
| Fallback to `auto` or `searxng` | Collection was not selected/resolved for that run |
| `langgraph-agent` showing generic `web_search` label | UI label can be generic; backend logs are more reliable |

### PDF/library distinction

| Action | Meaning |
|---|---|
| Add PDFs in New Research | Adds text to the current query/session only |
| Import/download into Library | Makes documents available for collection indexing |
| Index collection | Builds/refreshes embeddings for library search |

---

## 4. Logs and Troubleshooting

### Windows PowerShell

```powershell
# All Compose services
docker compose -f docker-compose.yml -f .runtime/docker-compose.runtime.yml logs -f

# Backend only
docker compose -f docker-compose.yml -f .runtime/docker-compose.runtime.yml logs -f local-deep-research

# SearXNG only
docker compose -f docker-compose.yml -f .runtime/docker-compose.runtime.yml logs -f searxng

# Frontend asset server log
Get-Content .\.runtime\frontend.log -Wait

# Runtime ports
Get-Content .\.runtime\ports.env
```

### Linux / macOS / WSL bash

```bash
# All Compose services
docker compose -f docker-compose.yml -f .runtime/docker-compose.runtime.yml logs -f

# Backend only
docker compose -f docker-compose.yml -f .runtime/docker-compose.runtime.yml logs -f local-deep-research

# SearXNG only
docker compose -f docker-compose.yml -f .runtime/docker-compose.runtime.yml logs -f searxng

# Frontend asset server log
tail -f .runtime/frontend.log

# Runtime ports
cat .runtime/ports.env
```

Stop log streaming with `Ctrl+C`.

### Common issues

| Symptom | Check/fix |
|---|---|
| Missing command | Install Docker, Docker Compose, Python, Node, npm, Bash |
| Version preflight fails | Upgrade to Python 3.12+, Node 24+, Compose 1.29+ |
| UI cannot change provider/model | Remove corresponding `LDR_*` env override from `.env`, then recreate backend container |
| `.env` change not reflected | Recreate container; plain restart keeps old container env |
| Need backend-only recreate | `docker compose -f docker-compose.yml -f .runtime/docker-compose.runtime.yml up -d --no-deps --force-recreate local-deep-research` |
| Dev mount Python code changed | Restart/recreate backend; Python process does not auto-reload |
| Frontend CSS/icon issue in dev mount | Check `.runtime/frontend.log` and browser console |
| Frontend port busy | Script tries next port; read `.runtime/ports.env` |
| Ollama embedding model test fails | Ensure `LDR_EMBEDDINGS_OLLAMA_MODEL` is pulled; `setup.sh --up` auto-pulls it |
| Registration disabled | Set `LDR_APP_ALLOW_REGISTRATIONS=true` in `.env`, then recreate backend |
| Rate-limited login/register | Wait, restart backend for dev reset, or adjust rate-limit envs for dev only |

---

## 5. Core Flow Summary

### Main pipeline

```mermaid
sequenceDiagram
    participant U as User
    participant W as Web UI
    participant B as Flask backend
    participant S as Search/Library
    participant L as LLM provider
    participant D as User DB

    U->>W: Submit research question
    W->>B: POST research request
    B->>D: Load settings/user state
    B->>S: Gather sources
    B->>L: Reason/synthesize
    L-->>B: Draft answer
    B->>D: Save result/history
    B-->>W: Stream progress + final report
```

### Components

| Component | Role |
|---|---|
| Flask backend | Auth, settings, API routes, research orchestration |
| Flask-SocketIO | Realtime progress updates |
| SearXNG | Default web search service in Compose |
| Ollama | Local embedding model service in Compose |
| Vite | Development/static asset server started by `setup.sh` |
| User DB/storage | Per-user settings, auth, history, library data |
| Embedding providers | Sentence Transformer, Ollama, OpenAI-compatible cloud/custom endpoints |

### Inputs and outputs

| Type | Examples |
|---|---|
| Inputs | Research question, selected LLM, search engine, strategy, local documents |
| Processing | Search, extraction, embedding/indexing, synthesis, citation assembly |
| Outputs | Report, citations, realtime status, saved history/library state |

---

## Provider Readiness Checklist

This repo is intended to be usable as an AI Hub provider source. A provider is not ready until it installs from a fresh clone, runs without port/process conflicts, executes a real workflow, and cleans provider-owned Docker/runtime artifacts.

### Source repository requirements

| Requirement | Status |
|---|---|
| `README.md` with setup/run/stop/clean instructions | Present |
| `.gitignore` excludes `.env`, runtime artifacts, caches, logs | Present |
| `.env.example` uses safe placeholders, no real secrets | Present |
| Startup script | `setup.sh` |
| Cleanup path | `setup.sh --clean` |
| Docker Compose | `docker-compose.yml` |
| Dockerfile | `Dockerfile` |
| Python package files | `pyproject.toml`, `pdm.lock` |
| Node package files | `package.json`, `package-lock.json` |
| Real workflow instructions | Included above |

### Port and process isolation

| Rule | Implementation |
|---|---|
| Host backend port configurable | `LDR_BACKEND_PORT`, default `5000` |
| No fixed `container_name` | Compose services use project-scoped names |
| No global Docker prune | Cleanup uses provider Compose cleanup only |
| No broad process kill | Frontend cleanup targets tracked PID and Vite process scoped by repo path |
| Runtime PID/log files scoped | `.runtime/frontend.pid`, `.runtime/frontend.log` |

### Docker cleanup contract

`setup.sh --clean` performs:

```bash
docker compose -f docker-compose.yml -f .runtime/docker-compose.runtime.yml down -v --rmi all --remove-orphans
```

Then removes:

| Path | Purpose |
|---|---|
| `.runtime` | Generated compose override, logs, PID, hash state |
| `.venv` | Local Python environment |
| `node_modules` | Node dependency install |
| `.pdm-python` | PDM local Python marker |

### Fresh install validation

Use this sequence before declaring provider readiness:

```bash
# 1. Fresh clone
# 2. Configure env
cp .env.example .env

# 3. Validate Compose config
LDR_BACKEND_PORT=5000 docker compose config --quiet

# 4. Start
./setup.sh --up

# 5. Run real workflow in UI
# Open http://localhost:5000, register/login, run a research query.

# 6. Stop
./setup.sh --down

# 7. Clean
./setup.sh --clean
```

### Real workflow validation record

```markdown
## Provider: local-deep-research

- Source repo:
- Branch:
- Expected commit:
- Fresh clone commit:
- Install task ID:
- Run task ID:
- Delete task ID:
- Runtime ports:
- Health endpoint result:
- Real workflow tested:
- Real workflow result:
- Fallback detected: yes/no
- Key presence checked without printing value: yes/no/not required
- Containers cleaned: yes/no
- Volumes cleaned: yes/no
- Networks cleaned: yes/no
- Source-built images cleaned: yes/no
- Remaining acceptable base images:
- Logs reviewed:
- Provider source changes pushed: yes/no/not needed
- Hub wrapper changes committed: yes/no/not needed
- Final status: PASS/FAIL/BLOCKED
- Notes:
```

### Notes on accuracy

- Health checks are not enough; a real research or library/RAG workflow must pass.
- `.env.example` is safe to publish, but real `.env` may contain secrets and must not be committed.
- `LDR_*` env vars are overrides, not defaults. If a setting appears locked in the UI, check `.env` first.
- `--clean` is destructive for provider-owned volumes. Use only when reset is intended.
