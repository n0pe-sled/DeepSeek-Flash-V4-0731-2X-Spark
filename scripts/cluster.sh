#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"

WORKER_HOST="${WORKER_HOST:-192.168.100.11}"
WORKER_SSH_USER="${WORKER_SSH_USER:-}"
REMOTE_PROJECT_DIR="${REMOTE_PROJECT_DIR:-${PROJECT_DIR}}"
START_TIMEOUT="${START_TIMEOUT:-900}"
POLL_INTERVAL="${POLL_INTERVAL:-10}"

if [[ -n "${WORKER_SSH_USER}" ]]; then
  WORKER_TARGET="${WORKER_SSH_USER}@${WORKER_HOST}"
else
  WORKER_TARGET="${WORKER_HOST}"
fi

SSH_OPTIONS=(
  -o BatchMode=yes
  -o ConnectTimeout=10
  -o ServerAliveInterval=15
  -o ServerAliveCountMax=3
)

printf -v REMOTE_PROJECT_DIR_Q '%q' "${REMOTE_PROJECT_DIR}"

usage() {
  cat <<EOF
Usage: $(basename "$0") {up|down|restart|status}

Environment overrides:
  WORKER_HOST          Worker address (default: 192.168.100.11)
  WORKER_SSH_USER      Optional SSH username
  REMOTE_PROJECT_DIR   Project path on worker (default: same as head)
  START_TIMEOUT        Seconds to wait for the API (default: 900)
  POLL_INTERVAL        Health-check interval in seconds (default: 10)
EOF
}

worker_exec() {
  local command="$1"
  ssh "${SSH_OPTIONS[@]}" "${WORKER_TARGET}" "cd ${REMOTE_PROJECT_DIR_Q} && ${command}"
}

validate() {
  (
    cd "${PROJECT_DIR}"
    docker compose --env-file .env.head --profile head config --quiet
  )
  worker_exec "docker compose --env-file .env.worker --profile worker config --quiet"
}

container_state() {
  docker inspect --format '{{.State.Status}} (restarts={{.RestartCount}})' "$1" 2>/dev/null || printf 'missing'
}

worker_container_state() {
  worker_exec "docker inspect --format '{{.State.Status}} (restarts={{.RestartCount}})' deepseek-v4-flash-0731-worker 2>/dev/null || printf missing" 2>/dev/null || printf 'unreachable'
}

status() {
  local head_state worker_state api_state
  head_state="$(container_state deepseek-v4-flash-0731-head)"
  worker_state="$(worker_container_state)"

  if curl -fsS --max-time 3 http://127.0.0.1:8000/health >/dev/null 2>&1; then
    api_state="healthy"
  else
    api_state="not ready"
  fi

  printf 'Head:   %s\n' "${head_state}"
  printf 'Worker: %s\n' "${worker_state}"
  printf 'API:    %s (http://127.0.0.1:8000)\n' "${api_state}"

  [[ "${head_state}" == running* &&
     "${worker_state}" == running* &&
     "${api_state}" == healthy ]]
}

wait_until_ready() {
  local started_at now elapsed head_state worker_state
  started_at="$(date +%s)"

  while true; do
    head_state="$(container_state deepseek-v4-flash-0731-head)"
    worker_state="$(worker_container_state)"

    if [[ "${head_state}" != running* || "${worker_state}" != running* ]]; then
      printf 'A container stopped during startup.\n' >&2
      status || true
      return 1
    fi

    if curl -fsS --max-time 3 http://127.0.0.1:8000/health >/dev/null 2>&1; then
      printf 'Cluster is ready.\n'
      status
      return 0
    fi

    now="$(date +%s)"
    elapsed=$((now - started_at))
    if (( elapsed >= START_TIMEOUT )); then
      printf 'Timed out after %ss waiting for the API.\n' "${START_TIMEOUT}" >&2
      docker logs --tail 100 deepseek-v4-flash-0731-head >&2 || true
      return 1
    fi

    printf 'Waiting for vLLM... %ss elapsed\n' "${elapsed}"
    sleep "${POLL_INTERVAL}"
  done
}

up() {
  validate

  printf 'Starting worker on %s...\n' "${WORKER_TARGET}"
  if ! worker_exec "docker compose --env-file .env.worker --profile worker up -d worker"; then
    printf 'Worker failed to start.\n' >&2
    return 1
  fi

  printf 'Starting head on this node...\n'
  if ! (
    cd "${PROJECT_DIR}"
    docker compose --env-file .env.head --profile head up -d head
  ); then
    printf 'Head failed to start; stopping the worker again.\n' >&2
    worker_exec "docker compose --env-file .env.worker --profile worker down" || true
    return 1
  fi

  wait_until_ready
}

down() {
  local worker_rc=0 head_rc=0

  printf 'Stopping worker on %s...\n' "${WORKER_TARGET}"
  worker_exec "docker compose --env-file .env.worker --profile worker down" ||
    worker_rc=$?

  printf 'Stopping head on this node...\n'
  (
    cd "${PROJECT_DIR}"
    docker compose --env-file .env.head --profile head down
  ) || head_rc=$?

  if (( worker_rc != 0 || head_rc != 0 )); then
    printf 'Shutdown completed with errors (worker=%s, head=%s).\n' "${worker_rc}" "${head_rc}" >&2
    return 1
  fi

  printf 'Cluster is stopped.\n'
}

main() {
  case "${1:-}" in
    up) up ;;
    down) down ;;
    restart)
      down
      up
      ;;
    status) status ;;
    -h|--help|help) usage ;;
    *)
      usage >&2
      return 2
      ;;
  esac
}

main "$@"

