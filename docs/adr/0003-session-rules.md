# 0003: Session rules where the specification leaves a choice

The session is a pure value. Packets go in and out, and time is an argument.

**Outcomes.** Every accepted QoS 1 or 2 publish ends with exactly one `Event.Published`:
`Acknowledged`, `Unknown` or `NotSent`. `Unknown` means it was sent and the session ended before the
acknowledgement came. QoS 0 gets no event, because nobody can know.

**After a reconnect.**

| | QoS 1 in flight | QoS 2 in flight |
|---|---|---|
| Server kept the session | sent again, DUP set | resumed at its stage |
| Server lost it (`session_present: false`) | sent again, DUP set | `Unknown` |
| Kept, but in doubt (ADR 0004) | sent again, DUP set | `Unknown` |
| `clean_session: true` | `Unknown` | `Unknown` |

4.4 says to send unacknowledged publishes again. We don't for QoS 2 when the server has lost the
session: it also lost the identifiers it had seen, so sending again could deliver twice. The
application decides instead. Publishes that never left the queue survive in every row.

**Receiving QoS 2.** The message is delivered on the first PUBLISH, and its identifier is kept until
PUBREL (method B of 4.3.3). PUBACK and PUBREC are sent when the packet is taken in, not when the
application has read the event, unless it asked to confirm each (ADR 0022).

**Unknown identifiers.** PUBACK, PUBCOMP, SUBACK and UNSUBACK for an identifier not in use are ignored.
PUBREC and PUBREL for one are answered, or the server would hold it for good. An acknowledgement that
contradicts the QoS or stage of a publish we do have ends the connection.

**Identifiers** go round all 65535 before one is used again, so a late acknowledgement cannot match a
newer publish.

**Subscriptions** are not queued or repeated. A request without an answer ends with `RequestLost`, and
`Connected { session_present: false }` tells the application to subscribe again.

**Bounds.** Window 1 to 1024, queue length chosen by the caller, 64 open requests, 1024 packets waiting
to be written before QoS 0 is refused, 65535 identifiers held for incoming QoS 2.

**Limit.** The state is in memory unless it is saved (ADR 0006). Without that, a process that restarts with the same client identifier and
`clean_session: false` meets a server that remembers more than it does. QoS 2 is then no longer exactly
once, and `model_tests.blood` shows the counterexample.
