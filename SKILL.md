---
name: fivem-local-harness
description: Drive a local FiveM client (GTA V Enhanced, Windows) and a local txAdmin dev server from the shell, so an agent can test in-game changes itself - screenshots of the real screen (NUI included), key presses, clicks and camera turns into the game, OCR clicks in the FiveM launcher, player and world control (teleport, time, weather, scripted cameras, spawns, animations, read position), txAdmin resource and server control, a restart that refuses while anyone is on or joining, and one command that quits, restarts resources, relaunches, joins and spawns. Use when a change needs checking in game on this PC, when told to test it yourself, or before restarting resources on a local dev server.
---

# FiveM local harness

Windows only (PowerShell + Git Bash). The game is FiveM for GTA V Enhanced; the server is a local FXServer under
txAdmin. Scripts are in this folder (`<HARNESS>`). Run the `.sh` scripts from Git Bash, `game.ps1` with
`powershell -NoProfile -ExecutionPolicy Bypass -File <HARNESS>/game.ps1 <cmd>` (or through `cycle.sh`).

Everything here is OS-level: it takes over the PC's screen, keyboard and mouse. Tell the person first ("hands off
the PC for a few minutes"); never run it while they are playing.

## Setup

| What | Where | Default |
|---|---|---|
| txAdmin login | `$TXA_CRED_DIR/txadmin.local`: line 1 user, line 2 password | Required for `txa.sh`. Point `TXA_CRED_DIR` at a mounted encrypted volume; the session files go there too. Unset, the script looks in `~/.claude`: never keep a plain-text login there, and never commit it. |
| Server log | `FX_LOG` | `<git repo of the current folder>/../default/logs/fxserver.log` (server data inside txData, profile `default`); set it otherwise. `SERVER_REPO` overrides the repo. |
| txAdmin URL | `TXA_URL` | `http://localhost:40120` |
| FiveM | `FIVEM_EXE` | `%LOCALAPPDATA%\FiveM for GTAV Enhanced\FiveM.exe` (not `%LOCALAPPDATA%\FiveM`, which is legacy GTA V) |
| Game server | — | `127.0.0.1:30120` (players.json) |

txAdmin sessions are cached in `$TXA_CRED_DIR/txadmin.session.*` and reused: txAdmin locks logins for 15 minutes after a
handful in a row, so logging in per call locks you out mid-install.

## The lock: several agents, one game

Before driving the game: `export HARNESS_OWNER=<your session name>`, then `bash lock.sh acquire $HARNESS_OWNER 30`
(exit 3 = someone else holds it; `lock.sh status` says who and until when: message that session instead of waiting
it out silently). `cycle.sh` takes it itself; `game.ps1` input commands refuse while another owner holds it.
`lock.sh release $HARNESS_OWNER` when done. `curl -s 127.0.0.1:30120/players.json` answers only "is anyone on". Player ids
aren't fixed: take them from `ctl.sh players` (`players.json` can show `0` for a player whose real id is 1).

While anyone holds the lock, no agent opens a visible window on the PC: start helpers hidden (`Start-Process -WindowStyle
Hidden`). A console in front of the game puts it in the background, where it runs so slowly that a recorded walk took 17
minutes instead of 4 and was worthless. Before recording or measuring, bring the game to the front and check it stays there.

## When the check is finished

With no further test queued in this session, in this order:

1. Put back what the server saves: items, money, job and player settings the test changed. Camera, clock, `god` and `invis`
   end with the client; if the next test uses the same session, send `cam off`, `time off`, `weather off`, `hud on`,
   `god off`, `freeze off`, `invis off` and `clear` as a batch.
