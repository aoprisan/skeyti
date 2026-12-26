# 21. A queue that is bounded in bytes, and messages that get too old

**Problem.** A device that is offline for long fills its queue. Its bound was a number of messages, so a thousand large ones could take
more memory than there is. And a reading with a `MessageExpiry` of a minute went out an hour later as if it were new, with the whole minute
still to go.

**Decision.**

- **`max_queue_bytes`**, 16 MiB, beside `max_queue`. What counts is the remaining length of the PUBLISH: topic, payload and properties. When
  either is reached, `publish` fails with `QueueFull` as before. Nothing in the queue is ever dropped to make room: which one is worth less
  only the program knows. A message larger than the whole bound can still go out when it does not have to wait.
- **Waiting counts.** The session takes the whole seconds in the queue off the `MessageExpiry`. When none are left the publish ends as
  `Expired`, a new `Outcome`: the server never had it. It leaves the queue then, also while offline, and makes room.
- **A new outcome, not `NotSent`.** That one means "we gave up when you closed", and a program may well publish again. Here that would be wrong.
- **The session still gets the time as an argument.** `publish` takes none, so the count begins at the first call of `next` after it. The queue is
  gone through once a second, when a message with an expiry has come, and right before it goes out.

**Changed with ADR 0023.** The property itself is only brought up to date when the message leaves the queue. Until then the session knows when each is over.

**Limits.**

- What was sent once keeps its expiry, also for the second copy. It may have arrived, so it has to end with an answer (4.4), and from then
  on the time is for the server to count.
- The clock only runs while the program does. A `FileStore` keeps the time that was left when it last saved, so what waits through a restart can
  live longer than it should. The session knows no time of day, and a device without a battery has none to know.

**Saved sessions** have a fourth form, with the new outcome. The three older ones are still read; older versions refuse the new one.

**Checked by** `queue_tests.blood`: known cases, a property against a plain list, and a client on the simulated network that is offline first.
