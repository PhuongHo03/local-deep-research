#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUNTIME_DIR="$ROOT_DIR/.runtime"
PORTS_FILE="$RUNTIME_DIR/ports.env"
COMPOSE_OVERRIDE_FILE="$RUNTIME_DIR/docker-compose.runtime.yml"
FRONTEND_PID_FILE="$RUNTIME_DIR/frontend.pid"
FRONTEND_LOG_FILE="$RUNTIME_DIR/frontend.log"
PY_DEPS_HASH_FILE="$RUNTIME_DIR/python_deps.sha256"
NODE_DEPS_HASH_FILE="$RUNTIME_DIR/node_deps.sha256"
IMAGE_BUILD_HASH_FILE="$RUNTIME_DIR/image_build.sha256"
PDM_PYTHON_FILE="$ROOT_DIR/.pdm-python"

PYTHON_BIN=""
PDM_BIN=""
declare -a PYTHON_LAUNCHER=()
FRONTEND_PORT_RESOLVED=""

usage() {
  cat <<'EOF'
Usage: ./setup.sh [--up|--down|--clean]

Lifecycle flags:
  --up     Start runtime stack. Reuses venv and installs only missing deps.
  --down   Stop services and frontend started by --up.
  --clean  Full teardown: down + remove runtime artifacts/dependencies from --up.
EOF
}

log() {
  printf '[setup] %s\n' "$*"
}

die() {
  printf '[setup][error] %s\n' "$*" >&2
  exit 1
}

ensure_runtime_dir() {
  mkdir -p "$RUNTIME_DIR"
}

ensure_command() {
  command -v "$1" >/dev/null 2>&1 || die "Missing required command: $1"
}

extract_semver() {
  printf '%s' "$1" | grep -Eo '[0-9]+(\.[0-9]+){1,2}' | head -1
}

version_ge() {
  local current="$1"
  local required="$2"
  [[ "$(printf '%s\n%s\n' "$required" "$current" | sort -V | head -1)" == "$required" ]]
}

resolve_python_launcher() {
  if command -v python3 >/dev/null 2>&1; then
    PYTHON_LAUNCHER=(python3)
  elif command -v python >/dev/null 2>&1; then
    PYTHON_LAUNCHER=(python)
  elif command -v py >/dev/null 2>&1; then
    PYTHON_LAUNCHER=(py -3)
  else
    die "Missing required command: python3 (or python / py -3)."
  fi
}

resolve_venv_binaries() {
  if [[ -x "$ROOT_DIR/.venv/bin/python" ]]; then
    PYTHON_BIN="$ROOT_DIR/.venv/bin/python"
  elif [[ -x "$ROOT_DIR/.venv/Scripts/python.exe" ]]; then
    PYTHON_BIN="$ROOT_DIR/.venv/Scripts/python.exe"
  else
    die "Could not find venv python binary (.venv/bin/python or .venv/Scripts/python.exe)."
  fi

  if [[ -x "$ROOT_DIR/.venv/bin/pdm" ]]; then
    PDM_BIN="$ROOT_DIR/.venv/bin/pdm"
  elif [[ -x "$ROOT_DIR/.venv/Scripts/pdm.exe" ]]; then
    PDM_BIN="$ROOT_DIR/.venv/Scripts/pdm.exe"
  else
    PDM_BIN=""
  fi
}

detect_compose_cmd() {
  if docker compose version >/dev/null 2>&1; then
    COMPOSE_CMD=(docker compose)
    return
  fi

  if command -v docker-compose >/dev/null 2>&1; then
    COMPOSE_CMD=(docker-compose)
    return
  fi

  die "Docker Compose is required (docker compose or docker-compose)."
}

check_prerequisites() {
  local min_python="3.12.0"
  local min_node="24.0.0"
  local min_compose="1.29.0"

  ensure_command docker
  ensure_command npm

  resolve_python_launcher
  detect_compose_cmd

  local python_version
  python_version="$("${PYTHON_LAUNCHER[@]}" -c 'import sys; print(".".join(map(str, sys.version_info[:3])))')"
  if ! version_ge "$python_version" "$min_python"; then
    die "Python >= ${min_python} is required. Found: ${python_version}."
  fi

  local node_version_raw node_version
  node_version_raw="$(node -v 2>/dev/null || true)"
  node_version="$(extract_semver "$node_version_raw")"
  if [[ -z "$node_version" ]] || ! version_ge "$node_version" "$min_node"; then
    die "Node.js >= ${min_node} is required. Found: ${node_version_raw:-unknown}."
  fi

  local compose_version_raw compose_version
  compose_version_raw="$("${COMPOSE_CMD[@]}" version --short 2>/dev/null || "${COMPOSE_CMD[@]}" version 2>/dev/null || true)"
  compose_version="$(extract_semver "$compose_version_raw")"
  if [[ -z "$compose_version" ]] || ! version_ge "$compose_version" "$min_compose"; then
    die "Docker Compose >= ${min_compose} is required. Found: ${compose_version_raw:-unknown}."
  fi

  log "Prerequisites OK: Python ${python_version}, Node ${node_version}, Compose ${compose_version}"
}

