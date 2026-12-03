# Secure Local LLM Platform (Python POC)

A local, Python-based model-serving platform that can replace the **Ollama runtime layer** while continuing to use an approved open-weight GGUF model. It is designed for a controlled infrastructure-AI POC and exposes both:

- OpenAI-compatible endpoints for Open WebUI (recommended)
- A small Ollama-compatible endpoint set for migration and command-line clients

This project **does not train a foundation model** and **does not download a model at runtime**. Security must approve and place the model file locally.

## What is included

- FastAPI gateway
- Direct local GGUF inference through `llama-cpp-python`
- Bearer/API-key authentication on model and generation endpoints
- Local model allowlist and startup SHA-256 verification
- Path traversal prevention for model files
- Prompt-size and output-token limits
- Per-key single-process rate limiting
- Request timeout
- Metadata-only JSON audit events; prompt and response bodies are not logged
- OpenAI `/v1/models`, `/v1/chat/completions`, `/v1/completions`
- Ollama-style `/api/tags`, `/api/generate`, `/api/chat`, `/api/version`
- Docker and hardened systemd examples
- Offline deterministic mock backend and automated tests

## Architecture

```text
Higher-management / infrastructure user
                 |
          Open WebUI (SSO/RBAC in production)
                 |
       OpenAI-compatible API + API key
                 |
      +-----------------------------+
      | Secure Python/FastAPI layer |
      | auth, limits, policy, audit |
      +-----------------------------+
                 |
         llama-cpp-python engine
                 |
      approved, hash-pinned GGUF model
                 |
            CPU or GPU
```

AAP/MCP and server access are deliberately **not** part of this first inference-only POC. A later tool layer should call AAP—not SSH directly—and must add RBAC, read-only job templates, approvals, and tool-result filtering.

## Important scope distinction

You are replacing this:

```text
Open WebUI -> Ollama -> Llama/Qwen model
```

with this:

```text
Open WebUI -> this Python API -> llama.cpp engine -> Llama/Qwen GGUF model
```

The model is still an approved open-weight model. Building a competitive model from scratch would be a separate data-science and GPU-training program.

## Prerequisites

- Ubuntu server with Docker Engine and Compose plugin, or Python 3.11+
- An approved GGUF instruct/chat model stored on local or internal storage
- Enough memory for the selected quantized model plus context and application overhead
- Existing Open WebUI container if you want a browser UI

For a small CPU POC with about 8 GiB RAM, start with a small 1B-3B **quantized** instruct model and a 4K context. Benchmark quality and latency before expanding. Do not select a model based only on parameter count; review license, provenance, security approval, language quality, and infrastructure-domain evaluation results.

## Fastest validation: mock backend

The mock backend proves authentication, API compatibility, Docker networking, and Open WebUI configuration without a model.

```bash
cd secure-local-llm-platform
cp .env.example .env
mkdir -p models secrets
openssl rand -hex 32 > secrets/api_key.txt
chmod 600 secrets/api_key.txt

docker compose -f docker-compose.yml -f docker-compose.mock.yml up --build -d
export API_KEY="$(cat secrets/api_key.txt)"
./scripts/smoke_test.sh
```

The expected assistant text starts with `Local mock response:`. Stop it with:

```bash
docker compose down
```

## Run with a real local model

### 1. Place the approved model

Do this through your approved internal software/model supply-chain process. Do not add model-download code to the runtime.

```bash
mkdir -p models secrets
cp /approved/internal/location/model.gguf models/approved-model.gguf
chmod 0444 models/approved-model.gguf
```

### 2. Pin the model hash

```bash
python3 scripts/hash_model.py models/approved-model.gguf
```

Copy the 64-character output into `config/models.yaml` under `sha256`. The container refuses to start if the file is missing, outside `/models`, or has a different hash.

Example:

```yaml
models:
  - id: infrastructure-assistant
    path: approved-model.gguf
    sha256: 0123456789abcdef...replace_with_the_full_64_character_hash...
    context_length: 4096
    gpu_layers: 0
```

`gpu_layers: 0` is CPU-only. GPU settings and the `llama-cpp-python` build must be reviewed for the actual NVIDIA/AMD platform.

### 3. Create the service secret

```bash
cp .env.example .env
openssl rand -hex 32 > secrets/api_key.txt
chmod 600 secrets/api_key.txt
```

Never commit this file. Rotate it after accidental exposure.

### 4. Build and start

```bash
docker compose up --build -d
docker compose logs -f secure-local-llm
```

The API is published only on `127.0.0.1:8000` by default. Do **not** change it to `0.0.0.0` on an untrusted network. Use an authenticated TLS reverse proxy for any non-local access.

### 5. Test

```bash
export API_KEY="$(cat secrets/api_key.txt)"
./scripts/smoke_test.sh
```

Direct OpenAI-compatible request:

