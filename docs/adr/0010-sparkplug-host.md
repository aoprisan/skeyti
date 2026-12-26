# 0010: A Sparkplug B host application

**Decision.** `HostApp` follows edge nodes and sends them commands. `Plant` is what it knows of them, pure and
with the time as an argument; `HostApp` adds a `Client` and what the host says about itself (STATE).

**In order, or not at all.** Values are only told in the order of `seq`. A message that comes too early waits
for the missing one for `reorder_timeout` (2 seconds). If that does not come, every value of the node is stale
and the host asks for a rebirth. Stale values stay readable, with the time since when they are stale.

**Numbers are not enough.** They start again at 0 with every birth, so after a birth that was overtaken or
lost, old numbers can fit in the new sequence. Random histories in the tests found several ways to go back to an
old value like that. So a message sent before the last one taken is refused, by the clock of the node, and
a held message that is older than the one before it means that two sequences are mixed. If the clock of a
node is set back, nothing it sends is taken until `reorder_timeout` is over; then the host asks for a birth
and takes any. One hole stays: if births are lost and the next number happens to fit, nothing tells. The values
are new ones even then.

**Asking for births.** At most once in `rebirth_wait` (5 seconds) for each node, but a request that has to wait is not forgotten,
since the node may say nothing more. After a reconnect, known nodes have a moment to come back by
themselves. Nodes that are silent and were never heard are not known: only their next message shows them.

**STATE.** The will gets the time of its CONNECT: it is written again five times a second until CONNECT goes out.
The birth repeats that time, after the subscriptions, and is the first publish. When the host hears that it is
offline, it says at once that it is not (5.4): the server can publish the will of an old connection
late, and it is retained. A STATE newer than its own is reported as `Conflict`; the host does not fight for its name.
`close` publishes the death with the time of the goodbye and waits up to a second for the answer.

**NDEATH** counts only with the `bdSeq` of the last birth. An older one is the will of an old connection.

**Commands** go by alias where the birth gave one, as the text demands. If the node changes its aliases at
that moment, a command could reach another metric; our own edge node never uses an alias twice.

**Limits** for nodes, devices, metrics and held messages keep a hostile client on the server from filling the
memory. Names in topics are free, so it can still use up `max_nodes`. Only the server's access rules help there.

**Left out:** forgetting nodes that are gone, and more than one server in one `HostApp` (ADR 0013; it came with ADR 0025). Data sets, templates and property sets
came with ADR 0012.
