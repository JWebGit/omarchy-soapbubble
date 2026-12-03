#!/bin/bash
# Offline tests for bin/omarchy-soapbubble against a fake hyprctl (no Hyprland needed), plus shader checks.
# Needs: bash, jq, glslangValidator (Arch: glslang), an EGL/GLES 3.2 driver such as Mesa, and python3 with
# lupa, PyOpenGL and numpy (tests/requirements.txt), e.g.
#   python3 -m venv .venv && .venv/bin/pip install -r tests/requirements.txt && PYTHON=.venv/bin/python tests/run.sh
# Every check runs; a missing dependency is a failure, not a silent skip. To leave one out on purpose:
# SKIP_GLSLANG=1 and/or SKIP_RENDER=1 (reported as skipped).
# Usage: tests/run.sh   (PYTHON=/path/to/python to pick an interpreter)
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLI="$ROOT/bin/omarchy-soapbubble"
PY="${PYTHON:-python3}"
# the tests run with a throwaway HOME; keep the real user site-packages (pip install --user) visible
export PYTHONUSERBASE="${PYTHONUSERBASE:-$("$PY" -c 'import site; print(site.getuserbase())' 2>/dev/null)}"
missing=$("$PY" - <<'PYEOF' 2>/dev/null || echo "python3 ($PY) itself"
import importlib.util as u
print(" ".join(m for m in ("lupa", "OpenGL", "numpy") if u.find_spec(m) is None))
PYEOF
)
if [[ "$missing" == *lupa* || "$missing" == python3* ]]; then   # the fake hyprctl cannot run without lua
  echo "FAIL missing Python modules for $PY: $missing (pip install -r tests/requirements.txt)" >&2; exit 1
fi
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
printf '#!/bin/bash\nexec %q %q "$@"\n' "$PY" "$ROOT/tests/fake-hyprctl" >"$T/hyprctl"; chmod +x "$T/hyprctl"
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" FAKE_HYPR_STATE="$T/state.json"
export SOAPBUBBLE_HYPRCTL="$T/hyprctl" HYPRLAND_INSTANCE_SIGNATURE=test
mkdir -p "$XDG_CONFIG_HOME/omarchy"
CONF="$XDG_CONFIG_HOME/omarchy/soapbubble.conf"
SH="$ROOT/shaders/soapbubble_close.glsl"
pass=0 fail=0
ok()  { pass=$((pass+1)); echo "ok   $*"; }
bad() { fail=$((fail+1)); echo "FAIL $*"; }
check() { local d="$1"; shift; if "$@"; then ok "$d"; else bad "$d"; fi; }
q() { jq -e "$@" "$FAKE_HYPR_STATE" >/dev/null; }
reset() {
  cat >"$FAKE_HYPR_STATE" <<JSON
{"plugins": [$1], "clients": [
 {"address":"0x1","class":"kitty","tags":["shader_close_default:/other/fire_close.glsl@1.0*"]},
 {"address":"0x2","class":"chromium","tags":["mytag"]},
 {"address":"0x3","class":"org.gnome.Nautilus","tags":[]}]}
JSON
  rm -f "$CONF"
}
OURS="shader_close_default:$SH@"

reset '"omarchy-fx"'
"$CLI" on --quiet 2>/dev/null; rc=$?
check "missing HyprWindowShade -> exit 3" test $rc -eq 3
check "missing HyprWindowShade -> no eval" q '[.log[] | select(.[0]=="eval")] | length == 0'

reset '"HyprWindowShade"'
check "on succeeds" "$CLI" on --quiet
check "every window tagged @1.9" q --arg t "${OURS}1.9*" '[.clients[] | select(.tags | index($t))] | length == 3'
check "foreign tags untouched" q '(.clients[0].tags | index("shader_close_default:/other/fire_close.glsl@1.0*")) and (.clients[1].tags | index("mytag"))'
check "exactly one enabled soapbubble rule" q '[.rules | to_entries[] | select(.value.enabled)] | length == 1'
"$CLI" on --quiet
check "on is idempotent (no duplicate tags)" q --arg p "$OURS" '[.clients[].tags[] | select(startswith($p))] | length == 3'
check "on is idempotent (still one rule)" q '[.rules | keys[]] | length == 1'

