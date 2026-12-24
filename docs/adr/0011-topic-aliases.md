# 0011: Topic aliases and subscription identifiers

**Decision.** The session uses topic aliases by itself, both ways, and no application ever sees one.
`Options.aliases_in` is how many the server may use, `Options.aliases_out` how many the client uses if the
server allows as many. Both are 0 unless asked for, and with MQTT 3.1.1 anything else is `NotInVersion`.

**Why hidden.** An alias only means something on one connection (3.3.2.3.4). A message that is queued, saved
or sent again would carry one that is wrong by then. So `take_packet` puts ours in as the packet leaves, when
the order is final, and `delivered` takes the server's out before anything else, also for a message it then
drops as a duplicate. Saved sessions only hold topics. `TopicAlias` on a message to publish, and
`TopicAliasMaximum` in `Connect.properties`, stay refused: there is one way to ask.

**Which topics.** The first ones published on a connection, until the aliases are used up; nothing is
replaced. That suits a device with a few long topics. One that publishes to ever new topics gains nothing and
loses three bytes for each alias. Topics of up to three bytes go as they are. So does one that the alias would
push over the server's packet limit.

**What it costs.** Each of the server's aliases can hold a topic of 65535 bytes: `aliases_in` is the limit the
caller sets. Looking up one of ours goes through the list, so a few hundred are fine and 65535 are not.

**What is refused.** An alias over the limit, or alone and never explained on this connection, ends the
connection with `ProtocolError.TopicAlias`. mochi-mqtt 2.7.9 does the second after a reconnect. Guessing the
topic could deliver a message under a wrong one, so the client does not. Leave `aliases_in` at 0 with it.

**Subscription identifiers.** `subscribe_as` gives an identifier to the filters of one request, and
`Message.subscriptions` says which ones a message came for. They stay in the message's properties, also when
it is saved. A server without them (`SubscriptionIdsAvailable`) is not asked. After
`Connected { session_present: false }` they are gone with the subscriptions.
