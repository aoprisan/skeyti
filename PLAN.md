# Plan

All milestones are done.

1. **Codec.** Done: `packet.blood`, `codec.blood`, ADR 0001.
2. **Incremental decoder.** Done: `decoder.blood`, ADR 0002.
3. **Session.** Done: `session.blood`, ADR 0003.
4. **Model.** Done: `model_tests.blood` drives the real session. It found the problem in ADR 0004.
5. **Connection.** Done: `client.blood`, ADR 0005, on the simulated network.
6. **Interop.** Done: `just interop`, against Mosquitto on 127.0.0.1 only. Ask before contacting any public broker.
7. **Release.** Done: `v0.1.0`, under the MIT licence, then `v0.2.0` with 24 to 26 and `v0.3.0` with 27 to 29. `v0.3.1` is for Blood 0.0.26, `v0.3.2` for 0.0.27 and `v0.3.3` for 0.0.28.

8. **Session on disk.** Done: `saved.blood`, `store.blood`, ADR 0006.
9. **WebSocket transport.** Done: `websocket.blood`, ADR 0007.
10. **MQTT 5.** Done: `properties.blood`, `codec5.blood`, ADR 0008.
11. **Sparkplug B edge node.** Done: `sparkplug_payload.blood`, `sparkplug.blood`, ADR 0009.
12. **Sparkplug B host application.** Done: `sparkplug_host.blood`, ADR 0010.
13. **Topic aliases and subscription identifiers.** Done: ADR 0011, `just interop-mochi`.
14. **Sparkplug data sets, templates and property sets.** Done: `sparkplug_types.blood`, ADR 0012.
15. **Sparkplug edge nodes with several servers.** Done: `sparkplug_walk.blood`, ADR 0013.
16. **Enhanced authentication for MQTT 5.** Done: `auth.blood`, ADR 0014, `just interop-scram`.
17. **Host names.** Done: `place.blood`, ADR 0015.
18. **TLS, experimental.** Done: `tls.blood`, ADR 0016, `just interop-tls`. With it a correction of
    milestone 4: PUBREL for a given-up publish is repeated until it is answered (ADR 0004).
19. **Many filters, many messages.** Done: `Routes` (ADR 0017), and a window whose size does not
    matter for the speed (ADR 0018). `just bench` measures the pure layers.
20. **Blood 0.0.23.** Done. It repairs loops that 0.0.22 compiled wrongly. No code had to change.
21. **A showcase.** Done: `showcase/`, a greenhouse with kvisl and leikari, ADR 0019. `just showcase` runs it against Mosquitto.
22. **Waking and ending.** Done: `waker()`, cancelled scopes and SIGTERM, ADR 0020.
23. **Fit for daily use.** Done: sanitizers and all but one of the interop runs in CI, `just deep` every night with new input, changelog and security policy.
24. **Long offline.** Done: a queue bounded in bytes, and messages that get too old, `queue_tests.blood`, ADR 0021.
25. **Confirming.** Done: messages acknowledged when the program is done with them, `confirm_tests.blood`, ADR 0022.
26. **A session file that grows by changes.** Done: `journal.blood`, `Store.append`, `journal_tests.blood`, ADR 0023.
27. **Subscribing again by itself.** Done: `Options.resubscribe`, `wishes.blood`, `resubscribe_tests.blood`, ADR 0024.
28. **A Sparkplug host on several servers.** Done: `HostOptions.others`, `sparkplug_sites_tests.blood`, ADR 0025. `interop/sparkplug_sites.py` runs it on two Mosquittos.
29. **The showcase on releases.** Done: skeyti by its newest tag, kvisl v0.1.0 and leikari v0.1.0 by tag.

Out of scope: a broker.
