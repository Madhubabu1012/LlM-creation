# syntax=docker/dockerfile:1.7
FROM python:3.12-slim AS builder
ARG INSTALL_LLAMA_CPP=1
ARG CMAKE_ARGS="-DGGML_NATIVE=OFF"
ENV PIP_DISABLE_PIP_VERSION_CHECK=1 PIP_NO_CACHE_DIR=1
RUN apt-get update && apt-get install -y --no-install-recommends build-essential cmake ninja-build \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /build
COPY requirements.txt requirements-llama-cpp.txt ./
RUN python -m venv /venv \
    && /venv/bin/pip install --upgrade pip \
    && if [ "$INSTALL_LLAMA_CPP" = "1" ]; then \
         CMAKE_ARGS="$CMAKE_ARGS" /venv/bin/pip install -r requirements-llama-cpp.txt; \
       else \
         /venv/bin/pip install -r requirements.txt; \
       fi

FROM python:3.12-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PATH="/venv/bin:$PATH"
RUN groupadd --gid 10001 llm && useradd --uid 10001 --gid llm --no-create-home --shell /usr/sbin/nologin llm
COPY --from=builder /venv /venv
WORKDIR /srv/app
COPY --chown=10001:10001 app ./app
USER 10001:10001
EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health/live', timeout=3).read()"
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--workers", "1", "--proxy-headers", "--forwarded-allow-ips", "127.0.0.1"]
