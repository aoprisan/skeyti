# 0001: Packets as types

**Decision.** A packet is a value of `Packet`, one variant per control packet. Where a type can rule
out a state the specification forbids, it does: `PacketId` is never 0, `Qos` is 0 to 2, a QoS 0
publish has no identifier and no duplicate flag (`Delivery`), a refusal cannot carry session-present
(`ConnAck`). The rest are typed errors, the same rule on both sides: what `decode` refuses,
`encode` refuses too.

**Why.** Code after the codec never re-checks. The round-trip property covers every packet that can
be built.

**Limits.** `decode(bytes, max_packet)` compares the announced size with the caller's limit before it
waits for the body or allocates. Lists grow with bytes that have arrived, never with a count from the
wire (MQTT has none).

**Consequences.**
- `Show` prints payload lengths, and only whether a user name or password is present.
- A padded remaining length (`80 00` for 0) is accepted. 3.1.1 does not forbid it.
- `decode` reads the packets a server receives as well, which gives the tests a broker's half.
