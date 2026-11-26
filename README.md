# Snow Race Sprite

A faithful 1:1 Godot 4.7.2 remake of **Snow Race!!** (`jp.co.goodroid.hyper.snow`,
Unity 2020.3.6f1 by Goodroid) — rebuilt entirely from reverse-engineered data:
the recovered live master data (all 118 tuning constants, the 5-stage × 6-field
level structure, NPC AI profiles, skins, economy), the IL2CPP class dump, and
the original game's sprites, sounds and fonts extracted from the APK.

Presentation is **2.5D**: solid 3D track, characters as billboard sprites using
the original skin art (Santa, Deer, Girl, Worker, Fireman, Baby, NewYearElf,
Clerk, Snowman + default), original UI art, original SFX (hit/hyu/walk/slash/
skate/explosion/cheer — the original has no BGM).

## Play

Install `builds/SnowRaceSprite.apk` (signed, `com.sanjeevtg.snowracesprite`,
minSdk 24, arm64-v8a + armeabi-v7a):

```bash
ANDROID_SDK=/home/sanjeevtg/Android/Sdk
"$ANDROID_SDK/platform-tools/adb" install -r builds/SnowRaceSprite.apk
```

Desktop: run with Godot 4.7.2. Controls: drag left/right (or A/D, arrows) to
steer — the character auto-runs.

## The game (exactly the original's v1.0.5 master data)

- 5 stages cycling in order; each stage = 6 fields chained along the course
- Roll over snow mounds and snow surface to grow the snowball
  (+1 per mound, +1 per 6 m rolled, cap 20, scale = 1 + 0.18 × (count−1))
- Gimmicks between fields: Bridge S/M/L (spend snow to pave the crossing,
  0.6 per meter), SkateWater / SkateMagma slides (12 m/s, still draining),
  CircusMagma (dodge barrels), Stairs, Slopes
- Exit rides: Gondora, SkiJump, Trolley (original timings)
- Up to 3 named rivals with the original 6 NPC AI profiles
  (research/wander/chase parameters from the `npc` table)
- Bigger ball knocks smaller balls (snow pieces drop for anyone to grab)
- Goal: your snow becomes a kicked goal ball through RateCubes —
  coins = 100 × (1 + cubes reached), cubes reached = clamp(snow, 0, 10),
  plus the 0.8-probability ×5 bonus roll
- Skin shop: the 9 original skins at 100 coins; gacha release rolls
- Ads/monetization of the original are intentionally NOT ported (documented
  in `snow_reversed/08_docs/` instead)

## Cloud features

`scripts/autoload/cloud.gd` (offline-first):
- **Live master refresh** from the *still-active original server*
  (`https://d2q4k4xylv1v4f.cloudfront.net/snow/master/prd/1.0.5_and_game.json.encrypted.zip`,
  same xor-0x31 + zip container the Unity client used) — graceful fallback to
  the embedded `data/master.json`
- **Cloud save sync + leaderboard** — set `Cloud.backend_url` to your
  endpoint (Firebase/Supabase edge function returning `{"ok":true}`); empty =
  fully offline, nothing leaves the device

## Tests

```bash
GODOT=/home/sanjeevtg/tools/godot/godot
"$GODOT" --headless --path . -- --autotest=1
```

Validates: master data (20 tables, 118 params), 5×6 level catalog, all
original constants, RateCube economy (40-roll distribution), save/skins/gacha,
xor-0x31+zip crypto round-trip, world builds for all 5 stages, and a full
auto-steered gameplay simulation to the goal (currently wins stage 1 with a
3000-coin payout).

## Layout

- `scripts/autoload/params.gd` — all 118 original tuning constants
- `scripts/autoload/master_data.gd` — the recovered master DB + level builder
- `scripts/autoload/cloud.gd` — master refresh / save sync / leaderboard
- `scripts/world/` — field builder (9 shapes, 18 gimmicks, 3 rides, goal),
  racer (player + NPC AI, snowball math, combat), camera (original offsets)
- `scripts/main.gd` — flow: home → run → clear/gameover → next (auto-next)
- `data/master.json` — the decrypted live 1.0.5 production master
- `assets/` — curated original sprites/audio/fonts from the APK

Everything about the reverse engineering lives in `../snow_reversed/`
(inventory: `MANIFEST.csv`, docs: `08_docs/`, disassembly: `09_disassembly/`,
live master data: `10_master_data/`).

## Rebuild

```bash
GODOT=/home/sanjeevtg/tools/godot/godot
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . --export-release Android builds/SnowRaceSprite.apk
```

Keystore: `android/release.keystore` (same as IceBridgeRush; credentials in
`export_presets.cfg`).
