# AGENTS.md

Context guide for working on this Cluedo Godot project.

## Project Overview
- **Engine**: Godot 4.5 (`GL Compatibility` renderer)
- **Window**: `800×800`, stretch mode `viewport`
- **Main scene**: `res://scenes/main_menu/main_menu.tscn` (`uid://c8xom0r251w4f`)
- **Autoloads**: None registered yet (`global/global_vars.gd` exists as an empty stub).
- **Input actions** (defined in `project.godot`):
  - `mouse_left_click` (mouse button 1)
  - `middle_click` (mouse button 3)
  - `scroll_up` (mouse button 4)
  - `scroll_down` (mouse button 5)

## Running & Verifying
Run headless verification with Godot 4.5.x console binary:
```powershell
godot --headless --path "." -s "<path_to_script.gd>"
```
Prefer headless verification scripts (extending `SceneTree`) to validate scene loading, TileMap logic, and assertions without opening the GUI. When adding a new `class_name`, note that Godot's script class cache may need an editor scan (`--editor --quit`) before other headless scripts resolve it; `preload()` works immediately without a cache refresh.

## Directory Layout
```
data/
  board/           cell.png, door.png, highlighted_cell.png, outside.png, room.png, wall.png, wall_corner.png
  cards/
    character/     green.png, mustard.png, peacock.png, plum.png, scarlet.png, white.png
    location/      ballroom.png, billiard_room.png, conservatory.png, dining_room.png, hall.png, kitchen.png, library.png, lounge.png, study.png
    weapon/        candlestick.png, knife.png, lead_pipe.png, revolver.png, rope.png, wrench.png
  menu/            main_menu_bg.webp
  player/          player_blue_sprite.png, player_red_sprite.png
global/
  global_vars.gd   Empty stub (`extends Node`), not yet autoloaded
scenes/
  audio/
    sfx_manager.gd  Procedural `AudioStreamWAV` board-game SFX (`click`, `step`, `dice`, `door`, `suggest`, `disprove`, `eliminated`, `win`) with mute toggle
  board/
    board.tscn     Board root (`Camera2D`, `main_board`, `highlights`, `BoardLabels`, `player_blue`, `GameController`, `SFXManager`, `GameHUD`)
    board_data.gd  Pure data/helper module (`ROOMS`, `DOOR_TO_ROOM`, `START_CELLS`, secret passages, standing slots)
    board_labels.gd  9 room name overlays, secret passage hints, and center `CLUEDO / CASE FILE` badge
    camera_2d.gd   HUD-aware default framing (`zoom = 0.87`), zoom-at-mouse (`0.87–4x`), clamped middle-click pan, `R` hotkey reset
    main_board.gd  Dynamic-bounds BFS + `find_path_for_player()`, tweened step movement, room entry/exit & secret passages, non-destructive highlights, `player_moved` & `destination_selected` signals, `controller_managed` mode
  card/
    card_resource.gd  Cluedo `Resource` (`class_name CardResource`: `id`, `display_name`, `category` enum `CHARACTER`/`WEAPON`/`ROOM`, `texture`, `get_category_name()`)
    deck_manager.gd   All 21 card definitions (`data/cards/`), `create_all_cards()`, `setup_game_deck()`, `check_accusation()`, `find_matching_cards()`
  game/
    game_controller.gd  Pass-and-play turn state machine (`SETUP` → `TURN_START` → `ROLL_OR_PASSAGE` → `MOVE` → `SUGGEST_OR_ACCUSE` → `DISPROVE` → `TURN_END` → `GAME_OVER`), `2d6` roll, suspect pull, clockwise disprove (including eliminated players)
  main_menu/
    main_menu.tscn Full-rect Control with background, "Cluedo" title, Start/Exit buttons
    main_menu.gd   Start -> `board.tscn`, Exit -> `get_tree().quit()`
  player/
    player.gd      Token state (`player_id`, `display_name`, `start_cell`, `current_cell`, `current_room`, `is_eliminated`, `is_ai`, `was_pulled_into_room`, `has_suggested_this_turn`, `hand`), `set_cell()`, `reset_turn_flags()`, initial badge (`S`/`M`/`W`/`G`/`Pe`/`Pl`), active-turn ring & eliminated dimming
    player_blue.tscn  Single `Sprite2D` (`player_blue_sprite.png` + `player.gd`)
  ui/
    game_hud.gd    `CanvasLayer` gameplay HUD built in code: top/bottom bars (`Cards`, `Notepad`, `SFX`, `Reset View` + turn actions), pass-and-play turn curtain (+ pre-game 2–6 player stepper), hand viewer, per-player detective notepad, suggestion/accusation dialogs, disprove & private reveal curtains, game-over case-file panel
styles/
  normal_button.tres, hover_button.tres, pressed_button.tres  Shared StyleBoxFlat (16px radius, shadow)
```