load_env_file() {
  local env_file="$ROOT_DIR/.env"
  local template_file="$ROOT_DIR/.env.template"
  local example_file="$ROOT_DIR/.env.example"

  if [[ ! -f "$env_file" ]]; then
    if [[ -f "$template_file" ]]; then
      log "No .env found. Creating .env from .env.template"
      cp "$template_file" "$env_file"
    elif [[ -f "$example_file" ]]; then
      log "No .env found. Creating .env from .env.example"
      cp "$example_file" "$env_file"
    fi
  fi

  if [[ -f "$env_file" ]]; then
    log "Loading environment from .env"
    set -a
    # shellcheck disable=SC1090
    source "$env_file"
    set +a
  else
    log "No .env, .env.template, or .env.example found. Continuing with current environment."
  fi
}

sha256_of_files() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$@" | sha256sum | awk '{print $1}'
    return
  fi

  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$@" | shasum -a 256 | awk '{print $1}'
    return
  fi

  if command -v openssl >/dev/null 2>&1; then
    cat "$@" | openssl dgst -sha256 | awk '{print $2}'
    return
  fi

  die "No SHA256 utility found (sha256sum/shasum/openssl)."
}

sha256_of_source_tree() {
  "$PYTHON_BIN" - "$ROOT_DIR" <<'PY'
import hashlib
import os
import sys
from pathlib import Path

root = Path(sys.argv[1])
paths = [
    root / "Dockerfile",
    root / "pyproject.toml",
    root / "pdm.lock",
    root / "package.json",
    root / "package-lock.json",
    root / "vite.config.js",
    root / "src",
    root / "scripts",
]

digest = hashlib.sha256()
for base in paths:
    if not base.exists():
        continue
    files = [base] if base.is_file() else sorted(p for p in base.rglob("*") if p.is_file())
    for path in files:
        rel = path.relative_to(root).as_posix()
        digest.update(rel.encode())
        with path.open("rb") as fh:
            for chunk in iter(lambda: fh.read(1024 * 1024), b""):
                digest.update(chunk)
print(digest.hexdigest())
PY
}

ensure_venv() {
  resolve_python_launcher

  if [[ ! -d "$ROOT_DIR/.venv" ]]; then
    log "Creating virtual environment at .venv"
    "${PYTHON_LAUNCHER[@]}" -m venv "$ROOT_DIR/.venv"
  else
    log "Reusing existing virtual environment at .venv"
  fi

  resolve_venv_binaries

  if [[ -z "$PDM_BIN" ]]; then
    log "Installing PDM into .venv"
    "$PYTHON_BIN" -m pip install --upgrade pip
    "$PYTHON_BIN" -m pip install pdm
    resolve_venv_binaries
  fi
}

ensure_python_deps() {
  local deps_hash
  deps_hash="$(sha256_of_files "$ROOT_DIR/pyproject.toml" "$ROOT_DIR/pdm.lock")"

  if [[ -f "$PY_DEPS_HASH_FILE" ]] && [[ "$(cat "$PY_DEPS_HASH_FILE")" == "$deps_hash" ]]; then
    log "Python dependencies are up to date; skipping install"
    return
  fi

  log "Installing/updating Python dependencies with PDM"
  "$PDM_BIN" install --no-self
  printf '%s' "$deps_hash" > "$PY_DEPS_HASH_FILE"
}

