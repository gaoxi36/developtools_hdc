# HDC host:transport capability

This fork adds a per-device `host:transport:<serial>` mode to the HDC server
client protocol on port 8710. It lets a trusted local proxy (for example a new
`hdckit` gateway) relay raw HDC daemon command frames to one device while the
existing HDC server keeps owning all USB devices.

## Build on macOS

```bash
brew install libuv libusb lz4 openssl@3
./scripts/build_macos_host.sh
```

The binary is written to `build/macos/hdc`.

## Protocol

1. Connect to the HDC server TCP port (default `127.0.0.1:8710`).
2. Read the server `ChannelHandShake` frame (`4-byte big-endian length` +
   payload). The payload starts with `OHOS HDC`.
3. Send a client `ChannelHandShake` frame using the same 12-byte banner with an
   empty `connectKey` (44-byte payload: banner + 32-byte connectKey).
4. Send a text command frame containing `host:transport:<serial>\0`.
5. The server replies with one framed status payload:
   - `OKAY` on success;
   - `FAIL<reason>` on failure (for example unknown/disconnected target).
6. After `OKAY`, the connection enters raw transport mode. Every frame payload
   has this fixed header followed by the command payload:

```text
+----------------+------------------+-------------------+
| remoteChannel  | commandFlag      | payload           |
| uint32  (BE)   | uint16 (BE)      | command-specific  |
+----------------+------------------+-------------------+
```

The server maps `remoteChannel` to an internal HDC channel, forwards the command
to the selected device's existing daemon session, and sends daemon responses back
with the same header format. `CMD_KERNEL_HANDSHAKE` and `CMD_HEARTBEAT_MSG` are
not forwarded in this mode. When the transport connection closes, the server
sends channel close frames to the device for all mapped channels.

If the selected device's daemon session is replaced (for example after a
transient USB reconnect), the server closes all remote channels bound to the old
session, drops late frames for those invalidated channels, and automatically
binds the bridge to the new daemon session for subsequent channels. The bridge
process and the `host:transport` connection do not need to be restarted.

The transport connection is scoped to the serial in the command; it cannot list
or operate on other devices and does not require stopping the HDC server.

## Smoke test

```bash
node scripts/test_host_transport.js NO_SUCH_DEVICE
```

Expected output (without stopping the HDC server):

```text
FAILdevice not found or not connected: NO_SUCH_DEVICE
```
