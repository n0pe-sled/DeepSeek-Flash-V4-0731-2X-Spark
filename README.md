# DeepSeek V4 Flash 0731 + DSpark on two DGX Sparks

Two-node Docker/vLLM deployment for the official
`deepseek-ai/DeepSeek-V4-Flash-0731` checkpoint. It uses one GB10 per node,
tensor parallelism 2, FP8 KV cache, and the checkpoint's built-in DSpark
speculative decoder.

The checked-in defaults match this fabric:

- Spark 1 / head: `192.168.100.10`
- Spark 2 / worker: `192.168.100.11`
- Ethernet interface: `enp1s0f1np1`
- RoCE HCAs: `rocep1s0f1,roceP2p1s0f1`

NCCL's InfiniBand/RoCE transport is explicitly enabled. `NCCL_DEBUG=INFO` is
enabled for initial verification; successful RDMA selection appears as
`NET/IB` in the container logs rather than `NET/Socket`.

## Configure both nodes

Clone this repo at the same path on both machines. Then create the ignored,
node-specific environment files:

```bash
# Spark 1
cp .env.head.example .env.head

# Spark 2
cp .env.worker.example .env.worker
```

Review the addresses and interface names before starting. The model is public;
if Hugging Face rate-limits either node, add the same read-only `HF_TOKEN` to
both local environment files. Never commit those files.

Pull the pinned container image on both nodes:

```bash
docker compose --env-file .env.head --profile head pull   # Spark 1
docker compose --env-file .env.worker --profile worker pull # Spark 2
```

The default `MODEL_ID` downloads from Hugging Face. To reuse an existing local
snapshot, set `MODEL_ID` in each ignored environment file to the corresponding
path inside `/root/.cache/huggingface`.

## Cluster controller

Passwordless SSH from the head to `192.168.100.11` is required. Run the
controller on the head node:

```bash
./scripts/cluster.sh up
./scripts/cluster.sh status
./scripts/cluster.sh restart
./scripts/cluster.sh down
```

Override connection or startup settings when necessary:

```bash
WORKER_SSH_USER=ubuntu WORKER_HOST=192.168.100.11 ./scripts/cluster.sh status
START_TIMEOUT=1200 ./scripts/cluster.sh up
```

The project must exist at the same path on both nodes unless
`REMOTE_PROJECT_DIR` is set.

## Manual start

Start the head first on Spark 1:

```bash
docker compose --env-file .env.head --profile head up -d head
docker compose --env-file .env.head logs -f head
```

Then start the worker on Spark 2:

```bash
docker compose --env-file .env.worker --profile worker up -d worker
docker compose --env-file .env.worker logs -f worker
```

The first run downloads the checkpoint and compiles Spark-specific kernels.
Follow the head logs until vLLM reports `Application startup complete`.

## Verify

On Spark 1:

```bash
docker exec deepseek-v4-flash-0731-head ray status
curl http://localhost:8000/health
curl http://localhost:8000/v1/models
```

Example request:

```bash
curl http://localhost:8000/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{
    "model": "deepseek-v4-flash-0731",
    "messages": [{"role": "user", "content": "Write a short Python hello-world."}],
    "chat_template_kwargs": {"thinking": false},
    "max_tokens": 256,
    "temperature": 1.0,
    "top_p": 0.95
  }'
```

Model and compiler caches remain under the ignored `cache/` directory. The
working defaults are a 1,048,576-token context cap, GPU memory utilization
`0.78`, twelve sequences, and three speculative tokens.

