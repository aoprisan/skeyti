# Troubleshooting

Print every `Disconnected { why }`. It nearly always names the problem.

```mermaid
flowchart TB
    A{"Do you see<br/><code>Connected</code>?"}
    A -->|"never, and no<br/>Disconnected either"| N["Is <code>next</code> called<br/>in a loop?"]
    A -->|"no, but<br/>Disconnected"| T["Look up <code>why</code><br/>in the table below"]
    A -->|yes| B{"Does it drop<br/>again and again?"}
    B -->|yes| S["Two programs with<br/>one <code>client_id</code>?"]
    B -->|no| C{"Messages<br/>do not arrive?"}
    C -->|yes| D["Subscribed after <b>every</b><br/>Connected without a session,<br/>or <code>resubscribe: true</code>?<br/>Do topic and filter match?<br/>Was the grant <code>Failed</code>?"]
```

## What `why` means

| `why` | Meaning | What to do |
|---|---|---|
| `Network { Connection refused }` | Nothing listens there | Is the broker running? Is the port right: 1883, or 8883 with TLS? |
| `Network { Connection reset by peer }` | Somebody hung up hard | With `tls` set: probably a port without TLS |
| `Lookup { NotFound }` | The name has no address | Check the name and your network's DNS |
| `Lookup { Invalid }` | Not a name at all. **Stops** | `host` takes a name only, without `mqtt://` and without a port |
| `NoReply` | No answer within the time limit | A firewall, or a port that speaks something else |
| `ServerClosed` | The broker hung up without a reason | Read the broker's log. Often: a broker that wants TLS, or a second program with the same `client_id` |
| `Refused { NotAuthorized }`, `Refused { BadCredentials }` | Wrong login. **Stops** | Check user name and password |
| `Refused { ProtocolVersion }` | The broker does not speak this MQTT. **Stops** | Leave out `version: .V5` |
| `Refused { ClientId }` | The broker does not take this `client_id`. **Stops** | Choose another |
| `Refused { ServerUnavailable }` | The broker is not ready | Nothing, the client tries again |
| `Told { reason }` | MQTT 5: the broker says why it hangs up. **Stops** when told to stay away, or when another client took the session | Look at the reason |
| `Malformed`, `Protocol` | The broker broke the rules of MQTT | Is it really an MQTT port? With MQTT 5, try 3.1.1 |
| `Storage` | The session file cannot be written | Disk full? Permissions? Nothing is sent until it works |
| `WebSocket { Refused { status } }` | A web server, but no MQTT at that path | Check the path, often `/mqtt` |
| `Login` | The server could not prove that it knows the password (SCRAM) | It may not be your server |
| `Tls` | See below | |

**Stops** means that `is_stopped` becomes true and the client does not try again. Everything else it retries by itself.

### TLS

| Error | What to do |
|---|---|
| `Certificate { Untrusted }` | Give `Tls.trusting` the authority that signed the broker's certificate, not the certificate itself |
| `Certificate { WrongName }` | The certificate has to name what you wrote in `Place`. `localhost` and `127.0.0.1` are two different names. Or use `expect_name` |
| `Certificate { Expired }`, `{ NotYetValid }` | Renew it, or set your clock |
| `Certificate { Unusable }` | It breaks a rule, or uses something Blood cannot check |
| `OldVersion` | The broker speaks only TLS 1.2, skeyti only 1.3 |
| `Refused { alert: 116 }` | The broker wants a certificate from you, which skeyti does not have |
| `Broken` | What came back is not TLS, or was changed on the way |

## Other questions

**`blood pkg add` says "authority approval required".** Add the `grants` line from
[tutorial 1](../tutorial/1-first-messages.md#make-a-package). `blood pkg` cannot do that for you.

**The compiler says "needs `.Random`" or "needs `.Fs`".** skeyti's `caps` in your `package.blood` have to be all four:
`[.Net, .Clock, .Random, .Fs]`.

**Another thread has something to publish, but `next` is waiting.** Give that thread a `waker()`. It puts the message in a channel and then
wakes the client: see the [README](../../README.md#with-other-threads-and-at-the-end).

**The broker publishes my will when I stop the program.** The program ended without `close`. Watch SIGTERM as
[`examples/service.blood`](../../examples/service.blood) does.

**`publish` fails with `Offline`.** At QoS 0 nothing waits for a connection. Publish after `Connected`, or use QoS 1.

**`publish` fails with `QueueFull`.** You publish faster than the broker takes it, or were offline for long. Wait, drop something, or
raise `max_queue` or `max_queue_bytes`. With MQTT 5 a `MessageExpiry` makes old messages leave by themselves.

**No more messages come after the first 20 or so.** With `confirm: true` every `receipt` has to go to `confirm`, or the broker waits.

**It is slow with TLS and Mosquitto.** Put `set_tcp_nodelay true` in Mosquitto's configuration.

**`RestoreError.OtherClient`.** The file belongs to another `client_id`. Each needs its own.

**`RestoreError.OtherVersion`.** The file was written by a newer skeyti. Old files can be read, newer ones cannot.

**My message came twice.** At QoS 1 that is allowed. At QoS 2, `dup: true` after a restart means that your program may not have finished with it
before it stopped. Mosquitto 2.0.18 can also repeat one by itself, see the [limits](../../README.md#limits).
