'use strict';

// Minimal HDC client-protocol probe for host:transport:<serial>.
// Usage: node scripts/test_host_transport.js [serial] [port]
const net = require('node:net');

function readFrame(sock, timeoutMs = 3000) {
  return new Promise((resolve, reject) => {
    let buf = Buffer.alloc(0);
    const cleanup = () => {
      clearTimeout(timer);
      sock.off('data', onData);
      sock.off('error', onError);
    };
    const onError = (err) => {
      cleanup();
      reject(err);
    };
    const onData = (chunk) => {
      buf = Buffer.concat([buf, chunk]);
      if (buf.length < 4) {
        return;
      }
      const len = buf.readUInt32BE(0);
      if (buf.length < 4 + len) {
        return;
      }
      cleanup();
      resolve(buf.subarray(4, 4 + len));
    };
    const timer = setTimeout(() => {
      cleanup();
      reject(new Error('timeout'));
    }, timeoutMs);
    sock.on('data', onData);
    sock.on('error', onError);
  });
}

function sendFrame(sock, payload) {
  const head = Buffer.alloc(4);
  head.writeUInt32BE(payload.length, 0);
  sock.write(Buffer.concat([head, payload]));
}

async function main() {
  const serial = process.argv[2] || 'NO_SUCH_DEVICE';
  const port = Number(process.argv[3] || 8710);
  const sock = net.connect(port, '127.0.0.1');
  await new Promise((resolve, reject) => {
    sock.once('connect', resolve);
    sock.once('error', reject);
  });
  const serverHandshake = await readFrame(sock);
  const clientHandshake = Buffer.alloc(44);
  serverHandshake.copy(clientHandshake, 0, 0, 12);
  sendFrame(sock, clientHandshake);
  sendFrame(sock, Buffer.from(`host:transport:${serial}\0`, 'utf8'));
  const response = await readFrame(sock);
  console.log(response.toString('utf8'));
  sock.end();
  process.exitCode = response.toString('utf8') === 'OKAY' ? 0 : 2;
}

main().catch((err) => {
  console.error(err.message);
  process.exit(1);
});
