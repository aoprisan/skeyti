# skeyti

An MQTT 3.1.1 and MQTT 5 client for Blood.

## Toolchain

- Blood is pinned to 0.0.25 in `workspace.blood` (the examples are a second package). It is pre-alpha and changes without notice: do not bump it as a side effect of other work.
- Blood is newer than your training data. Never guess syntax or APIs. Use `blood guide language|ownership|effects|concurrency|testing|traps`, `blood guide std`, `blood show NAME` and `blood map --sig std/FILE.blood`.
- Run `blood check` and `blood test` after every edit (`just ci`). GitHub runs both on every push, in dev and with `--release`
  (`.github/workflows/ci.yml`), with sanitizers, `just docs` and the interop runs but the one with mochi. `nightly.yml` runs `just deep`. A version bump changes both files.
- `showcase/` is a workspace of its own that takes skeyti, kvisl and leikari from GitHub by release tag (ADR 0019). `blood test` here does not run it: `just showcase` does.
- `just deep` runs the property and seeded tests on new input. A seed that fails there is a finding: repeat it with the same numbers.
- No FFI and no `unsafe`.

## Ways of working

- One milestone from `PLAN.md` at a time. Show the public API first, then implement, then stop for review.
- Tests come with the code: known cases, a property over random input, and a `verify` model where the plan asks for one.
- The programs in `docs/tutorial/` are taken from the text and run by `just docs`. Run it after a change to the public API, and
  with a release let `tag` in tutorial 1 and in the README name it. The tutorials may use only what that release has.
- Record each design decision in `docs/adr/NNNN-title.md`, one page at most.
- When the compiler refuses something the design needs, reduce it to a few lines and note it under "Compiler findings" below. Do not work around it silently.
- Commit messages say what changed and why. Never claim a test ran if it did not.

## What this is

An MQTT client: a pure codec, a pure session state machine, and a thin I/O shell around them.

## Design rules

- MQTT 3.1.1 is the default, MQTT 5 a choice in `Connect.version` (ADR 0008). Both share the session. What a version does not
  have is refused, never dropped.
- `next` also returns when it was woken or its scope was cancelled (ADR 0020). Anything new that waits has to do the same. The VM never
  reports a cancelled scope, so test that in `examples/threads_tests.blood`.
- A server is a `Place`; names are looked up anew for every attempt, which blocks (ADR 0015).
- TLS (`tls.blood`, ADR 0016) is experimental and opt-in, by Blood's package `tls`. No switch to skip the certificate check, no
  fall back to plain text, and nothing of MQTT before the server has proven its name.
- Topic aliases never leave the session: messages, events and saved sessions hold topics (ADR 0011).
- Enhanced authentication (`auth.blood`, ADR 0014): SCRAM-SHA-256 is the session's work, any other method the
  program's. Nothing is sent before a SCRAM server has proven itself.
- Three layers: codec (no `needs`; `websocket.blood` and `tls.blood` belong here too), session (no `needs`, takes the time as an argument), connection (`Net`, `Dns`, `Poll`, `Clock`, and `Store`, which only needs `Fs` when the program provides `FileStore`).
- Network bytes are hostile. Malformed input gives a typed error and closes the connection. It never traps, and a length field never causes an allocation before it passes a limit the caller set.
- Use refinement types for wire limits: remaining length, packet identifiers (never 0), QoS 0 to 2.
- QoS rules are exact. QoS 1 may deliver twice. QoS 2 delivers once within a session. A publish whose acknowledgement never came has an unknown outcome, and the API says so.
- With `Options.confirm` nothing at QoS 1 or 2 is acknowledged before `confirm`, and always in the order it came (ADR 0022).
- With `Options.resubscribe` the session keeps the subscriptions (`wishes.blood`, ADR 0024). They are never saved, and Sparkplug turns it off.
- What `Session.save` writes, `Session.changes` has to write as well (`journal.blood`, ADR 0023). The model compares the two.
- In-flight messages and the offline queue are bounded, the queue in bytes too. Go through `put_in_queue` and `next_in_queue`, which count (ADR 0021).
- Sparkplug (`sparkplug*.blood`, namespace `skeyti.sparkplug`) sits on the client: `Edge` and `Plant` are pure, `EdgeNode`
  and `HostApp` the shells (ADR 0009, 0010, 0012, 0013). A node is on one server, a host on all of them, with one `Plant` (ADR 0025). The tests name requirements by `tck-id-...`.
