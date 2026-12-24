# 0002: The decoder keeps one packet and fails for good

**Decision.** `Decoder` buffers raw bytes and runs `decode` on them. After an error it drops its
buffer, ignores further bytes and answers every call with the same error.

**Why.** After a malformed packet there is no known boundary to resume at, and 4.8 asks for the
connection to be closed. A decoder that could be used again would invite skipping bytes.

**Bound.** One packet of at most `max_packet` bytes plus the last feed, as long as the caller empties
it with `next` between feeds. The split properties check this bound.

**Cost.** `decode` starts again from the first byte of an incomplete packet. It stops at the length
field until the packet is whole, so a packet that arrives in n pieces costs n short reads and one
full decode, not n full ones.