ensure_node_deps() {
  ensure_command npm

  local deps_hash
  deps_hash="$(sha256_of_files "$ROOT_DIR/package.json" "$ROOT_DIR/package-lock.json")"

  if [[ -d "$ROOT_DIR/node_modules" ]] && [[ -f "$NODE_DEPS_HASH_FILE" ]] && [[ "$(cat "$NODE_DEPS_HASH_FILE")" == "$deps_hash" ]]; then
    log "Node dependencies are up to date; skipping install"
    return
  fi

  log "Installing/updating Node dependencies"
  (cd "$ROOT_DIR" && npm ci)
  printf '%s' "$deps_hash" > "$NODE_DEPS_HASH_FILE"
}

is_port_free() {
  local port="$1"
  "$PYTHON_BIN" - "$port" <<'PY'
import socket
import sys

port = int(sys.argv[1])

def can_connect(host, port):
  try:
    with socket.create_connection((host, port), timeout=0.2):
      return True
  except OSError:
    return False

def can_bind_ipv4(port):
  s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
  s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
  try:
    s.bind(("127.0.0.1", port))
    return True
  except OSError:
    return False
  finally:
    s.close()

def can_bind_ipv6(port):
  try:
    s = socket.socket(socket.AF_INET6, socket.SOCK_STREAM)
  except OSError:
    # IPv6 not available on this host; ignore this check.
    return True

  try:
    # On some platforms this option can be unavailable; ignore if so.
    try:
      s.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1)
    except OSError:
      pass
    s.bind(("::1", port, 0, 0))
    return True
  except OSError:
    return False
  finally:
    s.close()

# Conservative policy: if anything is listening on localhost (v4/v6), treat as busy.
if can_connect("127.0.0.1", port) or can_connect("::1", port):
  print("busy")
  raise SystemExit(1)

# Also require bindability on both stacks (when available) to avoid false-free.
if not can_bind_ipv4(port) or not can_bind_ipv6(port):
  print("busy")
  raise SystemExit(1)

print("free")
PY
}

find_free_port() {
  local start_port="$1"
  local end_port="$2"
  local p

  for ((p = start_port; p <= end_port; p++)); do
    if is_port_free "$p" >/dev/null 2>&1; then
      printf '%s' "$p"
      return
    fi
  done

  die "No free port in range ${start_port}-${end_port}"
}

write_runtime_compose_override() {
  local backend_port="$1"

  cat > "$COMPOSE_OVERRIDE_FILE" <<EOF
services:
  local-deep-research:
    image: localdeepresearch/local-deep-research:local
    build:
      context: .
      target: ldr
    env_file:
      - .env
EOF

  if [[ "${LDR_DEV_MOUNT:-0}" == "1" ]]; then
    cat >> "$COMPOSE_OVERRIDE_FILE" <<EOF
    environment:
      PYTHONPATH: /app/src
      VITE_PORT: ${FRONTEND_PORT:-5173}
EOF
    cat >> "$COMPOSE_OVERRIDE_FILE" <<'EOF'
    volumes:
      - ./src:/app/src
      - ./node_modules/@fortawesome/fontawesome-free/webfonts:/app/src/local_deep_research/web/static/webfonts:ro
      - ./node_modules/bootstrap-icons/font/fonts:/app/src/local_deep_research/web/static/bootstrap-icons-fonts:ro
      - ./pyproject.toml:/app/pyproject.toml:ro
      - ./pdm.lock:/app/pdm.lock:ro
EOF
  fi
}

save_state() {
  local backend_port="$1"
  local frontend_port="$2"

  cat > "$PORTS_FILE" <<EOF
BACKEND_PORT=${backend_port}
FRONTEND_PORT=${frontend_port}
EOF
}

load_state() {
  if [[ -f "$PORTS_FILE" ]]; then
    # shellcheck disable=SC1090
    source "$PORTS_FILE"
    return 0
  fi
  return 1
}

compose_up() {
  local backend_port="$1"
  local compose_files=("-f" "$ROOT_DIR/docker-compose.yml" "-f" "$COMPOSE_OVERRIDE_FILE")
  local build_args=()

  if [[ "${LDR_ENABLE_GPU:-0}" == "1" ]] && [[ -f "$ROOT_DIR/docker-compose.gpu.override.yml" ]]; then
    log "GPU mode requested via LDR_ENABLE_GPU=1"
    compose_files+=("-f" "$ROOT_DIR/docker-compose.gpu.override.yml")
  fi

  local image_hash
  image_hash="$(sha256_of_source_tree)"
  if ! docker image inspect localdeepresearch/local-deep-research:local >/dev/null 2>&1; then
    log "Local backend image not found; building"
    build_args=(--build)
  elif [[ ! -f "$IMAGE_BUILD_HASH_FILE" ]] || [[ "$(cat "$IMAGE_BUILD_HASH_FILE")" != "$image_hash" ]]; then
    log "Source changed since last image build; rebuilding backend image"
    build_args=(--build)
  else
    log "Local backend image is up to date; skipping build"
  fi

  log "Starting Docker services on backend port ${backend_port}"
  (cd "$ROOT_DIR" && LDR_BACKEND_PORT="$backend_port" "${COMPOSE_CMD[@]}" "${compose_files[@]}" up -d "${build_args[@]}")

  printf '%s' "$image_hash" > "$IMAGE_BUILD_HASH_FILE"
}

