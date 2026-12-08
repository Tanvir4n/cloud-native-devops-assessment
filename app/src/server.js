const http = require('node:http');
const config = require('./config');
const logger = require('./logger');
const { createApp } = require('./app');

const state = { shuttingDown: false };
const app = createApp(state);
const server = http.createServer(app);

server.listen(config.port, '0.0.0.0', () => {
  logger.info('server_started', {
    port: config.port,
    environment: config.environment,
    version: config.version,
  });
});

function shutdown(signal) {
  if (state.shuttingDown) {
    return;
  }
  state.shuttingDown = true;
  logger.info('shutdown_initiated', { signal });

  const forceTimer = setTimeout(() => {
    logger.error('shutdown_forced_timeout', { timeout_ms: config.shutdownTimeoutMs });
    process.exit(1);
  }, config.shutdownTimeoutMs);
  forceTimer.unref();

  server.close((err) => {
    clearTimeout(forceTimer);
    if (err) {
      logger.error('shutdown_error', { error: err.message });
      process.exit(1);
    }
    logger.info('shutdown_complete');
    process.exit(0);
  });
}

process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));
