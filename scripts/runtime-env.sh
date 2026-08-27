#!/usr/bin/env bash

export PATH="/opt/env/bin:/opt/env/nvvm/bin:/opt/env/targets/sbsa-linux/nvvm/bin:${PATH}"
export CUDA_HOME=/opt/env/targets/sbsa-linux
export CUDA_PATH=/opt/env/targets/sbsa-linux
export CUDAToolkit_ROOT=/opt/env/targets/sbsa-linux
export LD_LIBRARY_PATH="/opt/env/lib:/opt/env/targets/sbsa-linux/lib:${LD_LIBRARY_PATH:-}"

