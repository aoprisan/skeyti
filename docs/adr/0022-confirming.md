# 22. Acknowledging a message when the program is done with it

**Problem.** The client acknowledged a message at QoS 1 or 2 as it read it. From then on the server forgets it, and a program that ends while
it is at work on it, or that has handed it to another thread, loses it. A `FileStore` only covered the one last given by `next`.

**Decision.** `Options.confirm`, off by default. With it `Received` carries a `Receipt`, and PUBACK or PUBREC go out after `confirm(receipt)`.

- **In any order.** Workers finish as they finish, but acknowledgements have to go in the order the messages came (4.6), PUBACK and PUBREC each
  for itself. So the session keeps those that came too early until the ones before them are confirmed.
- **QoS 1: a receipt ends with its connection.** The server sends the message again, with a new one, and `confirm` answers `false` for the old.
  That is what QoS 1 allows, and nothing has to be guessed about a copy.
- **QoS 2: a receipt lasts as long as the session.** The copy after a cut is not shown again. It can be confirmed while offline; PUBREC then waits
  until the copy is there, since the server may not take it before.
- **The server is the store.** What is not confirmed is not saved, and comes again to the next process with `dup` set. A confirmed identifier at QoS 2
  is saved before its PUBREC goes, as before (ADR 0006). So QoS 2 is confirmed once, but a program killed between its work and `confirm` does
  that work twice. Only the program can close that gap, by writing both in one step.
- **`receipt` is an `Option`**, not a second event: at QoS 0, and for what an older process had acknowledged, there is nothing to confirm.

**Not done.** There is no way to refuse a message. MQTT 3.1.1 has none, and in MQTT 5 a reason code ends the delivery just the same.
Sparkplug keeps to acknowledging at once, as its sessions are clean ones.

**Costs.** A program that forgets a receipt stops the flow: Mosquitto lets 20 wait, MQTT 5 as many as `ReceiveMaximum` in CONNECT says. It also holds
back the acknowledgements behind it. With `clean_session: true` the option still slows the server down, but a crash loses what was open.

**Checked by** the model with an application that confirms in any order (`handled` in `model_tests.blood`), with cuts, a lost session and crashes; by a
property on the order in `confirm_tests.blood`; and by `interop/killer.py` with `confirm` against Mosquitto.