printf 'duration = 2\n' >"$CONF"
"$CLI" on --quiet
check "duration change: new tag" q --arg t "${OURS}2*" '[.clients[] | select(.tags | index($t))] | length == 3'
check "duration change: old tag gone" q --arg t "${OURS}1.9*" '[.clients[] | select(.tags | index($t))] | length == 0'
check "duration change: one enabled rule" q '[.rules | to_entries[] | select(.value.enabled)] | length == 1'

# Same duration, only match_class changes: the tag string stays @1.9, so
# already-open windows must be retagged (not left with a stale same-value tag).
reset '"HyprWindowShade"'
"$CLI" on --quiet
printf 'duration = 1.9\nmatch_class = ^kitty$\n' >"$CONF"
"$CLI" on --quiet
check "match_class change: existing non-matching window loses the tag" q --arg p "$OURS" '[.clients[] | select(.class != "kitty") | .tags[] | select(startswith($p))] | length == 0'
check "match_class change: existing matching window keeps or gets the tag" q --arg t "${OURS}1.9*" '.clients[] | select(.class == "kitty") | .tags | index($t)'
check "match_class change: foreign tags untouched" q '(.clients[0].tags | index("shader_close_default:/other/fire_close.glsl@1.0*")) and (.clients[1].tags | index("mytag"))'
check "match_class: only kitty tagged" q --arg p "$OURS" '[.clients[] | select(any(.tags[]; startswith($p))) | .class] == ["kitty"]'
printf 'duration = 1.9\nmatch_class = .*\n' >"$CONF"
"$CLI" on --quiet
check "match_class widened: existing windows all get the tag" q --arg t "${OURS}1.9*" '[.clients[] | select(.tags | index($t))] | length == 3'
check "match_class widened: foreign tags untouched" q '(.clients[0].tags | index("shader_close_default:/other/fire_close.glsl@1.0*")) and (.clients[1].tags | index("mytag"))'


# Hyprland reports nothing for a bad or non-matching class (RE2 full match, `hyprctl eval` answers ok),
# so `on` and `status` must say so themselves.
printf 'match_class = ^(kitty\n' >"$CONF"
"$CLI" on --quiet 2>"$T/err"; rc=$?
check "bad regex: on exits 4" test "$rc" = 4
check "bad regex: on warns that no open window matches" grep -q "matches none of the 3 open windows" "$T/err"
check "bad regex: no window is tagged" q --arg p "$OURS" '[.clients[].tags[] | select(startswith($p))] | length == 0'
check "bad regex: status warns" bash -c "\"$CLI\" status | grep -q '^warning:.*matches none of the 3 open windows'"
printf 'match_class = ^nothing$\n' >"$CONF"
"$CLI" on --quiet 2>"$T/err"; rc=$?
check "valid but non-matching class: on exits 4 and warns" bash -c "test $rc = 4 && grep -q 'matches none' \"$T/err\""
printf 'match_class = kitt\n' >"$CONF"
"$CLI" on --quiet 2>"$T/err"; rc=$?
check "class must match in full ('kitt' does not match 'kitty')" test "$rc" = 4
printf 'match_class = "^kitty$"\n' >"$CONF"
"$CLI" on --quiet 2>"$T/err"; rc=$?
check "quoted value works (quotes stripped), no warning" bash -c "test $rc = 0 && ! test -s \"$T/err\""
check "quoted value: only kitty tagged" q --arg p "$OURS" '[.clients[] | select(any(.tags[]; startswith($p))) | .class] == ["kitty"]'
printf "match_class = '^kitty\$'\n" >"$CONF"
"$CLI" on --quiet 2>"$T/err"; rc=$?
check "single-quoted value works too" bash -c "test $rc = 0 && ! test -s \"$T/err\""
check "status without a problem prints no warning" bash -c "! \"$CLI\" status | grep -q '^warning:.*match_class'"
FAKE_EVAL_REPLY="error: boom" "$CLI" on --quiet 2>"$T/err"; rc=$?
check "an eval reply other than ok fails (exit 1)" bash -c "test $rc = 1 && grep -q 'boom' \"$T/err\""
printf 'duration = .5\nmatch_class = .*\n' >"$CONF"
"$CLI" on --quiet 2>"$T/err"
check "duration = .5 is accepted as 0.5" q --arg t "${OURS}0.5*" '[.clients[] | select(.tags | index($t))] | length == 3'
printf 'duration 3\nduration = 1.9\n' >"$CONF"
"$CLI" on --quiet 2>"$T/err"
check "a line without '=' is warned about" grep -q "ignoring line without '='" "$T/err"
# garbage from `hyprctl clients` must not leak a jq parse error to the terminal
printf '#!/bin/bash\nif [[ $1 == clients ]]; then echo "not-json"; exit 0; fi\nexec %q %q "$@"\n' "$PY" "$ROOT/tests/fake-hyprctl" >"$T/hyprctl-bad"
chmod +x "$T/hyprctl-bad"
SOAPBUBBLE_HYPRCTL="$T/hyprctl-bad" "$CLI" on --quiet 2>"$T/err-jq"; rc=$?
check "garbage clients -j: no jq parse error on stderr" bash -c "! grep -qi jq \"$T/err-jq\""
check "garbage clients -j: on does not crash" test "$rc" -lt 100
SOAPBUBBLE_HYPRCTL="$T/hyprctl-bad" "$CLI" status >/dev/null 2>"$T/err-jq2"
check "garbage clients -j: status has no jq parse error" bash -c "! grep -qi jq \"$T/err-jq2\""
printf 'match_class = .*\n' >"$CONF"
"$CLI" on --quiet

