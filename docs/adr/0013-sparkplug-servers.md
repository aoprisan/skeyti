# 0013: Sparkplug edge nodes with several servers

**Decision.** `EdgeOptions.others` are more servers beside the one given to `EdgeNode.new`. The node is on one at
a time, as the text demands, and takes them in order, over and over.

**When it goes on.** At every end of a connection: the server is gone, it refused, or the node left because the
primary host is offline there (5.7) or sent `Node Control/Next Server`. Going back to the same server first
would be no better when it is healthy, and would cost a dial timeout when it is not.

**A server that says nothing about the host.** No STATE is retained where the host never was. The text only speaks of
one that says offline, and a node that takes it literally waits there for ever. So it goes on after `host_patience`, 10 seconds
unless set otherwise. With one server it waits, as before.

**Times of STATE are kept for each server.** The host has a session with each, and they begin at different
times. An "online" that is older than what another server said is not old news.

**Waiting.** Within one round through the servers the node goes on after a random wait of at most
`Backoff.first`, so that not all nodes fall on the next server at once. After a round it waits, longer each time.
If the host is nowhere, a node can so need up to `Backoff.max` (a minute) to find it again: set that lower if it matters.

**Refused for good,** for example with a bad password: that server is left out from then on, and the node is
stopped when all are. "Session taken over" (0x8E) stops it at once. Somebody else has its name, and on
two servers the two would both look alive.

**Only for nodes, not for `Client`.** A node has a clean session. With a kept one, another server would not know the
open QoS 1 and 2 messages, or worse, remember some from an earlier visit. So `Client.aim` is not `pub`.

**The WebSocket is moved** between node and client, never copied. Its masks come from a secret and a
counter, and a copy would use them again.

**`bdSeq` counts CONNECT packets on all servers together.** A host on one server sees gaps, which it has to expect
anyway.

**Left out:** other credentials or another version of MQTT for each server, and one `HostApp` on several servers. A host
makes one for each, with the same `id`. (The second came with ADR 0025.)

**Checked** as a pure walk; with three servers on the simulated network, which fail while the host comes and goes; and in
`interop/sparkplug_walk.py`, with two Mosquittos, one over WebSocket, of which one is killed.
