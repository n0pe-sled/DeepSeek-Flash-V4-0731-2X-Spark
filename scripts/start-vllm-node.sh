#!/usr/bin/env bash
set -euo pipefail

source /workspace/cluster/runtime-env.sh
/workspace/cluster/apply-dspark-overlay.sh

node_args=(
  --nnodes 2
  --node-rank "${NODE_RANK:?NODE_RANK must be 0 or 1}"
  --master-addr "${HEAD_IP}"
  --master-port 25000
)
if [[ -n "${HEADLESS:-}" ]]; then
  node_args+=(--headless)
fi

exec /opt/env/bin/vllm serve "${MODEL_ID}" \
  --served-model-name "${SERVED_MODEL_NAME:-deepseek-v4-flash-0731}" \
  --host 0.0.0.0 --port 8000 \
  --tensor-parallel-size 2 \
  --pipeline-parallel-size 1 \
  --distributed-executor-backend mp \
  --trust-remote-code \
  --kv-cache-dtype fp8 \
  --block-size 256 \
  --max-model-len "${MAX_MODEL_LEN:-1048576}" \
  --gpu-memory-utilization "${GPU_MEMORY_UTILIZATION:-0.78}" \
  --max-num-seqs "${MAX_NUM_SEQS:-12}" \
  --max-num-batched-tokens "${MAX_NUM_BATCHED_TOKENS:-8192}" \
  --enable-prefix-caching \
  --async-scheduling \
  --enable-chunked-prefill \
  --long-prefill-token-threshold 1024 \
  --max-num-partial-prefills 1 \
  --speculative-config "{\"method\":\"dspark\",\"num_speculative_tokens\":${NUM_SPECULATIVE_TOKENS:-3},\"draft_sample_method\":\"probabilistic\"}" \
  --tokenizer-mode deepseek_v4 \
  --tool-call-parser deepseek_v4 \
  --enable-auto-tool-choice \
  --reasoning-parser deepseek_v4 \
  --reasoning-config '{"reasoning_parser":"deepseek_v4","reasoning_start_str":"<think>","reasoning_end_str":"</think>"}' \
  --default-chat-template-kwargs '{"thinking":false}' \
  --generation-config vllm \
  --enable-flashinfer-autotune \
  "${node_args[@]}"

