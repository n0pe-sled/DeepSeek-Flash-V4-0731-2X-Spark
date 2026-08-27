#!/usr/bin/env bash
set -euo pipefail

export NODE_RANK=1
export HEADLESS=1
exec /workspace/cluster/start-vllm-node.sh

