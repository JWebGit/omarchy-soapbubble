// Soap Bubble: headless service for the Omarchy shell.
//
// While this plugin is enabled, the service keeps the close effect applied. It is
// purely event-driven (no timers, no polling, no retries):
// - when the service loads, it runs `bin/omarchy-soapbubble on`;
// - on Hyprland's `configreloaded` event it runs `on` again. A reload drops runtime
//   window rules, and Hyprland also reloads its config right after it loads any
//   plugin (src/plugins/PluginSystem.cpp), so this same event turns the effect on
//   when HyprWindowShade loads after the shell (via `hyprpm reload` or
//   `hyprctl plugin load` at login);
// - when the config file is created, changed or deleted (FileView watches the file
//   and its folder with inotify), it runs `on` again. `omarchy-soapbubble config`
//   therefore needs no extra step: the file it creates is seen here (and the
//   example holds the defaults, so creating it changes nothing anyway);
// - if HyprWindowShade is still missing when you close a window (Hyprland's
//   `closewindow` event), it shows the one-time "needs HyprWindowShade"
//   notification. That event is the moment you miss the effect, and by then
//   login-time plugin loading has normally finished, so a false alarm during
//   start-up is unlikely (closing a window before a slow plugin load ends can
//   still show it once).
// When the plugin is disabled or removed the shell destroys the service, which
// runs `bin/omarchy-soapbubble off`. Nothing else is touched. `omarchy plugin
// remove` deletes the plugin folder right after it disables the plugin, so `off`
// must not need the folder: the service keeps the script's text in memory from
// load time and runs that (`bash -c`, with the folder path passed in), so the
// effect is switched off even when the files are already gone.
//
// Owner token: on a shell reload the new instance's `on` and the old instance's
// `off` run as two unordered processes. Each instance therefore has its own
// token (its creation time in ms x 1000 plus a random 0-999, so a newer instance
// has a larger one). `on --owner` records it in Hyprland's Lua state unless a
// newer one is already there, and `off --owner` acts only while the recorded
// token is still its own, in one hyprctl eval (Hyprland runs each eval to the
// end before the next request). Whichever order they arrive in, the newest
// instance keeps the effect on.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Item {
  id: root

  // Injected by omarchy-shell.
  property var shell: null
  property var manifest: null
  property string omarchyPath: ""

  readonly property string pluginDir: {
    var url = Qt.resolvedUrl(".").toString()
    return decodeURIComponent(url.replace(/^file:\/\//, "")).replace(/\/$/, "")
  }
  readonly property string cli: pluginDir + "/bin/omarchy-soapbubble"
  property string cliSource: ""         // the CLI's text, read at load (see the header)
  readonly property string configPath: {
    var xdg = Quickshell.env("XDG_CONFIG_HOME")
    var base = xdg && String(xdg).length > 0 ? String(xdg) : String(Quickshell.env("HOME")) + "/.config"
    return base + "/omarchy/soapbubble.conf"
  }

  property bool pending: false          // an apply was requested while one was running
  property bool pendingNotify: false
  property bool hwsMissing: false       // the last apply found HyprWindowShade not loaded
  property bool notified: false         // the missing-dependency notice was shown this session
  property bool errorNotified: false    // an "could not apply" notice was shown this session (see applyProc)
  property bool noMatchNotified: false  // a "match_class matches no open window" notice was shown this session
  // this instance's owner token (see the header): ms since the epoch x 1000 plus a random 0-999
  readonly property string owner: String(Date.now() * 1000 + Math.floor(Math.random() * 1000))

  // Runs `on`. Requests that arrive while it runs are coalesced into one more run.
  function apply(notify) {
    if (applyProc.running) {
      root.pending = true
      root.pendingNotify = root.pendingNotify || notify
      return
    }
    var cmd = [root.cli, "on", "--quiet", "--owner", root.owner]
    applyProc.command = notify ? cmd.concat(["--notify-missing"]) : cmd
    applyProc.running = true
  }

  Process {
    id: applyProc
    onExited: function(exitCode) {
      root.hwsMissing = exitCode === 3
      // Exit 1: Hyprland did not accept the rule. Exit 4: applied, but match_class matches none of the
      // open windows (Hyprland itself reports nothing for a bad pattern). Each is shown once per session,
      // through the CLI so that `notify = no` silences it; a later clean apply re-arms them.
      if (exitCode === 0) {
        root.errorNotified = false
        root.noMatchNotified = false
      } else if (exitCode === 1 && !root.errorNotified) {
        root.errorNotified = true
        Quickshell.execDetached([root.cli, "notify", "error"])
      } else if (exitCode === 4 && !root.noMatchNotified) {
        root.noMatchNotified = true
        Quickshell.execDetached([root.cli, "notify", "nomatch"])
      }
      if (root.pending) {
        var n = root.pendingNotify
        root.pending = false
        root.pendingNotify = false
        Qt.callLater(function() { root.apply(n) })
      }
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "configreloaded") {
        root.apply(false)
      } else if (name === "closewindow" && root.hwsMissing && !root.notified) {
        root.notified = true
        root.apply(true)
      }
    }
  }

  // The config file is optional. FileView watches the file and its folder, so
  // creating, editing or deleting it is an event; its contents are read by the CLI.
  FileView {
    path: root.configPath
    preload: false
    watchChanges: true
    printErrors: false
    onFileChanged: root.apply(false)
  }

  // The CLI's own text, kept so that `off` still runs after the folder is deleted.
  FileView {
    id: cliFile
    path: root.cli
    blockLoading: true
    printErrors: false
    onLoaded: root.cliSource = cliFile.text()
  }

  function offCommand() {
    var args = ["off", "--quiet", "--owner", root.owner]
    if (root.cliSource.length === 0) return [root.cli].concat(args)
    // bash -c SCRIPT NAME ARGS...: the script from memory, its folder passed in (single-quoted)
    var here = "'" + root.pluginDir.replace(/'/g, "'\\''") + "'"
    return ["bash", "-c", "SOAPBUBBLE_HERE=" + here + "\n" + root.cliSource, "omarchy-soapbubble"].concat(args)
  }

  Component.onCompleted: {
    if (root.cliSource.length === 0) root.cliSource = cliFile.text()
    root.apply(false)
  }
  Component.onDestruction: Quickshell.execDetached(root.offCommand())
}
