# How it works

The ideas behind skeyti in pictures. You do not need them to use it, but they explain why it behaves as it does.

- [Three layers](#three-layers)
- [Everything happens in `next`](#everything-happens-in-next)
- [The life of a connection](#the-life-of-a-connection)
- [What QoS does on the wire](#what-qos-does-on-the-wire)
- [How a publish ends](#how-a-publish-ends)
- [Why there is an `Unknown`](#why-there-is-an-unknown)
- [Disk first, network second](#disk-first-network-second)

## Three layers

```mermaid
flowchart TB
    P["<b>your program</b>"] <-->|"publish, next"| C
    C["<b>Client</b><br/>sockets, timers,<br/>connecting again"]
    C <--> S["<b>Session</b><br/>identifiers, QoS,<br/>keep-alive"]
    C <--> K["<b>Codec</b><br/>packets, WebSocket,<br/>TLS"]
    C <--> ST["<b>Store</b>"]
    C <--> N(["network"])
    ST <--> D[("file")]
    classDef pure stroke-dasharray: 6 4
    class S,K pure
```

The two dashed boxes are pure: the same input always gives the same output. The session never sees a socket or a clock; it is told the time. So every rule about messages can be tested without a network,
over *every* order in which things can go wrong. `model_tests.blood` does that for small worlds.

## Everything happens in `next`

There is no thread in the background. `publish` and `subscribe` only put something in a queue.

```mermaid
flowchart TB
    A["<code>next(timeout)</code>"] --> E{"an event<br/>waiting?"}
    E -->|yes| R["return it"]
    E -->|no| L{"connected?"}
    L -->|"no, and it is time"| D["connect"]
    L -->|"no, not yet"| W
    L -->|yes| V["save the session,<br/>then write what is queued"]
    V --> W["wait for the network<br/>or the next deadline"]
    D --> W
    W --> T{"timeout<br/>over?"}
    T -->|no| E
    T -->|yes| N["return <code>None</code>"]
```

What follows from it:

- Call `next` often. If you stay away longer than the keep-alive, 60 seconds by default, the broker thinks you are gone.
- Take events until `next` returns `None`. No more is read from the network while events wait for you.
- Another thread can end the wait with a `waker()`, and a cancelled task scope ends it too.
- `next` can take longer than its timeout in one case: looking up the broker's name while there is no connection.

## The life of a connection

```mermaid
stateDiagram-v2
    direction LR
    [*] --> Waiting
    Waiting --> Connecting: time is up
    Connecting --> Online: Connected
    Connecting --> Waiting: Disconnected
    Online --> Waiting: Disconnected
    Connecting --> Stopped: refused for good
    Online --> Stopped: told not to come back
    Stopped --> [*]: close
```

*Connecting* is up to four steps, each with a time limit: find the address and open TCP, prove the name with TLS, open the WebSocket, send
CONNECT and wait for the answer. The waits get longer with each failure and are shortened at random by up to half, so that a thousand
clients do not all return in the same second.

`Stopped` is for refusals that will not change by asking again, such as a wrong password. [Troubleshooting](troubleshooting.md) has the list.

## What QoS does on the wire

```mermaid
sequenceDiagram
    participant C as client
    participant B as broker
    rect rgba(128, 128, 128, 0.12)
        Note over C,B: QoS 0: at most once
        C->>B: PUBLISH
    end
    rect rgba(128, 128, 128, 0.12)
        Note over C,B: QoS 1: at least once
        C->>B: PUBLISH 7
        B->>C: PUBACK 7
    end
    rect rgba(128, 128, 128, 0.12)
        Note over C,B: QoS 2: exactly once within a session
        C->>B: PUBLISH 8
        B->>C: PUBREC 8 (I have it)
        C->>B: PUBREL 8 (forget the number)
        B->>C: PUBCOMP 8 (forgotten)
    end
```

If the PUBACK of a QoS 1 message gets lost, the client sends the message again and the broker passes it on twice. With QoS 2 the broker remembers the
number 8 until PUBREL, and so recognises the second copy.

## How a publish ends

```mermaid
flowchart LR
    P(["publish"]) --> Q["queued"]
    Q -->|"room in<br/>the window"| S["sent"]
    S -->|"the broker<br/>answered"| A["<b>Acknowledged</b>"]
    S -->|"the session<br/>is gone"| U["<b>Unknown</b>"]
    S -->|"the broker<br/>said no"| R["<b>Refused</b>"]
    Q -->|"over a limit of<br/>the broker"| R
    Q -->|"closed without<br/>a store"| N["<b>NotSent</b>"]
    Q -->|"too old"| X["<b>Expired</b>"]
```

After a cut with the session kept, a publish that was *sent* is sent once more. `Refused` and `Expired` exist only with MQTT 5.

Each publish at QoS 1 or 2 ends in exactly one `Published` event with its ticket. At QoS 0 there is none.
At most 20 are on their way at once; that is the `window`.

A QoS 1 publish is sent again also when the session is gone: twice is allowed there. It is `Unknown` when you
close, or with `clean_session: true`.

## Why there is an `Unknown`

```mermaid
sequenceDiagram
    participant C as client
    participant B as broker
    C->>B: PUBLISH 8, QoS 2: "add 10 litres"
    Note over B: Did it get here?<br/>Was it passed on?
    B--xC: connection lost
    C->>B: CONNECT
    B->>C: welcome, I do not know you
    Note over C: Sending again may add 20 litres.<br/>Not sending may add none.
```

No client can answer that. One that reports success or failure here is guessing. skeyti says `Unknown` and leaves the decision to you.

There is a finer case, when the broker claims to know the session but it may be a newer one. It is in
[ADR 0004](../adr/0004-session-present-in-doubt.md).

## Disk first, network second

With a `FileStore` nothing is sent before the state it depends on is on disk. In the other order, a crash between the two would make
the client forget what it had said:

```mermaid
flowchart LR
    G["<b>skeyti</b>"] --- A1["save"] --> A2["send"] --> A3(["crash: still known,<br/>goes on"])
    H["<b>the other<br/>way round</b>"] --- B1["send"] --> B2(["crash: forgotten,<br/>sent again as new"])
```

It works the same way for messages that arrive: they are saved before they are acknowledged. When you call `next` again, you say that you are done with the last event.
After a crash that last one comes once more, marked `dup: true`.

If your work takes longer than that, set `confirm: true` in the `Options`. Then a message is only acknowledged when you say so, and until then the
broker keeps it for you:

```mermaid
sequenceDiagram
    participant B as Broker
    participant S as skeyti
    participant P as Your program
    B->>S: message
    S->>P: Received, with a receipt
    Note over P: works, perhaps on another thread
    P->>S: confirm(receipt)
    S->>B: acknowledged
```

Confirm in any order you like, but do not forget one: the broker stops sending when too many are open (20 with Mosquitto).
[ADR 0022](../adr/0022-confirming.md) says what happens to a receipt when the connection goes.

This costs one synced write for each step. It adds what changed to the end of the file, and now and then the file is written anew.
[ADR 0006](../adr/0006-session-on-disk.md) and [ADR 0023](../adr/0023-session-journal.md) have the details.
