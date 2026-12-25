# 0018: A large window costs no more than a small one

**Problem.** Each publish and each acknowledgement went through everything under way: to find a free identifier,
to look for publishes to send again, and to close the gap in the list. With a window of 1000 a QoS 1 publish took
8.4 µs of work, with 20 it took 0.3 µs.

**Decision.**

- **The list** keeps the place of a publish that ends at the front, empty, until half of the places are. Servers
  answer in the order of sending (4.6), so that is the usual case. One that ends in the middle still moves the rest.
- **Identifiers.** The session counts once how many are free from `next_id` on, and hands those out before it
  counts again. New exchanges only take from there, so the count stays true. It gives the same identifiers as before.
- **Sending again** is looked for only after a reconnect with MQTT 5.

**Not part of the state.** All of this could be found out again from the lists. So `Eq` and `Hash` leave it out, and
the model checker does not tell two sessions apart by it. Saved sessions do not hold it either.

**Result.** 0.43 µs with a window of 1000 and 0.21 µs with 20, from `just bench`. Checked against a plain list with a
property test, with identifiers that go around twice while three stay in use, and by the model of milestone 4.
