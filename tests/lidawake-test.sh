#!/bin/sh
# Tests lidawake against fake sudo/pmset/ioreg/pgrep/launchctl. Touches nothing outside a temp folder.
#   sh tests/lidawake-test.sh
L="$(cd "$(dirname "$0")/.." && pwd)/lidawake"
T=$(mktemp -d); export T L
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/home"
fails=0

stub() { printf '#!/bin/sh\n%s\n' "$2" > "$T/bin/$1"; chmod +x "$T/bin/$1"; }
stub sudo 'case "$*" in
  "-n /usr/bin/pmset -a disablesleep "*) echo "pmset=$5" >> "$T/calls"; echo "$5" > "$T/sd" ;;
  *) echo "sudo-root" >> "$T/calls" ;;
esac'
stub pmset 'case "$*" in
  "-g batt") echo "Now drawing from '"'"'$(cat "$T/power")'"'"'"; echo " -InternalBattery-0 (id=1)	$(cat "$T/pct")%; discharging; present: true" ;;
  "-g") echo " SleepDisabled		$(cat "$T/sd")" ;;
  sleepnow) echo sleepnow >> "$T/calls" ;;
esac'
stub ioreg 'case "$*" in
  *AppleSmartBattery*) echo "  \"Temperature\" = $(cat "$T/temp")"; echo "  \"VirtualTemperature\" = 9999" ;;
  *AppleClamshellState*) echo "  | \"AppleClamshellState\" = $(cat "$T/lid")" ;;
  *IOHIDSystem*) echo "  \"HIDIdleTime\" = $(cat "$T/idle")000000000" ;;
esac'
stub pgrep 'i=0; while [ "$i" -lt "$(cat "$T/nclaude")" ]; do echo 1; i=$((i + 1)); done'
stub launchctl 'case "$1" in kickstart) sh "$L" watch >/dev/null 2>&1 & ;; esac'

la() { HOME="$T/home" LIDAWAKE_PATH="$T/bin" LIDAWAKE_SUDOERS="$T/sudoers-rule" LIDAWAKE_GRACE=2 LIDAWAKE_TICK=1 sh "$L" "$@"; }
D="$T/home/.lidawake"

reset() {  # reset MODE: cool, plugged in, lid open, no sessions; MODE "" = not armed
  rm -rf "$D" "$T/calls"; mkdir -p "$D/busy"; : > "$T/calls"
  echo 3000 > "$T/temp"; echo No > "$T/lid"; echo 0 > "$T/idle"; echo 'AC Power' > "$T/power"
  echo 80 > "$T/pct"; echo 0 > "$T/nclaude"; echo 0 > "$T/sd"
  [ -z "$1" ] || echo "$1" > "$D/mode"
}
calls() { tr '\n' ' ' < "$T/calls"; }
check() {  # check NAME EXPECTED_CALLS
  if [ "$(calls)" = "$2" ]; then echo "ok    $1"; else echo "FAIL  $1: expected [$2] got [$(calls)]"; fails=$((fails + 1)); fi
}
working() { echo $$ > "$D/busy/s1"; }  # a session that is working, owned by this live process

reset auto; working; (sleep 2; rm "$D/busy/s1") & la watch; wait
check "auto: holds while working, lets go after quiet, lid open so no forced sleep" "pmset=1 pmset=0 "
[ ! -f "$D/mode" ] || { echo "FAIL  auto: still armed after finishing"; fails=$((fails + 1)); }

reset auto; working; echo Yes > "$T/lid"; echo 900 > "$T/idle"; (sleep 2; rm "$D/busy/s1") & la watch; wait
check "auto: lid closed and nobody at the keyboard, so it sleeps when done" "pmset=1 pmset=0 sleepnow "

reset auto; working; echo Yes > "$T/lid"; echo 5 > "$T/idle"; (sleep 2; rm "$D/busy/s1") & la watch; wait
check "auto: lid closed but in use (docked), so no forced sleep" "pmset=1 pmset=0 "

reset auto; working; echo Yes > "$T/lid"; echo 900 > "$T/idle"; (sleep 2; echo 4600 > "$T/temp"; sleep 3; la stop >/dev/null) & la watch; wait
check "guard: 46C lets go and sleeps even though work continues" "pmset=1 pmset=0 sleepnow pmset=0 pmset=0 "

reset always; echo 'Battery Power' > "$T/power"; echo 10 > "$T/pct"; (sleep 4; echo 'AC Power' > "$T/power"; sleep 2; la stop >/dev/null) & la watch; wait
check "guard: held off past the grace period, it still picks up again when plugged in" "pmset=1 pmset=0 pmset=0 "

reset always; (sleep 2; la stop >/dev/null; echo always > "$D/mode"; sleep 2; cat "$T/sd" > "$T/mid"; la stop >/dev/null) & la watch; wait
[ "$(cat "$T/mid")" = 1 ] && echo "ok    stop then start within one tick holds again" || { echo "FAIL  stop-start race left the Mac unheld"; fails=$((fails + 1)); }

reset auto; working; echo 'Battery Power' > "$T/power"; echo 10 > "$T/pct"; (sleep 3; la stop >/dev/null) & la watch; wait
check "guard: 10% unplugged never holds" "pmset=0 pmset=0 "

