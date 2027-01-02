#!/bin/bash
# SPDX-License-Identifier: MIT
# Change the lock-screen PIN or password, and say what this phone has. Prints one line of JSON.
#   pin.sh change pin|password   reads three lines from stdin (the current one, the new one, the new one again) and
#                     hands them, still on stdin, to `omamobile-set-pin --change`, which feeds them to passwd and
#                     saves the choice. {"changed":true,"type":T}, with "unsaved":true when only the choice could
#                     not be saved, or {"error":TEXT,"code":C,"type":T}: C is wrong (the current one), refused (the
#                     new one), unknown (then also "unknown":true: it may or may not have changed) or failed.
#   pin.sh check      reads the current one from stdin: {"right":true}, {"right":false} or {"error":TEXT}
#   pin.sh status     {"type":"pin"|"password","hasPassword":true|false}: how the phone unlocks (what
#                     omamobile-set-pin recorded) and whether the account has a password at all.
# The test runs a copy of this script with the tool paths replaced.
set -euo pipefail
PATH=/usr/bin
# Every tool is named by its full path; none is looked up by name.
# The last three lines, at most 400 characters, cut as text and escaped by python. passwd's first line names the user.
say() {  # say TEXT CODE [TYPE]
  printf '%s' "$1" | CODE=$2 TYPE=${3:-} /usr/bin/python3 -I -c 'import json,os,sys
lines = [l for l in sys.stdin.buffer.read().decode(errors="replace").strip().splitlines() if not l.startswith("Changing password for ")]
code, kind = os.environ["CODE"], os.environ["TYPE"]
r = {"error": "\n".join(lines[-3:])[-400:] or "it was not changed", "code": code}
if kind: r["type"] = kind
if code == "unknown": r["unknown"] = True
print(json.dumps(r, separators=(",", ":")))'
}
missing() { say "omamobile-set-pin is missing; nothing was changed" failed; exit 2; }
case ${1:-} in
change)
  [[ ${2:-} == pin || ${2:-} == password ]] || { say "usage: change pin|password" failed; exit 2; }
  [[ -x /usr/bin/omamobile-set-pin ]] || missing
  # stdin goes straight through; only stderr is kept (passwd's prompts are answered, echo is off, so what was
  # typed is never in it)
  rc=0
  err=$(/usr/bin/omamobile-set-pin --change "$2" 2>&1 >/dev/null) || rc=$?
  case $rc in
    0) printf '{"changed":true,"type":"%s"}\n' "$2"; exit 0 ;;
    78) printf '{"changed":true,"type":"%s","unsaved":true}\n' "$2"; exit 0 ;;
    75) say "$err" unknown "$2" ;;
    76) say "$err" wrong "$2" ;;
    77) say "$err" refused "$2" ;;
    *) [[ -n ${err//[[:space:]]/} ]] || err="it was not changed (exit $rc)"; say "$err" failed "$2" ;;
  esac
  exit 1
  ;;
check)
  [[ -x /usr/bin/omamobile-set-pin ]] || missing
  rc=0
  err=$(/usr/bin/omamobile-set-pin --check 2>&1 >/dev/null) || rc=$?
  case $rc in
    0) printf '%s\n' '{"right":true}' ;;
    76) printf '%s\n' '{"right":false}' ;;
    *) say "$err" failed; exit 1 ;;
  esac
  ;;
status)
  # Fails closed: a phone where either answer cannot be had gets no form.
  cannot() { printf '%s\n' '{"error":"cannot tell how this phone unlocks"}'; exit 2; }
  [[ -x /usr/bin/omamobile-set-pin ]] || cannot
  type=$(/usr/bin/omamobile-set-pin --type 2>/dev/null) || cannot
  [[ $type == pin || $type == password ]] || cannot
  state=$(/usr/bin/passwd -S 2>/dev/null | /usr/bin/awk '{ print $2; exit }') || cannot
  [[ -n $state ]] || cannot
  has=true
  [[ $state == NP ]] && has=false
  printf '{"type":"%s","hasPassword":%s}\n' "$type" "$has"
  ;;
*)
  printf '%s\n' '{"error":"usage: change|check|status"}'
  exit 2
  ;;
esac
