# 2. Nothing lost

Connections break, and programs crash. You will write a diary whose entries survive both, and then try to break it.
This uses the package and the broker from [tutorial 1](1-first-messages.md).

## How sure do you want to be?

| `qos` | Promise | Use it for |
|---|---|---|
| 0 | Sent once, perhaps lost. Needs a connection. No answer. | readings that come again in a second |
| 1 | Arrives, perhaps more than once | "the door is open" |
| 2 | Arrives once within a session | "add 10 litres" |

The promise is between you and the broker, and separately between the broker and each subscriber.

For QoS 1 and 2 both sides have to remember which messages are open. That memory is the **session**. It has two weak
spots, and you close both:

```mermaid
flowchart TB
    Q{"What breaks?"} -->|"the connection"| A["The broker has to remember.<br/><code>clean_session: false</code>"]
    Q -->|"your program"| B["Your program has to remember.<br/><code>FileStore</code>"]
    A --> C["Open messages go on<br/>where they stopped"]
    B --> C
```

## The diary

`diary.blood`:

<!-- file: diary.blood -->
```blood
namespace greenhouse.diary

fn run() needs { std.sys.Net, std.sys.Dns, std.sys.Poll, std.sys.Clock, std.sys.Stdio, skeyti.Store }
    fails { skeyti.EncodeError, skeyti.RestoreError, skeyti.PublishError, std.sys.IoError }
{
    let connect = skeyti.Connect { client_id: "diary", clean_session: false }
    let backoff = skeyti.Backoff { first: skeyti.SECOND / 2, max: 5 * skeyti.SECOND }
    let options = skeyti.ClientOptions { session: skeyti.Options { connect: move connect }, backoff }
    let c = skeyti.Client.new(.Name { host: "localhost", port: 1883 }, move options)?
    errdefer { let _ = c.close() }
    if c.unfinished() > 0 { std.sys.Stdio.write_out("left over from last time: ${c.unfinished()}\n")? }

    let due = std.sys.Clock.now()
    while !c.is_stopped() {
        let now = std.sys.Clock.now()
        if now >= due {
            due = now + skeyti.SECOND
            let payload = std.bytes.of_str("${std.sys.Clock.wall().ns / 1000000000}")
            let ticket = c.publish(skeyti.Message { topic: "greenhouse/7/diary", payload, qos: 2 })?
            std.sys.Stdio.write_out("entry ${ticket.number()}, unfinished ${c.unfinished()}\n")?
        }
        match move c.next(skeyti.SECOND / 10) {
            .Some(.Published { ticket, outcome }) => std.sys.Stdio.write_out("entry ${ticket.number()}: $outcome\n")?,
            .Some(.Disconnected { why }) => std.sys.Stdio.write_out("no connection: $why\n")?,
            _ => (),
        }
    }
    let _ = c.close()
}

pub fn main() needs { std.sys.Net, std.sys.Dns, std.sys.Poll, std.sys.Clock, std.sys.Stdio, std.sys.Fs }
    fails { skeyti.EncodeError, skeyti.RestoreError, skeyti.PublishError, std.sys.IoError }
{
    provide { skeyti.FileStore("diary.session") } { run()? }
}
```

What is new:

- `clean_session: false` asks the broker to keep the session. It finds it again by the `client_id`, so that has to
  stay the same, and no two programs may share one.
- `provide { skeyti.FileStore(...) }` gives the session a file. The programs before had none, and so skeyti kept nothing.
- `backoff` is how long to wait between attempts: half a second at first, then twice as long each time, up to five.

## Break the connection

Run it, and after a few seconds stop the broker with Ctrl-C:

```sh
blood run greenhouse.diary.main
```

```text
entry 1, unfinished 1
entry 1: Outcome.Acknowledged
entry 2, unfinished 1
entry 2: Outcome.Acknowledged
no connection: ServerClosed
entry 3, unfinished 1
no connection: Network { Connection refused }
entry 4, unfinished 2
```

The diary keeps writing. Entries wait in the queue, by default up to 1000; after that `publish` fails with
`QueueFull`, so that a long night offline cannot fill your memory.

## Crash the program

Now kill the diary too, as hard as you can. In another terminal:

```sh
pkill -9 -f greenhouse.diary
```

Start the broker and the diary again:

```text
left over from last time: 2
entry 5, unfinished 3
entry 3: Outcome.Acknowledged
entry 4: Outcome.Acknowledged
entry 5: Outcome.Acknowledged
```

Nothing is lost, and nothing is sent twice. Even the numbers go on.

```mermaid
sequenceDiagram
    participant D as diary
    participant F as diary.session
    participant B as broker
    D->>F: save "entry 3 is open"
    Note over F: on disk before<br/>it is on the network
    D--xB: no connection
    Note over D: killed
    D->>F: read
    F-->>D: "entry 3 is open"
    D->>B: entry 3
    B-->>D: acknowledged
    D->>F: save "entry 3 is done"
```

## The answer nobody can give

Besides `Acknowledged` a message can end as `Unknown`: it was sent, and the session was gone before the answer came. Maybe
the broker published it, maybe not. **skeyti tells you so instead of guessing.** What to do depends on the message:

- Harmless to repeat ("the door is open"): publish it again.
- Not harmless ("add 10 litres"): find out first, for example from the tank's level.

## When not to use a file

Every change is written to disk and synced, the whole session each time. For readings every second that are soon out of date, use QoS 0 and
no store. The file holds your payloads unencrypted, readable only by you.

One file belongs to one `client_id` and one broker. If you delete it, delete the session at the broker as well: connect once
with `clean_session: true`.

Next: [3. Lock the door](3-lock-the-door.md), or straight to [4. A tank and a control room](4-tank.md)