## Board & TileSet Reference (`scenes/board/board.tscn`)
- **Grid**: `25×25` tiles (`X: 0..24`, `Y: 0..24`), `32×32 px` each = `800×800 px`.
- **Scene node order** (draw order bottom → top):
  1. `Camera2D` (`anchor_mode = 0`, top-left origin, framed at `zoom = 0.87` between HUD bars)
  2. `main_board` (`TileMapLayer`, `main_board.gd`) — authoritative board geometry
  3. `highlights` (`TileMapLayer`, shares `TileSet_8l818`) — overlay for movement highlights
  4. `BoardLabels` (`Node2D`, `board_labels.gd`) — room names, secret passage hints, center `CLUEDO` badge
  5. `player_blue` (`Sprite2D`, `player.gd`) — reused for `"peacock"` (hidden otherwise)
  6. `GameController` (`Node`, `game_controller.gd`) — runs `setup_game.call_deferred()` and spawns tinted player tokens as siblings on `Board`
  7. `SFXManager` (`Node`, `sfx_manager.gd`) — procedural `AudioStreamWAV` sound effects (no-ops in headless mode)
  8. `GameHUD` (`CanvasLayer`, `layer = 10`, `game_hud.gd`) — connects to `GameController` signals before Turn 1 starts
- **Custom data layers** (`bool`, type `1`):
  - Layer `0`: `is_walkable`
  - Layer `1`: `is_room`
  - Layer `2`: `is_door`
- **TileSet atlas sources** (IDs `3`, `4`, `5`, `9` are unused):
  - `0`: `highlighted_cell.png` — no flags
  - `1`: `cell.png` — `is_walkable = true` (192 tiles)
  - `2`: `outside.png` — no flags (61 tiles)
  - `6`: `room.png` — `is_room = true` (182 tiles)
  - `7`: `wall.png` — `is_room = true` (130 tiles)
  - `8`: `wall_corner.png` — `is_room = true` (43 tiles)
  - `10`: `door.png` — `is_walkable = true`, `is_door = true` (17 tiles)
- **Door coordinates (17 total, mapped in `board_data.gd`)**:
  - `kitchen`: `(4,6)` — secret passage ↔ `study`
  - `ballroom`: `(8,5)`, `(9,7)`, `(15,7)`, `(16,5)`
  - `conservatory`: `(21,5)` — secret passage ↔ `lounge`
  - `dining_room`: `(7,12)`, `(6,15)`
  - `billiard_room`: `(19,9)`, `(23,12)`
  - `library`: `(21,14)`, `(18,16)`
  - `lounge`: `(7,19)` — secret passage ↔ `conservatory`
  - `hall`: `(12,17)`, `(13,17)`, `(15,19)`
  - `study`: `(18,21)` — secret passage ↔ `kitchen`
- **Suspect starting corridor tiles (`BoardData.START_CELLS`)**:
  `white`: `(9,0)`, `green`: `(15,0)`, `peacock`: `(24,6)`, `scarlet`: `(17,24)`, `plum`: `(8,24)`, `mustard`: `(0,17)`
- **Board layout** (`.` corridor, `D` door, `R` room, `#` wall, `+` corner, space outside):
  ```
      0123456789012345678901234
   0: +####+   .     .   +####+
   1: #RRRR# ...+###+... #RRRR#
   2: #RRRR#..+#RRRRR#+..#RRRR#
   3: #RRRR#..#RRRRRRR#..#RRRR#
   4: #RRRR#..#RRRRRRR#..+RRRR+
   5: +RRRR#..DRRRRRRRD...+D#+ 
   6:  +##D+..#RRRRRRR#........
   7: ........+D#####D+....... 
   8:  ..................+####+
   9: +####..............DRRRR#
  10: #RRRR##+..      ...#RRRR#
  11: #RRRRRR#..      ...#RRRR#
  12: #RRRRRRD..      ...+###D+
  13: #RRRRRR#..      ........ 
  14: #RRRRRR#..      ...+#D#+ 
  15: +#####D+..      ..+RRRRR+
  16:  .................DRRRRR#
  17: ..........+#DD#+..+RRRRR+
  18:  .........#RRRR#...+###+ 
  19: +######D..#RRRRD.........
  20: #RRRRRR#..#RRRR#........ 
  21: #RRRRRR#..#RRRR#..D#####+
  22: #RRRRRR#..#RRRR#..#RRRRR#
  23: #RRRRRR#..#RRRR#..#RRRRR#
  24: +######+. +####+ .+#####+
  ```

