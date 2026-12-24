# skeyti documentation

New here? Start with the first tutorial and go on in order. Each takes about ten minutes and ends with
something that runs on your own machine.

```mermaid
flowchart LR
    T1["<b>1. First messages</b><br/>publish and subscribe"] --> T2["<b>2. Nothing lost</b><br/>cuts, crashes, files"]
    T2 --> T3["<b>3. Lock the door</b><br/>TLS and a password"]
    T2 --> T4["<b>4. A tank</b><br/>Sparkplug"]
    T1 -.-> G["<b>How it works</b><br/>the ideas in pictures"]
    T1 -.-> P["<b>Troubleshooting</b><br/>what an event means"]
    T1 -.-> R["<b>Reference</b><br/>options and events"]
```

| I want to | Read |
|---|---|
| send and receive my first message | [Tutorial 1: first messages](tutorial/1-first-messages.md) |
| survive a lost connection, or a crash | [Tutorial 2: nothing lost](tutorial/2-nothing-lost.md) |
| encrypt, and log in | [Tutorial 3: lock the door](tutorial/3-lock-the-door.md) |
| connect equipment with Sparkplug | [Tutorial 4: a tank and a control room](tutorial/4-tank.md) |
| understand what happens underneath | [How it works](guide/how-it-works.md) |
| know why it does not connect | [Troubleshooting](guide/troubleshooting.md) |
| look up an option or an event | [Reference](guide/reference.md) |
| know what it cannot do | [Limits](../README.md#limits) |
| know why it was built this way | [Decisions](adr) |

**Before you begin:** skeyti and the language it is written in, Blood, are experiments. Do not use them to control
real equipment, and do not trust the encryption with anything that matters.

Every program in the tutorials is compiled and run by `just docs`.
