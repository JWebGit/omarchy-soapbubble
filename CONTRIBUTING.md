# Contributing

Thanks for helping. Keep changes small and focused.

- **Bugs:** open an issue and include the output of
  `~/.config/omarchy/plugins/io.github.jwebgit.soapbubble/bin/omarchy-soapbubble status`,
  your Hyprland version and your GPU.
- **Tests:** run `bash tests/run.sh` before sending a pull request (see
  `tests/requirements.txt` for the Python packages it uses).
- **Shader changes:** the test suite pins a checksum of the shader's code
  (`tests/shader-code.sha256`, comments stripped). If you change the shader on
  purpose, explain why in the pull request and update the checksum with it.
- **Scope:** the plugin does not edit the user's Hyprland config, run timers
  or need root; please keep it that way.
- **License:** by contributing you agree your work is released under the MIT
  license in [LICENSE](LICENSE).
