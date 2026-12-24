# 0015: Servers with a name

**Decision.** `Client.new` takes a `Place`: an address, or a name and a port. A name is looked up before every
attempt to connect, on the caller's thread, with `std.sys.Dns`. `Client.next` therefore needs `Dns`.

**The lookup blocks.** Blood 0.0.22 only has the system's blocking lookup, without a time limit, so `next` can take
longer than its timeout. It happens only while there is no connection: nothing that is alive misses its keep-alive.
A thread of our own would make the client need a scheduler and end the simulation of the whole client on one virtual
clock. Whoever cannot wait gives an address, which is never looked up.

**Why not a second constructor.** Then `next` would need `Dns` just the same, and Sparkplug's lists of servers would
need both kinds. Replacing the `SocketAddr` breaks programs, once and before the first release: `.Address(at)`.

**Every time anew.** A server that moved is found on the next attempt, and we keep no copy that could be too old: how
long an answer may be kept is not something the system tells us.

**All addresses are one attempt.** They are tried in the system's order, each for at most `dial_timeout`, without a wait in
between. Only when none took the connection is there a `Disconnected`, with the reason of the last one, and
then the usual wait. At most 16 are tried. They are not dialed side by side (RFC 8305), which costs time when the
first is dead, and saves us two sockets with one session.

**An address that leads nowhere.** One that takes the connection but never gets to CONNACK, such as a balancer
with nothing behind it, goes to the end of the next attempt's list. Otherwise the others would never have a turn.

**When there is no answer.** `Down.Lookup` says why, and the client tries again, also after "no such name": a machine often
starts before its network does. Only a name that cannot be one stops the client.

**Strict about names.** Letters, digits, dots, hyphens and underscores, and not digits and dots alone: some systems read
`127.1` or `2130706433` as an address. Other scripts have to come as `xn--` names.

**No proof of identity.** Whoever answers the lookup decides where the client goes. Without TLS nothing checks who is there,
except the server's signature with SCRAM.
