# 4. A tank and a control room

MQTT carries bytes and does not care what they mean. **Sparkplug** adds that: which machines there are, what they measure, in
which type, and whether they are alive. You will build a water tank and a control room that keeps it from running dry.

> Do not control real equipment with this. Anybody who may publish to the broker can send commands.

You need the package from [tutorial 1](1-first-messages.md) and its open broker on port 1883.

## The cast

```mermaid
flowchart LR
    subgraph farm ["group: farm"]
        T["<b>tank</b><br/>edge node<br/>level, pump"]
    end
    B(("broker"))
    R["<b>control-room</b><br/>host application"]
    T -- "birth, data, death" --> B --> R
    R -- "commands" --> B --> T
```

- An **edge node** stands at the machine. It announces every value it will ever report in a **birth**, then sends changes as **data**.
- If it vanishes, the broker publishes its **death**, which the node left there when it connected.
- A **host application** follows the nodes and can ask them to change something with a **command**.

## The tank

`tank.blood`. The level falls by half a unit each second, and rises by one with the pump on:

<!-- file: tank.blood -->
```blood
namespace greenhouse.tank

pub fn main() needs { std.sys.Net, std.sys.Dns, std.sys.Poll, std.sys.Clock, std.sys.Stdio, skeyti.Store }
    fails { skeyti.sparkplug.EdgeError, skeyti.EncodeError, skeyti.RestoreError, std.sys.IoError }
{
    let connect = skeyti.Connect { client_id: "tank" }
    let options = skeyti.sparkplug.EdgeOptions {
        group: "farm",
        node: "tank",
        client: skeyti.ClientOptions { session: skeyti.Options { connect: move connect } },
    }
    // Everything the node will ever report, with a first value that also sets the type.
    let n = skeyti.sparkplug.EdgeNode.new(.Name { host: "localhost", port: 1883 }, move options, [
        skeyti.sparkplug.Metric { name: "level", value: .Double(10.0) },
        skeyti.sparkplug.Metric { name: "pump", value: .Boolean(false) },
    ])?
    errdefer { n.close() }

    let level: f64 = 10.0
    let pump = false
    while !n.is_stopped() {
        match move n.next(skeyti.SECOND) {
            .Some(.Born) => std.sys.Stdio.write_out("born\n")?,
            .Some(.Offline { why }) => std.sys.Stdio.write_out("offline: $why\n")?,
            .Some(.Command { writes, .. }) => for w in writes {
                if w.name == "pump" && w.value is .Boolean(on) {
                    std.sys.Stdio.write_out("told to switch the pump: $on\n")?
                    pump = on
                    n.report(.None, [skeyti.sparkplug.Reading { name: "pump", value: .Boolean(on) }])?
                }
            },
            .None => {
                if pump { level = level + 1.0 } else { level = level - 0.5 }
                n.report(.None, [skeyti.sparkplug.Reading { name: "level", value: .Double(level) }])?
            },
            _ => (),
        }
    }
    n.close()
}
```

The command is a wish. The tank decides, and then *reports* the new state. That report, and not the command, is what the control room may believe.

## The control room

`room.blood`. It switches the pump on below 9 and off above 12:

<!-- file: room.blood -->
```blood
namespace greenhouse.room

pub fn main() needs { std.sys.Net, std.sys.Dns, std.sys.Poll, std.sys.Clock, std.sys.Stdio, skeyti.Store }
    fails { skeyti.sparkplug.HostError, skeyti.EncodeError, skeyti.RestoreError, std.sys.IoError }
{
    let connect = skeyti.Connect { client_id: "control-room" }
    let options = skeyti.sparkplug.HostOptions {
        id: "control-room",
        groups: ["farm"],
        client: skeyti.ClientOptions { session: skeyti.Options { connect: move connect } },
    }
    let h = skeyti.sparkplug.HostApp.new(.Name { host: "localhost", port: 1883 }, move options)?
    errdefer { h.close() }

    while !h.is_stopped() {
        match move h.next(skeyti.SECOND) {
            .Some(.NodeBorn { node, metrics, .. }) => std.sys.Stdio.write_out("${node.node} is born with ${metrics.len()} metrics\n")?,
            .Some(.NodeDied { node, .. }) => std.sys.Stdio.write_out("${node.node} is gone\n")?,
            .Some(.Data { node, readings, .. }) => for r in readings {
                if r.name == "pump" && r.value is .Boolean(on) { std.sys.Stdio.write_out("pump: $on\n")? }
                if r.name == "level" && r.value is .Double(level) {
                    std.sys.Stdio.write_out("level: $level\n")?
                    // Sent, not done: the tank did it when it reports the new value.
                    if level < 9.0 { switch_pump(mut h, node, true) }
                    if level > 12.0 { switch_pump(mut h, node, false) }
                }
            },
            _ => (),
        }
    }
    h.close()
}

fn switch_pump(mut h: skeyti.sparkplug.HostApp, node: skeyti.sparkplug.NodeId, on: bool) needs { std.sys.Clock } {
    // Fails when the tank is gone. Its next level will tell again.
    h.write(node, .None, [skeyti.sparkplug.Reading { name: "pump", value: .Boolean(on) }]) ?? ()
}
```

## Run both

The control room in one terminal, the tank in another:

```sh
blood run greenhouse.room.main
blood run greenhouse.tank.main
```

```text
tank is born with 2 metrics
level: 9.5
level: 9.0
level: 8.5
pump: true
level: 9.5
level: 10.5
level: 11.5
level: 12.5
pump: false
level: 12.0
```

What you see, step by step:

```mermaid
sequenceDiagram
    participant T as tank
    participant B as broker
    participant R as control room
    T->>B: connect, and leave my death here
    T->>B: birth: level = 10.0, pump = false
    B->>R: birth
    loop every second
        T->>R: level
    end
    Note over R: 8.5 is below 9
    R->>T: command: pump = true
    Note over T: switches the pump
    T->>R: data: pump = true
    Note over T: killed
    B->>R: death
```

## Try this

- **Kill the tank** with Ctrl-C. The control room says `tank is gone`: the broker noticed.
- **Start the tank first**, then the control room. The tank says `born` twice: the room came late, knew nothing, and asked it for a new birth.
- **Restart the control room** in the middle. It asks for the birth again and carries on.
- **Give the tank a device** of its own with `add_device`, such as a pump with a speed.

## Going further

- `HostApp.current` gives the last value and says since when it is stale.
- `primary_host: .Some("control-room")` in the tank's options keeps it silent until the control room is there.
- Tables, structured values, quality marks and more than one broker are in the [README](../../README.md#sparkplug).
- `examples/edge.blood` and `examples/host.blood` do all of it.

Back to the [overview](../README.md)
