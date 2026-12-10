# Calamity Switch

A three-lane side-scrolling survival game written in Verilog for the **Digilent Nexys A7-100T** FPGA board (CPE222 final project).

Dodge obstacles for a 3-minute round. Use the four switches to turn on abilities, but only two can be on at a time. The game is drawn on a VGA monitor, and the score and high score are shown on the 7-segment display.

![Gallery of the VGA output](screenshots/gallery.png)

*Frames captured from a simulation of `game_top` (640×480 VGA output).*

---

## Hardware

| Item | Value |
|---|---|
| Board | Digilent Nexys A7-100T |
| FPGA part | `xc7a100tcsg324-1` |
| Tool | Vivado 2024.2 |
| Display | VGA, 640×480 @ 60 Hz |
| Clock | 100 MHz on-board clock |

## Controls

| Input | Action |
|---|---|
| **BTNC** | Start, pause or resume. On GAME OVER it goes back to the START screen. |
| **BTNU / BTND** | Move up or down a lane (needs Lane Switch, SW3) |
| **BTNR** | Melee attack (needs Melee, SW1) |
| **SW0** | Speed |
| **SW1** | Melee |
| **SW2** | Shrink |
| **SW3** | Lane Switch |
| **CPU_RESETN** | Full reset (also clears the high score) |
| **LED0–3** | Show which abilities are on |
| **7-segment** | Left 4 digits = score, right 4 digits = high score |

## How to play

1. **START screen:** put all four switches **down**, then press **BTNC**.
2. **Playing:** the world scrolls and the timer counts down from **3:00**. Flip switches to turn abilities on or off.
   - At most **two** abilities can be on. Turning on a third replaces the oldest one.
   - A small **1** and **2** above the ability boxes show which ability was turned on first and second.
   - Switches only work while playing. They do nothing on the START, PAUSE or GAME OVER screens.
3. **BTNC** pauses the game. Everything freezes until you press BTNC again.
4. **GAME OVER:**
   - **Red** screen: you crashed into an obstacle.
   - **Green** screen: you survived until the timer reached 0:00.
5. Press **BTNC** to return to a fresh START screen, then **BTNC** again to play another round. The high score is kept.

### Abilities

| Switch | Ability | Effect |
|---|---|---|
| SW0 | Speed | Scrolls 1.5× faster and scores twice as fast |
| SW1 | Melee | Press BTNR to destroy the obstacle in front of you |
| SW2 | Shrink | Player hitbox shrinks from 80 px to 40 px, so you can duck under ceiling enemies |
| SW3 | Lane Switch | Lets BTNU / BTND change lanes |

### Scoring

- +1 point every 0.4 s (2.5 points/s), or every 0.2 s with Speed (5 points/s)
- +10 for each obstacle destroyed with melee (+20 with Speed)
- The score stops at 9999

### Difficulty

The scroll speed goes up when 2:00 and 1:00 are left: 2 → 2.5 → 3 px per frame, or 3 → 3.75 → 4.5 px per frame with Speed.

---

## Project structure

```
Calamity Switch.xpr                  Vivado project file
game_top.bit                         Prebuilt bitstream
Calamity Switch.srcs/
  sources_1/new/                     Verilog design
    game_top.v                       Top level: connects every module
    game_controller.v                Game FSM (IDLE, PLAYING, PAUSED, GAME_OVER)
    input_controller.v               Button and switch debouncing
    button_debouncer.v
    ability_controller.v             Max-two abilities, activation order
    player_controller.v              Lane, size and melee attack
    obstacle_controller.v            Obstacle map, scrolling and speed-up
    collision_controller.v           Player vs obstacle hit test
    score_controller.v               Tick generator, timer, score, high score
    sevenseg_controller.v            7-segment display
    vga_sync.v                       VGA timing and output register
    game_renderer.v                  Draws background, obstacles, player, HUD and text
    running_animation.v              Player sprite animation
  sources_1/imports/Walking Animation/
    *.mem                            Sprite and background ROM images
  constrs_1/new/nexys_a7.xdc         Pin constraints and timing exceptions
  sim_1/new/                         Testbenches
screenshots/                         Simulated VGA frames
sprite_backups/                      Old sprite versions
```

## Building

1. Open `Calamity Switch.xpr` in Vivado 2024.2.
2. Click **Reset Runs** (to clear old results), then **Generate Bitstream**.
3. Open **Hardware Manager**, connect to the board and program it with `game_top.bit`.

> `game_top.bit` in this repo may be older than the source code. Regenerate it before programming the board.

Timing is met (WNS about +0.29 ns) using the multicycle path in `nexys_a7.xdc`. Vivado shows a harmless synthesis warning that `-hold` is not supported there.

## Simulation

- `game_top_tb.v` tests the whole game: 224 checks, all passing.
- The other files in `sim_1/new/` test single modules (ability, collision, game controller, score and 7-segment).

Run them from Vivado with **Run Simulation → Run Behavioral Simulation**, after choosing the testbench as the simulation top.
