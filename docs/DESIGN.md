# TFWQuestItemTag — design

Mark **quest items** in *The Forever Winter*'s item tooltip, with a line **beneath the
Volume/Weight line**, so you know at a glance whether a piece of loot matters for a quest.

Everything below is grounded in decoding the shipped paks (CUE4Parse via the sibling
`forever-winter-datamine`) — the specific facts are flagged **VERIFIED** vs **HYPOTHESIS**.

---

## 1. Concept & scope

**Quest item (v1) = a dedicated quest object the game ships in `ItemDetailsData`.** In the
current build these are exactly the rows whose `RowName` begins with **`Quest_`** — 44 rows,
minus the one placeholder `Quest_DUMMY_WEAPON_ASSEMBLY_ITEM`, = **43 items** (Dog Tags, Water
Map, Teddy Bear, Battle Plans, Comms Device, Rat King's Wake, …).

Why the `Quest_` prefix and not the `Category` field: the datamine's existing `parse_items.py`
marks quest items by `Category ∈ {Banner, Insignia, Logbook, …}` (16 values). That rule is a
**strict subset** — it catches only **16** of the 43, missing 27 quest items (e.g.
`Quest_Water_Map`, `Quest_Teddy_Bear`, `Quest_RatKingPart`) whose `Category` is the generic
`Loot`. The `Quest_` RowName prefix is the game's own convention and the complete signal.
(VERIFIED: all 16 `QUEST_CAT` rows are also `Quest_`-prefixed; zero exceptions.)

**In scope (v1):** the 43 dedicated `Quest_*` items.
**Out of scope (v1), see §6:** loot a quest merely *requests* as a fetch/turn-in target, and
the 6 legacy rows in the separate `QuestItemDetailsData` table.

---

## 2. The tooltip, and why placement is easy (VERIFIED)

Decoded widgets: `WBP_ItemTooltips` (generic-loot card — the one in the feature screenshot)
derives from `WBP_BaseTooltip`. The base widget's tree has **exactly two `TextBlock`s**:
`ItemName` and `ItemDescription`. **There is no separate Weight or Volume widget.**

The Volume/Weight line is part of the **`ItemDescription` text**. Each item's
`ItemDetailsData.ItemDescription` string literally ends with a template tail:

```
Dog Tags of a Fallen Soldier Volume: {Volume} Weight: {Weight}
```

At display time the widget's ubergraph does `GetDataTableRowFromName → InventoryItemDetails`,
then `FText::Format` substitutes `{Volume}`/`{Weight}` (with `Fractional Digits = 2`, → `2.00`)
and writes the result into the `ItemDescription` TextBlock. **Nothing follows `{Weight}`.**

**Consequence:** to place our marker *beneath* Weight/Volume we only need to **append** to that
string — either the stored description (static vector) or the assembled TextBlock text (runtime
vector). No new widget, no layout surgery. (VERIFIED: 0 rows have any token after `{Weight}`.)

The item identity is available two ways (VERIFIED symbols): the tooltip instance carries
`ContainerItem.ItemRowHandle.RowName` (an FName == the `ItemDetailsData` key), and the shared
factory `BPFL_Tooltips_C:CreateTooltips(Selection, RowHandle, IsCurrency, …)` receives that same
`RowHandle` and returns the widget.

---

## 3. Two vectors (the FW modding pattern)

Same as the `field-guide.md` split. Both give correct placement; they trade user-friction
against build-complexity.

| | **A. Static pak (DataTable edit)** — *recommended for distribution* | **B. UE4SS Lua runtime** — *built, ready to test now* |
|---|---|---|
| Edit | append `\n>> QUEST ITEM` to the `ItemDescription` (Source+Localized) of the 43 quest rows in `ItemDetailsData` | hook the tooltip, read RowName, append to the live `ItemDescription` TextBlock |
| Ships as | a normal `_P.pak` (Nexus), like the `*Fix` mods | loose Lua under `ue4ss/Mods/` |
| End-user needs | **only the Signature Bypass** (every FW pak needs it) — **no UE4SS** | **RE-UE4SS via MO2** |
| Placement | beneath Weight (append after `{Weight}`) ✅ | beneath Weight (append after assembly) ✅ |
| Covers | every surface that renders `ItemDescription` (inventory, world/dangly, vendor) automatically | the widget class(es) we hook |
| Risk | **whole-asset clobber** — replaces `ItemDetailsData`, must rebase each patch | hook-timing hypothesis (see §5); per-variant |
| Safety | DataTable UAssetAPI round-trip is the **proven-safe** case (field-guide caveat #2) | reflection writes, idempotent |

**Recommendation:** ship **A** (widest reach, proven pipeline, no UE4SS). Keep **B** as the
prototype / live-tuning bench and as an option for players already running UE4SS.

---

## 4. Data pipeline (shared by both vectors)

`tools/gen_manifest.py` reads the decoded `ItemDetailsData.json` and emits the 43-row set:

- `mods/TFWQuestItemTag/Scripts/quest_items.lua` — `{ ["Quest_Radio"] = "Radio", … }`, `require()`d by the Lua mod.
- `data/quest_items.json` — the same list, reviewable in git; also the input list for the pak builder (§5A).

Selection rule: `RowName` startswith `Quest_`, minus `DUMMY`/`PLACEHOLDER`. Re-run after any
game patch. (The script prints a prefix-vs-`QUEST_CAT` diff as a sanity check.)

---

## 5. Build plans

### A. Static pak (recommended) — **build + in-game test still pending**
1. `python tools/gen_manifest.py` → the 43 RowNames (done).
2. Extract the current `ItemDetailsData.uasset` from the live paks (decoder `raw` mode, or
   `retoc` from `../UnkillablesRebalanceFix/tools/retoc/`). Always rebase on the current cook.
3. For each of the 43 rows, append `"\n>> QUEST ITEM"` to `InventoryItemDetails.ItemDescription`
   (both the Source and Localized FText) via **UAssetAPI** (the proven-safe DataTable path).
   No-op round-trip test first (caveat #2).
4. Repack with `retoc` into `900_TFWQuestItemTag_P.pak` (+ `.utoc/.ucas`).
5. Install behind the Signature Bypass; launch; hover a known quest item (Dog Tags) → the line
   shows beneath Weight. Verify a *non*-quest item is unchanged.

### B. UE4SS Lua (built) — **in-game confirmation pending**
Already in `mods/TFWQuestItemTag/` (`Scripts/main.lua` + `quest_items.lua` + `enabled.txt`).
Flow: POST-hook the tooltip → read `ContainerItem.ItemRowHandle.RowName` → manifest lookup →
append to `ItemDescription`. Idempotent.

**The one HYPOTHESIS to confirm live:** *which* lifecycle function has finished assembling the
description text. `main.lua` post-hooks `WBP_ItemTooltips_C:PreConstruct` (best guess: the only
BP event besides the ubergraph, and it reads the ExposeOnSpawn `ContainerItem`). If the
`UE4SS.log` `desc-before` line lacks `Volume:`/`Weight:`, assembly runs later — switch
`HOOK_FUNCS` to the widget's `Construct`/`Tick`, or hook `ExecuteUbergraph_WBP_ItemTooltips`
(post), or the cleaner shared factory `BPFL_Tooltips_C:CreateTooltips` (post; read `RowHandle`
param + returned widget — covers all tooltip variants at once). See the mod README "Tuning the
hook".

---

## 6. Risks & open questions

- **"Required for quests" broader scope (v2).** Loot a quest *requests* as a fetch/turn-in is
  **not** flagged. The mapping isn't a clean table: `BP_Gacha_DogFetch_*` pulls loot by **value
  tier**, not fixed items; `BP_CrateSpawner_ForQuests*` binds requirements on *level-placed
  actor instances* (empty in class dumps); `BP_QuestDataComponent` is an actor-level
  `IsQuestItem?` bool, not a lookup. So item→quest wiring lives in level actors, not static
  data. Extracting it would need level/actor dumps — a research task of its own.
- **Legacy `QuestItemDetailsData` (6 rows, excluded).** A separate table (Radio, Turret_*,
  Food, FoodTin) with generic keys and `_QUEST`/`_Demo` icons — likely GDC-demo leftovers.
  Excluded from v1 because their keys (`Radio`, `Food`) risk colliding with other RowNames and
  their in-game presence is unconfirmed. Revisit if they're seen live.
- **Patch durability.** Vector A clobbers `ItemDetailsData` → rebase per patch (the `*Fix`
  scripts already do this). Vector B is keyed by RowName → survives patches unless the widget
  UFunction names change. The `Quest_` convention itself could change (low risk).
- **Localization.** Vector A should edit both Source and Localized FText; non-English strings
  that lack the entry fall back to Source. Vector B tags the live text regardless of locale.
- **`Sniper Rifle` category** is a fragile label but irrelevant here (we select by prefix).

---

## 7. Next action

Vector B (Lua) is ready — **launch via MO2 with RE-UE4SS, hover Dog Tags, watch `UE4SS.log`
for `[TFWQuestItemTag] tagged Quest_DogTags (QUEST)`** and confirm the in-game line + hook
timing. If good, build Vector A (static pak) for a no-UE4SS Nexus release.