ensure_ollama_embedding_model() {
  local model="${LDR_EMBEDDINGS_OLLAMA_MODEL:-}"
  if [[ -z "$model" ]]; then
    return
  fi

  local model_base="${model%%:*}"
  if "${COMPOSE_CMD[@]}" -f "$ROOT_DIR/docker-compose.yml" -f "$COMPOSE_OVERRIDE_FILE" exec -T ollama ollama list 2>/dev/null | awk 'NR > 1 {print $1}' | grep -Eq "^(${model}|${model_base}:latest)$"; then
    log "Ollama embedding model already installed: ${model}"
    return
  fi

  log "Pulling Ollama embedding model: ${model}"
  (cd "$ROOT_DIR" && "${COMPOSE_CMD[@]}" -f "$ROOT_DIR/docker-compose.yml" -f "$COMPOSE_OVERRIDE_FILE" exec -T ollama ollama pull "$model")
}

compose_down() {
  local remove_volumes="${1:-0}"
  local compose_files=("-f" "$ROOT_DIR/docker-compose.yml")

  if [[ -f "$COMPOSE_OVERRIDE_FILE" ]]; then
    compose_files+=("-f" "$COMPOSE_OVERRIDE_FILE")
  fi

  if [[ "${LDR_ENABLE_GPU:-0}" == "1" ]] && [[ -f "$ROOT_DIR/docker-compose.gpu.override.yml" ]]; then
    compose_files+=("-f" "$ROOT_DIR/docker-compose.gpu.override.yml")
  fi

  if [[ "$remove_volumes" == "1" ]]; then
    log "Stopping Docker services and removing volumes/images"
    (cd "$ROOT_DIR" && "${COMPOSE_CMD[@]}" "${compose_files[@]}" down -v --rmi all --remove-orphans)
    log "Removing local backend image if it still exists"
    docker rmi --force localdeepresearch/local-deep-research:local >/dev/null 2>&1 || true
  else
    log "Stopping Docker services"
    (cd "$ROOT_DIR" && "${COMPOSE_CMD[@]}" "${compose_files[@]}" down --remove-orphans)
  fi
}

start_frontend() {
  local backend_port="$1"
  local frontend_port="$2"
  local max_attempts=8
  local attempt=1
  FRONTEND_PORT_RESOLVED=""

  while (( attempt <= max_attempts )); do
    log "Starting frontend dev server on port ${frontend_port} (attempt ${attempt}/${max_attempts})" >&2
    : > "$FRONTEND_LOG_FILE"
    (
      cd "$ROOT_DIR"
      NO_COLOR=1 \
      FORCE_COLOR=0 \
      VITE_PORT="$frontend_port" \
      VITE_BACKEND_URL="http://localhost:${backend_port}" \
      nohup ./node_modules/.bin/vite > "$FRONTEND_LOG_FILE" 2>&1 &
      echo $! > "$FRONTEND_PID_FILE"
    )

    local pid
    pid="$(cat "$FRONTEND_PID_FILE")"

    # Wait for explicit success/failure markers instead of relying only on PID.
    local startup_deadline=20
    local tick=0
    local ready=0
    while (( tick < startup_deadline )); do
      # Vite prints colored output by default; strip ANSI escape codes
      # before matching readiness/failure markers.
      local plain_log
      plain_log="$(sed -E $'s/\x1B\[[0-9;]*[[:alpha:]]//g' "$FRONTEND_LOG_FILE" 2>/dev/null || true)"

      if grep -Eqi "Local:[[:space:]]+http://localhost:[0-9]+/" <<< "$plain_log"; then
        ready=1
        break
      fi

      if grep -qi "Port ${frontend_port} is already in use" <<< "$plain_log"; then
        break
      fi

      if grep -qi "error when starting dev server" <<< "$plain_log"; then
        break
      fi

      sleep 1
      tick=$((tick + 1))
    done

    if (( ready == 1 )); then
      local detected_port
      detected_port="$(sed -E $'s/\x1B\[[0-9;]*[[:alpha:]]//g' "$FRONTEND_LOG_FILE" 2>/dev/null | grep -Eo 'http://localhost:[0-9]+/' | tail -1 | sed -E 's#http://localhost:([0-9]+)/#\1#')"
      if [[ -n "$detected_port" ]]; then
        frontend_port="$detected_port"
      fi
      FRONTEND_PORT_RESOLVED="$frontend_port"
      return
    fi

    # Cleanup failed process before retrying.
    if [[ -n "$pid" ]] && kill -0 "$pid" >/dev/null 2>&1; then
      kill "$pid" >/dev/null 2>&1 || true
    fi

    if sed -E $'s/\x1B\[[0-9;]*[[:alpha:]]//g' "$FRONTEND_LOG_FILE" 2>/dev/null | grep -qi "Port ${frontend_port} is already in use"; then
      frontend_port=$((frontend_port + 1))
      attempt=$((attempt + 1))
      continue
    fi

    die "Frontend failed to start. See $FRONTEND_LOG_FILE"
  done

  die "Frontend failed to find a free port after ${max_attempts} attempts"
}

