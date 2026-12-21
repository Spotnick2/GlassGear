# AGENTS.md: Glass Gear

This is the shared baseline for any coding agent. `CLAUDE.md` adds Claude-specific notes; where the
two overlap, this file wins. The workspace-wide rules are in `C:\Projects\WoW\CLAUDE.md`: the API
dump, References, probes, deploy target and secrets.

## What this is

Glass Gear is a WoW **Forever** addon (Interface 16001, Lua 5.1, Vanilla content on the Retail
codebase) for gear comparison and upgrade advice.

The single global is `GlassGear`, and `GlassGear.API` is the public v1 contract
([docs/API.md](docs/API.md)).

## Rules

- **Pure engine.** `Engine/*`, `Profiles/PawnString.lua`, `Item/ItemContext.lua` (decisions),
  `Character/Spec.lua` and `Character/Baselines.lua` never call game APIs. Every decision lives
  there and is tested under plain Lua.
- **`Core/Compat.lua` is the only file that calls item and character game APIs.** Every name it
  uses is in the newest dump (`References/Forever/api`, highest build). Behaviour is trusted only
  after a probe ([docs/FOREVER-PROBE.md](docs/FOREVER-PROBE.md)).
- **The three policies are independent.** Tooltip, marker and protection never share settings, and
  protection never reads marker visibility ([adr/0006](docs/adr/0006-independent-policies.md)).
- **Missing data is never zero.**
  - No weights reads "no weights".
  - Missing item data is `pending`.
  - A missing baseline slot is `unknown`.
  - Untrusted baselines never give a `clear` protection verdict.
- **Ownership comes from provenance** (`self` / `own-account`), never from AltStable's `account`
  label or roster membership. "Synced" never means "transferable".
- **Sync** follows AltStableSync's per-entry model ([adr/0001](docs/adr/0001-sync-ownership.md)).
  - Never field-merge.
  - Never mint a version on receipt, except when retiring conflict copies.
  - The writer token is fresh every session.
- **Spec keys and entry ids are stable.** Add to them; never rename them.
- **Pawn is CC BY-NC-ND.** Implement its documented format and behaviour; never copy its code.
- **Reference copies stay private.** Never cite a third-party reference copy (its path, version or
  `file.lua:line`) in code, docs, tests or issues; the citations live in the private project
  memory, which the reference index reads. Naming an addon we integrate with is fine.
- **No `## Dependencies`**, only `OptionalDeps`. No GameTooltip restyling, no writes to Blizzard
  globals (`SlashCmdList` fields only).
- **Player text goes through `GG.L`** (GG-403, `Core/Locale.lua`): `L["English text"]`, a literal
  key, one format string per sentence (`L["Not an upgrade for %s"]:format(spec)`). Never branch on
  displayed text: return a kind or a flag beside it. Codes, keys, Pawn syntax, API data for other
  addons and `geterrorhandler()` messages stay English. After adding keys, run
  `python -I Tools/locale_catalogue.py` (tests/test_locale.lua checks `Locales/enUS.lua`).
- **Tests.** Every new test is mutation-checked once: break the code and watch the test fail.
  Stubs (`tests/wow_stubs.lua`) model Forever, and every stubbed name must exist in the dump.
- **WowTestKit.** The test scaffolding is WowTestKit (`C:\Projects\WoW\WowTestKit`; its README is
  the reference) at the commit and client build `tests\kit.pin` names. `tests\run.ps1` puts that
  commit in `%LOCALAPPDATA%\WowTestKit\<sha>` and hands off to the kit's runner; CI fetches it
  with `tests\fetch_kit.sh`. `tests\kit.lua`, `kit.ps1` and `fetch_kit.sh` are the kit's
  bootstrap copies: never edit them here. A kit need is an issue on the kit, worked around in
  `tests\wow_stubs.lua` with a `-- WowTestKit #N:` comment meanwhile. `tests\run.ps1 -KitDev`
  runs against the `..\WowTestKit` working copy instead of the pin. A test that loads the addon
  dofiles `tests/wow_stubs.lua` first; a pure engine test dofiles only `tests/harness.lua`.

## Build, test, deploy

```
pwsh tests/run.ps1          # luac -p on every file + tests/test_*.lua (Lua 5.1, WowTestKit)
pwsh Tools/deploy.ps1       # -> _forever_\Interface\AddOns\GlassGear (+ LibGlass at its .pkgmeta pin)
pwsh Tools/deploy.ps1 -SiblingLibs   # ...with ..\LibGlass as it is, to try local library work
```

A set `$env:LIBGLASS` wins over the pin. If the pin can't be resolved, nothing is deployed.

After deploying, the owner does `/reload` in game, which loads a brand-new addon folder too. Deploy
yourself after a change.

## Workflow

- The backlog is [docs/BACKLOG.md](docs/BACKLOG.md), mirrored as GitHub issues.
- Work goes issue → branch off `main` → PR with `Closes #N`. The owner reviews and merges, except
  docs-only PRs that aren't worth a review.
- Cross-repo work goes as issues in the other repos ([docs/INTEGRATION-GAPS.md](docs/INTEGRATION-GAPS.md)).
  Never edit a sibling repo from this one.
- Releases follow `References\Docs\RELEASING.md`.

## At an Interface bump

A new client build with the same Interface needs nothing here, unless an issue names an API it
changed. No code or saved data records the build the addon was checked on. A new `## Interface:`
is a full check:

1. Update `16001` where it means the client (`git grep 16001`): the TOCs, `Tools/deploy.ps1`, the
   package check and the tests.
2. Check that every name the addon calls is in the newest dump, and move `build=` in
   `tests/kit.pin` to a build of that Interface. Run the tests.
3. In game, `/reload`: Bugsy (`/bugsy`, This session) shows nothing from `AddOns/GlassGear/`, and
   `/gg diag` reports the running build.
4. Re-run P1 to P11 of [docs/FOREVER-PROBE.md](docs/FOREVER-PROBE.md), and record each result with
   its build.

## Releasing

- **A release tag** (`vX.Y.Z`, not an alpha or beta) updates `README.md` and `README.curseforge.md`
  in its prep PR, and the PR says that `README.curseforge.md` changed (`RELEASING.md` §3).
  The next prep PR also starts tracking `README.curseforge.md` (`RELEASING.md` §1).
- **CurseForge** project `1778699`; its packager builds a file from every pushed tag through the
  repo's webhook. No CurseForge key lives in the repo, and the packager never uploads from CI.
- **Wago Addons** project `O67b5PN3`; the `wago` job uploads CI's zip for a tag (`WAGO_API_TOKEN`
  secret, set from the owner's secrets folder).
- **GitHub Release**: the `release` job publishes the same zip and `release.json` for a tag.
- The TOC carries both IDs (`X-Curse-Project-ID`, `X-Wago-ID`; `tests/test_manifest.lua`).
- `README.curseforge.md` (the CurseForge and Wago description) is untracked: `.git/info/exclude`
  and `.pkgmeta` ignore it. The owner pastes it.
