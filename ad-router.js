// Alwaysdata dual-node front router.
// The platform gives the site exactly one $IP:$PORT and speaks HTTP to the
// user program. This router owns that port and forwards by path prefix:
//   XHTTP_PATH -> 127.0.0.1:39101 (Xray VLESS+XHTTP backend)
//   WS_PATH    -> 127.0.0.1:39102 (Xray VLESS+WS backend, incl. upgrades)
// Anything else gets a plain 404.
const http = require('http');
const net = require('net');
const fs = require('fs');

const secrets = {};
for (const line of fs.readFileSync(__dirname + '/secrets.env', 'utf8').split('\n')) {
  const m = line.match(/^([A-Z_]+)=(.*)$/);
  if (m) secrets[m[1]] = m[2].trim();
}
if (!secrets.XHTTP_PATH || !secrets.WS_PATH) {
  console.error('ad-router: XHTTP_PATH / WS_PATH missing in secrets.env');
  process.exit(1);
}

const routes = [
  { prefix: secrets.XHTTP_PATH, port: 39101 },
  { prefix: secrets.WS_PATH, port: 39102 },
];
function backendFor(url) {
  if (!url) return null;
  for (const r of routes) {
    if (url === r.prefix || url.startsWith(r.prefix + '/') || url.startsWith(r.prefix + '?')) return r.port;
  }
  return null;
}

const server = http.createServer((req, res) => {
  const port = backendFor(req.url);
  if (!port) { res.writeHead(404); res.end(); return; }
  const up = http.request(
    { host: '127.0.0.1', port, method: req.method, path: req.url, headers: req.headers },
    (upRes) => {
      res.writeHead(upRes.statusCode || 502, upRes.headers);
      upRes.pipe(res);
    }
  );
  up.on('error', () => { if (!res.headersSent) res.writeHead(502); res.end(); });
  req.pipe(up);
});
// Long-lived XHTTP download streams must not be cut by server timeouts.
server.timeout = 0;
server.requestTimeout = 0;
server.headersTimeout = 0;
server.keepAliveTimeout = 0;

server.on('upgrade', (req, socket, head) => {
  const port = backendFor(req.url);
  if (!port) { socket.destroy(); return; }
  const up = net.connect(port, '127.0.0.1', () => {
    const lines = [`${req.method} ${req.url} HTTP/${req.httpVersion}`];
    for (let i = 0; i + 1 < req.rawHeaders.length; i += 2) {
      lines.push(`${req.rawHeaders[i]}: ${req.rawHeaders[i + 1]}`);
    }
    up.write(lines.join('\r\n') + '\r\n\r\n');
    if (head && head.length) up.write(head);
    up.pipe(socket);
    socket.pipe(up);
  });
  up.on('error', () => socket.destroy());
  socket.on('error', () => up.destroy());
});

const listenHost = process.env.IP || '127.0.0.1';
const listenPort = parseInt(process.env.PORT || '8080', 10);
server.listen(listenPort, listenHost, () => {
  console.log(`ad-router listening on ${listenHost}:${listenPort}`);
});