## Conventions & Gotchas
- **Never overwrite `main_board` for highlights or overlays**: Use the `highlights` `TileMapLayer` (source `0`) and clear it with `highlights.clear()`.
- **Derive board bounds dynamically**: Use `get_used_rect()` (currently `Rect2i(0, 0, 25, 25)`); do not hardcode `21`.
- **Keep `visited` seeded with `start`** in BFS so even dice rolls cannot loop back onto the current tile.
- **Use `_unhandled_input`** for board clicks so future UI controls can consume clicks first.
- **Put gameplay HUD inside a `CanvasLayer`** on `board.tscn` so UI stays fixed while `Camera2D` zooms/pans.
- **Preserve `tile_map_data`** in `board.tscn`; edit board metadata in code/resources or the Godot editor rather than hand-editing the base64 blob.

## Progress & Roadmap
- [x] **Step 1 — Board prototype fixes**: Dynamic `25×25` bounds, `highlights` overlay layer, validated click-to-move, flattened `player_blue.tscn`, added `player.gd`, fixed BFS start-revisit bug. `player_blue` starts at `(24, 6)` with `@export var move_steps := 5` for testing.
- [x] **Step 2 — Board semantics**: Added `board_data.gd` mapping all 9 rooms, 17 doors, 6 standing slots per room (source `6`), 6 suspect starting tiles, and 4 bidirectional secret passages (`kitchen ↔ study`, `conservatory ↔ lounge`). Updated `main_board.gd` with room entry on door clicks, multi-door room-exit BFS (no same-room re-entry), `use_secret_passage()`, `get_occupied_cells()`, and `player_moved` signal.
- [x] **Step 3 — Card & deck layer**: Replaced `card_resource.gd` with Cluedo fields (`id`, `display_name`, `category` enum, `texture`, `get_category_name()`). Added `deck_manager.gd` wiring all 21 cards from `data/cards/` (6 characters, 6 weapons, 9 rooms matching `BoardData` 1:1), secret envelope selection + fair round-robin dealing (`setup_game_deck()`), `check_accusation()`, and `find_matching_cards()`.
- [x] **Step 4 — Turn state machine**: Added `scenes/game/game_controller.gd` (pass-and-play default, `is_ai` hook for future bots) with phases `SETUP → TURN_START → ROLL_OR_PASSAGE → MOVE → SUGGEST_OR_ACCUSE → DISPROVE → TURN_END → GAME_OVER`, `2d6` dice rolls, secret passages, stay-and-suggest when pulled into a room, suspect pull, clockwise disprove (including eliminated players), elimination & win/loss handling, deferred setup for clean HUD signal binding, and tinted player tokens wired into `board.tscn`. Updated `main_board.gd` with `controller_managed` mode and `destination_selected` signal.
- [x] **Step 5 — Gameplay UI (`CanvasLayer`)**: Added `scenes/ui/game_hud.gd` wired into `board.tscn` (`layer = 10`) with top status/dice bar, bottom action bar (`Cards`, `Notepad`, `Roll Dice`, secret passage, `Stay & Suggest`, `Suggest`, `Skip`, `Accuse`, `End Turn`), pass-and-play turn curtain with 2–6 player count selector, hand viewer, per-player detective notepad (`✓`/`✗`/`?`), suggestion & accusation dialogs, private disprove & pass-back reveal modals, and end-of-game envelope reveal with replay/menu buttons.
- [x] **Step 6 — Polish**: Added HUD-aware camera framing (`zoom = 0.87`–`4.0`), pan bounds clamping, and `R` / `Reset View` reset (`camera_2d.gd`); 9 room labels, secret passage badges, and center `CLUEDO / CASE FILE` badge (`board_labels.gd`); BFS shortest-path step-by-step tweened movement + secret-passage pop (`main_board.gd`); distinct token initial badges, active-turn ring/scale highlight, and eliminated dimming (`player.gd`); procedural `AudioStreamWAV` SFX (`sfx_manager.gd`) with HUD `SFX`/`Muted` toggle.
