# skeyti

An MQTT 3.1.1 and MQTT 5 client for Blood, with a Sparkplug B edge node and host application.

**Experimental.** Blood is early pre-alpha, and so is this package. Do not use it to control real equipment.

The name: Icelandic for "message" or "telegram".

**[Tutorials and guides](docs/README.md)**: first messages, surviving crashes, TLS, Sparkplug, how it works, and what to do when it does not.

## Status

Version 0.3, for Blood 0.0.27 only. Within the limits below it is meant to be complete and to stay up, and this is what is checked:

- **On every push:** all tests in dev and release, also with the address and thread sanitizers; the tutorials, Mosquitto with cut
  connections and killed clients, TLS, SCRAM, and Sparkplug against another implementation.
- **Every night:** the property tests with thousands of inputs that nobody has tried, and the connection tests on new bad networks.
- **By model:** the QoS promises, over every order of events in a small world (`model_tests.blood`).

What we cannot give is what Blood itself does not have yet: a stable compiler, and cryptography that somebody has audited. How the
version numbers work is in the [changelog](CHANGELOG.md), how to report a weakness in [SECURITY.md](SECURITY.md).

## Limits

- **Blood's own TLS and cryptography are unaudited** and, in their authors' words, early pre-alpha and not for
  production. [TLS](#tls-experimental) here is built on them, so it is experimental: do not trust it with anything that matters. A
  proven TLS proxy next to the client is the safer way.
- **TLS is off unless you ask for it.** Without it everything travels in the clear, user names and passwords included.
- **The session is only in memory unless you provide a `FileStore`** ([below](#surviving-a-restart)).
  Without one, unfinished messages are gone when the process ends, and if it comes back with the same
  client identifier and `clean_session: false`, QoS 2 is no longer exactly once.
- **The session file is not encrypted.** It holds topics and payloads, readable by its owner. It never
  holds the user name or the password.
- **Every save is a synced write**, of what changed. That limits how many messages a second can be saved one by one; those published
  between two calls of `next` share one ([ADR 0023](docs/adr/0023-session-journal.md)).
- **`Acknowledged` means the server has it**, not that a subscriber does.
- **An outcome can be `Unknown`**: sent, and the connection's session ended before the answer. Nothing can
  tell whether the message was published. Sending it again may publish it twice.
- **One QoS 2 case stays open.** When the server loses its session and the next connection is cut before
  CONNACK arrives, a message from the server can be mistaken for an old one and dropped. Neither version of
  MQTT gives a client a way to tell ([ADR 0004](docs/adr/0004-session-present-in-doubt.md)).
- **Received messages are acknowledged when they are read from the network**, before your code has them.
  With a `FileStore` they are saved first, so a crash does not lose them. If work goes on after the next call of `next`, on another thread
  say, set `confirm: true` and call `Client.confirm` when it is done ([ADR 0022](docs/adr/0022-confirming.md)). A program that is killed between its work and
  `confirm` gets the message again, at QoS 2 too.
- **Subscriptions are not repeated for you unless you set `resubscribe: true`** ([ADR 0024](docs/adr/0024-resubscribe.md)). Without it, subscribe again
  after `Connected { session_present: false }`. Either way, what was published while the server had no subscription is lost.
- **The queue is bounded**: 1000 messages and 16 MiB unless you choose otherwise. When it is full, `publish` fails; nothing is dropped to make room.
- **You have to call `next` regularly.** There is no background thread, so nothing is sent, received or
  kept alive between calls.
- The masks in a WebSocket hide nothing. For `wss://` give both `websocket` and `tls`.
- **SCRAM hides the password, not the messages**, and without TLS whoever listens can still try passwords at
  leisure: use a long one. Names and passwords for it have to be printable ASCII.
- With MQTT 5 the time in the client's own queue counts towards a `MessageExpiry`, but only while the program runs, not across a restart
  ([ADR 0021](docs/adr/0021-queue-limits.md)).
- **Sparkplug without metadata and extensions.** Edge nodes and hosts can have several servers.
  The official test kit was not run. Values that change while the node is offline are lost, except the last
  of each metric, unless you keep them yourself.
- **Looking up a name blocks.** `next` can then take longer than its timeout, and nothing can end it, but only while there is no
  connection. Give an address if that is too long. Without TLS nothing proves that the name led to your server.
- **Do not go back from this version's session file to an older one's.** It reads old files; old versions refuse its files.
- Tested on Linux, against the simulated network and Mosquitto 2.0.18, for SCRAM with a plugin of our own in it. mochi-mqtt 2.7.9 was tried with MQTT 5
  and an uncut connection only. It answers QoS 1 publishes with a reason code that MQTT 5 does not allow there, and
  this client hangs up on that; the test corrects it in the broker.
- **Mosquitto 2.0.18 can itself send a QoS 2 message twice** when the connection drops twice in a row at a bad
  moment. No client can tell. `interop/stepped_back.py` says how.

## Use

```blood
fn report() needs { std.sys.Net, std.sys.Dns, std.sys.Poll, std.sys.Clock, skeyti.Store } fails { skeyti.EncodeError, skeyti.RestoreError, std.sys.IoError, skeyti.PublishError } {
    let connect = skeyti.Connect { client_id: "greenhouse-7", clean_session: false }
    let c = skeyti.Client.new(.Name { host: "broker.example", port: 1883 }, skeyti.ClientOptions { session: skeyti.Options { connect: move connect } })?
    errdefer { let _ = c.close() }
    // Queued until there is a connection.
    let _ = c.publish(skeyti.Message { topic: "greenhouse/7/temperature", payload: std.bytes.of_str("21.5"), qos: 1 })?
    while c.unfinished() > 0 && !c.is_stopped() {
        match move c.next(skeyti.SECOND) {
            .Some(.Published { outcome: .Acknowledged, .. }) => (), // the server has it
            .Some(.Published { outcome: .Unknown, .. }) => (),      // nobody can tell
            .Some(.Disconnected(_)) => (),                          // reconnects by itself
            _ => (),
        }
    }
    let _ = c.close()
}
```

`Client` is linear: a program that forgets to `close` it does not compile. `close` returns the outcome of
everything still open.

### With other threads, and at the end

One thread owns the client. Others put what they want to publish in a `std.sync.Channel` and then wake it:

```blood
let w = c.waker()?          // on the thread of the client; `release` it at the end
outbox.send(text)?          // on another thread: first the message,
w.wake()                    // then the wake. `next` returns `None` at once, and the client looks into the channel
```

When the task scope around the client is cancelled, `next` returns too and `is_stopped()` is true, so the loop above ends and
`close` says goodbye. To end at SIGTERM or Ctrl-C, watch `std.sys.Signals`: [`examples/service.blood`](examples/service.blood) does it.

### Many subscriptions

A message does not say which filter it came for. `Routes` tells you, however many there are:

```blood
let routes = skeyti.Routes.new<Job>()        // Job is an enum of yours
routes.add("plant/+/temperature", .Record)?
routes.add("plant/#", .Show)?
for job in routes.find(message.topic) { ... }
```

## Surviving a restart

`skeyti.Store` is where the client keeps its session. By default that is nowhere. Provide a file, and
give your own package the `.Fs` capability:

```blood
provide { skeyti.FileStore("/var/lib/greenhouse/session") } { report(at)? }
```

- Nothing is sent before the state it depends on is on disk.
- A publish is on disk after the next call to `next`; `is_saved` tells. Its `Ticket.number` is the same
  after a restart.
- Calling `next` says that you are done with the last event. If the process dies before that, the event
  comes again, a message with `dup: true`. This holds for QoS 2 as well, one message at a time.
- `close` gives nothing up: what is unfinished waits for the next run.
- If saving fails, the client hangs up with `Disconnected(.Storage)` and tries again.
- Use one file for each client identifier and server, from one process at a time. Deleting it, or putting
  back an old copy, is like losing the session.

`examples/restart.blood` is a program that can be killed at any moment.

## Where the server is

`.Address(at)` with a `std.sys.SocketAddr`, `.Name { host, port }`, or `skeyti.Place.parse("broker.example:1883")` for
text from a user. A name is looked up before every attempt to connect, and all its addresses are tried before the
client waits. `Disconnected(.Lookup(why))` says that there was none; the client keeps trying
([ADR 0015](docs/adr/0015-host-names.md)). Your program needs `std.sys.Dns` and the `.Net` capability.

## Over a WebSocket

```blood
skeyti.ClientOptions { session: options, websocket: .Some(skeyti.WebSocket.new("broker.example:8080", "/mqtt")?) }
```

`Client.new` still takes the place to connect to. The host here is for the request. `WebSocket.new`
needs `std.sys.Random`; nothing else does but `Scram.new` and making a `Tls`.

## TLS, experimental

Read the first of the [limits](#limits) before you use this.

```blood
fn private(move session: skeyti.Options) -> skeyti.Client
    needs { std.sys.Fs, std.sys.Random, std.sys.Poll, std.sys.Clock, skeyti.Store }
    fails { skeyti.TlsError, skeyti.EncodeError, skeyti.RestoreError, std.sys.IoError, std.os.Errno }
{
    let tls = skeyti.Tls.trusting(std.sys.Fs.read("/etc/greenhouse/ca.pem")?)?
    skeyti.Client.new(.Name { host: "broker.example", port: 8883 }, skeyti.ClientOptions { session, tls: .Some(tls) })?
}
```

- `Tls.trusting(pem)` trusts the authorities in `pem` and nobody else. `Tls.system()` trusts whom the machine trusts,
  and needs `std.sys.TlsRoots`.
- The server has to prove the name or address in its `Place`, or the one you give to `expect_name`. This check cannot be
  switched off, and the client never falls back to plain text. Until it is done nothing of MQTT is sent.
- `Disconnected(.Tls(why))` says what is wrong. The client keeps trying, as a certificate can be renewed.
- TLS 1.3 only. No client certificates, so no servers that want one, such as AWS IoT Core with its usual login. Nobody is asked
  whether a certificate was revoked.
- Make a new `Tls` for every client, do not copy one: copies could use the same keys.
- Mosquitto is slow over TLS, up to 40 ms at a time, without `set_tcp_nodelay true` in its configuration.

Every program that depends on skeyti has to grant what the TLS package names, used or not:

```blood
caps: [.Net, .Clock, .Random, .Fs],
deps: [Dep { name: "skeyti", source: .Git { url: "https://github.com/aoprisan/skeyti", tag: "v0.3.2" }, caps: [.Net, .Clock, .Random, .Fs] }],
grants: [Grant { source: .Blood, via: ["skeyti", "tls"], caps: [.Fs] }],
```

The decisions are in [ADR 0016](docs/adr/0016-tls.md).

## MQTT 5

```blood
fn careful(client_id: str) -> skeyti.Options {
    skeyti.Options { connect: skeyti.Connect { client_id: client_id.clone(), clean_session: false, version: .V5, properties: [.SessionExpiry(3600)] } }
}

fn reading() -> skeyti.Message {
    skeyti.Message { topic: "greenhouse/7/temperature", payload: std.bytes.of_str("21.5"), qos: 1, properties: [.MessageExpiry(60), .User { name: "unit", value: "C" }] }
}
```

MQTT 3.1.1 stays the default. With `version: .V5`:

- Messages, the will and CONNECT carry `properties`. MQTT 3.1.1 refuses them instead of dropping them.
- The client keeps to the limits the server names: publishes in flight, highest QoS, packet size, retained
  messages, keep-alive. `Client.server_properties` shows what the server said.
- A publish can end as `Refused` with the server's reason. That means it was not published. If it had been
  sent twice, the outcome is `Unknown` instead.
- A publish that waits in the queue for longer than its `MessageExpiry` ends as `Expired` and is not sent. So a device that was offline does
  not report an old reading as a new one.
- `clean_session: false` keeps the session for ever, as in 3.1.1, unless you set a `SessionExpiry`.
- When the server hangs up it can say why: `Disconnected(.Told { reason })`. If another client took over the
  session, this one stops.
- There is no falling back to 3.1.1 with a server that does not know MQTT 5: the client stops with
  `Refused(.ProtocolVersion)`.

- `subscribe_as(filters, 7)` makes the server say with every message which subscription it came for:
  `message.subscriptions()` then has 7 in it.
- Long topics can go over the wire once and then as a number. Set `aliases_out` in `skeyti.Options` to how many
  topics that is worth, and `aliases_in` to how many the server may shorten. Your code only ever sees topics.

The decisions are in [ADR 0008](docs/adr/0008-mqtt-5.md) and [ADR 0011](docs/adr/0011-topic-aliases.md).

### Proving who you are

A server of MQTT 5 can ask for more than a password in the clear. With SCRAM-SHA-256 the password is never sent, and the
server has to prove that it knows it too, before the client sends anything:

```blood
fn login(password: str) -> skeyti.Options needs { std.sys.Random } fails { skeyti.ScramError, std.os.Errno } {
    let scram = skeyti.Scram.new("greenhouse-7", password)?
    skeyti.Options { connect: skeyti.Connect { client_id: "greenhouse-7", version: .V5 }, auth: .Some(.Scram(scram)) }
}
```

- The client logs in by itself on every connection. If the server is not the right one there is a
  `Disconnected(.Login(.WrongServer))`, and it tries again later.
- For any other method, such as a token, use `Auth.Own { method, data }`. If the server asks back, `next` gives
  `Challenged { data }`: call `answer` within `reply_timeout`. Whether to believe the server is then up to you.
- Before a token runs out, call `set_auth` with a new one and `reauthenticate`. `Reauthenticated` says that it worked.
  A server that hangs up because the token ran out, as "not authorized", stops the client for good.
- Behind `EdgeNode` and `HostApp` SCRAM works, and so does a method for which the server never asks back.

The decisions are in [ADR 0014](docs/adr/0014-enhanced-authentication.md).

## Sparkplug

```blood
fn tank(move at: skeyti.Place) needs { std.sys.Net, std.sys.Dns, std.sys.Poll, std.sys.Clock, skeyti.Store } fails { skeyti.sparkplug.EdgeError, skeyti.EncodeError, skeyti.RestoreError, std.sys.IoError } {
    let client = skeyti.ClientOptions { session: skeyti.Options { connect: skeyti.Connect { client_id: "plant-tank-7" } } }
    let options = skeyti.sparkplug.EdgeOptions { group: "plant", node: "tank-7", aliases: true, client: move client }
    // Everything that will ever be reported is declared first.
    let n = skeyti.sparkplug.EdgeNode.new(move at, move options, [skeyti.sparkplug.Metric { name: "level", value: .Double(0.0) }])?
    errdefer { n.close() }
    n.add_device("pump", [skeyti.sparkplug.Metric { name: "on", value: .Boolean(false) }])?
    while !n.is_stopped() {
        n.report(.None, [skeyti.sparkplug.Reading { name: "level", value: .Double(1.5) }])?
        match move n.next(skeyti.SECOND) {
            .Some(.Command { device, writes, .. }) => (), // a host wants values written: check them, do it, report back
            .Some(.CannotListen) => break,                // the server refused the subscriptions
            _ => (),
        }
    }
    n.close()
}
```

`skeyti.sparkplug` follows the Eclipse Sparkplug 3.0 specification. The node looks after the connection, the
births and deaths, the sequence numbers and requests for a rebirth.

- `report` sends at once while the node is live. Offline, the last value of each metric waits for the next
  birth. Send older values with `report_history` after `Born`.
- With `primary_host` the node is silent until that host is online.
- `others` in `EdgeOptions` are more servers. The node is on one at a time and goes on to the next when its server
  is gone, refuses it, or has no primary host. A host can send it on with `Node Control/Next Server`.
- Sparkplug has no acknowledgements: values go at QoS 0, and nobody tells you whether they arrived.
- Anyone who may publish to the server can send commands. Check every value before it moves something.

Values can be compound: a `Template` for a machine or a recipe, a `DataSet` for a table. Metrics and readings can
have `properties`, such as a unit, and a quality:

```blood
fn motors() -> Vec<skeyti.sparkplug.Metric> {
    let rpm = skeyti.sparkplug.Reading { name: "rpm", value: .Double(0.0) }
    let on = skeyti.sparkplug.Reading { name: "on", value: .Boolean(false) }
    let definition = skeyti.sparkplug.Template { members: [rpm, on] }
    let instance = skeyti.sparkplug.Template { of: .Some("Motor"), ..definition.clone() }
    let unit = skeyti.sparkplug.Property { name: "unit", value: .String("cm") }
    [
        skeyti.sparkplug.Metric { name: "Motor", value: .Template(definition) }, // the node's, given to `EdgeNode.new`
        skeyti.sparkplug.Metric { name: "motor-1", value: .Template(instance) }, // devices can have these too
        skeyti.sparkplug.Metric { name: "level", value: .Double(0.0), properties: [unit] },
    ]
}
```

- A report or a write can name just the members that changed; the others stay. `HostApp.current` has them all.
- Properties stay until they change. The quality does not: report `Quality.Bad.property()` with every value
  that is in doubt, or the value counts as good. A host reads it with `quality()`.

The other side is a host application:

```blood
fn control_room(move at: skeyti.Place) needs { std.sys.Net, std.sys.Dns, std.sys.Poll, std.sys.Clock } fails { skeyti.sparkplug.HostError, skeyti.EncodeError, skeyti.RestoreError, std.sys.IoError } {
    let client = skeyti.ClientOptions { session: skeyti.Options { connect: skeyti.Connect { client_id: "control-room" } } }
    let h = skeyti.sparkplug.HostApp.new(move at, skeyti.sparkplug.HostOptions { id: "control-room", groups: ["plant"], client: move client })?
    errdefer { h.close() }
    while !h.is_stopped() {
        match move h.next(skeyti.SECOND) {
            .Some(.DeviceBorn { node, device, .. }) => {
                // Sent, not done: the device did it when it reports the new value.
                h.write(node, .Some(device), [skeyti.sparkplug.Reading { name: "on", value: .Boolean(true) }]) ?? ()
            },
            .Some(.Data { node, device, readings, .. }) => (), // new values, in the order they were sent
            .Some(.NodeStale { node, .. }) => (),              // messages were lost: wait for the next birth
            _ => (),
        }
    }
    h.close()
}
```

- `current` gives the last value of a metric, and since when it is stale: because its node or device died,
  messages were lost, or the host was offline. That is the host's own doubt, apart from the node's `quality()`.
- The host asks for a rebirth by itself when it missed something. A node that was there before the host, does
  not wait for it and says nothing stays unknown until it speaks.
- Edge nodes name the host's `id` as their `primary_host`. No two hosts may share one.
- With several servers a host has to be on all of them: name the others in `HostOptions.others`. A node is alive on one of
  them, `server_of` says which, and commands go there. While the name of one server is looked up, nothing is heard from the others.

`examples/edge.blood` and `examples/host.blood` are whole programs. The decisions are in
[ADR 0009](docs/adr/0009-sparkplug.md), [ADR 0010](docs/adr/0010-sparkplug-host.md),
[ADR 0012](docs/adr/0012-sparkplug-compound-values.md), [ADR 0013](docs/adr/0013-sparkplug-servers.md) and [ADR 0025](docs/adr/0025-host-servers.md).

## Command line

```sh
blood build examples.pub_cli.main -o pub
blood build examples.sub_cli.main -o sub
./sub 127.0.0.1:1883 'greenhouse/#' 1 &
./pub 127.0.0.1:1883 greenhouse/7/temperature 21.5 1
```

Instead of `127.0.0.1:1883` both take a name, as `localhost:1883`, or `ws://127.0.0.1:8080/mqtt`, and with TLS
`mqtts://localhost:8883` or `wss://localhost:8443/mqtt`. `MQTT_CA_FILE` then names the file of authorities to trust instead of the machine's. Put `5:` in front for MQTT 5. A user name and password come from `MQTT_USER` and
`MQTT_PASSWORD`, those for SCRAM from `MQTT_SCRAM_USER` and `MQTT_SCRAM_PASSWORD`.

## Inside

| File | What it does | Needs |
|---|---|---|
| `lib.blood`, `packet.blood`, `codec.blood`, `properties.blood`, `codec5.blood`, `decoder.blood` | bytes to packets and back | nothing |
| `routes.blood` | which of many filters select a topic | nothing |
| `auth.blood` | SCRAM-SHA-256, and how an exchange begins | `Random`, once, in `Scram.new` |
| `session.blood`, `saved.blood`, `journal.blood` | identifiers, QoS, keep-alive, resending; the session, and what changed in it, as bytes | nothing; takes the time as an argument |
| `websocket.blood` | MQTT bytes into a WebSocket and out of it | `Random`, once, in `WebSocket.new` |
| `tls.blood` | TLS 1.3, by Blood's package `tls` | `Random`, once, when a `Tls` is made |
| `store.blood` | where the session is kept | `NoStore` nothing, `FileStore` `Fs` |
| `client.blood` | the socket, timers, reconnecting | `Net`, `Poll`, `Clock`, `Store` |
| `sparkplug_types.blood`, `sparkplug_payload.blood`, `sparkplug_walk.blood`, `sparkplug.blood`, `sparkplug_host.blood` | the Sparkplug payload, and edge node and host on top of the client | the payload and the rules nothing, `EdgeNode` and `HostApp` as the client |

`model_tests.blood` checks the QoS promises over every interleaving of a small bounded world, with the real
session code against a reference broker, crashes of the client included. The decisions are in `docs/adr`.

```sh
just setup     # install Blood 0.0.27
just ci        # check and test
just bench     # what the pure layers cost for each message
just docs      # does what the tutorials say; needs mosquitto, its clients, openssl 3 and python3
just interop   # against a local Mosquitto on 127.0.0.1; needs mosquitto, its clients and python3
just interop-mochi   # against a mochi-mqtt broker that it builds; needs go and python3
just interop-scram   # a SCRAM login at Mosquitto; also needs a C compiler and the headers of mosquitto and OpenSSL
just interop-tls   # TLS at Mosquitto and OpenSSL; needs openssl 3
just interop-sparkplug   # also needs paho-mqtt and pysparkplug for python3
just deep      # the property tests on 30 times as much new input, a few minutes
just showcase  # the greenhouse below; needs mosquitto and its clients
```

## A larger program

[`showcase/`](showcase/README.md) watches a greenhouse with skeyti, [kvisl](https://github.com/aoprisan/kvisl) for the averages and the silent
sensors, and [leikari](https://github.com/aoprisan/leikari) to restart what crashes.

## Licence

[MIT](LICENSE)
