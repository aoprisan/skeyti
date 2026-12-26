# 19. A showcase with kvisl and leikari

**Decision.** `showcase/` is one program that uses skeyti, kvisl and leikari together, to see whether they fit.

- **A workspace of its own.** In ours, a package may only grant what the root package has, so skeyti would have to declare `.Scheduler`, which it does not use. This also keeps the two others out of our lock file.
- **All three come from GitHub**, by the tag of a release. A path that leaves the workspace is refused. So the showcase tests what others get, and a change here reaches it only with the next release, when the tag in its `package.blood` moves.
- **The client has a thread of its own**, with a channel in each direction. No reading may block it, as it also keeps the connection alive: a reading that finds no room is counted.

**What did not fit so well.**
- `Client.next` waited for the network only, so the program had to look at its outbox every 50 ms. `waker()` came out of this (ADR 0020), and
  now a small task carries each post over and wakes the client.
- A `Client` is linear, and the state of a leikari actor may not be. So the client is not supervised. It connects again by itself, so little is lost.
- kvisl counts time in the caller's unit, but what waits counts nanoseconds. The program still needs two clocks, but since
  `every_in`, which came out of this, the ticks are in its own unit.
- `Task.cancel` cancels the whole scope, not one task. The first version stopped its heartbeat before the keeper had ended, and
  a keeper that had just crashed then gave up its restart. The simulated scheduler does not show this. What never ends by itself is
  cancelled last.

**Checked by** a test of all but the network in virtual time, one on real threads for the end, and by `showcase/check.sh` against Mosquitto, with a restart of the broker.
