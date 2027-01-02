# ADR-0005: Weight sources and provenance

- Status: accepted (2026-11-01); `default` implemented by GG-120 (the numbers are WoWSims Forever's preset weights since 2027-01-01, the owner's decision)

Every profile records `source`, `importedAt` / `updatedAt` and, when it is known, `origin` (a free
text label, such as the Pawn scale name).

| `source` | Meaning | Import path |
|---|---|---|
| `imported-pawn` | A Pawn v1 scale string | Pawn string import |
| `wowsims-pawn-ep` | A WoWSims "Pawn EP" export, recognised by its scale name `"<Spec> WoWSims Weights"` | Pawn string import. The warning about stats WoWSims drops was removed in #97: WoWSims Forever's exporter carries hit, crit, haste and school damage (only Hp5 among scored tokens is left out, [FORMATS.md](../FORMATS.md)) |
| `manual` | Edited in Glass Gear | Profile editor |
| `default` | Glass Gear's per-spec defaults (`Data/Defaults.lua`, GG-120), generated from WoWSims Forever's preset weights (MIT; `Tools/gen_default_weights.py` -> `Data/DefaultWeights.lua`). Read-only data, never stored or synced; any import for the spec replaces it; never trusted by protection | None: used when a spec has no profile. Pawn's built-in numbers are CC BY-NC-ND and are never shipped ([research/default-weights.md](../research/default-weights.md)) |
| `sim-result` | Results of an external simulation | Future (GG-502), through AltStable Companion (ASC-001) |

These are **not weights**, and cannot be imported as weights:

- a SimulationCraft addon profile;
- a WoWSims character JSON or WowSimsExporter export.

Each is a character description that needs an external simulation. Import shows that explanation
instead of failing silently.

The UI shows the source label and freshness on every profile, and in the detailed comparison
("Source: imported weights"). Imported, default and simulated results are never mixed or relabelled.
