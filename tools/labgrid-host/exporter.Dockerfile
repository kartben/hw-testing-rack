# labgrid-exporter with ser2net, for the host that attaches the rack's boards (docs/ci.md, labgrid).
#   docker build -t rack-labgrid-exporter -f exporter.Dockerfile .
FROM python:3.12-slim
RUN apt-get update && apt-get install -y --no-install-recommends ser2net && rm -rf /var/lib/apt/lists/*
RUN pip install --no-cache-dir labgrid==26.0.1
ENTRYPOINT ["labgrid-exporter"]
