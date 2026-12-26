# Reference

The options, calls and events of the client. The source has a comment on each of them: `blood show skeyti.Client.next`.
Times are in nanoseconds; `skeyti.SECOND` is one second.

## Where the broker is: `Place`

| | |
|---|---|
| `.Name { host: "broker.example", port: 1883 }` | Looked up before every attempt |
| `.Address(at)` | A `std.sys.SocketAddr`, never looked up |
| `skeyti.Place.parse("broker.example:1883")` | From text |

## `ClientOptions`

| Field | Default | |
|---|---|---|
| `session` | | `Options`, below |
| `max_packet` | 1 MiB | The largest packet to accept |
| `dial_timeout` | 10 s | For opening TCP, then TLS, then the WebSocket, each |
| `websocket` | `.None` | `WebSocket.new(host, path)` |
| `tls` | `.None` | `Tls.trusting(pem)` or `Tls.system()`. Experimental |
| `backoff` | 0.5 s to 60 s | `Backoff { first, max }` |

## `Options`

| Field | Default | |
|---|---|---|
| `connect` | | `Connect`, below |
| `window` | 20 | Publishes at QoS 1 and 2 on their way at once, 1 to 1024 |
| `max_queue` | 1000 | Publishes at QoS 1 and 2 that may wait |
| `max_queue_bytes` | 16 MiB | How large those may be together |
| `reply_timeout` | 10 s | For the answer to CONNECT and to a ping |
| `will_on_leaving` | `false` | Publishes the will also when you leave on purpose |
| `confirm` | `false` | `true`: messages at QoS 1 and 2 are acknowledged when you call `confirm` |
| `resubscribe` | `false` | `true`: subscriptions are kept, and repeated when the broker lost them |
| `aliases_in`, `aliases_out` | 0 | MQTT 5: long topics as numbers |
| `auth` | `.None` | MQTT 5: `.Scram(...)` or a method of your own |

## `Connect`

| Field | Default | |
|---|---|---|
| `client_id` | | Has to be unique at the broker |
| `clean_session` | `true` | `false` keeps the session when the connection ends |
| `keep_alive` | 60 | In **seconds**. 0 turns it off |
| `will` | `.None` | A message the broker publishes when you vanish |
| `username`, `password` | `.None` | |
| `version` | `.V311` | or `.V5` |
| `properties` | `[]` | MQTT 5 |

## `Message` and `Subscription`

`Message`: `topic`, `payload`, `qos` (0), `retain` (`false`), and for MQTT 5 `properties`.

`Subscription`: `filter`, `qos`, and for MQTT 5 `no_local`, `as_published`, `retained`.

## `Client`

| Call | |
|---|---|
| `Client.new(place, options)` | Does not connect yet. Reads the store |
| `next(timeout)` | Does all the work, and returns one event, or `None` after `timeout`, a wake or a cancelled scope |
| `publish(message)` | Gives a `Ticket` |
| `subscribe(filters)`, `unsubscribe(filters)` | Only while connected. With `resubscribe: true`, `subscribe` at any time |
| `subscribe_as(filters, id)` | MQTT 5: messages say which subscription they came for |
| `confirm(receipt)` | You are done with a message. `false` if it was too late: at QoS 1 it comes again |
| `unfinished()` | Publishes at QoS 1 and 2 whose end you have not seen |
| `is_online()` | Connected now |
| `is_stopped()` | Gave up for good, or its task scope was cancelled. Time to `close` |
| `waker()` | For other threads: `wake()` makes `next` return `None` early. `release` it at the end |
| `is_saved()` | A crash now would lose no publish |
| `connects()` | How often it has asked to be let in |
| `server_properties()` | MQTT 5: what the broker said when it let us in |
| `reconnect()` | Leaves and comes back |
| `set_will(will)`, `set_auth(auth)` | For the next connection |
| `answer(data)`, `reauthenticate()` | MQTT 5: enhanced authentication |
| `close()` | Says goodbye. Returns what was still open. Required |

## `Event`

| Event | When |
|---|---|
| `Connected { session_present }` | If `false`, subscribe again, unless `resubscribe` is on |
| `Disconnected { why }` | The connection ended or could not be made. See [Troubleshooting](troubleshooting.md) |
| `Received { message, dup, receipt }` | A message for you. With `confirm: true` the receipt is for `confirm` |
| `Published { ticket, outcome }` | A publish at QoS 1 or 2 has ended |
| `Subscribed { ticket, grants }` | One answer for each filter. It can be `Failed`. With `resubscribe: true` it comes again after each repetition |
| `Unsubscribed { ticket, reasons }` | |
| `RequestLost { ticket }` | The connection ended before the answer to a subscribe or unsubscribe |
| `Challenged { data }`, `Reauthenticated { data }` | MQTT 5: enhanced authentication |

## `Routes`

Tells which of your subscriptions a message came for. `T` is a type of your own.

| | |
|---|---|
| `Routes.new<T>()` | |
| `add(filter, value)` | Fails if it is not a filter |
| `find(topic)` | The values of all filters that select the topic, in the order added |
| `remove(filter)` | Says how many went |
| `matches(filter, topic)` | For a single filter, without `Routes` |

It does not subscribe: call `client.subscribe` as well.

## `Outcome`

| | The broker has it? | |
|---|---|---|
| `Acknowledged` | yes | |
| `Unknown` | nobody can tell | [Why](how-it-works.md#why-there-is-an-unknown) |
| `NotSent` | no | It never left the queue |
| `Refused { reason }` | no | MQTT 5 |
| `Expired` | no | MQTT 5: it waited for longer than its `MessageExpiry` |

## `Store`

| | |
|---|---|
| nothing, or `skeyti.NoStore` | The session ends with the program |
| `provide { skeyti.FileStore("path") } { ... }` | It survives. Needs `std.sys.Fs` |
| a layer of your own | Has `keeps`, `load`, `save` and `append` |

## What a program needs

| For | `needs` |
|---|---|
| any client | `std.sys.Net, std.sys.Dns, std.sys.Poll, std.sys.Clock, skeyti.Store` |
| a WebSocket, SCRAM, TLS | also `std.sys.Random` |
| `Tls.system()` | also `std.sys.TlsRoots` |

Sparkplug is in the [README](../../README.md#sparkplug).
