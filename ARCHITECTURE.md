# Architecture and Extension Plan

## Runtime flow

```text
Open WebUI
   |  Authorization: Bearer <workload key>
   v
FastAPI
   |-- authenticate and rate-limit
   |-- validate schema and prompt size
   |-- resolve allowlisted model ID
   |-- add policy system message
   |-- enforce timeout and max output
   v
llama-cpp-python
   |-- load hash-verified local GGUF
   |-- serialize generation per model
   v
CPU/GPU
```

The API returns OpenAI-compatible JSON/SSE or Ollama-compatible JSON/NDJSON. In this POC, stream-compatible responses are buffered rather than token-native.

## Component decisions

| Component | Choice | Reason |
|---|---|---|
| API | FastAPI/Pydantic | Typed validation and simple compatibility routes |
| Inference | llama-cpp-python | Direct local GGUF model without Ollama |
| Model registry | YAML + SHA-256 | Explicit allowlist, repeatable deployment, no runtime downloads |
| Authentication | API key | Small POC; easy Open WebUI integration |
| Audit | JSON metadata | Traceability without storing prompt text |
| UI | Existing Open WebUI | Avoid building another UI during runtime validation |
| Tool execution | None | Keeps phase one inference-only and prevents server access |

## Why the Python layer is valuable

The inference engine should remain a proven library. Organization-specific value belongs in the gateway:

- identity and role mapping;
- prompt/data classification;
- model routing and approved model lifecycle;
- audit correlation;
- RAG authorization filters;
- AAP/MCP tool allowlists;
- approval workflows;
- input/output redaction;
- policy and evaluation telemetry.

## Migration from Ollama

1. Keep the working Ollama/Open WebUI POC unchanged.
2. Run this service on port 8000 with the mock backend.
3. Add an OpenAI-compatible Open WebUI connection and validate networking/auth.
4. Add the approved GGUF, pin its hash, and run side-by-side tests.
5. Compare response quality, latency, memory, concurrency, failure recovery, logs, and upgrade procedure.
6. Make the Python endpoint the pilot default only after acceptance.
7. Bind Ollama to loopback or stop it only after rollback is documented.

## Phase roadmap

### Phase 1 — inference-only POC

- 5-10 users
- no documents, tools, credentials, or server connections
- API key, one model, one host
- model and security evaluation

### Phase 2 — enterprise gateway

- corporate SSO and group RBAC
- TLS/mTLS and network segmentation
- centralized audit/SIEM
- approved internal model registry and signed release process
- true token streaming and production inference engine if concurrency requires it

### Phase 3 — read-only Linux assistant

```text
Python policy/agent layer -> approved MCP client -> AAP -> 5 test Linux servers
```

Only typed, allowlisted read-only AAP templates. No raw shell tool and no direct SSH from the model service.

### Phase 4 — controlled scale-out

- staged expansion from 5 to 20 to 80 SUSE/RHEL servers;
- human approval for all changes;
- separate execution identities and least privilege;
- canary hosts, rollback, change windows, and kill switch;
- SLOs, capacity planning, disaster recovery, and ownership model.

## Backend extension

Implement the `InferenceBackend` protocol in `app/backends/base.py` to add a reviewed inference engine. The FastAPI security and compatibility layers can remain stable. A higher-throughput GPU deployment may place a dedicated inference server behind the gateway, but it must be isolated, authenticated at the gateway, and prevented from bypassing policy controls.
