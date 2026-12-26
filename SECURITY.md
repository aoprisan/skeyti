# Security

**Report a weakness in private**, not in an issue: on GitHub, under *Security*, *Report a vulnerability*. Say which version, and what
bytes or steps show it. Leave out real passwords and payloads.

Only the newest version gets fixes.

## What it defends against

- **Whatever a broker or somebody on the way sends.** Malformed packets, frames, records and Sparkplug payloads give a typed error and
  close the connection. They never trap, and no length field makes it allocate more than the limit you set (`max_packet`).
- **Growing without end.** The queue, the window and what is held for the network are bounded.
- **Leaking through logs.** Passwords and authentication data are `Secret`, and the library logs nothing.

## What it does not

- **Without TLS** everybody on the way can read and change everything, passwords included.
- **TLS and SCRAM here use Blood's own cryptography, which nobody has audited.** Use a proven TLS proxy next to the client for anything that
  matters.
- **The file of a `FileStore`** holds topics and payloads unencrypted, readable by its owner.
- **What a message says.** A payload is what somebody sent. Check it before you act on it.
