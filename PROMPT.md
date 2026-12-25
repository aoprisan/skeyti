# First prompt

Open Claude Code in this folder and paste:

```text
Read CLAUDE.md and PLAN.md, then lib.blood and lib_tests.blood. Run `just setup` if `blood --version` is not 0.0.23, then `just ci` and confirm it passes before you change anything.

Start with milestone 1. Before writing the codec, show me the packet types, the error type and the decode function signatures.

Stop after the milestone for my review. If the compiler refuses the design, show me the smallest example that fails instead of working around it.
```
