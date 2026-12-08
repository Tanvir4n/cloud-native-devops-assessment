const config = {
  port: Number.parseInt(process.env.PORT || '8080', 10),
  logLevel: (process.env.LOG_LEVEL || 'info').toLowerCase(),
  environment: process.env.ENVIRONMENT || process.env.NODE_ENV || 'development',
  version: process.env.APP_VERSION || '1.0.0',
  shutdownTimeoutMs: Number.parseInt(process.env.SHUTDOWN_TIMEOUT_MS || '10000', 10),
};

module.exports = config;
