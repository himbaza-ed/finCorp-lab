FROM public.ecr.aws/docker/library/python:3.12-alpine

RUN addgroup -S app && adduser -S -G app app

WORKDIR /app

COPY requirements.txt .

# In the pipeline, pip's index URL (CodeArtifact, with a short-lived token) is
# passed as a BuildKit secret so it never lands in an image layer. Local builds
# without the secret fall back to the public PyPI index.
RUN --mount=type=secret,id=pip_index_url \
    if [ -f /run/secrets/pip_index_url ]; then \
      export PIP_INDEX_URL="$(cat /run/secrets/pip_index_url)"; \
    fi; \
    pip install --no-cache-dir --disable-pip-version-check -r requirements.txt

COPY app.py .

USER app

EXPOSE 8080

CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "2", "app:app"]
