# How Soap Bubble works

## What it changes on your system

Soap Bubble is built to sit next to your setup, not inside it.

- **Your Hyprland config stays as it is.** It does not write to `hyprland.lua`, your
  animations, your theme, or any other plugin's files. The only file it ever
  creates is `~/.config/omarchy/soapbubble.conf`, and only when you run
  `config`.
- **The service only reacts to events.** The shader runs only while a window
  is closing. The bubble plays in Hyprland's close animation, after the window
  is gone, so focus moves on at once.
- **One active runtime window rule.** "On" is a Hyprland window rule, added
  live with `hyprctl eval`. It tags windows with this plugin's shader as a
  HyprWindowShade *default* close shader (`shader_close_default:`).
- **Your own close shaders win.** If you set a close shader yourself with
  `shader_close:` (for all windows or for some), HyprWindowShade uses yours,
  and Soap Bubble only fills in where you have none. Use `match_class` to
  narrow it further.
- **"On" re-applies cleanly.** It first strips this plugin's own tags from open
  windows, then adds the rule, so a changed `duration` or `match_class` also
  reaches windows that are already open (other tags are left alone).
- **"Off" undoes exactly what "on" did.** It disables its own rule and removes
  only its own tag from open windows. Other rules and tags, including other
  effects' tags, are left as they are.
- **Everything it does is reversible.** `omarchy plugin add` copies the plugin
  folder in; `omarchy plugin remove` takes the effect off and deletes that
  folder. The effect starts when the shell loads the plugin's service.
- **Every monitor.** The rule is per window, so it works the same on every
  monitor, scale and resolution.

## The service

`Service.qml` is an Omarchy shell service, and it only reacts to events. When the shell loads it, it runs
`bin/omarchy-soapbubble on`; it runs it again on Hyprland's `configreloaded`
event (a reload drops runtime rules, and Hyprland also reloads right after it
loads any plugin, which is how a late HyprWindowShade is picked up) and when
the config file is created, changed or deleted (an inotify watch). If
HyprWindowShade is still missing when you first close a window, it shows the
one-time notification. When you disable or remove the plugin, the shell
unloads the service, which runs `bin/omarchy-soapbubble off`. `omarchy
plugin remove` deletes the plugin folder right after it disables the plugin,
so the service keeps the script's text in memory from load time and runs
`off` from there; the effect goes off even when the files are already gone. When the shell
reloads, the old instance's `off` and the new instance's `on` can arrive in
either order, so each instance passes its own token: `off` only acts while
Hyprland still records that token as the owner (checked and applied in a
single `hyprctl eval`), and the newest instance wins. The effect itself is
`shaders/soapbubble_close.glsl`, a GLSL ES 3.2 fragment shader for
HyprWindowShade's close stage.

## Tests

Tests: `tests/run.sh`. They run the command against a fake `hyprctl` (no
Hyprland needed), compile the shader with `glslangValidator`, check that the
shader's code is the reviewed build (`tests/shader-code.sha256`; comments can
change freely), and render it offline through EGL over edge cases (tiny, thin,
fullscreen, off-screen, light, white, dark and transparent windows, several
seeds). The render checks that the output is finite and at most 1 with the
final clamp removed, that no NaN/Inf appears inside the film block (a probe
before its own clamps, which would otherwise hide one; a self-test makes sure
the probe catches an injected NaN), that nothing is drawn outside the window,
that the colour stays premultiplied and that nothing is left at the end. The
drops and spray drawn after the film block have only the output check, and
their own coverage limits could hide a NaN there. They need `jq`,
`glslangValidator` (Arch: `glslang`), an EGL driver such as Mesa, and Python
with `lupa`, `PyOpenGL` and `numpy` (`tests/requirements.txt`):

Put those in a Python virtual environment (`python3 -m venv .venv`, then the
modules from `tests/requirements.txt`) and run:

```bash
PYTHON=.venv/bin/python tests/run.sh
```

A missing dependency fails the run rather than skipping silently; set
`SKIP_GLSLANG=1` or `SKIP_RENDER=1` to leave a check out on purpose.
