# 24. Subscribing again by itself

**Problem.** When the server lost the session, the program had to subscribe again after `Connected { session_present: false }`. One that
forgot heard nothing any more, and no error said so. Doing it as told was not enough either:

- The connection ends before SUBSCRIBE arrives. The server has a session by then, so the next `Connected` says `session_present: true`, and
  nobody subscribes.
- A CONNECT is never answered. The session that is present next time can be a new one without subscriptions (ADR 0004).

**Decision.** `Options.resubscribe`, off by default. With it the session keeps what `subscribe` and `subscribe_as` were given (`wishes.blood`).

- **When it asks:** for everything when no session is present, or when it is in doubt; otherwise for what was never answered. An intact session is
  not asked again, as that would bring every retained message again (3.8.4).
- **Also while offline.** One `subscribe` right after `Client.new` is enough. At most 64 may wait for their first answer.
- **No new event.** Each answer is a `Subscribed` with the ticket of the call, so a program sees when the server now says no. A server whose
  limits forbid a subscription is not asked; the grants then are `Refused`. The next connection is asked again, also
  when the session is still there.
- **The last word on a filter counts.** One subscribed twice is kept once, as the server does it (3.8.4), unless the later was refused.
- **Before the publishes.** After CONNACK the subscriptions go first, so that an answer to a publish that waited is heard.
- **Off by default.** A program that subscribes itself would otherwise get two `Subscribed` for each. That does no harm, but it is a surprise.

**Not saved.** Which filters a program wants is in its code, and may be different in its next version. So a new process subscribes once, whatever
session there is. A filter that only the last version wanted stays with the server until it is unsubscribed.

**Limits.**

- `unsubscribe` still needs a connection. When that ends before the answer, `RequestLost` says so as before: the filter is not wanted any more, but the
  server may still have it.
- What was published while the server had no subscription is lost. Nothing in MQTT can bring it back.
- `EdgeNode` and `HostApp` turn it off. Sparkplug says when they have to subscribe, and they do.

**Checked by** `resubscribe_tests.blood`: known cases, and a property that cuts connections anywhere, loses sessions, and compares the server's list
with the program's in the end.
