# 3. Lock the door

So far anybody on the way could read everything and pretend to be the broker. You will set up a broker with a certificate and a
password, connect to it, and see what happens to an impostor.

> **Experimental.** The encryption is Blood's own, which nobody independent has checked. Its authors say not to use it in
> production. Where it matters, put a proven TLS proxy such as stunnel next to your program.

## Three questions

```mermaid
sequenceDiagram
    participant C as your program
    participant B as broker
    C->>B: hello
    B->>C: my certificate: "localhost", signed by Greenhouse CA
    Note over C: 1. Do I trust who signed it?<br/>2. Is it for the name I asked for?<br/>3. Is it valid today?
    alt all three
        C->>B: user name and password, encrypted
        B->>C: welcome
    else any "no"
        C--xB: hangs up
        Note over C: Disconnected(.Tls(why))<br/>the password was never sent
    end
```

You cannot switch these questions off, and skeyti never goes on without TLS when you asked for it.

## Certificates and a password

You need `openssl` 3. In a new directory:

<!-- file: certs.sh -->
```sh
# An authority of our own, for ten days.
openssl req -x509 -newkey rsa:2048 -nodes -days 10 -subj "/CN=Greenhouse CA" \
    -addext "keyUsage=critical,keyCertSign" -keyout ca.key -out ca.pem
# A key for the broker, and a certificate for the name `localhost`.
openssl req -newkey rsa:2048 -nodes -subj "/CN=broker" -keyout broker.key -out broker.csr
printf 'subjectAltName=DNS:localhost\nbasicConstraints=CA:FALSE\nkeyUsage=digitalSignature\nextendedKeyUsage=serverAuth\n' > broker.ext
openssl x509 -req -in broker.csr -CA ca.pem -CAkey ca.key -days 10 -extfile broker.ext -out broker.pem
# A user with a password.
mosquitto_passwd -b -c passwords greenhouse tomatoes
chmod 644 broker.key passwords
```

- `ca.pem` is public. Your programs trust whatever it signed.
- `ca.key` can sign new certificates. Keep it away from everyone.
- The `chmod` is there because Mosquitto may run as a user of its own. For a real broker give the files to that user instead.

The broker's configuration, `vault.conf`:

<!-- file: vault.conf -->
```text
set_tcp_nodelay true
listener 8883 127.0.0.1
certfile broker.pem
keyfile broker.key
password_file passwords
allow_anonymous false
```

`set_tcp_nodelay` matters: without it Mosquitto holds back small packets, and every exchange can take 40 ms longer.

```sh
mosquitto -c vault.conf
```

## The program

Copy `ca.pem` to your package's directory. `vault.blood`:

<!-- file: vault.blood -->
```blood
namespace greenhouse.vault

pub fn main() needs { std.sys.Net, std.sys.Dns, std.sys.Poll, std.sys.Clock, std.sys.Stdio, std.sys.Env, std.sys.Fs, std.sys.Random, skeyti.Store }
    fails { skeyti.EncodeError, skeyti.RestoreError, skeyti.PublishError, skeyti.TlsError, std.sys.IoError, std.os.Errno }
{
    let password: Option<Vec<u8>> = if std.sys.Env.var("MQTT_PASSWORD") is .Some(p) { .Some(std.bytes.of_str(p)) } else { .None }
    let connect = skeyti.Connect { client_id: "vault", username: .Some("greenhouse"), password: move password }
    let tls = skeyti.Tls.trusting(std.sys.Fs.read("ca.pem")?)?
    let options = skeyti.ClientOptions { session: skeyti.Options { connect: move connect }, tls: .Some(tls) }
    let c = skeyti.Client.new(.Name { host: "localhost", port: 8883 }, move options)?
    errdefer { let _ = c.close() }

    let _ = c.publish(skeyti.Message { topic: "greenhouse/7/door", payload: std.bytes.of_str("locked"), qos: 1 })?
    while c.unfinished() > 0 && !c.is_stopped() {
        if c.next(skeyti.SECOND) is .Some(event) { std.sys.Stdio.write_out("$event\n")? }
    }
    let _ = c.close()
}
```

The password comes from the environment, so it is not in your source:

```sh
MQTT_PASSWORD=tomatoes blood run greenhouse.vault.main
```

```text
Event.Connected { session_present: false }
Event.Published { ticket: Ticket { n: 1 }, outcome: Outcome.Acknowledged }
```

Compared with the thermometer there are three changes: `username` and `password` in `Connect`, `tls` in `ClientOptions`, and port 8883.

## Now go wrong

**A wrong password.** The broker refuses, and the client gives up, because asking again would not help:

```text
Event.Disconnected { why: Refused { Refusal.NotAuthorized } }
```

That is what `is_stopped` is for. A loop without it would wait for ever.

**An impostor.** Put the certificate of some other authority into `ca.pem`:

```sh
openssl req -x509 -newkey rsa:2048 -nodes -days 10 -subj "/CN=Other" -keyout /dev/null -out ca.pem
```

```text
Event.Disconnected { why: Tls { TlsError.Certificate { error: CertificateError.Untrusted } } }
```

This time the client keeps trying, since certificates do get replaced. Stop it with Ctrl-C.

## On the internet

For a broker with a certificate from a public authority use `skeyti.Tls.system()?` instead of `trusting`. It trusts whom your
machine trusts, and needs `std.sys.TlsRoots` in `needs`. Brokers that ask *you* for a certificate, such as AWS IoT Core with its usual login, do
not work with skeyti.

MQTT 5 can also prove both sides by password without ever sending it:
[Proving who you are](../../README.md#proving-who-you-are).

Next: [4. A tank and a control room](4-tank.md)
