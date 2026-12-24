# 0004: When session-present cannot be trusted

**Found by the model** (`model_tests.blood`), in the first version of the session:

1. A QoS 2 publish was delivered, and its PUBREC was lost with the connection.
2. The server lost its session.
3. The client reconnected. The server started a new session, and the connection was cut before CONNACK
   arrived.
4. The client reconnected again. The server said session-present, which was true of the new session.
5. The client resent the publish, and it was delivered twice.

MQTT 3.1.1 has nothing that tells the client which session is meant.

**Decision.** After a CONNECT that was sent and never answered, the next session-present is in doubt.
Then:

- QoS 2 publishes in flight end as `Unknown`, as if the session were lost. A PUBREL follows for each, so
  a server that did keep the session frees the identifier. It is repeated on every connection until PUBCOMP
  comes, and is saved. Until then the identifier is not used again and takes up a place in the window.
- QoS 2 identifiers held for incoming messages become stale. A PUBLISH with DUP under a stale
  identifier is the old message, and one without DUP is new, because every resend must set it (3.3.1.1).
- QoS 1 is sent again as always.

**Cost.** `Unknown` is reported now and then for a publish that a patient client could have completed.

**Corrected with milestone 18.** That PUBREL used to go out once. When its connection died too, the server held the
identifier for ever. Mosquitto 2.0.18 lets a client hold 20; beyond that it acknowledges a QoS 1 publish of
MQTT 3.1.1 and drops it. TLS makes connecting slower and so showed it: 893 of 1500 messages were gone in one
run with cuts. The model had not asked for it. Now it does (`freed`), and finds the old mistake in 15 steps.

**What stays open.** In that same sequence, a message of the new session can be lost on its first
sending and come again with DUP under a stale identifier. It is then taken for the old one and not
delivered. The model shows it, and a test pins it. The two cases look the same to the client.
