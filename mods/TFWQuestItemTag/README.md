# TFWQuestItemTag

**Vector:** UE4SS Lua runtime · **Difficulty:** easy · **Needs UE4SS:** yes (RE-UE4SS via MO2)

Appends a **`>> QUEST ITEM`** line to an item's in-game tooltip when that item is a quest
item — placed **beneath the Volume/Weight line**, so at a glance you know whether a piece of
loot is worth grabbing for a quest.

It does this without adding a UMG widget or shipping a pak: the game assembles
`Volume: X  Weight: Y` as the *tail* of the tooltip's `ItemDescription` text, so the mod
simply appends one more line to that text when the hovered item's RowName is in the manifest.

## Files
```
Scripts/main.lua          -- the mod (hook -> read RowName -> manifest lookup -> append line)
Scripts/quest_items.lua   -- GENERATED manifest (RowName -> display name); do not hand-edit
enabled.txt               -- empty; UE4SS auto-enables the folder
```

Regenerate the manifest after a game patch from the repo root:
```
python tools/gen_manifest.py
```

## Install (MO2)
Stage it like any UE4SS Lua mod, at
`…/mods/TFWQuestItemTag/Root/Windows/ForeverWinter/Binaries/Win64/ue4ss/Mods/TFWQuestItemTag/`
(the `Scripts/` + `enabled.txt` folder above). Enable **TFWQuestItemTag** in the MO2 profile
(below RE-UE4SS in the list) and launch through MO2. Alternatively add `TFWQuestItemTag : 1`
to `ue4ss/Mods/mods.txt` instead of using `enabled.txt`.

## Config
Edit the top of `main.lua`:
- `MARKER` — the text to append (default `>> QUEST ITEM`; the tooltip's VCR font is ASCII).
- `SHOW_NAME` — `true` appends the item's quest name too (`>> QUEST ITEM: Water Map`).
- `MARK_NON_QUEST` — `true` also prints `Quest Item: No` on non-quest items (noisy; off by default).
- `DEBUG` — logs every tooltip's RowName + pre-text to `UE4SS.log` (leave on until confirmed).

## How it works (and why polling, not a hook)
`v0.1.0` tried to `RegisterHook` `WBP_ItemTooltips_C:PreConstruct` at load and failed —
`no UFunction with the specified name was found` — because the tooltip widget class isn't in
memory at startup (it loads lazily on first inventory/hover). `v0.1.1` instead **polls** for
live tooltip instances (`FindAllOf("WBP_ItemTooltips_C")` on a `POLL_MS` timer, the FWStealth
pattern) and tags them. That sidesteps two problems at once: it can't fire before the class
exists (poll just finds nothing), and anything it finds is already constructed — so the
`ItemDescription` text (incl. `Volume:`/`Weight:`) is fully assembled and our line appends
beneath it. Idempotent: guarded on the marker, so a re-set/pooled tooltip never double-tags.

Verify: launch, hover a quest item (Dog Tags, Water Map), check `UE4SS.log` for
`tagged Quest_… (QUEST)` and the in-game line. With `DEBUG` on, each tooltip logs once:
`tooltip rowName=Quest_DogTags desc="… Volume: 5.00 Weight: 0.20"`. If `rowName=` is
`nil`/`None`, the struct read needs adjusting; if `desc=` has the text but no marker appears,
the `SetText` path is the fix (the log will print `SetText failed …`). `dump_object` (via
`ConsoleCommandsMod`) on a live tooltip helps inspect the instance.

## Scope (v1)
Tags the game's **dedicated quest items** — the 43 `ItemDetailsData` rows named `Quest_*`
(minus the `PLACEHOLDER` dummy). These are the objects you collect/turn in for quests. Loot
that a quest merely *requests* (fetch/turn-in targets) is **not** flagged yet — that mapping
isn't cleanly datamined; see the repo `docs/DESIGN.md` "Open questions".

## Notes / fallback
Uses reflected property access (`tooltip.ContainerItem.ItemRowHandle.RowName`,
`tooltip.ItemDescription:GetText()/:SetText(FText(...))`) like FWStealth. If a UE4SS build
rejects the direct struct read, resolve the row via `Reflection()` instead. The append is
idempotent (guarded on the marker), so re-scanning a live tooltip never double-tags.

**Status:** `v0.1.1` loads cleanly and the manifest reads (confirmed under UE4SS v3.0.1 Beta:
`loaded manifest: 43 quest items`). **Pending:** confirmation that the tag renders in-game —
check `UE4SS.log` for `[TFWQuestItemTag] tagged …`.
