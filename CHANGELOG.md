# Changelog

Versions follow [Semantic Versioning](https://semver.org). Before 1.0 a minor version may break something; it says so here.

## 0.1.0 (not tagged yet)

The first release, for Blood 0.0.23.

- MQTT 3.1.1 and MQTT 5, QoS 0 to 2, over TCP and WebSocket. TLS 1.3 is experimental.
- Reconnects by itself, with a bounded queue. With a `FileStore` the session survives a crash.
- SCRAM-SHA-256 and other enhanced authentication, topic aliases, subscription identifiers.
- `waker()` ends the wait of `next` from another thread. `next` also returns when its task scope is cancelled, and `is_stopped()` is
  then true.
- `Routes`: which of many filters select a topic.
- Sparkplug B: `EdgeNode`, also with several servers, and `HostApp`.
