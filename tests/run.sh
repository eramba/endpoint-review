#!/bin/bash
# Tests for endpoint-review.sh.
# Runs the script against stand-ins for the system commands (tests/stub), so
# every check can be made to fail on purpose. Reads and changes nothing on
# this Mac. Usage: bash tests/run.sh

cd "$(dirname "$0")/.." || exit 1
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
BAD=0

mkdir -p "$T/bin" "$T/home/Desktop" "$T/apps/1Password.app" "$T/eset/Contents/MacOS"
for c in sw_vers defaults dscl bioutil sysadminctl pmset socketfilterfw fdesetup pgrep \
         spctl csrutil xprotect systemextensionsctl system_profiler scutil id; do
  ln -s "$PWD/tests/stub" "$T/bin/$c"
done
ln -s "$PWD/tests/stub" "$T/eset/Contents/MacOS/upd"
ln -s "$PWD/tests/stub" "$T/eset/Contents/MacOS/lic"

# Same script, with the three fixed locations pointed at the stand-ins.
copy() { # copy <name> [extra sed expression]
  sed -e 's|/usr/libexec/ApplicationFirewall/socketfilterfw|socketfilterfw|' \
      -e "s|^ESET_APP=.*|ESET_APP=\"$T/eset\"|" \
      -e "s|\"/Applications/\$pm.app\"|\"$T/apps/\$pm.app\"|" \
      ${2:+-e "$2"} endpoint-review.sh > "$T/$1.sh"
}
copy script
copy no-eset   's|^ESET_APP=.*|ESET_APP="/nonexistent"|'
copy eset-off  's|^CHECK_ESET=.*|CHECK_ESET=0|'

check() { # check <script copy> <description> <expected RESULT> <row that must fail, or ''> [FAKE_X=value ...]
  local script=$1 desc=$2 want=$3 row=$4; shift 4
  local out
  out=$(env "$@" HOME="$T/home" PATH="$T/bin:$PATH" bash "$T/$script.sh" --no-open 2>&1)
  if echo "$out" | grep -q "^RESULT: $want" &&
     { [ -z "$row" ] || echo "$out" | grep -q "^FAIL | $row"; } &&
     ! echo "$out" | grep -q "stub: unexpected"; then
    echo "ok    $desc"
  else
    echo "WRONG $desc (expected RESULT: $want${row:+, failing row: $row})"
    echo "$out" | sed 's/^/        /'
    BAD=1
  fi
}

one="FAIL (1 to fix)"
check script   "everything in order"                 "PASS" ""
check script   "old macOS"                           "$one" "macOS version"            FAKE_MACOS=26.7
check script   "automatic login on"                  "$one" "Automatic login"          FAKE_AUTOLOGIN=bob
check script   "empty login password"                "$one" "Login password"           FAKE_EMPTY_PASSWORD=1
check script   "display never off on power adapter"  "$one" "Screen lock within 5 min" FAKE_DISPLAY_AC=0
check script   "display off after 10 min on battery" "$one" "Screen lock within 5 min" FAKE_DISPLAY_BATTERY=10
check script   "screen saver covers a display that never turns off" "PASS" ""          FAKE_DISPLAY_AC=0 FAKE_DISPLAY_BATTERY=0 FAKE_SAVER=120
check script   "password delay pushes lock over 5 min" "$one" "Screen lock within 5 min" "FAKE_LOCK=screenLock delay is 300 seconds"
check script   "short password delay still within 5 min" "PASS" ""                     FAKE_DISPLAY_AC=2 "FAKE_LOCK=screenLock delay is 60 seconds"
check script   "password after sleep turned off"     "$one" "Screen lock within 5 min" "FAKE_LOCK=screenLock is off"
check script   "firewall off"                        "$one" "Firewall"                 "FAKE_FIREWALL=Firewall is disabled. (State = 0)"
check script   "FileVault off"                       "$one" "FileVault"                "FAKE_FILEVAULT=FileVault is Off."
check script   "password manager not running"        "$one" "Password manager"         FAKE_PM_RUNNING=0
check script   "Gatekeeper off"                      "$one" "Gatekeeper"               "FAKE_GATEKEEPER=assessments disabled"
check script   "SIP off"                             "$one" "System Integrity Protection" "FAKE_SIP=System Integrity Protection status: disabled."
check script   "XProtect scans off"                  "$one" "XProtect"                 FAKE_XPROTECT=disabled
check script   "ESET real-time protection off"       "$one" "ESET real-time protection" "FAKE_ESET_REALTIME=activated disabled"
check script   "ESET detection engine too old"       "$one" "ESET detection engine"    FAKE_ESET_ENGINE=20200101
check script   "ESET license expired"                "$one" "ESET license"             FAKE_ESET_VALID=2020-01-01
check script   "ESET license not activated"          "$one" "ESET license"             "FAKE_ESET_STATUS=Not activated"
check no-eset  "ESET not installed"                  "$one" "ESET installed"
check eset-off "ESET check switched off"             "PASS" ""                         FAKE_ESET_VALID=2020-01-01

# The results page is written and carries the fix hint for a failed row.
env FAKE_FILEVAULT="FileVault is Off." HOME="$T/home" PATH="$T/bin:$PATH" bash "$T/script.sh" --no-open >/dev/null 2>&1
if grep -q "How to fix: System Settings &gt; Privacy &amp; Security &gt; FileVault" "$T"/home/Desktop/endpoint-review-*.html
then echo "ok    results page shows the fix hint"
else echo "WRONG results page shows the fix hint"; BAD=1
fi

echo ""
if [ "$BAD" -eq 0 ]; then echo "All tests passed."; else echo "Some tests failed."; fi
exit $BAD
