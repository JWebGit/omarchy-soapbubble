# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-03

First release.

### Added

- A close effect for Omarchy: the closing window rounds into a soap bubble
  whose thin film drains, turns black at the top, pops and breaks into
  droplets, in 1.9 seconds. One GLSL shader (`shaders/soapbubble_close.glsl`)
  for HyprWindowShade's close stage, shaded from a spectral thin-film model.
- An Omarchy shell service (`Service.qml`) and the `bin/omarchy-soapbubble`
  command (`on`, `off`, `status`, `config`). The effect is one active runtime Hyprland
  window rule that tags windows with `shader_close_default:`, so a
  `shader_close:` you set yourself always wins. `off` removes exactly what `on`
  added. The service reacts to events only, with no timers or polling, and
  re-applies the effect after a Hyprland config reload.
- Options in `~/.config/omarchy/soapbubble.conf` (all optional): `duration`
  (default 1.9 s, 0.5 to 5), `match_class` (default `.*`) and `notify`
  (default `yes`). Changes apply as soon as the file is saved, including to
  windows that are already open.
- A one-time notification when HyprWindowShade is not loaded, or when `match_class`
  matches none of the open windows (`on` and `status` warn about it too).
- Documentation: install, uninstall, configuration, troubleshooting, known
  limits and the physics of the shader (`docs/`).
- A test suite (`tests/run.sh`) covering the command, the service, the
  shader's compile and a reviewed code checksum, and a render check.

### Known limitations

- Maximizing a window right after closing a neighbouring tiled window can cut
  the bubble off.

[1.0.0]: https://github.com/JWebGit/omarchy-soapbubble/releases/tag/v1.0.0
