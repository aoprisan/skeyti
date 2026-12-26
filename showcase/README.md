# A greenhouse

skeyti, [kvisl](https://github.com/aoprisan/kvisl) and [leikari](https://github.com/aoprisan/leikari) in one program. It watches the beds of a greenhouse over MQTT.

```mermaid
flowchart LR
    B((broker)) -- readings --> C[skeyti client]
    C --> S[send_each]
    S --> A[average per second]
    S --> Q[silent beds]
    H[every second] --> K
    A --> K[keeper actor]
    Q --> K
    K -- posts --> C
    C -- "averages, silent, back" --> B
```

- **skeyti** talks to the broker and connects and subscribes again when it is lost.
- **kvisl** makes streams of the readings: `tumbling_fold_by_live` for the average of each bed, `quiet_by_live` for beds that have gone silent, and `every` for the heartbeat.
- **leikari** runs the keeper, whose pretend journal breaks at every sixth entry. The keeper crashes, starts over with a new journal, and goes on with its mail.

With Mosquitto on this machine (see [tutorial 1](../docs/tutorial/1-first-messages.md)), from this folder:

```sh
blood run showcase.greenhouse.main -- 127.0.0.1:1883 60
mosquitto_sub -v -t 'greenhouse/#'                   # in a second terminal
mosquitto_pub -t greenhouse/7/temperature -m 21      # in a third
```

`./check.sh` does this with a broker of its own, which it restarts in the middle. `blood test` runs everything but the network on a simulated clock.

The program is `greenhouse.blood` (all that is MQTT) and `works.blood` (all that is not).
