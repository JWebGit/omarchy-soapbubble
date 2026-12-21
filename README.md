# Soap Bubble

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**Close a window and it pops like a soap bubble.**

A close effect for [Omarchy](https://omarchy.org/). The window rounds into a
bubble whose thin film drains, turns black at the top and bursts into droplets,
in 1.9 seconds.

![A terminal window closing in real time: it rounds into an iridescent soap bubble, drains, ruptures at the top, and bursts into droplets in 1.9 seconds](preview.gif)

![Soap Bubble hero card showing key features alongside three moments of the bubble — iridescent and intact, rupturing at the top, and bursting into droplets as a half-bowl](preview.png)

## Install

Soap Bubble needs [HyprWindowShade](https://github.com/ManofJELLO/HyprWindowShade),
the Hyprland plugin that runs window shaders.

**1. HyprWindowShade.** Check your Hyprland version with `hyprctl version`, then run the matching pair.
These are the revisions [HyprWindowShade](https://github.com/ManofJELLO/HyprWindowShade)
lists for each version. Soap Bubble was tested on Hyprland 0.56.2 and 0.57.2.

If HyprWindowShade is already installed, first run `hyprpm remove HyprWindowShade`, then the matching pair for your version.

**Hyprland 0.56.2**

```bash
hyprpm add https://github.com/ManofJELLO/HyprWindowShade a4c6b8af424a189072427c4c90ef2938e1b481d3
hyprpm enable HyprWindowShade
```

**Hyprland 0.57.x**

```bash
hyprpm add https://github.com/ManofJELLO/HyprWindowShade c84e9bae0503773e647eee50ef3e2ea484660fd4
hyprpm enable HyprWindowShade
```

To load it at every login, add this to `~/.config/hypr/hyprland.lua`:

```lua
hl.on("hyprland.start", function()
    hl.exec_cmd("hyprpm reload -n")
end)
```

hyprpm builds the plugin for your Hyprland, which needs `cmake`, `cpio`,
`pkg-config`, `git`, `g++`, `gcc` and `make` (see [Requirements](#requirements)),
and may ask for your password. `hyprpm` is a separate package (it is no longer
shipped inside `hyprland`) and Omarchy does not install it by default. If the
`hyprpm` command is missing, install it with `omarchy pkg add hyprpm`, or from
Install → Package in the Omarchy menu. It installs the hyprpm package only, and
does not by itself upgrade Hyprland. hyprpm then builds HyprWindowShade for the
version you are running. After a Hyprland update, run `hyprpm remove HyprWindowShade`,
then `hyprpm update` so the headers match the new Hyprland, then check
`hyprctl version` and run the matching pair above.

**2. Soap Bubble.**

```bash
omarchy plugin add https://github.com/JWebGit/omarchy-soapbubble --enable
```

From a script or any other non-interactive terminal, add `--yes` to
`omarchy plugin add` and `omarchy plugin remove`.

The effect is on straight away, with no reload or logout: close a window to see
it. It comes back by itself at every login.

- **If HyprWindowShade is not loaded,** you get one notification, the first time
  you close a window.
- **Set this shader up by hand before?** Remove that rule or script first: any
  rule that tags windows with `shader_close:` or `shader_close_default:` and
  points at a copy of `soapbubble_close.glsl`. A `shader_close:` you set always
  wins. If two default close shaders are set, HyprWindowShade plays only one of
  them.

## Update

```bash
omarchy plugin update io.github.jwebgit.soapbubble
```

Then restart the Omarchy shell, or log out and back in, so the new service code is loaded.

## Turn it off, on, or remove it

```bash
omarchy plugin disable io.github.jwebgit.soapbubble   # off, stays installed
omarchy plugin enable io.github.jwebgit.soapbubble    # on again
omarchy plugin remove io.github.jwebgit.soapbubble    # off and uninstalled
```

Each command takes effect at once, and the close effect you had before comes
back. Removing the plugin deletes its folder. The only thing left behind is your
own `~/.config/omarchy/soapbubble.conf`, if you created one, so a reinstall
keeps your settings. To remove every trace:

```bash
omarchy plugin remove io.github.jwebgit.soapbubble && rm -f ~/.config/omarchy/soapbubble.conf
```

HyprWindowShade is a separate plugin and stays installed. If nothing else uses
it, remove it with `hyprpm remove HyprWindowShade`.

## Configure

You don't need a config file; without one the defaults apply. Options live in
`~/.config/omarchy/soapbubble.conf`, and changes apply as soon as you save, including to windows that are already
open.

| Option        | Default | What it does |
|---------------|---------|--------------|
| `duration`    | `1.9`   | Seconds from the closing window to the last droplet, 0.5 to 5. The same bubble plays faster or slower; 1.5 to 3 looks best. |
| `match_class` | `.*`    | Which windows get the bubble: a Hyprland window-class regex (RE2) that must match the whole class, e.g. `^(kitty\|Alacritty)$`. It cannot contain `#`. |
| `notify`      | `yes`   | Notify once per session if HyprWindowShade is not loaded, or if `match_class` matches no open window. `yes`, `true`, `on` or `1`, in any case; anything else is off. |

A `#` starts a comment anywhere on a line. Values may not be quoted (one pair
of surrounding quotes is ignored); `duration` accepts `0.5` or `.5`. A line
without `=` is ignored with a warning.

The plugin ships a small command, `bin/omarchy-soapbubble`. It creates the file
with every option documented, shows the status, and switches the effect by
hand. A switch by hand lasts until the next login, config reload or change to
`soapbubble.conf`. Below, `SB` is just a shorthand for its path:

```bash
SB=~/.config/omarchy/plugins/io.github.jwebgit.soapbubble/bin/omarchy-soapbubble
$SB config    # create soapbubble.conf (never overwrites)
$SB status    # Hyprland, HyprWindowShade, duration and class, tagged windows
$SB off       # effect off by hand
$SB on        # effect on by hand
```

## Requirements

- **Omarchy 4.5 or newer**, for `omarchy plugin` and the shell plugin system.
- **Hyprland with a Lua config** (`~/.config/hypr/hyprland.lua`), as on current
  Omarchy, in a version HyprWindowShade supports. Soap Bubble was tested on
  Hyprland 0.56.2 and 0.57.2.
- **HyprWindowShade** by ManofJELLO (MIT). hyprpm builds it with a C++23
  toolchain and `cmake`, `cpio`, `pkg-config`, `git`, `g++`, `gcc` and `make`;
  see its README.
- **A GPU and driver that can compile GLSL ES 3.20**, which the shader
  requires. Soap Bubble was tested on an AMD GPU with Hyprland 0.56.2 and
  0.57.2. If the
  driver rejects the shader, HyprWindowShade shows a red notification; open an
  issue with that message and your GPU.
- **`jq` and `notify-send`**, both part of a stock Omarchy install.

## Troubleshooting

Run `status` first (see [Configure](#configure)).

- **Nothing happens on close.**
  - Check that `hyprctl plugin list` shows `HyprWindowShade`. If it loads after
    the shell, the effect turns on by itself.
  - Check that `status` doesn't warn that Hyprland's `fadeOut` animation is
    off. Close shaders run in that animation, so
    `hl.animation({ leaf = "fadeOut", enabled = false })` or
    `hl.config({ animations = { enabled = false } })` turns them off. On stock
    Omarchy, Appearance → Animations Off turns every animation off.
- **A different effect plays.** A close shader you set with `shader_close:`
  takes priority on purpose. If two *default* close shaders are set,
  HyprWindowShade picks one; turn the other off or narrow it.
- **A red HyprWindowShade notification about the shader.** Your GPU driver
  rejected it. Please open an issue with the message and your GPU.
- **Nothing happens after you change `match_class`.** Hyprland reports
  nothing for a pattern that is invalid or matches no window; the rule just
  matches nothing, so no window gets the bubble. Run `status`: if it says
  `0 of N windows tagged` with a warning, fix the pattern. The pattern must
  match the **whole** class (`kitty` does not match `kitty-2`; use `^kitty.*`),
  it is an RE2 regex (no lookahead), don't put quotes around it, and a `#`
  starts a comment, so it cannot appear in it. `on` and `status` print a
  warning, and the plugin shows one notification (unless `notify = no`). If you
  really meant to match only windows that are not open right now, ignore it.

## What it changes on your system

- **Your Hyprland config stays as it is.** The only file the plugin can create
  is `soapbubble.conf`, and only when you run `config`.
- **The service only reacts to events.** The shader runs only while a window is
  closing. The window is already gone by then, so focus moves on at once.
- **One active runtime window rule.** "On" adds a Hyprland window rule with
  `hyprctl eval` (a changed config adds a new one and disables the old one;
  a Hyprland config reload drops them all). "Off" disables that rule and removes only its own tag.
- **Everything it does is reversible.** `omarchy plugin remove` takes the effect
  off and deletes the plugin folder. It works on every monitor, scale and
  resolution.

Details: [docs/how-it-works.md](docs/how-it-works.md).

## Known limits

- **A maximize right after a close can cut the bubble off.** Maximizing a
  window (Super+Alt+F for full width, or Super+F for full screen, on stock
  Omarchy) just after closing a neighbouring tiled window hides the bubble:
  stock Hyprland draws the maximized window above fading-out tiled windows.
  A 0.15 s stock fade hides this; the 1.9 s bubble shows it.

## How it works

The bubble is one GLSL shader for HyprWindowShade's close stage. The film's
thickness becomes its colour. Gravity drains the film so it thins to black at
the top, where it pops. The rim then sweeps around the sphere and the film
breaks into droplets.

A small Omarchy shell service turns the effect on and off.

- What the shader models, phase by phase: [docs/physics.md](docs/physics.md)
- Where the hole starts: [docs/hole-start.md](docs/hole-start.md)
- Why the reflection's twin is as large as the front image:
  [docs/twin-size.md](docs/twin-size.md)
- The service, removal and the tests: [docs/how-it-works.md](docs/how-it-works.md)

## Credits

- [HyprWindowShade](https://github.com/ManofJELLO/HyprWindowShade) by
  ManofJELLO, the Hyprland plugin that makes window shaders possible.
- Small MIT-licensed snippets by David Hoskins and Inigo Quilez; see
  [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- The spectral colour tables are generated by `tools/spectral_consts.py`
  (needs `numpy` and `colour-science`; `--check` compares them with the shader).

## Contributing

Bug reports and pull requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md).
Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE) © 2026 Jakob Widmann
