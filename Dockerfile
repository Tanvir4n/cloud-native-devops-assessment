# Stage 1: Install production dependencies
FROM node:22.14.0-alpine3.21 AS builder

WORKDIR /build

COPY app/package.json app/package-lock.json* ./
RUN npm ci --omit=dev --ignore-scripts && npm cache clean --force

# Stage 2: Minimal runtime image
FROM node:22.14.0-alpine3.21 AS runtime

ARG APP_VERSION=1.0.0
ARG GIT_SHA=dev

LABEL org.opencontainers.image.title="devops-assessment-app" \
      org.opencontainers.image.description="Production-ready Node.js web service for DevOps assessment" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.revision="${GIT_SHA}" \
      org.opencontainers.image.source="https://github.com/Tanvir4n/cloud-native-devops-assessment" \
      org.opencontainers.image.licenses="MIT"

ENV NODE_ENV=production \
    PORT=8080 \
    LOG_LEVEL=info \
    ENVIRONMENT=production \
    APP_VERSION=${APP_VERSION}

WORKDIR /app

# Create dedicated non-root user and group
RUN addgroup -g 10001 -S appgroup && \
    adduser -u 10001 -S appuser -G appgroup

COPY --from=builder --chown=10001:10001 /build/node_modules ./node_modules
COPY --chown=10001:10001 app/package.json ./package.json
COPY --chown=10001:10001 app/src ./src

USER 10001:10001

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD ["node", "-e", "fetch('http://127.0.0.1:' + (process.env.PORT || 8080) + '/health').then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"]

CMD ["node", "src/server.js"]