2. `game.ps1 quitall`: the client is what burns the GPU. The txAdmin server can stay up.
3. With `players.json` at `[]`, stop what you started: `ctl.sh capture off`, `ctl.sh off`, `quiet.sh off`, and
   `txa.sh stop_res` for your own test resources. Delete those from `resources/[harness]/` (the harness's copies too, unless
   another test follows; leave other people's), then `txa.sh refresh_res`.
4. Delete the shots nobody needs as proof, then `lock.sh release $HARNESS_OWNER`.

## Scripts

| script | what |
|---|---|
| `game.ps1 shot <out.png> [maxW]` | the game window as a PNG (brings the game to the front first). Includes NUI, which in-game screenshot exports usually leave out. maxW 1280 keeps reads cheap. |
| `game.ps1 key <F3/Escape/T/...> [holdMs]` | one key, scancode SendInput. Refuses if the game can't be brought to the front: no stray typing into other windows. |
| `game.ps1 type <text>` / `click <x> <y> [right]` / `move <x> <y>` | x, y ≤ 1 are fractions of the window (0.5 0.5 = middle). `type` sends letters, digits, space and `/ . - ,`: chat is `key T`, `type /tp 231.3 362.6 105`, `key Enter`. |
| `game.ps1 wheel <n>` | mouse wheel notches (+ up, - down), e.g. a framework's "scroll up: start engine". |
| `game.ps1 look <dx> [dy]` | turn the camera with relative mouse moves (+ is right / down). How far is not verified (62° and a half turn were both noted for 1000) and depends on the mouse sensitivity: turn once, read `cam.rot` in `ctl.sh where`, then scale. The camera keeps its heading across teleports, and W walks where it faces. |
| `game.ps1 lshot <out>` / `lclick <x> <y>` | the FiveM launcher window (server browser) instead of the game. |
| `game.ps1 ltext` / `lclicktext <text>` | the launcher's text lines with their centres (Windows' built-in OCR) / click the line reading `<text>`, throwing if it isn't there. Press launcher buttons this way, never by fixed coordinates. |
| `game.ps1 pixel <x> <y>` | `r g b` at that point of the game window: tells screens apart cheaply. |
| `game.ps1 launch` / `quit` / `quitall` / `running` / `focus` | start FiveM / end the game (launcher stays) / end both / is it up / bring it to the front. |
| `cycle.sh <resource...>` | quit the game, wait for players.json to be empty, refresh and `ensure` each resource via txAdmin (a running one restarts), close a crash dialog if up, click "Connect to localhost on LAN" (by OCR), wait for the join, press the character screen's Play and the spawn selector's Spawn until the log says `Player loaded:`, then stay 25 s: exit 2 if the client crashed. `SERVER_RESTART=1` restarts the whole server instead. ~3 min. |
| `film.sh <outdir> <steps> '<cmd with @T@>' [maxW] [cols]` | a filmstrip: for t = 0..1 in `steps` runs the command with `@T@` = t (`bash $HARN/ctl.sh animt @T@`, or the project's own scrub), takes a screenshot, and joins them into `<outdir>/sheet.png` (`sheet.py`, needs Pillow) with t on each frame. Run from the server repo; set the camera first (`ctl.sh cam orbit ...`). 8 steps = 15 s. Seeing an animation frame by frame is how to judge it. |
| `quiet.sh on` / `off` | no ambient traffic or peds on the local server (below). `cycle.sh` runs `on` by default. |
| `ctl.sh [id] <command...>` / `on` / `off` | drive the player and the world from the shell (below). `cycle.sh` runs `on`. |
| `ctl.sh capture on` / `off` | installs / stops [rivo-capture](https://github.com/RivoLabs/rivo-capture) (MIT) as `straye-capture` under `resources/[harness]/`, never in server.cfg. Downloads the pinned v1.0.0 release (sha256-checked, cached in `~/.cache`), puts its scripts under `dist/` as its manifest expects, turns off every upload provider, and points its output folder inside the resource (FXServer's file sandbox refuses anything else, and the resource then fails to load). `snap` needs it. |
| `ctl.sh [id] snap <out.jpg>` | the game frame at 1920x1080 from straye-capture, with no NUI and no HUD, ~2-3 s. Works with the game behind other windows or minimized (tested: live frames, not stale ones), so the user can keep working while it runs. The opposite of `game.ps1 shot`: use `snap` for the model or the world, `shot` for UI. The image comes back through the game as a latent event, not straye-capture's own HTTP upload: this server build resets any HTTP request body over 8 KB. JPEG only: latent events move ~150 KB/s here, so a 1080p PNG takes ~40 s and stalls the next snaps. straye-capture's video recording uploads over HTTP, so it can't work here. |
| `ctl.sh batch [id] [file]` | one list, one trip. Lines run in order on the machine (stdin or a file). Blank lines and `#` comments are skipped. Stops at the first `timeout:`, `error:`, `refused:` or `no such player`. 40 lines and 8 KB max. |
| `txa.sh <action> [param]` | txAdmin API: `restart_res` / `start_res` / `stop_res` / `ensure_res` / `refresh_res` / `admin_broadcast` …, and `server_restart` / `server_stop` / `server_start`. |
| `safe_restart.sh <resource...>` | restarts each only if players.json is `[]` **and** the log has no `Player connected` in the last 10 min newer than the last leave (players.json leaves out clients still loading). Checks right before each restart, so run it after a long install. Exit 3 = someone is on or joining. Refreshes first. |
| `lock.sh acquire <owner> [min]` / `release <owner>` / `status` / `check <owner>` | the lock (`~/.claude/fivem-harness.lock`: owner, expiry); an expired lock is free. |

## Quiet world while testing

Tests run with **no ambient traffic or peds** unless the test is about them: stray cars and pedestrians wander into
shots, block spawns and change what a screenshot shows. `quiet.sh on` (and `cycle.sh`, unless `QUIET=0`) starts
`harness_quiet` on the client. Each frame it sets the ped and vehicle density multipliers to 0 and the population
budgets to 0, so the game does not generate ambient traffic or peds. Cars and peds already out are left alone.
`/car`, test NPCs and resource-spawned peds are not population spawns, so they still appear.

- Use `QUIET=0 cycle.sh ...` when the test is about traffic, ambient peds, density settings, scenario peds or police
  dispatch. `quiet.sh off` is not enough in a running session: the population budgets stay at 0 until the next join.
- It is copied into `<server repo>/resources/[harness]/` and listed in `.git/info/exclude`, so it never shows up in
  `git status` or a commit. It is never in `server.cfg`: a server restart turns it off. `cycle.sh` turns it back on.
- No streamed assets. `quiet.sh on` replaces the copied resource, so an older copy that deleted cars is removed.
  Take the lock first if someone else may be driving the game.

## Driving the player and the world: `ctl.sh`

A test that is several steps is one list: write the commands and send them with `ctl.sh batch` (a file or stdin).
The machine runs them in order and returns every reply in that one response. One `ctl.sh` call per step is the slow path.

Replies come back through a job id and `/result` because FXServer cuts HTTP replies after ~5 s, so commands may run longer than 5 s.

`ctl.sh on` (and `cycle.sh`) starts the `harness_ctl` server + client resource; `ctl.sh [id] <command...>` then runs a
command in that player's game and prints the reply (the id defaults to the one player). `ctl.sh help` lists all of them:

| command | what |
|---|---|
| `where` | JSON: position, heading, speed, vehicle, interior, camera, clock, locks. Use it instead of reading the screen. |
| `tp x y z [h]` / `tpg x y [h]` | teleport as is / onto the ground (waits for the map to stream in; use this one). |
| `time h [m]` / `weather NAME` | lock the clock / the weather (`off` frees it). On a WHIP server this is a `whip_core` time layer: whip_core re-sets the clock every second, so a native override fights it and **the sky flashes**. Never set the clock by native there. |
| `cam orbit dist angle height [look] [fov]` | a scripted camera that follows the player: angle 0 front, 90 right, 180 back; `look` = a height or `lhand rhand head chest`. Hand close-ups for animation and prop work. `cam pos` / `point` / `fov` for a fixed shot, `cam off` back to gameplay. |
| `veh model [in]` / `npc model [freeze]` / `obj model` / `clear` | spawn a car, ped or object ahead of the player; `clear` deletes what this resource spawned. |
| `anim dict name [flag] [ms]` / `walk x y z [speed]` / `stop` | play an animation, walk to a point, clear tasks. |
| `animt phase [dict name]` / `animspeed x [dict name]` / `animinfo [dict name]` | a scrub bar for any clip (default: the last one `anim` played): freeze it at phase 0..1, change its speed (0.2 slow, 0 frozen), or read its phase and length. `SetEntityAnimSpeed` + `SetEntityAnimCurrentTime`. A resource that restarts or ends its own clip (a phone, an emote script) needs its own scrub. |
| `god` `freeze` `invis` `heal` `hud` `fade` | keep the player alive, still, hidden; clean screenshots (`hud off` hides the game's HUD only, not a framework's own NUI HUD). |
| `lua <code>` | any Lua in the game; an expression returns its value (`lua GetEntityModel(PlayerPedId())`). The escape hatch for what has no command. |
| `players` / `bag <key>` | server side: who is on; the player's state bag value as JSON (`ctl.sh 2 bag whip_phone:hand`). |
| `cmd <chat command>` | run a chat command as the player, no typing: `cmd car adder`, `cmd e wave`. |
| `exec <console command>` | as the server console; the output is in the server log. |

**On a WHIP server** read [references/whip.md](references/whip.md) first: character, items, screens and prompts without a
screenshot, error logs, frame rate (`me`, `give`, `revive`, `screen`, `press`, `errors`, `serrors`, `fps`), and WHIP's own traps.

- Localhost and a per-start token only (`resources/[harness]/harness_ctl/.token`); it needs the harness lock like
  `game.ps1` input does. Like `harness_quiet` it is copied into `[harness]/`, kept out of git, and never in `server.cfg`.
- It is a raw `lua` hatch on your own game: don't leave it running on a server other people join.
- A scripted camera from your own test (a phone's prop camera) and `cam orbit` fight each other: `cam off` first.
- The game's idle camera takes over after some minutes without key presses, even from a scripted camera, and spoils
  pictures and frame rates. `harness_ctl` switches it off while it runs, and holds sprint for 1.5 s every 4 minutes so
  a server's away (AFK) script doesn't take the camera or pose the player either. Still read the camera position back after a
  long measurement, and throw out a run that moved.
- In an MLO, a fixed scripted camera (`cam pos`) a few metres from the player can drop room entities and the exterior
  beyond the windows: a garden bed looked empty, though it was full from the player's own view. Before you call a prop
  missing, look again with the gameplay camera (`tp` there, first person) or stand the player at the camera.
- A scripted camera or `tp` that jumps a few metres inside an MLO can show sky and floating doors in a sound room: the game
  keeps the old room, or the room has not streamed in yet. Before each picture move the camera far off (60 m up), move it
  back and wait about 6 s. Prove a real fault by walking in with W, first person.

## Restarting resources

- **Always refresh before restart:** a restart alone keeps the old fxmanifest `files {}` list while clients read the
  new manifest, and new data files fail (`Unknown file in resource X` / `Failed to load data file`).
- **Streamed world assets (MLOs, maps, ydr / ytyp / ycd / ytd) and core framework resources:** restarting them with a
  player on can crash the game. Use `safe_restart.sh`, or `cycle.sh` when a client must reload them. Never a
  players.json check followed by a slow step and then `txa.sh restart_res`.
- `txa.sh ensure_res x` restarts a running resource and starts a stopped one (`restart_res` fails on a stopped one). On a
  restart the log shows only the resource's own start-up print, no `Starting resource` line. Call either one directly only for
  resources that may restart live; the streamed and core ones above go through `safe_restart.sh` or `cycle.sh`.
- **Maps** (`this_is_a_map`, ITYP / interior proxy data files) can need a full server restart: `SERVER_RESTART=1`.
- **Vehicles with their own audio** (AUDIO_GAMEDATA / SOUNDDATA / WAVEPACK): spawning one after a live restart has
  crashed the client; after a fresh join it was fine. Tell players to reconnect before spawning it.
- Your server's own rules (which resources restart live) belong in your project's instructions.

## Gotchas learned the hard way

- The Enhanced launcher takes no arguments: `FiveM.exe fivem://connect/...` exits at once (code 2, "Failed to parse
  arguments"). Join from the server browser, and **only** the local server ("Connect to localhost on LAN"), pressed
  by its words (`lclicktext`). The list around it holds other public servers' Connect buttons and the layout moves
  between builds: a fixed-coordinate click can join someone else's server.
- After a game crash the launcher shows "Connection failed / The game has crashed ... Close": click Close and join
  again; FiveM itself need not restart.
- "Connection failed / Steam pipe failed to connect" (also in `fivem-launcher*.log` as `Failed to start game`), while Steam
  runs and is signed in: retrying does not help (seen 3 times with Steam up for a week). `game.ps1 quitall`, then
  `steam.exe -shutdown` from Steam's folder (never taskkill; not while it downloads or a Steam game runs), start it with
  `-silent`, wait until `HKCU:\Software\Valve\Steam\ActiveProcess` shows the new pid and `ActiveUser` is not 0, join once.
- The server resets HTTP request bodies over 8 KB, and `ctl.sh lua` over about 8 KB (URL-encoded) returns nothing and runs
  nothing: send long code in pieces into a global, then `load` it. A resource that uploads pictures over HTTP gets none
  through; send them as a latent event, as `snap` does.
- `cycle.sh`'s Play / Spawn positions fit a character screen with a white PLAY pill at about 0.102 0.858 (and a Delete
  button right under it, so it only clicks when `pixel` there is white) and a spawn selector with a white SPAWN HERE
  pill at about 0.115 0.889, measured on 16:9. For another character screen or aspect ratio, check with `shot` and set
  `PLAY_XY` / `PLAY_PX` / `SPAWN_XY` / `SPAWN_PX` (and `SPAWN_AT_XY` to pick a spawn option first).
- The game's window is GTA5_Enhanced.exe's "Grand Theft Auto V", not the launcher. `game.ps1` is DPI-aware, so
  Windows display scaling doesn't throw clicks off.
- Git Bash rewrites an argument that starts with `/` into a Windows path: `game.ps1 type /tp 1 2 3` types
  `C:/Program Files/Git/tp 1 2 3` into chat. `export MSYS_NO_PATHCONV=1` before typing slash commands.
  With it set, a `/c/...` path reaches Windows programs unchanged and fails: write `C:/...`.
- The server log is written a few seconds late: poll for the line, don't sleep.
- `ctl.sh lua` loses a `+` in the code (the request decodes it as a space: `"']' expected near '1'"`): write `a - (-b)`.
  `SetEntityCollision` on a map object hidden with `CreateModelHide` crashed the client.
- Checking an interior doorway in game: a closed door fills the view. Stand 0.4 m inside the destination room, facing
  in, with the first-person camera (`lua SetFollowPedCamViewMode(4)`) or a third-person one; look twice if a frame shows a
  blank wall straight after a `tp` (the camera had not settled).
- Audio add-ons always log `references data file 'x.dat' ... that does not exist` on the server: harmless (the client
  maps `x.dat` to `x.dat151.rel` / `x.dat54.rel`).
- Client logs: `%APPDATA%\FiveM for GTAV Enhanced\logs\fivem-for-gtav-enhanced.log-*.log`; crash dumps in
  `%APPDATA%\FiveM for GTAV Enhanced\gta5enhanced\crashes\`.
- After ANY crash, first grep the newest client log for `Pool Full` and `Assertion` and put the line in the crash note:
  it often names the cause by itself. `0xEF7129CB Pool Full, Size == 700` = the script-created objects pool (a test
  that placed about 700 objects did this).
- Keys go to a NUI page while it has focus: game key mappings don't fire then.
- `resmon 1` is refused on Enhanced ("Not allowed to execute command"). Open it from the F8 console's Performance menu >
  Resource Monitor (a toggle; `game.ps1 click 0.066 0.011` then `click 0.072 0.067` at 16:9), close F8, and take
  screenshots. To scroll to `whip_*`: F8, `move 0.4 0.75`, `wheel -200`, F8.
- In first person the ped turns back to the camera after a teleport, so the heading given to `tp` is lost: wait, then
  `SetEntityHeading` and `SetGameplayCamRelativeHeading(0.0)` together.
- A picture taken right after a teleport into a cold interior can show sky instead of walls: wait about 6 s before
  calling it a hole.
- A notification after a key press is gone in about 2 s: screenshot within 1 s.
- A character wearing a mask fills the middle of every first-person picture with a dark oval: take the mask off for the
  shots (`SetPedComponentVariation(ped, 1, 0, 0, 0)`, read the old values first) and put it back.
- `could not bring the game to the front: no input sent` with a `LogonUI` process running means the PC is locked: nothing
  that needs input (joining, keys, shots) works until it is unlocked. Say so; don't retry in a loop.
- The same error with no `LogonUI` running can be a Windows notification holding the focus (front window "New notification", `ShellExperienceHost`).
  It stays until its Close is pressed, and a click on the bottom right of the game lands on it: click game buttons away from that corner.
- `cycle.sh` can stop at "stuck: the FiveM launcher" when the launch right after the quit fails: run it again with no
  resources (it then only joins). If someone restarts the whole server while it joins, it ends "stuck: character
  screen": wait for the boot and run it again.
- Other people or agents may restart things on the same server: before blaming your change for a crash, read the
  log's `restart "x"` lines and `Player saved and removed ... (reason: Client crashed)` times.
- Run `ctl.sh` / `cycle.sh` from the server repo (or set `SERVER_REPO`). Run from the skill's own folder they find
  `resources/` there and copy harness_ctl into the skill repo.
- A resource moved to another folder within one refresh keeps its old path (`fxmanifest.lua not found`). Take it out, refresh,
  copy it to the new place, refresh again.
- A real-key walk through a door: `tp` to the start, then in `lua` face the goal (`SetEntityHeading`,
  `SetGameplayCamRelativeHeading(0.0)`), set walking pace (`SetPedMaxMoveBlendRatio(PlayerPedId(), 1.0)`) and start a thread that
  keeps the closest distance to the goal; then `game.ps1 key W 4000`. Judge the closest distance, not the end point: the
  player walks on past it. Put the ratio back to 3.0. Three tries, 0.3 m either side of the middle, find a jamb that sticks.
- To make test data a script can't reach through the UI (an owned car, a damaged car), write a throwaway resource under
  `resources/[harness]/` (kept out of git by `ctl.sh on`) with `RegisterCommand(name, fn, false)` and run it with
  `ctl.sh exec`. Restricted commands (`true`) fail with "has no permissions". Delete it when the check is done.
- `ctl.sh tp` sets the ped's middle, not the feet: give floor height plus 1. At floor height the player can end up under a
  thin floor and fall out of the map, which looks like a hole in the map.
- `ctl.sh lua` also URL-decodes `%xx`: `%360.0` arrives broken. Use `math.fmod`.
- `ctl.sh fps` answers `timeout` at 20 s: measure about 9 s at a time.
- `resmon 1` is refused in the console on this build. F8 > Performance > Resource Monitor works.
- A Windows Python that runs `bash` gets WSL's. Pass `C:/Program Files/Git/bin/bash.exe`.
