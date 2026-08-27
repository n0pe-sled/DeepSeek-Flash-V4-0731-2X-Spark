#!/usr/bin/env bash
set -euo pipefail

VLLM_ROOT=/opt/env/lib/python3.12/site-packages/vllm
OVERLAY_SRC=/tmp/dspark-overlay-src
OVERLAY_ARCHIVE=/tmp/dspark-overlay.tar.gz
OVERLAY_COMMIT=d728faee9f5a8d5ebafe7bc44bca6c5d8d0d192f
OVERLAY_MARKER="${VLLM_ROOT}/.sparkrun-dspark-overlay-${OVERLAY_COMMIT}"

if [[ ! -x /usr/bin/kill && ! -x /bin/kill && ! -x /usr/local/bin/kill ]]; then
  printf '#!/bin/bash\nbuiltin kill "$@"\n' > /usr/local/bin/kill
  chmod +x /usr/local/bin/kill
  echo '[dspark-overlay] installed kill shim'
fi

if [[ -e "${OVERLAY_MARKER}" ]]; then
  echo "[dspark-overlay] ${OVERLAY_COMMIT} already applied"
  exit 0
fi

echo "[dspark-overlay] fetching pinned overlay ${OVERLAY_COMMIT}"
rm -rf "${OVERLAY_SRC}" "${OVERLAY_ARCHIVE}"
mkdir -p "${OVERLAY_SRC}"
/opt/env/bin/python -c 'import sys, urllib.request; urllib.request.urlretrieve(sys.argv[1], sys.argv[2])' \
  "https://codeload.github.com/tonyd2wild/DeepSeek-v4-Flash-0731-DSpark-1M-NVFP4-KV-2x-DGX-Spark/tar.gz/${OVERLAY_COMMIT}" \
  "${OVERLAY_ARCHIVE}"
tar -xzf "${OVERLAY_ARCHIVE}" -C "${OVERLAY_SRC}" --strip-components=1

echo '[dspark-overlay] applying base overlay and NVFP4 stages'
cp -a "${OVERLAY_SRC}/recipe/overlay/vllm/." "${VLLM_ROOT}/"
for stage in a b c; do
  sed -n "/<<'PY'/,/^PY$/p" "${OVERLAY_SRC}/recipe/nvfp4/Dockerfile.stage-${stage}" \
    | sed '1d;$d' \
    | /opt/env/bin/python -
done

# The benchmark intentionally omits apply-nonuniform-guard.py: its proposer
# already handles non-uniform batches and stacking the guard rejects all drafts.
grep -q 'is_prefill_chunk' "${VLLM_ROOT}/v1/core/sched/scheduler.py" \
  || { echo '[dspark-overlay] FATAL: cold-prefill patch missing' >&2; exit 1; }
grep -q 'shared_experts.gate_up_proj' "${VLLM_ROOT}/v1/spec_decode/dspark.py" \
  || { echo '[dspark-overlay] FATAL: shared-expert loader patch missing' >&2; exit 1; }

find "${VLLM_ROOT}" -name __pycache__ -type d -prune -exec rm -rf {} + || true
/opt/env/bin/python -m py_compile \
  "${VLLM_ROOT}/envs.py" \
  "${VLLM_ROOT}/v1/core/sched/scheduler.py" \
  "${VLLM_ROOT}/v1/spec_decode/dspark.py" \
  "${VLLM_ROOT}/v1/spec_decode/dspark_proposer.py"
touch "${OVERLAY_MARKER}"
echo "[dspark-overlay] applied ${OVERLAY_COMMIT}"

