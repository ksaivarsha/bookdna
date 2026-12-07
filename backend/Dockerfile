# BookDNA backend image: FastAPI served by uvicorn.
FROM python:3.12-slim

# Don't write .pyc files; print logs immediately instead of buffering them.
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    BOOKDNA_DB_PATH=/data/bookdna.db

WORKDIR /app

# Install dependencies first, in their own layer: Docker reuses this layer on
# rebuilds as long as requirements.txt hasn't changed, even if the code has.
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app ./app
COPY scripts ./scripts

# Run as an unprivileged user. /data is where SQLite lives; in Kubernetes a
# PersistentVolume is mounted over it so the database survives pod restarts.
RUN useradd --uid 10001 --create-home bookdna \
    && mkdir -p /data && chown bookdna:bookdna /data
USER 10001

EXPOSE 8000

# Plain uvicorn (no --reload, no OpenTelemetry wrapper). 0.0.0.0 so traffic from
# outside the container can reach it.
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
