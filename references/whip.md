# Testing on a WHIP server

These `ctl.sh` commands use whip_core's own dev exports, not stand-ins:

| command | what |
|---|---|
| `cmd <chat command>` | WHIP's staff commands (`/tp /car /fix /dv /time /weather /revive /heal /freeze /bring`) need developer mode. |
| `dev on\|off` | WHIP developer mode (`SetDeveloperMode`; off after every join and every whip_core restart; the account needs `whip.devtools`). Reply `refused: ...` says why. |
| `me` | the character as WHIP sees it: charId, name, cash, health, hunger, thirst, dead, whether dev tools are on. Hunger at or below 10 is starvation damage. |
| `feed` | set hunger and thirst to 100. The same stats a finished meal writes; no bite animation. |
| `give <item> [n]` / `revive` | `AddItem` / `RevivePlayer`. Items a resource registers can carry its name (`<resource>_<id>`). A wrong item name answers `Unknown item "x"`. A character that died in an earlier test stays dead for the server (`me` shows `isDead`) while it still walks and teleports: doors and shops then refuse it with no message. Run `me` before a test that presses anything, and `revive` if needed. |
| `screen [controls]` / `press <words> [:: choice]` | `ReadScreen` / `PressScreen`: the text and clickable controls of whip_core's screens and of any page with `page-tools.js`, and a press as a mouse would. Reads the UI without a screenshot or OCR (developer mode on). A DUI phone screen is not one of those pages. |
| `errors [n]` / `serrors [n]` | whip_core's client / server error log. Run both before saying a test is clean. |
| `fps [s]` | `MeasureFrames`: fps, median and worst frame time. |
| `exec <console command>` | WHIP's console commands: `exec whip_giveitem 4 bread 2`, `exec whip_players`. |

## Traps

- Aim a world prompt with the game camera: `ctl.sh lua "SetGameplayCamRelativeHeading(0.0) SetGameplayCamRelativePitch(-6.0, 1.0) return 1"`
  after a teleport (the camera keeps its old world heading), stand 1-3 m away, and scroll options with `game.ps1 wheel -1`
  (down) / `wheel 1` (up). Which option is focused resets unpredictably after a press: read the screenshot first.
- A prompt that is registered but not drawn is usually focus, not a bug: `focusMode = 'aim'` (the default) draws only the
  prompt nearest the crosshair, so another prompt in view (a bay or counter point) hides it. Pitch the camera down at the
  thing itself (`SetGameplayCamRelativePitch(-30.0, 1.0)`), or give the prompt `focusMode = 'near'`. `exports.whip_core:GetAction(id)`
  run from `ctl.sh lua` is always `false` (it only returns the calling resource's own actions): ask from inside the resource.
- A phone (whip_phone) in the game: a click often only hovers, so click twice (the second can land on the next screen:
  read a shot between), scroll a long screen with `game.ps1 wheel -10`, and a phone app's rows are slanted in the shot, so
  take each button's fraction from the shot, not from a grid.
- WHIP's `Alert` and `Confirm` show one paragraph: newlines collapse and `<br>` shows as text.
- A damage test (fire, falls) can leave the character down, and every check after it is then worthless: `god on` straight after,
  read `isDead` from `ctl.sh me`, and `ctl.sh revive` if true.
- Night shots look hazy, with halos round every light: that is `whip_graphics` (WHIP's "look": night grade,
  bigger coronas, glow; it needs Post FX on High). Not the map under test. `/ledambient` is a TOGGLE, and a server can
  start with the look off (`setr whip_graphics_look 0`): check first with
  `ctl.sh lua "return GetTimecycleModifierIndex()"` (-1 = look off) and only run `ExecuteCommand('ledambient')` when it is
  on. Blindly running it once turned the glow ON for a night check. Per client, gone on rejoin.
- A WHIP shop's `npcModel` keeper is created at the z you give and snapped to the floor once a client owns it (about 15 s,
  the console says "has had no owner" until then). Check its height after that, not at the first sight.