stop_frontend() {
  if [[ ! -f "$FRONTEND_PID_FILE" ]]; then
    log "No tracked frontend process"
    return
  fi

  local pid
  pid="$(cat "$FRONTEND_PID_FILE")"
  if [[ -n "$pid" ]] && kill -0 "$pid" >/dev/null 2>&1; then
    log "Stopping frontend process ${pid}"
    kill "$pid" >/dev/null 2>&1 || true
  fi

  # Fallback cleanup for stale Vite processes that can remain after parent exits.
  if command -v pkill >/dev/null 2>&1; then
    pkill -f "node.*vite.*$ROOT_DIR" >/dev/null 2>&1 || true
    pkill -f "vite.*$ROOT_DIR" >/dev/null 2>&1 || true
  fi

  rm -f "$FRONTEND_PID_FILE"
}

do_up() {
  ensure_runtime_dir
  check_prerequisites
  load_env_file
  stop_frontend
  ensure_venv
  ensure_python_deps
  ensure_node_deps

  local backend_port frontend_port
  backend_port="$(find_free_port 5000 5099)"
  frontend_port="$(find_free_port 5173 5273)"

  write_runtime_compose_override "$backend_port"
  compose_up "$backend_port"
  ensure_ollama_embedding_model
  start_frontend "$backend_port" "$frontend_port"
  frontend_port="$FRONTEND_PORT_RESOLVED"
  if [[ -z "$frontend_port" ]]; then
    die "Frontend resolved port is empty after startup"
  fi
  save_state "$backend_port" "$frontend_port"

  log "Stack is up"
  log "UI URL      : http://localhost:${backend_port}"
  log "Vite assets : http://localhost:${frontend_port}/static/"
  log "Ports file  : .runtime/ports.env"
  log "Frontend log: .runtime/frontend.log"
  log "Service logs: ${COMPOSE_CMD[*]} -f docker-compose.yml -f .runtime/docker-compose.runtime.yml logs -f"
  log "App logs    : ${COMPOSE_CMD[*]} -f docker-compose.yml -f .runtime/docker-compose.runtime.yml logs -f local-deep-research"
}

do_down() {
  ensure_runtime_dir
  detect_compose_cmd
  load_env_file
  load_state || true

  stop_frontend
  compose_down 0
  log "Stack is down"
}

do_clean() {
  ensure_runtime_dir
  detect_compose_cmd
  load_env_file

  stop_frontend
  compose_down 1

  log "Removing runtime artifacts"
  rm -rf "$RUNTIME_DIR"
  rm -rf "$ROOT_DIR/.venv"
  rm -rf "$ROOT_DIR/node_modules"
  rm -f "$PDM_PYTHON_FILE"

  log "Clean complete"
}

main() {
  if [[ $# -ne 1 ]]; then
    usage
    exit 1
  fi

  case "$1" in
    --up)
      do_up
      ;;
    --down)
      do_down
      ;;
    --clean)
      do_clean
      ;;
    -h|--help)
      usage
      ;;
    *)
      usage
      exit 1
      ;;
  esac
}

main "$@"