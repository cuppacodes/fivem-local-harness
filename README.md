# fivem-local-harness

Let an AI agent (or a script) test FiveM changes on a local dev server by itself: take screenshots of the real game
window (NUI included), send keys, clicks and camera turns, click FiveM launcher buttons by their text (Windows OCR),
control txAdmin from the shell, restart resources only when nobody is on or joining, and run one command that quits
the game, restarts resources, relaunches, joins and spawns. Tests run with no ambient traffic or peds unless the test
is about them.

Windows only: FiveM for GTA V Enhanced, a local FXServer under txAdmin, PowerShell and Git Bash.

It is packaged as a [Claude Code](https://claude.com/claude-code) skill: [SKILL.md](SKILL.md) is the full manual.
The scripts work without Claude too.

## Install

```bash
git clone https://github.com/cuppacodes/fivem-local-harness ~/.claude/skills/fivem-local-harness
```

Then put your txAdmin login in a file `txadmin.local` (line 1 user, line 2 password) on an encrypted volume, set
`TXA_CRED_DIR` to its folder, and set `FX_LOG` to your
server's `fxserver.log` if it isn't at the default (see SKILL.md, Setup).

## Warning

It takes over the PC's keyboard, mouse and screen while it runs. Don't use it on a PC someone is using, and only
against your own local server.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
