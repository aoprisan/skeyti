# 0017: Routes, for programs with many subscriptions

**Problem.** A message does not say which filter it came for. MQTT 5 can say it (`subscribe_as`, ADR 0011), but
3.1.1 cannot, and not every server does. A program with many subscriptions had to try `matches` on each.

**Decision.** `Routes<T>` holds filters, and a value of the program's own for each. `find(topic)` gives the values of
all that select the topic, in the order they were added. The filters stand in a tree, one level of the topic at
each step, so what does not fit is never looked at. With 1000 filters `find` took 0.15 µs, and trying each 9.5 µs.

**Apart from the client.** Nothing connects the two: `Client.subscribe` and `Routes.add` are two calls. Subscribing
is asked for again after a reconnect and can be refused, while routes stay. A value instead of a function, because
0.0.22 cannot store a closure, and a program can `match` on an enum of its own.

**Rules.** The same as `matches`: wildcards at the start leave out topics with `$` (4.7.2), and `a/#` selects `a`.
A shared subscription, `$share/group/filter`, stands for its filter, since that is what its messages look like.
What is not a filter is refused.

**Hostile topics.** The topic comes from the network. Each node of the tree is reached on one way only, so the work
is bounded by the filters and the length of the topic.

**The price.** `remove` builds the tree again. Programs subscribe rarely and look up often.
