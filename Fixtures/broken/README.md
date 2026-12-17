Damaged files for robustness tests (`GP5RobustnessTests`). Each must give a readable error, never a crash.

- `truncated.gp5`: the first 4,000 bytes of `gp5-examples/soft-spot.gp5`
- `header-only.gp5`: the first 31 bytes (just the version string); MuseScore 4.7.8 crashes on this one
- `garbage.gp5`: the text "not a guitar pro file"
- `gp4.gp5`: soft-spot with its version string changed to Guitar Pro 4.06
