# The Adventure Together table service, for running on your own computer. Python's standard library only;
# nothing is downloaded at start. Built locally by docker compose; never pushed to any registry.
FROM python:3.13-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    TABLE_SERVICE_HOST=0.0.0.0 \
    TABLE_SERVICE_PORT=8790 \
    TABLE_SERVICE_DATA=/data

# A plain user owns the data folder; the service never runs as root.
RUN useradd --system --uid 10001 --home-dir /nonexistent --shell /usr/sbin/nologin table \
    && mkdir /data && chown table:table /data

COPY table-service/table_service.py /app/table_service.py

USER table
VOLUME /data
EXPOSE 8790

HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
    CMD ["python", "-c", "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8790/health', timeout=3).status == 200 else 1)"]

# Inside the container it listens on every address so Docker can pass traffic in; docker-compose.yml decides
# who can reach it from outside (this computer only, by default).
CMD ["python", "/app/table_service.py"]