```bash
curl --fail http://127.0.0.1:8000/v1/chat/completions \
  -H "Authorization: Bearer $API_KEY" \
  -H 'Content-Type: application/json' \
  -d '{
    "model":"infrastructure-assistant",
    "messages":[{"role":"user","content":"Say hello in one sentence."}],
    "stream":false,
    "max_tokens":100
  }'
```

Ollama-style request:

```bash
curl --fail http://127.0.0.1:8000/api/generate \
  -H "Authorization: Bearer $API_KEY" \
  -H 'Content-Type: application/json' \
  -d '{
    "model":"infrastructure-assistant",
    "prompt":"Say hello in one sentence.",
    "stream":false
  }'
```

## Connect your existing Open WebUI

Use Open WebUI's **OpenAI-compatible connection**, because it supports a base URL and API key cleanly.

1. Ensure this service is running; Compose creates the `local-ai` Docker network.
2. Connect the existing Open WebUI container to that network:

   ```bash
   docker network connect local-ai open-webui 2>/dev/null || true
   ```

3. In Open WebUI administrator settings, add an OpenAI-compatible connection:

   ```text
   Base URL: http://secure-local-llm:8000/v1
   API key:  contents of secrets/api_key.txt
   ```

4. Refresh the model list and select `infrastructure-assistant`.
5. Keep the existing Ollama connection during side-by-side validation. Remove or stop it only after acceptance testing.

Do not expose port 8000 publicly just to make the containers communicate. Use the Docker network name.

## Endpoint mapping

| Purpose | Endpoint | Authentication |
|---|---|---|
| Liveness | `GET /health/live` | Optional by default; contains no model details |
| Readiness | `GET /health/ready` | Required |
| List models | `GET /v1/models` | Required |
| Chat | `POST /v1/chat/completions` | Required |
| Text completion | `POST /v1/completions` | Required |
| Ollama-style tags | `GET /api/tags` | Required |
| Ollama-style generation | `POST /api/generate` | Required |
| Ollama-style chat | `POST /api/chat` | Required |

API documentation endpoints are disabled so the service does not advertise its schema on the network.

## Security defaults

- Fails closed when no 32+ character API key is configured
- Rejects unknown models
- Only loads files inside `MODEL_ROOT`
- Verifies each model's SHA-256 before serving
- Runs as non-root in a read-only container with all Linux capabilities dropped
- Binds the host port to loopback
- Does not log prompt or response text
- Does not include remote download, arbitrary URL retrieval, shell execution, AAP, SSH, MCP, RAG, or file upload
- Uses one worker because one in-process model can consume significant memory

See [SECURITY.md](SECURITY.md) before any production pilot.

## Local development and tests

```bash
python3 -m venv .venv
. .venv/bin/activate
pip install -r requirements-dev.txt
pytest -q
python3 -m compileall -q app tests scripts
```

To run outside Docker with the mock backend:

```bash
export API_KEY="$(openssl rand -hex 32)"
export BACKEND=mock
export MODEL_MANIFEST="$PWD/config/models.mock.yaml"
export MODEL_ROOT="$PWD/models"
export REQUIRE_MODEL_SHA256=false
uvicorn app.main:app --host 127.0.0.1 --port 8000
```

For a native real-model install, install `requirements-llama-cpp.txt`, use the sample systemd unit, and keep the API on loopback behind a reverse proxy.

## Current POC limitations

- API keys, not enterprise OIDC/SSO
- In-memory rate limiting; one replica only
- One-process inference and no distributed scheduling
- Responses are generated first and then emitted in stream-compatible chunks; this is not true token-by-token streaming
- No RAG, vector database, file upload, AAP, MCP, tools, or server credentials
- No GPU-specific image is supplied; build and benchmark one for the approved hardware
- No automatic model download, update, rollback, or vulnerability/license workflow
- Open WebUI account security remains a separate responsibility

These limitations are intentional. They keep the first POC small and safe.

## Recommended acceptance gates

1. **Offline/API gate:** all tests pass; API rejects missing keys and unapproved models.
2. **Model gate:** Security/Legal approve license and provenance; SHA-256 is pinned.
3. **Network gate:** only Open WebUI/reverse proxy can reach the API; no public model port.
4. **Data gate:** representative prompts are classified; prompt bodies are absent from logs.
5. **Quality gate:** evaluate 50-100 approved infrastructure questions for correctness, refusal behavior, latency, and hallucination.
6. **Leadership POC:** 5-10 users; inference only; no server actions.
7. **AAP read-only gate:** separately design MCP/AAP permissions, allowlisted templates, approvals, and audit correlation before touching the 80 Linux servers.

## Leadership summary

> We are not building a foundation model. We are building an internally controlled Python AI-serving and governance layer that runs a security-approved local model. The POC keeps data processing local, disables cloud/model downloads at runtime, verifies the exact model binary, authenticates every inference call, and records metadata without logging prompts. Server access is excluded from phase one and would later occur only through governed AAP workflows.
