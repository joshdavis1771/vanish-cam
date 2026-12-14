const http = require('node:http');

const viewer = `<!doctype html>
<html lang="en"><meta charset="utf-8"><title>Vanish Cam Feed</title>
<style>html,body{margin:0;width:100%;height:100%;background:#101018;overflow:hidden}
img{width:100%;height:100%;display:block;object-fit:contain}</style>
<img alt="" id="feed">
<script>
const image = document.getElementById('feed');
function connect() { image.src = '/video?' + Date.now(); }
image.onerror = () => setTimeout(connect, 800);
connect();
</script></html>`;

function createFeed(port = 48731) {
  const clients = new Set();
  let frame;
  const server = http.createServer((request, response) => {
    response.setHeader('Cache-Control', 'no-store');
    response.setHeader('Cross-Origin-Resource-Policy', 'same-origin');
    response.setHeader('X-Frame-Options', 'DENY');
    const address = server.address();
    if (!address || request.method !== 'GET' ||
        ![`127.0.0.1:${address.port}`, `localhost:${address.port}`].includes(request.headers.host) ||
        request.headers['sec-fetch-site'] === 'cross-site') {
      response.writeHead(403).end();
      return;
    }

    const route = request.url.split('?', 1)[0];
    if (route === '/obs' || route === '/') {
      response.writeHead(200, {'Content-Type': 'text/html; charset=utf-8'}).end(viewer);
    } else if (route === '/video' && clients.size < 12) {
      response.writeHead(200, {
        'Content-Type': 'multipart/x-mixed-replace; boundary=vanish-frame',
        Connection: 'close',
      });
      response.flushHeaders();
      clients.add(response);
      response.on('close', () => clients.delete(response));
    } else {
      response.writeHead(route === '/video' ? 503 : 404).end();
    }
  });
  server.maxConnections = 24;
  server.headersTimeout = 5000;
  const interval = setInterval(() => {
    for (const client of clients) {
      if (frame && !client.writableNeedDrain) client.write(frame);
    }
  }, 33).unref();

  return {
    server,
    listen() {
      return new Promise((resolve, reject) => {
        server.once('error', reject);
        server.listen(port, '127.0.0.1', () => {
          server.removeListener('error', reject);
          resolve(`http://127.0.0.1:${server.address().port}/obs`);
        });
      });
    },
    submit(bytes) {
      if (!(bytes instanceof Uint8Array) || bytes.length < 4 || bytes.length > 2_000_000) return;
      if (bytes[0] !== 255 || bytes[1] !== 216 || bytes.at(-2) !== 255 || bytes.at(-1) !== 217) return;
      frame = Buffer.concat([
        Buffer.from(`--vanish-frame\r\nContent-Type: image/jpeg\r\nContent-Length: ${bytes.length}\r\n\r\n`),
        bytes, Buffer.from('\r\n'),
      ]);
    },
    clear() { frame = undefined; },
    close() {
      clearInterval(interval);
      for (const client of clients) client.destroy();
      server.close();
    },
  };
}

module.exports = {createFeed};