"$CLI" off --quiet
check "off: no window keeps our tag" q --arg p "$OURS" '[.clients[].tags[] | select(startswith($p))] | length == 0'
check "off: all our rules disabled" q '[.rules | to_entries[] | select(.value.enabled)] | length == 0'
check "off: foreign tags untouched" q '(.clients[0].tags == ["shader_close_default:/other/fire_close.glsl@1.0*"]) and (.clients[1].tags == ["mytag"])'
check "off twice is harmless" "$CLI" off --quiet

reset '"HyprWindowShade"'
printf 'duration = banana\nmatch_class = x]==]os.exit()\nfoo = 1\n' >"$CONF"
"$CLI" on --quiet 2>"$T/err"
check "bad duration falls back to 1.9" q --arg t "${OURS}1.9*" '[.clients[] | select(.tags | index($t))] | length == 3'
check "lua-breaking match_class falls back (warned)" grep -q "match_class" "$T/err"
check "unknown option warned" grep -q "unknown option 'foo'" "$T/err"
printf 'match_class = kitty]==\n' >"$CONF"; "$CLI" on --quiet 2>"$T/err"
check "match_class ending in ']==' rejected" grep -q "match_class" "$T/err"
check "  ... and falls back to every window" q --arg t "${OURS}1.9*" '[.clients[] | select(.tags | index($t))] | length == 3'
printf 'duration = 99\n' >"$CONF"; "$CLI" on --quiet
check "duration clamped to 5" q --arg t "${OURS}5*" '[.clients[] | select(.tags | index($t))] | length == 3'
printf 'duration = 2.5   # slower\n' >"$CONF"; "$CLI" on --quiet 2>"$T/err"
check "'#' after a value starts a comment" q --arg t "${OURS}2.5*" '[.clients[] | select(.tags | index($t))] | length == 3'

rm -f "$CONF"
"$CLI" config --quiet
check "config creates the file" test -f "$CONF"
echo "duration = 1.2" >"$CONF"; "$CLI" config --quiet
check "config never overwrites" grep -q "1.2" "$CONF"
check "status runs" bash -c "\"$CLI\" status >/dev/null"

