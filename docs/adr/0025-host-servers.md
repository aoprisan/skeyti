# 25. One host on several servers

**Problem.** An edge node with several servers is on one at a time (ADR 0013), so its host has to be on all of them. That took one `HostApp` for each,
called in turn. Each knew a part: a node that moved died in one and was born in another, and the program had to put that together,
and to know which of them to write to.

**Decision.** `HostOptions.others`, and one `Plant` for all servers.

- **A node is where it was last born.** A birth from another server takes over. Its clock decides, as before (ADR 0010): what was sent before that birth
  is not taken. NDEATH counts only from the server where the node is, since the will of the old connection can come late, and a node may count
  `bdSeq` for each server.
- **Data from another server without a birth** says that the node moved and the birth was missed. Its values are stale then, and it is asked.
- **Requests for a birth go to every server,** commands only to the one where the node is.
- **Losing a server** makes only the values of the nodes there stale.
- **STATE for each server by itself,** with the times of that connection. Edge nodes compare them only within one server.
- **One wait for all.** Each client does what it can without waiting (`next(0)`); then one poller waits for all sockets, the earliest timer and the
  waker. They are registered for that wait only, as a client may close its socket and the number be used again. A round takes at most one event from each server.
- **Secrets are split.** The clients share user name, password and authorities. The seeds for TLS keys and SCRAM nonces are derived anew for each;
  a WebSocket is given for each server.
- **Events name their server,** a `Place`. That breaks patterns on `Online`, `Offline`, `CannotListen`, `CannotSend` and `Conflict`. Events about nodes
  do not: `server_of` tells.
- **No `Store`.** A host has clean sessions and nothing to keep, and several clients would write over each other's file. So it uses `NoStore` itself.

**Limits.**

- Looking up a name blocks (ADR 0015), now for all servers: while one name server does not answer, nothing is heard from the others. Give addresses if
  that matters.
- The same server named twice throws the host out of one connection with the other, as both have one client identifier. This is not checked: two paths
  of one address can be two servers.
- `close` says goodbye everywhere first, but then waits up to a second for each server that does not hang up.

**Checked by** `sparkplug_sites_tests.blood`: the rules by themselves; a real `EdgeNode` and a real `HostApp` with three servers between them that fail, lose
messages and publish wills late; and long waits. `examples/threads_tests.blood` cancels one with real sockets. `interop/sparkplug_sites.py` has a host on two
Mosquittos, one over WebSocket, of which one is killed and comes back while a node moves between them.
