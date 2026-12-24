# 0007: WebSocket as a layer between the socket and the decoder

**Why this one.** (TLS came later, ADR 0016.) Blood 0.0.22 has no TLS in its standard library, only the primitives and the machine's
root certificates. TLS would mean a second unaudited package, or our own. MQTT 5 is a decision of its
own. WebSocket needs neither.

**Decision.** `WebSocket` in `websocket.blood` is pure, like the decoder. Bytes from the socket go in,
MQTT bytes come out for `Decoder`, and answers to pings and closes come out for the socket. The session
does not know it exists. `ClientOptions.websocket` turns it on, and TCP users pay nothing.

**Nothing is collected.** MQTT 3.1.1 section 6 lets a packet spread over frames and a frame hold many
packets, so payload goes straight to the decoder, which has its own limit. A frame may claim 2^63 bytes
and costs nothing. What is held back is the response head, 8 KiB at most, and control frames, 127 bytes at
most.

**Strict.** Everything RFC 6455 says a client must fail on ends the connection: a wrong accept value,
extensions we did not offer, masks, reserved bits, lengths not in the shortest form. So does a server
that does not agree to `mqtt`. A refused upgrade is tried again with the usual waits, because a proxy
answers 502 or 503 while its server restarts. Redirects are not followed.

**Randomness.** Masks have to be unpredictable (RFC 6455, 5.3 and 10.3). Drawing them where they are used
would make `next` and `close` need `Random` for everyone. Instead `WebSocket.new` draws 32 bytes once, and
each key and mask is SHA-256 of those and a counter. Masks are not encryption: anyone on the path reads
everything.

**One frame for each packet** from us. Simple, and every server has to take it.

**When CONNECT goes out.** Only after the server agreed. A connection cut during the upgrade therefore
leaves no doubt in the sense of ADR 0004.

**Left out.** `wss://`, compression, extra request headers such as cookies or tokens, and the server's
half.