# notify: one notification when HyprWindowShade is missing, none with notify = no
mkdir -p "$T/bin"; printf '#!/bin/bash\necho "$*" >>%q\n' "$T/notified" >"$T/bin/notify-send"; chmod +x "$T/bin/notify-send"
reset '"omarchy-fx"'; rm -f "$T/notified"
PATH="$T/bin:$PATH" "$CLI" on --quiet --notify-missing 2>/dev/null
check "notify = yes (default): notifies when HyprWindowShade is missing" test -s "$T/notified"
printf 'notify = no\n' >"$CONF"; rm -f "$T/notified"
PATH="$T/bin:$PATH" "$CLI" on --quiet --notify-missing 2>/dev/null
check "notify = no: no notification" test ! -e "$T/notified"
printf 'notify = YES\n' >"$CONF"; rm -f "$T/notified"
PATH="$T/bin:$PATH" "$CLI" on --quiet --notify-missing 2>/dev/null
check "notify = YES: treated as yes" test -s "$T/notified"
printf 'notify = Yes\n' >"$CONF"; rm -f "$T/notified"
PATH="$T/bin:$PATH" "$CLI" on --quiet --notify-missing 2>/dev/null
check "notify = Yes: treated as yes" test -s "$T/notified"
rm -f "$T/notified"; printf 'notify = yes\n' >"$CONF"
PATH="$T/bin:$PATH" "$CLI" notify nomatch; check "notify nomatch: shows a notice" grep -q "match_class" "$T/notified"
rm -f "$T/notified"; printf 'notify = no\n' >"$CONF"
PATH="$T/bin:$PATH" "$CLI" notify nomatch; PATH="$T/bin:$PATH" "$CLI" notify error
check "notify = no silences the nomatch and error notices" test ! -e "$T/notified"

# owner tokens (B2): on a shell reload the old instance's `off` and the new instance's `on` are unordered
reset '"HyprWindowShade"'
OLD=1764600000000100 NEW=1764600000500200
"$CLI" on --quiet --owner $OLD
"$CLI" on --quiet --owner $NEW
"$CLI" off --quiet --owner $OLD           # the old instance's off arrives after the new on
check "late old off after new on: rule stays on" q '[.rules | to_entries[] | select(.value.enabled)] | length == 1'
check "late old off after new on: tags kept" q --arg p "$OURS" '[.clients[] | select(any(.tags[]; startswith($p)))] | length == 3'
check "late old off after new on: new instance is the owner" q --argjson n $NEW '.luaglobals.SoapbubbleOwner == $n'
"$CLI" on --quiet --owner $OLD           # a stale on from the old instance cannot take ownership back
check "stale old on: owner stays the newer instance" q --argjson n $NEW '.luaglobals.SoapbubbleOwner == $n'
"$CLI" off --quiet --owner $OLD
check "  ... so its off stays a no-op" q --arg p "$OURS" '[.clients[] | select(any(.tags[]; startswith($p)))] | length == 3'
reset '"HyprWindowShade"'
"$CLI" on --quiet --owner $OLD
"$CLI" off --quiet --owner $OLD           # the other order: old off first ...
"$CLI" on --quiet --owner $NEW           # ... then the new on
check "old off before new on: effect on, all windows tagged" q --arg p "$OURS" '([.rules | to_entries[] | select(.value.enabled)] | length == 1) and ([.clients[] | select(any(.tags[]; startswith($p)))] | length == 3)'
"$CLI" off --quiet                       # a manual off without a token is unconditional ...
check "manual off (no token): effect off" q --arg p "$OURS" '([.rules | to_entries[] | select(.value.enabled)] | length == 0) and ([.clients[].tags[] | select(startswith($p))] | length == 0)'
check "  ... and leaves the owner alone" q --argjson n $NEW '.luaglobals.SoapbubbleOwner == $n'
"$CLI" on --quiet; "$CLI" off --quiet --owner $NEW   # the plugin's own off still works after manual on
check "owner's off after a manual on: effect off" q --arg p "$OURS" '([.rules | to_entries[] | select(.value.enabled)] | length == 0) and ([.clients[].tags[] | select(startswith($p))] | length == 0)'
reset '"HyprWindowShade"'
"$CLI" on --quiet --owner $OLD; "$SOAPBUBBLE_HYPRCTL" fake-reload; "$CLI" on --quiet --owner $NEW
"$CLI" off --quiet --owner $OLD           # after a config reload (fresh Lua state) the old token is gone too
check "late old off after a config reload: effect stays on" q --arg p "$OURS" '([.rules | to_entries[] | select(.value.enabled)] | length == 1) and ([.clients[] | select(any(.tags[]; startswith($p)))] | length == 3)'
check "--owner must be a number" bash -c "! \"$CLI\" off --quiet --owner 'x]] os.exit()' 2>/dev/null"