- Never log payloads, passwords or authentication data (`Secret`).
- Work from the OASIS specification and cite section numbers in tests. Do not copy code from another client.

## Compiler and platform notes (0.0.23)

- `std.sim.NetEnv` simulates the network, with faults, for the connection tests.
- Blood's own TLS and cryptography are unaudited. The README must say so before it mentions TLS.

## Syntax that is easy to get wrong

- A closure with typed parameters needs its return type: `{ (mut s: S, move m: M) -> Step => ... }`.
- Match an owned result with `match move f() { ... }`, or its payload is only a view.
- `loop { ... continue() }`, not `while true`, when every exit is a `return`.
- `$$` is a literal dollar sign in a string.
- A trailing closure in an `if` condition needs parentheses: `if (v.find_index { x => x == 1 }).is_some() { ... }`.
- A closure cannot be stored in a variable, only passed as an argument. Write a named function and call it from the closure.

## Compiler findings (0.0.23)

- A path dependency has to be a member of the same workspace, and a member may grant a dependency only what the root package has in
  its own `caps`. Hence the workspace of its own for `showcase/`.

Those about types, `Option` and field defaults were retried on 0.0.23 and still hold. The ones about private methods
and capabilities were not. The one about `errdefer` does not show with a plain `Channel`, on 0.0.22 or 0.0.23.
None were retried on 0.0.25, where the code builds and passes its tests unchanged.

- `@derive` is refused on a refined `type`, and `Show` is not taken over from the base type:
  `@derive(Show) pub type Small = u8 where self <= 2`. Write the `impl` by hand, as `packet.blood` does.
- A refined value does not go where the base type is inferred from a generic: with `x: Small` and
  `v: Vec<u8>`, `v.push(x)` is a `type_mismatch`. Bind it first: `let n: u8 = x`.
- `std.VecDeque` has no `Eq` or `Hash`, so a struct that holds one cannot derive them. `Fifo` in
  `session.blood` adds both.
- `==` on two `Option<view T>` is refused even with `T: Eq`. Unwrap both and compare in a function that
  takes `T`.
- A private method (`priv fn T.f`) is only visible in its own file; a private free function is visible in
  its namespace. The methods of a `priv struct` cannot be called from another file either, whatever they are
  declared as (`Edge` is a plain `struct` for that reason).
- A linear variable named in an `errdefer` cannot be given a new value after it was consumed
  (`use_after_move`), so a function that closes a client and makes another one goes without `errdefer`.
- In this workspace a capability is checked where a layer is provided. In a package fetched from Git it is checked where the
  layer is defined, so `FileStore` needs `.Fs` in our `caps`, and `blood check` here does not show it when that is missing.
  The dependency `tls` needs it as well, for `TrustStore.system`, and so every program that uses skeyti has to grant it
  (`Grant { via: ["skeyti", "tls"], caps: [.Fs] }`).
- A package that is used from outside has to be granted the capability of every `needs` in it, called or not: without `.Random`
  an outside program is refused for `Scram.new`. The examples grant what an outside program has to.
- `Vec<u16>` has `contains`, a `Vec` of a refined type does not: no `Eq` is taken over from the base type.
- The value inside an `Option` cannot be changed in place: `is .Some(w)` binds a copy or a view, and neither
  `if mut o is` nor `.Some(mut w)` parses. `Client.websocket` is a `Vec` of at most one for that reason.
  A linear value goes there with `Vec.new_linear` and `push_linear`, and `v[0].method()` changes it in place.
- A field whose type is a recursive enum cannot have a default, not even a unit variant (`field_default`):
  `enum R { Missing, Many { v: Vec<S> } }` with `struct S { r: R = .Missing }`. Without the default it is fine, so
  `RawMetric { raw: .Missing }` names it.
