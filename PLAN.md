# Plan

Done in the seed: the remaining-length field (`put_length`, `read_length`) and topic matching (`matches`), with 4 tests.

1. **Codec.** All 14 MQTT 3.1.1 packet types, both directions. Known byte vectors, round-trip properties, and random bytes that must never trap. Validate topic names and filters.
2. **Incremental decoder.** Any split of the byte stream gives the same packets. Enforce a maximum packet size.
3. **Session.** A pure state machine: packet identifiers, QoS 0, 1 and 2, keep-alive, resend after reconnect.
4. **Model.** A `verify` model of QoS 1 and 2 with loss, duplication and reconnect. QoS 1: at least once. QoS 2: exactly once within a session. Include a broken variant that the model must catch.
5. **Connection.** Connect, publish, subscribe, clean disconnect, reconnect with backoff. Test on the simulated network with delays, resets and partitions.
6. **Interop.** Run against a local Mosquitto broker on 127.0.0.1 only. Ask before contacting any public broker.
7. **Release.** README with limits first, small `pub` and `sub` command-line examples, tag `v0.1.0`.

Later, each its own decision: TLS, MQTT 5, WebSocket transport, Sparkplug B.
Out of scope: a broker.
