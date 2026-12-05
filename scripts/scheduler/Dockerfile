# The scheduler's control plane (D204). Build from this folder:
#   docker build -t pi-factory-scheduler scripts/scheduler
# Run (the store lives on the volume, so a restart loses nothing):
#   docker run -d --restart unless-stopped -p 127.0.0.1:7400:7400 -v pi-factory-scheduler:/data \
#     -e FACTORY_SCHEDULER_PASSWORD=... -e FACTORY_SCHEDULER_RUNNERS=laptop:... pi-factory-scheduler
# The cockpit is then at http://127.0.0.1:7400/ (D215). On a network, put TLS in front.
FROM node:24-alpine
WORKDIR /app
COPY store.mjs server.mjs cockpit.html ./
RUN mkdir /data && chown node:node /data
USER node
VOLUME /data
ENV FACTORY_SCHEDULER_DB=/data/store.db FACTORY_SCHEDULER_PORT=7400 NODE_OPTIONS=--no-warnings
EXPOSE 7400
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://127.0.0.1:7400/healthz || exit 1
CMD ["node", "server.mjs"]
