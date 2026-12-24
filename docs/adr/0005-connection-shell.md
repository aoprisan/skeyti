# 0005: One thread, one `next`

**Decision.** `Client` owns a non-blocking socket and a poller, and works only inside `next` and
`close`, on the caller's thread. It needs `Net`, `Poll` and `Clock`, nothing else. There are no
callbacks and no background tasks.

**Why.** The state machine stays the only place where MQTT happens, and `std.sim.NetEnv` can run the
real client on a virtual clock. The price is that the application has to call `next` at least as often
as keep-alive needs.

**Linear.** `Client` has to be closed, or the program doesn't compile. `close` reports what became of
every open publish, so the last outcome cannot get lost either. `errdefer { let _ = c.close() }` covers
the early exits.

**Bounded.** Above 64 KiB of unwritten bytes nothing more is encoded and nothing more is read. While
the application has unread events nothing is read either. A server that floods or stalls us meets TCP
back-pressure.

**Reconnecting.** Waits double from `first` to `max`, each shortened at random by up to half. They
start over only once a connection outlived the last wait: a server that accepts and hangs up, or a
second client with our identifier, must not cause a tight loop. Refusals other than "server unavailable"
stop the client, because trying again gives the same answer.

**Closing.** DISCONNECT goes out, then the write side is shut, then we read until the server hangs up,
for at most a second. Closing with unread input would reset the connection, and the server could miss
the DISCONNECT and publish the will.

**Addresses.** `Client.new` takes a `SocketAddr`. Looking names up would block and need `Dns`, so it is
the caller's to do.
