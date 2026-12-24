# 0009: A Sparkplug B edge node

**Decision.** `skeyti.sparkplug` is an edge node after the Eclipse Sparkplug 3.0 specification. It has the
same three layers: the payload codec and `Edge`, which decides what to say next, are pure; `EdgeNode` is that
plus a `Client`. Births, sequence numbers, `bdSeq` and rebirths are the node's business. The application
declares metrics and reports values.

**Values wait, messages do not.** Sparkplug sends at QoS 0, so nothing is queued while offline. The node keeps
the last value of each metric, and the next birth carries it. Values in between are lost unless the
application keeps them and sends them with `report_history` after `Born`.

**One state per metric, `fresh`,** instead of a queue of messages. A message is made at the moment the client
takes it, so a rebirth cannot be overtaken by older data. That is also why the memory used is bounded.

**The will.** It is set again for every CONNECT, since `bdSeq` changes. This needed `Client.set_will`, used
between `Disconnected` and the next dial, and `Client.connects`: a number is used up when a CONNECT is
sent, whether or not the server got it.

**Leaving on purpose.** The text asks for an NDEATH before the connection ends, and with MQTT 5 for DISCONNECT
with reason 0x04, which makes the server publish the will too. The official test kit wants both, so
`will_on_leaving` does both. Hosts then get NDEATH twice, which changes
nothing for them. It is an option of the session, off by default.

**Where the specification is unclear.**
- Float and double arrays: the text says little-endian, its examples are big-endian. We write little-endian.
- Negative Int8 and Int16: "uint32" is all it says. We write only the bits of the type, which
  pysparkplug insists on, and read that and the 32-bit form.
- An unsigned 32-bit value is read from the 64-bit field as well.

**Commands that are retained are ignored,** although a host must never send one: an old one would run again
at every connect. This is a choice for safety, not a rule.

**With a primary host** births wait for it. "Offline" older than its last "online" is ignored. After a real
one the node says goodbye and connects again, as the text asks. There is only one server address.

**Left out:** host applications, DataSet, Template, property sets and metadata, multi-part files, compression,
and more than one server. Metrics of those types in a command count as `ignored`.

**Checked** by a host in the tests that knows only the rules, over random histories and over a simulated network that
cuts connections; byte by byte against Google's Protocol Buffers library; and in `interop/sparkplug.sh` with a
Python host on Mosquitto. The official test kit was read, not run: it needs HiveMQ.
