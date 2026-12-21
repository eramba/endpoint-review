#!/bin/bash
# eramba endpoint review - macOS
#
# Reads security settings and opens one results page to screenshot.
# No sudo, no network, no settings changed, nothing installed.
# Does not read files, browser history or the list of installed apps.
# The only thing it writes is the results page on the Desktop.
#
# Usage: bash endpoint-review.sh [--no-open]

REQUIRED_MACOS_MAJOR=27                   # latest major macOS (Apple listed 27.3 on 2026-12-21)
MAX_LOCK_SECONDS=300                      # screen must lock within 5 minutes
PASSWORD_MANAGERS="1Password Bitwarden"   # ASSUMPTION, not confirmed
CHECK_ESET=1                              # set to 0 once ESET is retired
ESET_APP="/Applications/ESET Endpoint Security.app"
ESET_MAX_ENGINE_AGE_DAYS=7                # PLACEHOLDER, made up, not confirmed

OUT="$HOME/Desktop/endpoint-review-$(scutil --get LocalHostName)-$(date +%Y-%m-%d).html"
FAILS=0
ROWS=""

esc()    { printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }
never()  { if [ "$1" -eq 0 ]; then echo never; else echo "$1 $2"; fi; }
report() { # report <PASS|FAIL|INFO> <check> <what was found> [how to fix]
  printf '%-4s | %-24s | %s\n' "$1" "$2" "$3"
  local fix=""
  if [ "$1" = FAIL ]; then
    FAILS=$((FAILS + 1))
    fix="<div class=\"fix\">How to fix: $(esc "$4")</div>"
  fi
  ROWS="$ROWS<tr class=\"$1\"><td><span>$1</span></td><td>$(esc "$2")</td><td>$(esc "$3")$fix</td></tr>"
}

# Who and which computer
HW=$(system_profiler SPHardwareDataType 2>/dev/null)
hw()     { echo "$HW" | awk -F': ' -v k="$1" '$0 ~ k {print $2; exit}'; }
NAME=$(id -F)
COMPUTER=$(scutil --get ComputerName)
MODEL="$(hw 'Model Name') ($(hw 'Model Identifier'))"
SERIAL=$(hw 'Serial Number')
NOW=$(date '+%Y-%m-%d %H:%M %Z')
if [ -f "$0" ]; then SHA=$(shasum -a 256 "$0" | cut -c1-12); else SHA=unknown; fi

echo "eramba endpoint review - $NAME - $COMPUTER - $SERIAL - $NOW"
echo ""

# 1. OS on the latest major version
v=$(sw_vers -productVersion)
[ "${v%%.*}" -ge "$REQUIRED_MACOS_MAJOR" ] && r=PASS || r=FAIL
report $r "macOS version" "$v (required: $REQUIRED_MACOS_MAJOR or newer)" \
  "System Settings > General > Software Update. Upgrade to macOS $REQUIRED_MACOS_MAJOR."

# 2. Password / Touch ID for login
auto=$(defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser 2>/dev/null)
[ -z "$auto" ] && r=PASS || r=FAIL
report $r "Automatic login" "${auto:+on for user }${auto:-off}" \
  "System Settings > Users & Groups. Set 'Automatically log in as' to Off."
dscl . -authonly "$USER" "" </dev/null >/dev/null 2>&1 && r=FAIL || r=PASS
[ $r = PASS ] && pw=set || pw=empty
touchid=$(bioutil -c 2>&1 | awk -F'\t' '/template/{print $2}')
report $r "Login password" "$pw, Touch ID: ${touchid:-not available}" "System Settings > Touch ID & Password. Set a password."

# 3. Screen locks within 5 minutes
# lock time = (screen saver start or display off, whichever is first) + password delay
saver=$(defaults -currentHost read com.apple.screensaver idleTime 2>/dev/null || echo 0)
lock=$(sysadminctl -screenLock status 2>&1 | sed 's/.*] //')
case "$lock" in
  *immediate*)   delay=0 ;;
  *seconds*)     delay=$(echo "$lock" | grep -oE '[0-9]+ seconds' | grep -oE '[0-9]+') ;;
  *)             delay=-1 ;;   # off or unknown: fail
