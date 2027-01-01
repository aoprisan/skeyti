# Changelog

Versions follow [Semantic Versioning](https://semver.org). Before 1.0 a minor version may break something; it says so here.

## 0.3.4 (2027-01-01)

For Blood 0.0.30, which refuses 0.3.3: two comparisons in the Sparkplug host had to be written in another way. They do the same as before.

## 0.3.3 (2026-12-30)

For Blood 0.0.28. The library is the same as in 0.3.2.

## 0.3.2 (2026-12-30)

For Blood 0.0.27. Version 0.3.1 does not compile with it. The library does the same.

- Blood now wants a `source` in every `Grant`: `Grant { source: .Blood, via: ["skeyti", "tls"], caps: [.Fs] }`.

## 0.3.1 (2026-12-29)

For Blood 0.0.26. The library is the same as in 0.3.0.

## 0.3.0 (2026-12-26)

For Blood 0.0.23, as before. Only programs with a Sparkplug `HostApp` have to change. Session files stay as they are.

- `Options.resubscribe`: the client keeps what the program subscribed to, and subscribes again when the server lost the session. `subscribe` then also
  works without a connection.
- `HostOptions.others`: one Sparkplug `HostApp` on several servers, with one view of all nodes. `online_at` and `server_of` say what is where.
  **Breaking:** `HostEvent.Online`, `Offline`, `CannotListen`, `CannotSend` and `Conflict` have a new field, `server`. The compiler finds them.
- A `HostApp` does not use a `Store` any more. It never had anything to keep.

## 0.2.0 (2026-12-26)

For Blood 0.0.23, as before. The three things marked **Breaking** are found by the compiler.

- `Options.confirm` and `Client.confirm`: a message is acknowledged when the program is done with it, not when it is read. **Breaking:** `Event.Received`
  has a new field, `receipt`. A pattern without `..` has to name it.
- `max_queue_bytes` bounds the queue in bytes as well, at 16 MiB. A program that queued more than that has to raise it.
- MQTT 5: the time in the queue counts towards a `MessageExpiry`, and a publish that got too old ends as `Outcome.Expired`. **Breaking:** a `match` on
  `Outcome` without `_` needs an arm for it.
- A `FileStore` adds what changed to its file instead of writing all of it each time. **Breaking:** a `Store` of your own needs `append`.
- The session file has a new form. Older files are read; 0.1.0 refuses new ones.

## 0.1.0 (2026-12-26)

The first release, for Blood 0.0.23.

- MQTT 3.1.1 and MQTT 5, QoS 0 to 2, over TCP and WebSocket. TLS 1.3 is experimental.
- Reconnects by itself, with a bounded queue. With a `FileStore` the session survives a crash.
- SCRAM-SHA-256 and other enhanced authentication, topic aliases, subscription identifiers.
- `waker()` ends the wait of `next` from another thread. `next` also returns when its task scope is cancelled, and `is_stopped()` is
  then true.
- `Routes`: which of many filters select a topic.
- Sparkplug B: `EdgeNode`, also with several servers, and `HostApp`.
