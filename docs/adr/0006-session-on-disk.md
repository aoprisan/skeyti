# 0006: Save the session before speaking

**Problem.** A process that restarts with `clean_session: false` meets a server that remembers more than
it does. Messages get lost or are delivered twice at QoS 2 (ADR 0003, and `ClientRestarts` in the model).

**Rule.** Nothing goes to the server before the state it depends on is on disk. A PUBREL that went out
but was not saved is the clearest case: the server frees the identifier, the restarted client sends the
PUBLISH again, and the server takes it for a new one. The model finds this in twelve steps.

**The session stays pure.** `Session.save` gives bytes, `Session.restore` takes them, and `needs_save`
says when. `Client` saves before it takes packets, once for everything that changed in one turn. If a save
fails it hangs up with `Down.Storage` and tries again later.

**A `Store` service, not a path in the options.** The default, `NoStore`, keeps nothing. `FileStore`
needs `std.sys.Fs`, and the client itself cannot touch files. Blood 0.0.22 still wants every program that depends on
skeyti to grant `.Fs`, because it checks a fetched package where the layer is defined.

**The whole state every time, not a journal.** `std.sys.Fs.write` replaces a file atomically and syncs
it, so a save is there or not, and nothing has to be replayed or compacted. The price is that every save
writes everything unfinished, including the queue: with many large queued messages that is a lot of
writing. A journal could come later behind the same `Store`.

**A CONNECT without an answer** is saved as a doubt before it goes out, so ADR 0004 holds across a
restart.

**The application's side.** A message or outcome stays saved until the application calls `next` again.
If the process dies while handling one, it comes again, with `dup` set on a message. Nobody but the
application can close that gap, because only it knows whether it was done. QoS 2 messages are struck off
one by one; QoS 1 messages and outcomes when the last waiting event is taken, so more of those may
repeat.

**Closing keeps.** With a store, `close` gives nothing up: open publishes and unread messages wait for the
next run.

**What it does not do.** The bytes are not encrypted, and hold topics and payloads (no user name, password
or will). A checksum finds damage, not tampering. Nothing stops two processes from using one file, or one
file from being used with another server. Putting back an old copy of the file breaks QoS 2 as losing it
does.