esac
worst=0; detail=""
while read -r profile mins; do
  idle=$((mins * 60))
  if [ "$saver" -gt 0 ] && { [ "$idle" -eq 0 ] || [ "$saver" -lt "$idle" ]; }; then idle=$saver; fi
  [ "$idle" -eq 0 ] && idle=999999
  [ "$idle" -gt "$worst" ] && worst=$idle
  detail="${detail}display off on $profile: $(never "$mins" min), "
done < <(pmset -g custom | awk '/Power:/{p=$1} /displaysleep/{print p, $2}')
[ "$delay" -ge 0 ] && [ $((worst + delay)) -le "$MAX_LOCK_SECONDS" ] && r=PASS || r=FAIL
report $r "Screen lock within 5 min" "${detail}screen saver: $(never "$saver" s), password: $lock" \
  "System Settings > Lock Screen. Set 'Turn display off' (battery and power adapter) or 'Start Screen Saver when inactive' to 5 minutes or less, and 'Require password' to Immediately."

# 4. Firewall
fw=$(/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate 2>&1)
[[ "$fw" == *enabled* && "$fw" != *"State = 0"* ]] && r=PASS || r=FAIL
report $r "Firewall" "$fw" "System Settings > Network > Firewall. Turn it on."

# 5. FileVault
fv=$(fdesetup status 2>&1 | head -1)
[ "$fv" = "FileVault is On." ] && r=PASS || r=FAIL
report $r "FileVault" "$fv" "System Settings > Privacy & Security > FileVault. Turn it on."

# 6. Password manager installed and running
found=""
for pm in $PASSWORD_MANAGERS; do
  [ -d "/Applications/$pm.app" ] && pgrep -xq "$pm" && found="$found$pm (installed, running) "
done
[ -n "$found" ] && r=PASS || r=FAIL
report $r "Password manager" "${found:-none of: $PASSWORD_MANAGERS installed and running}" \
  "Install and open your password manager. Ask Adrian if you need a license."

# 7. Built-in malware protection
gk=$(spctl --status 2>&1)
[ "$gk" = "assessments enabled" ] && r=PASS || r=FAIL
report $r "Gatekeeper" "$gk" "Contact Adrian."
sip=$(csrutil status 2>&1)
[[ "$sip" == *"enabled."* ]] && r=PASS || r=FAIL
report $r "System Integrity Protection" "$sip" "Contact Adrian."
xp=$(xprotect status 2>&1 | sed 's/^XProtect //' | tr '\n' ',' | sed 's/,$//; s/,/, /g')
[[ "$xp" == *"launch scans: enabled"* && "$xp" == *"background scans: enabled"* ]] && r=PASS || r=FAIL
report $r "XProtect" "$xp, version $(xprotect version 2>&1 | awk '{print $2}')" "Contact Adrian."

# 8. ESET (temporary, remove with CHECK_ESET=0)
if [ "$CHECK_ESET" = 1 ]; then
  if [ ! -d "$ESET_APP" ]; then
    report FAIL "ESET installed" "not found" "Install ESET Endpoint Security. Ask Adrian for the installer."
  else
    ever=$(defaults read "$ESET_APP/Contents/Info.plist" CFBundleShortVersionString 2>&1)
    rt=$(systemextensionsctl list 2>&1 | grep "com.eset.endpoint" | grep -o "activated enabled")
    [ -n "$rt" ] && r=PASS || r=FAIL
    report $r "ESET real-time protection" "ESET $ever, system extension com.eset.endpoint: ${rt:-not active}" \
      "Open ESET Endpoint Security and turn on Real-time file system protection."

    engine=$("$ESET_APP/Contents/MacOS/upd" --list-modules 2>&1 | awk -F'[()]' '/Detection engine/{print $2}')
    age=$(( ( $(date +%s) - $(date -j -f %Y%m%d "$engine" +%s 2>/dev/null || echo 0) ) / 86400 ))
    [ -n "$engine" ] && [ "$age" -le "$ESET_MAX_ENGINE_AGE_DAYS" ] && r=PASS || r=FAIL
    report $r "ESET detection engine" "${engine:-could not read}, $age days old (max: $ESET_MAX_ENGINE_AGE_DAYS)" \
      "Open ESET Endpoint Security > Update > Check for updates."

    lic=$("$ESET_APP/Contents/MacOS/lic" -s 2>&1)
    status=$(echo "$lic" | awk -F': ' '/^Status/{print $2; exit}')     # first block = Endpoint Security
    valid=$(echo "$lic" | awk -F': ' '/^Validity/{print $2; exit}')
    [ "$status" = "Activated" ] && [[ ! "$valid" < "$(date +%Y-%m-%d)" ]] && r=PASS || r=FAIL
    report $r "ESET license" "${status:-could not read}, valid until ${valid:-unknown}" "Contact Adrian."
  fi
