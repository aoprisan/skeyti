# 20. Waking the client, and ending it

**Problem.** `next` waited for the network and nothing else. A program with threads had to come back every few
milliseconds to see whether there was something to publish (ADR 0019). And cancelling the task scope around a client did
nothing: in a trial `next` went on returning `None` after each full timeout for the 21 seconds that we watched, so
`while !c.is_stopped()` never ended.

**Decision.**

- **`waker()`** gives Blood's `std.sys.Waker`, on the poller that the client already has. `next` then returns `None` early. It is
  not an event: `None` already means "look around and call again", and every program handles it. A wake while nobody waits is
  kept, and several count as one. So the order is: put the message in the channel first, then wake.
- **A cancelled scope** makes `next` return `None` at once, and `is_stopped()` true. The usual loop then ends by itself and reaches
  `close`, which still sends what is queued for up to a second and says goodbye, so the will is not published. A second question,
  `is_cancelled()`, would have been more exact, but every existing loop would have gone on for ever without it.
- **An event wins.** If there is one, `next` returns it, and the wake stays for the next call.
- **`EdgeNode` and `HostApp`** pass both on. Their own reconnecting asks whether the client gave up, not `is_stopped`.
- **Signals are the program's.** The library installs no handler. `examples/service.blood` shows how to end at SIGTERM.

**Not done.** Looking up a name still blocks, and neither a waker nor a cancelled scope ends that.

**Checked by** `waker_tests.blood` on the simulated network; `examples/threads_tests.blood` with real threads and sockets, as Blood's
simulated scheduler never reports a cancelled scope; and `interop/run.sh`, which sends SIGTERM to the example. Without the wake or
without the cancellation the tests fail.
