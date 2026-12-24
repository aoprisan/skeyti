# 0014: Enhanced authentication

**Decision.** `Options.auth` adds an authentication method to CONNECT and follows it with AUTH packets (MQTT 5,
4.12). There are two kinds. `Auth.Scram` is SCRAM-SHA-256 (RFC 5802, RFC 7677), and the session does all of it.
`Auth.Own` is any other method: the session keeps the turns, and the program answers `Event.Challenged`.

**Why SCRAM is built in.** Every connection needs a fresh nonce, and the server has to be checked before anything is
sent: a program that learns of `Connected` from an event is too late, the queue is on its way. With SCRAM the
session says `Connected` only once the server's signature is right. With `Own` it cannot know what is right,
and says so. SCRAM is also the method the MQTT standard uses as its example.

**What SCRAM does not do.** Without TLS it keeps the password off the wire, but not the messages, and whoever listens can
try passwords offline. There is no channel binding. A name or password must be printable ASCII, because the rest
needs SASLprep; it is refused, not passed on. The primitives are Blood's own and unaudited.

**The server's numbers have limits.** Fewer than 4096 rounds is refused, as an impostor would ask for few. More than
`max_iterations` is refused too, because `next` does nothing else meanwhile. The result is kept for the next connection.

**Randomness.** `Scram.new` draws once, as `WebSocket.new` does, so that the session stays pure. A nonce is a hash of that
seed, the time and a counter. The time is there because a program may use copies of one `Scram`.

**Time.** The whole exchange has to fit in `reply_timeout`. A server that asks for ever does not get for ever.

**After a failure.** A refusal ends the client, as any other. A server that cannot sign (`Down.Login`) does not: the client says so
and tries again, or anybody who can answer once in the server's place could switch it off for good.

**Again on a live connection.** `set_auth` then `reauthenticate` brings a new token without a reconnect (4.12.1).
Meanwhile the client sends nothing but AUTH. The standard allows more, but Mosquitto 2.0.18 answers any other packet
with a hang-up (`mosq_cs_reauthenticating` in its sources). What piles up is bounded by what an honest server can cause.
Leaving does not wait.

**Strict about the method.** AUTH and CONNACK have to name the method of CONNECT, and may name none if it did not. A server
that ignores the method has not checked it, so the client does not go on.

**Secrets.** `Auth` cannot be printed, `Secret` prints its length, and the saved session has none of it. They stay in
memory while the client lives: the next connection needs them.

**Tested** with the example of RFC 7677 and against Mosquitto with a plugin that uses OpenSSL (`interop/scram.sh`).
No broker with a SCRAM of its own was tried.
