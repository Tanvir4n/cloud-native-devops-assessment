const express = require('express');
const crypto = require('node:crypto');
const config = require('./config');
const logger = require('./logger');
const {
  register,
  httpRequestsTotal,
  httpRequestErrorsTotal,
  httpRequestDurationSeconds,
} = require('./metrics');

function createApp(state = { shuttingDown: false }) {
  const app = express();
  app.disable('x-powered-by');

  app.use((req, res, next) => {
    const startNs = process.hrtime.bigint();
    const requestId = req.headers['x-request-id'] || crypto.randomUUID();
    res.setHeader('x-request-id', requestId);

    res.on('finish', () => {
      const durationSeconds = Number(process.hrtime.bigint() - startNs) / 1e9;
      const route = req.route ? req.route.path : (res.statusCode === 404 ? 'unmatched' : req.path);
      const statusCode = String(res.statusCode);
      const labels = {
        method: req.method,
        route,
        status_code: statusCode,
      };

      httpRequestsTotal.inc(labels);
      httpRequestDurationSeconds.observe(labels, durationSeconds);

      if (res.statusCode >= 400) {
        httpRequestErrorsTotal.inc(labels);
      }

      const logLevel = res.statusCode >= 500 ? 'error' : res.statusCode >= 400 ? 'warn' : 'info';
      logger[logLevel]('http_request', {
        request_id: requestId,
        method: req.method,
        path: req.path,
        status: res.statusCode,
        duration_ms: Number((durationSeconds * 1000).toFixed(3)),
      });
    });

    next();
  });

  app.get('/', (_req, res) => {
    res.status(200).json({
      message: 'Hello from DevOps Task!',
      status: 'running',
      version: config.version,
    });
  });

  app.get('/health', (_req, res) => {
    if (state.shuttingDown) {
      return res.status(503).json({
        status: 'shutting_down',
        environment: config.environment,
        version: config.version,
      });
    }

    return res.status(200).json({
      status: 'healthy',
      environment: config.environment,
      version: config.version,
      uptime_seconds: Number(process.uptime().toFixed(2)),
    });
  });

  app.get('/metrics', async (_req, res, next) => {
    try {
      res.set('Content-Type', register.contentType);
      res.status(200).send(await register.metrics());
    } catch (err) {
      next(err);
    }
  });

  app.use((req, res) => {
    res.status(404).json({
      error: 'Not Found',
      path: req.path,
    });
  });

  app.use((err, req, res, _next) => {
    logger.error('unhandled_error', {
      path: req.path,
      method: req.method,
      error: err.message,
    });
    res.status(500).json({
      error: 'Internal Server Error',
    });
  });

  return app;
}

module.exports = { createApp };
