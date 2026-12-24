# 0012: Data sets, templates and property sets

**Decision.** They are values like the others: `Value.DataSet`, `Value.Template`, and `properties` on `Metric`,
`Reading` and `Current`. A property's value can again be a set or a list of sets. The structs are plain data; the
rules are checked when a metric is declared, reported or written (`BadValue`, `BadTemplate`).

**Definitions** are metrics of the node with `of: None`. All of them are in the NBIRTH, so they are given to
`EdgeNode.new` and never change. An instance has to name one of them, also one on a device, and has all its
members and parameters with the same types when it is declared. The text has no way to define a template later.

**A part changes a part.** `report`, `write` and incoming data may name only some members. Those take the
place of the old ones, the others stay with their own times. The edge node always sends the whole instance: at
QoS 0 a host can then miss a message and still be right after the next. A command goes out as it was written.
`HostEvent.Data` has what was sent, `HostApp.current` has everything.

**All or nothing.** A template with one member nobody can read is not read at all, and neither is a command
with such a property: half a recipe is worse than none. In births and data an unreadable property is left out
and counted in `skipped`, since the value beside it is still good. A data set whose columns, types and rows do
not agree is no value.

**Properties stay, the quality does not.** The text does not say what a missing property in a data message
means. Here the old one holds, as a unit does, except for `Quality`: that is about one value, and none means
good. Since another host may read it the other way, a metric that once had a quality always says it.
Codes other than 0, 192 and 500 cannot be sent, and are read as `quality() == None`.

**Hostile input.** Two bytes can make a member, and nesting costs a stack frame. So templates and sets go at
most 16 deep, on both sides, and `max_values` (100000) bounds the members, properties, columns, rows
and cells of a message, beside `max_metrics`. A metric keeps at most 100 properties. For a known instance only its own members are
taken, so what a host holds does not grow with every message.

**Where the specification is unclear.** A null cell or parameter has no flag: it is one without a value. Members
always carry their type when we send them, and may lack it when we read data. Whether an instance refers to a
definition the node sent is a rule for the sender; the host does not check it.

**Left out:** metadata, extensions, and a null template, since nobody could tell of which kind.

**Checked** byte by byte against Google's Protocol Buffers library; over random nested values, damaged ones and
random reports, after which node and host have to agree; and in `interop/sparkplug.sh`, both ways, with the
Python host and node.
