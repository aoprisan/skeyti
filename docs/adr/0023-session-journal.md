# 23. Adding changes to the session file

**Problem.** Every save wrote the whole session (ADR 0006). With a long queue, a publish of a few bytes cost as many as everything
that waited. That is slow, and wears out flash memory.

**Decision.** `Session.changes` gives what is new since the last save as one record, and `Store.append` adds it to the file.

- **One file, not two.** A whole save still replaces the file in one step, and its records go with it. With a file for the records beside
  it, a crash between the two could put old records on a new session.
- **A record holds what is small in full, and what is large once.** Identifiers and stages are written as they are. The topic and payload of a publish
  are written when it is new; after that its ticket stands for it. Only what left the queue is a true difference. So the session does not have to log every
  step it takes, which could be forgotten in one place.
- **Time.** A record says how long the session has run since the last. That ages everything in the queue at once (ADR 0021).
- **When to write all again.** When the records are as long as the whole save before them, and at least 64 KiB; at the first save of every run; and after an
  addition that failed, since a part of it may be there. So at most about twice what is needed is written, and stored.
- **A last record that is not whole is dropped.** Each is synced before anything is sent, so nobody was told of it. Damage before the last record
  makes the file `Damaged`, as before: going on without what follows could deliver a QoS 2 message twice.

**Costs.**

- Damage to the last record itself looks like a power cut, and is taken for one. Before, any damage was found. A `Store` that loses the end of what it
  was given breaks QoS 2 without a word.
- A program with a `Store` of its own has to write `append`. One that cannot add may fail there: then all is saved, as before.
- A synced write each time remains. That is the promise, and only grouping publishes makes it cheaper: those between two calls of `next` share one.

**Measured** with 1000 publishes of 1 KB, each saved by itself while there is no server: 7.1 MB written instead of 523 MB, in 0.1 s instead of 1.0 s.

**Checked by** the model, which compares a file with records to a whole save after every step (`journal`); by random walks, cut and damaged files in
`journal_tests.blood`; there too with the power cut before and after every write of a `FileStore` on a simulated disk; and by
`interop/killer.py`.
