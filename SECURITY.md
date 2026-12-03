# Security Review Guide

This is a secure-by-default POC, not a production security certification.

## Trust boundaries

1. User browser to Open WebUI
2. Open WebUI to the Python model API
3. Python API to the local inference engine/model file
4. Future tool layer to AAP/MCP (not implemented)

The model must never receive credentials, private keys, API tokens, or unrestricted command output.

## Implemented controls

| Risk | Control in this project |
|---|---|
| Unauthenticated model use | Bearer or `X-API-Key`; startup fails without a strong configured key |
| Rogue model | Manifest allowlist and SHA-256 verification |
| Path traversal | Resolved model path must remain under `MODEL_ROOT` |
| Denial of service | Prompt/output limits, request timeout, per-key request limit, container CPU/RAM/PID limits |
| Sensitive logs | Audit metadata only; prompt and response bodies omitted |
| Excess container privilege | Non-root, read-only filesystem, capability drop, `no-new-privileges` |
| Accidental network exposure | Host port bound to `127.0.0.1` |
| Hidden remote retrieval | No model downloader, URL loader, web tool, shell tool, or telemetry code |
| Model claiming actions | Mandatory policy prompt says not to claim system access |

## Required before a production pilot

- Put Open WebUI and the API behind corporate TLS and enterprise SSO/OIDC.
- Replace shared API keys with short-lived workload identity or mTLS where supported.
- Apply network ACLs so only the reverse proxy/Open WebUI can call the API.
- Enforce outbound-deny egress rules at the host/firewall level and document exceptions.
- Send audit records to the approved SIEM over an authenticated channel.
- Add retention, access control, integrity, time synchronization, and incident-response procedures.
- Scan the container image, Python dependencies, base image, and model artifact.
- Document model license, provenance, acceptable-use scope, evaluation, and rollback owner.
- Add an HA/shared rate-limit design before multiple replicas.
- Perform threat modeling, penetration testing, abuse testing, and model red-team evaluation.

## Model supply chain

Treat a model binary like executable software.

1. Acquire it only through an approved internal process.
2. Record original source, version/revision, license, approver, and acquisition date.
3. Malware-scan and evaluate it in a quarantined environment.
4. Compute SHA-256 and pin it in `models.yaml`.
5. Copy it to read-only runtime storage.
6. Do not overwrite a model in place. Add a new ID/hash, evaluate, canary, then retire the old ID.
7. Preserve the previous artifact for rollback according to policy.

## Secrets

- Do not store real keys in `.env`, Git, chat, images, or tickets.
- The Compose deployment reads a Docker secret file.
- Use separate credentials for each calling workload to improve audit attribution.
- Rotate keys on staff changes and immediately after suspected disclosure.
- Model prompts must not contain service credentials or SSH private keys.

## Prompt and response data

The audit event records request ID, key ID, model ID, endpoint, lengths/counts, status, and duration. It intentionally excludes prompt and response bodies. Confirm that reverse proxy and Open WebUI logging also meet this rule; this application cannot control their logs.

If the organization needs prompt retention for investigations, implement it only after classification, encryption, access-control, retention, legal/privacy review, and user notice.

## AAP/MCP phase

Do not give the model SSH access. A future tool layer should:

- expose only allowlisted AAP job templates;
- begin with inventory and read-only diagnostics on five test servers;
- map the human identity through every hop;
- validate typed parameters and reject free-form shell commands;
- require approval for change/destructive templates;
- redact secrets and excessive logs before model ingestion;
- enforce timeouts and output-size limits;
- correlate AI request ID, approval ID, AAP job ID, target hosts, and final status;
- keep an emergency kill switch independent of the model.

The LLM should propose and summarize; AAP and policy code should decide what is executable.

## Known residual risks

- A valid key can consume compute and submit sensitive content.
- In-memory rate limiting resets on restart and is not shared across replicas.
- Local models can hallucinate, follow malicious text, or produce unsafe advice.
- System prompts are controls for behavior, not a security boundary.
- `llama-cpp-python` and GGUF parsers process complex inputs and require patching/scanning.
- Buffered streaming increases time to first visible token.
- Open WebUI introduces its own accounts, plugins, logging, file handling, and upgrade risks.