reset auto; working; echo 'Battery Power' > "$T/power"; echo 60 > "$T/pct"; (sleep 2; rm "$D/busy/s1") & la watch; wait
check "battery at 60% unplugged still holds" "pmset=1 pmset=0 "

reset keep; echo 2 > "$T/nclaude"; (sleep 2; echo 0 > "$T/nclaude") & la watch; wait
check "keep: holds while sessions are open even when idle, lets go when all close" "pmset=1 pmset=0 "

reset auto; echo 2 > "$T/nclaude"; la watch
check "auto: open but idle sessions do not hold" "pmset=0 "

reset auto; echo 999999 > "$D/busy/dead"; la watch
check "auto: a working file from a dead session is ignored" "pmset=0 "

reset ""; working; la watch
check "not armed: only makes sure sleep is allowed" "pmset=0 "

reset keep; echo 2 > "$T/nclaude"; (sleep 2; la stop >/dev/null) & la watch; wait
check "stop: lets go at once and the watcher exits" "pmset=1 pmset=0 pmset=0 "

reset always; (sleep 3; la stop >/dev/null) & la watch; wait
check "always: holds with no Claude session at all, until stop" "pmset=1 pmset=0 pmset=0 "

reset always; echo 2 > "$T/nclaude"; echo 'Battery Power' > "$T/power"; echo 9 > "$T/pct"
j=$(la status --json)
echo "$j" | jq -e '.mode == "always" and .held == false and .open == 2 and .working == 0 and .temp == 30 and .battery == 9 and .plugged == false and (.guard | test("9%")) and .installed == false' >/dev/null \
  && echo "ok    status --json reports mode, sessions, battery and the guard" || { echo "FAIL  status --json: $j"; fails=$((fails + 1)); }

reset ""
echo '{"session_id":"abc-123","hook_event_name":"PreToolUse"}' | CLAUDE_PID=4242 la hook busy
[ "$(cat "$D/busy/abc-123" 2>/dev/null)" = 4242 ] && echo "ok    hook busy records the session" || { echo "FAIL  hook busy"; fails=$((fails + 1)); }
echo '{"session_id":"abc-123"}' | la hook idle
[ ! -e "$D/busy/abc-123" ] && echo "ok    hook idle clears it" || { echo "FAIL  hook idle"; fails=$((fails + 1)); }
echo '{"session_id":"../../evil"}' | CLAUDE_CODE_SESSION_ID= la hook busy
[ -e "$D/busy/unknown" ] && [ ! -e "$T/home/evil" ] && echo "ok    hook rejects a path-like session id" || { echo "FAIL  hook path check"; fails=$((fails + 1)); }

# install and uninstall against a fake home with existing settings
rm -rf "$T/home"; mkdir -p "$T/home/.claude"; : > "$T/calls"
S="$T/home/.claude/settings.json"
: > "$T/home/.claude/settings.json"; la install >/dev/null
jq -e '(.hooks.PreToolUse | length) == 1' "$T/home/.claude/settings.json" >/dev/null && echo "ok    install fills an empty settings.json" || { echo "FAIL  empty settings.json"; fails=$((fails + 1)); }
rm -rf "$T/home"; mkdir -p "$T/home/.claude"
echo '{"model":"x","hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo hi"}]}]}}' > "$S"; cp "$S" "$T/orig.json"
la start 2>&1 | grep -q '^not installed' && echo "ok    start refuses before install" || { echo "FAIL  start before install"; fails=$((fails + 1)); }
la install >/dev/null && la install >/dev/null && : > "$T/sudoers-rule" || { echo "FAIL  install exited non-zero"; fails=$((fails + 1)); }
jq -e '.model == "x" and (.hooks.Stop | length) == 2 and (.hooks.PreToolUse | length) == 1 and (.hooks.SessionEnd[0].hooks[0].command | endswith("/.lidawake/lidawake\" hook idle"))' "$S" >/dev/null \
  && echo "ok    install merges hooks once and keeps existing settings" || { echo "FAIL  install hooks: $(cat "$S")"; fails=$((fails + 1)); }
plutil -lint "$T/home/Library/LaunchAgents/com.lidawake.watch.plist" >/dev/null && [ -x "$D/lidawake" ] && [ -s "$T/home/.claude/skills/lidawake/SKILL.md" ] \
  && echo "ok    install writes a valid launchd job, the script and the skill" || { echo "FAIL  install files"; fails=$((fails + 1)); }
echo 2 > "$T/nclaude"; out=$(la start --keep)
echo "$out" | grep -q '^mode:      keep' && echo "$out" | grep -q '^lid sleep: blocked' \
  && echo "ok    start --keep starts the watcher, holds, and reports it" || { echo "FAIL  start: $out"; fails=$((fails + 1)); }
la stop >/dev/null; sleep 2; [ "$(cat "$T/sd")" = 0 ] && echo "ok    stop releases the hold" || { echo "FAIL  stop left the hold on"; fails=$((fails + 1)); }
la uninstall >/dev/null
[ "$(jq -S . "$S")" = "$(jq -S . "$T/orig.json")" ] && [ ! -e "$D" ] && [ ! -e "$T/home/.claude/skills/lidawake" ] \
  && echo "ok    uninstall restores settings and removes its files" || { echo "FAIL  uninstall: $(cat "$S")"; fails=$((fails + 1)); }

[ "$fails" = 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