fi

echo ""
if [ "$FAILS" -eq 0 ]; then VERDICT=PASS; SUMMARY="All checks passed"
else VERDICT=FAIL; SUMMARY="$FAILS to fix"; fi
echo "RESULT: $VERDICT ($SUMMARY)"

cat > "$OUT" <<HTML
<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>Endpoint review - $(esc "$NAME")</title>
<style>
  body { margin: 0; background: #f4f6f8; color: #1c2733; font: 13px/1.4 -apple-system, "Helvetica Neue", sans-serif; }
  main { max-width: 900px; margin: 12px auto; background: #fff; border: 1px solid #dde3ea; border-radius: 10px; overflow: hidden; }
  header { display: flex; justify-content: space-between; align-items: center; padding: 11px 24px; border-bottom: 1px solid #dde3ea; }
  h1 { font-size: 16px; margin: 0; font-weight: 600; }
  .verdict { font-weight: 600; padding: 5px 14px; border-radius: 999px; }
  .verdict.PASS, tr.PASS span { color: #2e7d4f; background: #e6f3ea; }
  .verdict.FAIL, tr.FAIL span { color: #b3402e; background: #f8e9e5; }
  tr.INFO span { color: #5b6876; background: #eef1f4; }
  dl { display: grid; grid-template-columns: repeat(3, 1fr); gap: 8px 24px; margin: 0; padding: 10px 24px; background: #fafbfc; border-bottom: 1px solid #dde3ea; }
  dt { font-size: 11px; text-transform: uppercase; letter-spacing: .05em; color: #5b6876; }
  dd { margin: 2px 0 0; font-weight: 500; }
  table { width: 100%; border-collapse: collapse; }
  td { padding: 5px 12px; border-bottom: 1px solid #eef1f4; vertical-align: top; }
  td:first-child { padding-left: 24px; width: 70px; }
  td:nth-child(2) { width: 210px; font-weight: 500; }
  td:last-child { padding-right: 24px; color: #3b4855; overflow-wrap: anywhere; }
  tr span { font-size: 11px; font-weight: 700; padding: 2px 8px; border-radius: 999px; }
  tr.FAIL td { background: #fdf7f5; }
  .fix { margin-top: 2px; color: #b3402e; font-weight: 500; }
  footer { padding: 10px 24px; color: #5b6876; font-size: 12.5px; }
</style></head><body><main>
<header><h1>eramba endpoint review</h1><div class="verdict $VERDICT">$VERDICT · $SUMMARY</div></header>
<dl>
  <div><dt>Name</dt><dd>$(esc "$NAME") ($USER)</dd></div>
  <div><dt>Computer</dt><dd>$(esc "$COMPUTER")</dd></div>
  <div><dt>Serial number</dt><dd>$SERIAL</dd></div>
  <div><dt>Model</dt><dd>$(esc "$MODEL")</dd></div>
  <div><dt>Checked on</dt><dd>$NOW</dd></div>
  <div><dt>Script version</dt><dd>$SHA</dd></div>
</dl>
<table>$ROWS</table>
<footer>Take a screenshot of this window (Shift + Cmd + 4, then Space, then click the window) and send it to Adrian. If something failed, fix it and run the script again.</footer>
</main></body></html>
HTML

echo "Results page: $OUT"
[ "$1" = "--no-open" ] || open "$OUT"
