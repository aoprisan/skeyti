# Plan

Milestones 1 to 6 are done. Of 7, the README and the examples are done; the tag waits for a review.

1. **Codec.** Done: `packet.blood`, `codec.blood`, ADR 0001.
2. **Incremental decoder.** Done: `decoder.blood`, ADR 0002.
3. **Session.** Done: `session.blood`, ADR 0003.
4. **Model.** Done: `model_tests.blood` drives the real session. It found the problem in ADR 0004.
5. **Connection.** Done: `client.blood`, ADR 0005, on the simulated network.
6. **Interop.** Done: `just interop`, against Mosquitto on 127.0.0.1 only. Ask before contacting any public broker.
7. **Release.** Open: review, then tag `v0.1.0`.

8. **Session on disk.** Done: `saved.blood`, `store.blood`, ADR 0006.
9. **WebSocket transport.** Done, waits for a review: `websocket.blood`, ADR 0007.
10. **MQTT 5.** Done, waits for a review: `properties.blood`, `codec5.blood`, ADR 0008.
11. **Sparkplug B edge node.** Done, waits for a review: `sparkplug_payload.blood`, `sparkplug.blood`, ADR 0009.
12. **Sparkplug B host application.** Done, waits for a review: `sparkplug_host.blood`, ADR 0010.
13. **Topic aliases and subscription identifiers.** Done, waits for a review: ADR 0011, `just interop-mochi`.
14. **Sparkplug data sets, templates and property sets.** Done, waits for a review: `sparkplug_types.blood`, ADR 0012.
15. **Sparkplug edge nodes with several servers.** Done, waits for a review: `sparkplug_walk.blood`, ADR 0013.
16. **Enhanced authentication for MQTT 5.** Done, waits for a review: `auth.blood`, ADR 0014, `just interop-scram`.
17. **Host names.** Done, waits for a review: `place.blood`, ADR 0015.

Later, its own decision: TLS. Blood 0.0.22 has none in its standard library, but its own package `tls` (1.3 only, no client
certificates, unaudited, not for production by its own word) finished a handshake and a CONNECT with Mosquitto 2.0.18 in a trial.
Out of scope: a broker.