# `omarchy plugin remove` deletes the folder right after disabling the plugin: the service's off runs the
# script's text from memory (bash -c, SOAPBUBBLE_HERE), so it must work with the folder already gone
reset '"HyprWindowShade"'
GONE="$T/plugins/io.github.jwebgit.soapbubble"; mkdir -p "$T/plugins"; cp -r "$ROOT" "$GONE"
GSH="$GONE/shaders/soapbubble_close.glsl"
"$GONE/bin/omarchy-soapbubble" on --quiet --owner $NEW
check "removed folder: effect was on" q --arg p "shader_close_default:$GSH@" '[.clients[] | select(any(.tags[]; startswith($p)))] | length == 3'
SRC="$(cat "$GONE/bin/omarchy-soapbubble")"; rm -rf "$GONE"
(cd "$T" && bash -c "SOAPBUBBLE_HERE='$GONE'"$'\n'"$SRC" omarchy-soapbubble off --quiet --owner $NEW)
check "removed folder: off from memory disables the rule" q '[.rules | to_entries[] | select(.value.enabled)] | length == 0'
check "removed folder: off from memory strips every tag" q --arg p "shader_close_default:$GSH@" '[.clients[].tags[] | select(startswith($p))] | length == 0'
check "removed folder: foreign tags untouched" q '(.clients[0].tags == ["shader_close_default:/other/fire_close.glsl@1.0*"]) and (.clients[1].tags == ["mytag"])'
check "Service.qml runs off from the script text it read at load" bash -c "grep -q 'SOAPBUBBLE_HERE=' \"$ROOT/Service.qml\" && grep -q 'execDetached(root.offCommand())' \"$ROOT/Service.qml\""

# the service is event-driven only: no timers, no polling, no retries
check "no timers, sleeps or polling anywhere (Service.qml, bin/, fake-hyprctl)" bash -c "! grep -Eq '\\bTimer\\b|setInterval|setTimeout|interval *:|\\bsleep\\b|\\btimeout\\b|inotifywait' \"$ROOT/Service.qml\" \"$ROOT\"/bin/* \"$ROOT/tests/fake-hyprctl\""
check "Service.qml reacts to configreloaded and to the config file" bash -c "grep -q '\"configreloaded\"' \"$ROOT/Service.qml\" && grep -q 'watchChanges: true' \"$ROOT/Service.qml\""

# the shader: compiles (glslangValidator, if installed) and is the reviewed code (comments aside)
if command -v glslangValidator >/dev/null 2>&1; then
  cp "$SH" "$T/s.frag"
  check "shader compiles (glslangValidator, GLSL ES 3.20)" bash -c "glslangValidator -S frag \"$T/s.frag\" >\"$T/glslang.txt\" 2>&1"
elif [[ -n "${SKIP_GLSLANG:-}" ]]; then
  echo "skip shader compile (SKIP_GLSLANG set)"
else
  bad "shader compiles: glslangValidator not installed (Arch package glslang; or set SKIP_GLSLANG=1)"
fi
check "shader code matches tests/shader-code.sha256 (reviewed build)" "$PY" "$ROOT/tests/shader_code.py" --check
if [[ -n "${SKIP_RENDER:-}" ]]; then
  echo "skip render check (SKIP_RENDER set)"
elif [[ -n "$missing" ]]; then
  bad "shader renders: python modules missing for $PY: $missing (pip install -r tests/requirements.txt, or set SKIP_RENDER=1)"
else
  check "shader renders: no NaN/Inf, nothing outside the window, transparent at the end (edge cases)" "$PY" "$ROOT/tests/render_check.py" "$SH"
fi

unset HYPRLAND_INSTANCE_SIGNATURE
"$CLI" on --quiet 2>/dev/null; rc=$?
check "no Hyprland -> on exits 2" test $rc -eq 2
check "no Hyprland -> off exits 0" "$CLI" off --quiet

echo "$pass passed, $fail failed"
[[ $fail -eq 0 ]]
