# 1. First messages

You will write two programs: a thermometer that sends readings, and a display that shows them.

```mermaid
flowchart LR
    T["thermometer<br/><i>publishes to</i><br/>greenhouse/7/temperature"] -- "21" --> B(("broker<br/>Mosquitto"))
    B -- "21" --> D["display<br/><i>subscribes to</i><br/>greenhouse/+/temperature"]
```

The two never talk to each other. Both know only the **broker**, the server in the middle. A message has a **topic**, which
is a path like `greenhouse/7/temperature`, and a **payload**, which is any bytes. A subscriber names a **filter**: `+` stands for
any one level, and `#` at the end for everything below.

## What you need

- Linux or macOS. skeyti was tested on Linux.
- Blood 0.0.27. With [just](https://just.systems) and a clone of skeyti, `just setup` installs it. Then put `~/.blood/bin` on your `PATH`.
- [Mosquitto](https://mosquitto.org), the broker, with its command line clients: `apt install mosquitto mosquitto-clients` or
  `brew install mosquitto`.

## Start a broker

In a terminal of its own:

```sh
printf 'listener 1883 127.0.0.1\nallow_anonymous true\n' > open.conf
mosquitto -c open.conf
```

It lets anybody in, but only from this machine. If it says that the address is in use, your system runs a Mosquitto
already; stop that one first.

## Make a package

```sh
blood new greenhouse
cd greenhouse
```

Replace `package.blood` with this:

<!-- file: package.blood -->
```blood
Package {
    name: "greenhouse"
    version: "0.1.0"
    entry: "greenhouse.main"
    deps: [Dep {
        name: "skeyti",
        source: .Git { url: "https://github.com/aoprisan/skeyti", tag: "v0.3.1" },
        caps: [.Net, .Clock, .Random, .Fs],
    }]
    grants: [Grant { source: .Blood, via: ["skeyti", "tls"], caps: [.Fs] }]
}
```

- `tag` names the release of skeyti to use.
- `caps` are the capabilities skeyti may use: network, clock, random numbers, files. Blood lets no package have one that you did not grant.
- `grants` does the same for the TLS package that skeyti uses. It is needed even if you never use TLS.

Then fetch it:

```sh
blood pkg lock
```

## The thermometer

`thermometer.blood`:

<!-- file: thermometer.blood -->
```blood
namespace greenhouse.thermometer

pub fn main() needs { std.sys.Net, std.sys.Dns, std.sys.Poll, std.sys.Clock, std.sys.Stdio, skeyti.Store }
    fails { skeyti.EncodeError, skeyti.RestoreError, skeyti.PublishError, std.sys.IoError }
{
    let connect = skeyti.Connect { client_id: "thermometer" }
    let options = skeyti.ClientOptions { session: skeyti.Options { connect: move connect } }
    let c = skeyti.Client.new(.Name { host: "localhost", port: 1883 }, move options)?
    errdefer { let _ = c.close() }

    for degrees in 20..23 {
        let payload = std.bytes.of_str("$degrees")
        let _ = c.publish(skeyti.Message { topic: "greenhouse/7/temperature", payload, qos: 1 })?
    }
    while c.unfinished() > 0 && !c.is_stopped() {
        if c.next(skeyti.SECOND) is .Some(event) { std.sys.Stdio.write_out("$event\n")? }
    }
    let _ = c.close()
}
```

```sh
blood run greenhouse.thermometer.main
```

```text
Event.Connected { session_present: false }
Event.Published { ticket: Ticket { n: 1 }, outcome: Outcome.Acknowledged }
Event.Published { ticket: Ticket { n: 2 }, outcome: Outcome.Acknowledged }
Event.Published { ticket: Ticket { n: 3 }, outcome: Outcome.Acknowledged }
```

Three things to notice:

1. **`publish` only puts the message in a queue.** Everything on the network happens inside `next`: connecting, sending,
   receiving, connecting again. A program that does not call `next` does nothing.
2. **`publish` gives a ticket, and `next` later says how that ticket ended.** `Acknowledged` means that the broker has the message. That
   is what `qos: 1` buys. With `qos: 0` there would be no answer at all.
3. **`close` is not optional.** Leave it out, and the program does not compile.

`needs` lists what the function touches in the world and `fails` how it can go wrong. The compiler checks both.

## The display

`display.blood`:

<!-- file: display.blood -->
```blood
namespace greenhouse.display

pub fn main() needs { std.sys.Net, std.sys.Dns, std.sys.Poll, std.sys.Clock, std.sys.Stdio, skeyti.Store }
    fails { skeyti.EncodeError, skeyti.RestoreError, skeyti.RequestError, std.sys.IoError }
{
    let connect = skeyti.Connect { client_id: "display" }
    let options = skeyti.ClientOptions { session: skeyti.Options { connect: move connect, resubscribe: true } }
    let c = skeyti.Client.new(.Name { host: "localhost", port: 1883 }, move options)?
    errdefer { let _ = c.close() }
    let _ = c.subscribe([skeyti.Subscription { filter: "greenhouse/+/temperature", qos: 1 }])?

    while !c.is_stopped() {
        match move c.next(skeyti.SECOND) {
            .Some(.Subscribed { .. }) => std.sys.Stdio.write_out("waiting for readings\n")?,
            .Some(.Received { message, .. }) => {
                let text = std.text.from_utf8_lossy(message.payload)
                std.sys.Stdio.write_out("${message.topic}: $text\n")?
            },
            .Some(.Disconnected { why }) => std.sys.Stdio.write_out("no connection: $why\n")?,
            _ => (),
        }
    }
    let _ = c.close()
}
```

Start it in a second terminal, then run the thermometer again in the first:

```sh
blood run greenhouse.display.main
```

```text
waiting for readings
greenhouse/7/temperature: 20
greenhouse/7/temperature: 21
greenhouse/7/temperature: 22
```

Any other MQTT client works too:

```sh
mosquitto_pub -t greenhouse/3/temperature -m 19.5
```

**`resubscribe: true` keeps the subscription.** After a cut the broker may have forgotten it, and the display would wait for ever without an
error. With this option it subscribes once, before there is a connection, and the client asks again whenever that is needed. What was published
while the broker had no subscription does not come later.

## Try this

- Stop the broker while the display runs. You see `no connection`, a few times with longer and longer waits. Start the broker, and the display
  finds it again, says `waiting for readings` once more, and goes on.
- Add `retain: true` to the message. A display started *after* the thermometer now gets the last reading at once.
- Change the filter to `greenhouse/#`.

Stop the display with Ctrl-C.

Next: [2. Nothing lost](2-nothing-lost.md)
