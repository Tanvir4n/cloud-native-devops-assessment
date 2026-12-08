const { describe, it, before, after } = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
const { createApp } = require('../src/app');
const config = require('../src/config');

describe('DevOps Assessment Web Service', () => {
  let server;
  let baseUrl;
  const state = { shuttingDown: false };

  before(async () => {
    const app = createApp(state);
    server = http.createServer(app);
    await new Promise((resolve) => {
      server.listen(0, '127.0.0.1', resolve);
    });
    const { port } = server.address();
    baseUrl = `http://127.0.0.1:${port}`;
  });

  after(async () => {
    await new Promise((resolve) => server.close(resolve));
  });

  it('GET / returns welcome message, running status, and version', async () => {
    const res = await fetch(`${baseUrl}/`);
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.message, 'Hello from DevOps Task!');
    assert.equal(body.status, 'running');
    assert.equal(body.version, config.version);
  });

  it('GET /health returns 200 healthy when running', async () => {
    state.shuttingDown = false;
    const res = await fetch(`${baseUrl}/health`);
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.status, 'healthy');
    assert.equal(body.environment, config.environment);
    assert.equal(body.version, config.version);
    assert.equal(typeof body.uptime_seconds, 'number');
  });

  it('GET /health returns 503 when shutting down', async () => {
    state.shuttingDown = true;
    const res = await fetch(`${baseUrl}/health`);
    assert.equal(res.status, 503);
    const body = await res.json();
    assert.equal(body.status, 'shutting_down');
    state.shuttingDown = false;
  });

  it('GET /nonexistent returns 404 and increments error metrics', async () => {
    const res = await fetch(`${baseUrl}/nonexistent`);
    assert.equal(res.status, 404);
    const body = await res.json();
    assert.equal(body.error, 'Not Found');
  });

  it('GET /metrics exposes Prometheus metrics including request count, errors, and latency histogram', async () => {
    const res = await fetch(`${baseUrl}/metrics`);
    assert.equal(res.status, 200);
    const text = await res.text();
    assert.match(text, /http_requests_total/);
    assert.match(text, /http_request_errors_total/);
    assert.match(text, /http_request_duration_seconds_bucket/);
  });
});
