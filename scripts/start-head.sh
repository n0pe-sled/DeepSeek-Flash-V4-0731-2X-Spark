#!/usr/bin/env bash
set -euo pipefail

export NODE_RANK=0
export HEADLESS=
exec /workspace/cluster/start-vllm-node.sh

