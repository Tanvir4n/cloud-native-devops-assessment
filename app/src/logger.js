const config = require('./config');

const LEVELS = {
  debug: 10,
  info: 20,
  warn: 30,
  error: 40,
};

function shouldLog(level) {
  const configured = LEVELS[config.logLevel] ?? LEVELS.info;
  const current = LEVELS[level] ?? LEVELS.info;
  return current >= configured;
}

function log(level, message, meta = {}) {
  if (!shouldLog(level)) {
    return;
  }

  const entry = {
    timestamp: new Date().toISOString(),
    level,
    message,
    environment: config.environment,
    version: config.version,
    ...meta,
  };

  process.stdout.write(`${JSON.stringify(entry)}\n`);
}

module.exports = {
  debug: (msg, meta) => log('debug', msg, meta),
  info: (msg, meta) => log('info', msg, meta),
  warn: (msg, meta) => log('warn', msg, meta),
  error: (msg, meta) => log('error', msg, meta),
};
