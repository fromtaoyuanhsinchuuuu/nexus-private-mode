FROM node:22-slim

WORKDIR /app
COPY gate.js /app/gate.js

ENV NODE_ENV=production \
    EVENTS_FILE=/events/events.jsonl

# node:22-slim ships uid 1000 as `node`; the mounted ./state dir is owned by the
# host user, so events are writable without running the Gate as root.
USER node

EXPOSE 8080
CMD ["node", "/app/gate.js"]
