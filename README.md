# TFWQuestItemTag

Marks **quest items** in *The Forever Winter*'s item tooltip — a **`>> QUEST ITEM`** line
**beneath the Volume/Weight line** — so you can tell at a glance whether a piece of loot is
worth grabbing for a quest. Grounded in decoding the shipped paks (UE 5.4.2).

![where the line goes: beneath the Volume/Weight line on the item mouse-over card]

## The one-paragraph answer

The tooltip (`WBP_ItemTooltips`, child of `WBP_BaseTooltip`) has just two text blocks —
`ItemName` and `ItemDescription` — and the "Volume: X Weight: Y" line is the **tail of the
description text** (each item's `ItemDetailsData.ItemDescription` literally ends with
`… Volume: {Volume} Weight: {Weight}`). So marking an item is just **appending one line** to
that string; it lands beneath weight/volume for free. "Which items are quest items?" is
answered by the game's own naming: the **43** `ItemDetailsData` rows named `Quest_*` (minus a
placeholder). See **[docs/DESIGN.md](docs/DESIGN.md)** for the full, evidence-flagged design.

## Two ways to ship it

- **Static pak (recommended for release)** — append the marker to the 43 quest rows'
  `ItemDescription` in `ItemDetailsData` and repack. A normal Nexus pak; end users need only
  the **Signature Bypass**, no UE4SS. Uses the proven-safe DataTable pipeline. *Build + in-game
  test pending* — recipe in [docs/DESIGN.md §5A](docs/DESIGN.md).
- **UE4SS Lua (built, test now)** — [`mods/TFWQuestItemTag/`](mods/TFWQuestItemTag/): hooks the
  tooltip, reads the item RowName, appends the line at runtime. Needs RE-UE4SS via MO2. Great
  as the live bench and for players already running UE4SS.

## Layout

```
tools/gen_manifest.py                     datamine ItemDetailsData -> the quest-item manifest
data/quest_items.json                     the 43 selected rows (reviewable)
mods/TFWQuestItemTag/
    Scripts/main.lua                      the UE4SS Lua mod
    Scripts/quest_items.lua               GENERATED manifest (require()d by main.lua)
    enabled.txt                           empty; UE4SS auto-enables the folder
    README.md                             install + config + hook-tuning
docs/DESIGN.md                            concept, verified widget facts, both build plans, risks
```

## Regenerate the manifest (after a game patch)

```
python tools/gen_manifest.py
```

Reads the sibling `forever-winter-datamine` dump by default; pass `--item-details <path>` to
point elsewhere. Selection rule: `RowName` starts with `Quest_`, minus dummies.

## Requires

- **Manifest:** `python3` + a decoded `ItemDetailsData.json` (from `forever-winter-datamine`).
- **Lua mod (vector B):** the game + **RE-UE4SS** (UE5.4 build) launched through **MO2**.
- **Static pak (vector A):** `retoc.exe` (reuse `../UnkillablesRebalanceFix/tools/retoc/`) +
  UAssetAPI + the Signature Bypass.

## Status

Research + Lua mod complete and grounded in the pak dump. **Pending:** in-game confirmation of
the Lua hook timing (§5B), then the static-pak build for a no-UE4SS release. Not yet published.

## License

MIT — see [LICENSE](LICENSE).
