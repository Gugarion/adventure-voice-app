# The Adventure Together stats collector, for running on your own computer. Python's standard library only;
# nothing is downloaded at start. Built locally by docker compose; never pushed to any registry.
FROM python:3.13-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    STATS_HOST=0.0.0.0 \
    STATS_PAGE_HOST=0.0.0.0 \
    STATS_UPLOAD_PORT=8791 \
    STATS_PAGE_PORT=8792 \
    STATS_DATA=/data

# A plain user owns the data folder; the collector never runs as root.
RUN useradd --system --uid 10002 --home-dir /nonexistent --shell /usr/sbin/nologin stats \
    && mkdir /data && chown stats:stats /data

COPY stats_service.py schema.json /app/

USER stats
VOLUME /data
EXPOSE 8791 8792

HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
    CMD ["python", "-c", "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8791/health', timeout=3).status == 200 else 1)"]

CMD ["python", "/app/stats_service.py"]
