#!/bin/bash
# SPDX-License-Identifier: MIT
# backends/pin.sh against stand-ins for omamobile-set-pin and `passwd -S` (the paths are replaced in a copy of the
# script; nothing in the environment can do that). `change` is checked for each exit status of `omamobile-set-pin
# --change`, `check` for right, wrong and no answer, and both for a missing helper. The stand-in takes the three lines on
# stdin like the real one and fails if any of them reached it as an argument or through the environment. When the
# repository's omamobile-set-pin is next to this package, the same cases run once more through it and a passwd
# stand-in, so the two stay in step.
set -euo pipefail
src=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT
# stand-in for omamobile-set-pin: --type prints $tmp/type; --check and --change know only 5061
cat > "$tmp/set-pin" <<EOF
#!/bin/bash
env | grep -c '5061\|7384\|Gate' >/dev/null && exit 98
case "\$*" in
  --type) cat "$tmp/type"; exit 0 ;;
  --check) IFS= read -r old; [[ \$old == 5061 ]] && exit 0; [[ \$old == none ]] && { echo "No PIN or password is set yet." >&2; exit 1; }; exit 76 ;;
  "--change pin"|"--change password") echo "\$2" > "$tmp/got" ;;
  *) exit 99 ;;
esac
IFS= read -r old; IFS= read -r new; IFS= read -r again
[[ \$new == "\$again" ]] || { echo "The two PINs do not match." >&2; exit 1; }
[[ \$old == 5061 ]] || { printf 'Changing password for lef.\npasswd: Authentication failure\npasswd: password unchanged\n' >&2; exit 76; }
case \$new in
  88888888) echo 'BAD PASSWORD: it is too simple "quoted" \\ back' >&2; exit 77 ;;
  77777777) echo "passwd did not finish" >&2; exit 75 ;;
  55555555) echo "It was changed, but" >&2; exit 78 ;;
  66666666) exit 3 ;;
esac
exit 0
EOF
chmod +x "$tmp/set-pin"
mkpinsh() { sed -e "s|/usr/bin/passwd|$tmp/passwd|g" -e "s|/usr/bin/omamobile-set-pin|$1|g" "$src/backends/pin.sh" > "$tmp/pin.sh"; grep -q "$1" "$tmp/pin.sh"; }
mkpinsh "$tmp/set-pin"
change() { printf '%s\n' "$2" "$3" "$4" | bash "$tmp/pin.sh" change "$1" 2>"$tmp/err" || true; }
check() { printf '%s\n' "$1" | bash "$tmp/pin.sh" check 2>"$tmp/err" || true; }
eq() { [[ $1 == "$2" ]] || { echo "FAIL: got $1, want $2" >&2; exit 1; }; }

eq "$(change pin 5061 7384 7384)" '{"changed":true,"type":"pin"}'; eq "$(cat "$tmp/got")" pin
eq "$(change password 5061 Gate-27x Gate-27x)" '{"changed":true,"type":"password"}'; eq "$(cat "$tmp/got")" password
eq "$(change pin 5061 55555555 55555555)" '{"changed":true,"type":"pin","unsaved":true}'
# passwd's first line names the user: left out
eq "$(change pin 4417 7384 7384)" '{"error":"passwd: Authentication failure\npasswd: password unchanged","code":"wrong","type":"pin"}'
eq "$(change pin 5061 88888888 88888888)" '{"error":"BAD PASSWORD: it is too simple \"quoted\" \\ back","code":"refused","type":"pin"}'
eq "$(change password 5061 77777777 77777777)" '{"error":"passwd did not finish","code":"unknown","type":"password","unknown":true}'
eq "$(change pin 5061 66666666 66666666)" '{"error":"it was not changed (exit 3)","code":"failed","type":"pin"}'
eq "$(change pin 5061 7384 9152)" '{"error":"The two PINs do not match.","code":"failed","type":"pin"}'
rm "$tmp/got"
for bad in '' letters; do eq "$(change "$bad" 5061 7384 7384)" '{"error":"usage: change pin|password","code":"failed"}'; done
[[ ! -e $tmp/got ]] || { echo "FAIL: an unknown type reached set-pin" >&2; exit 1; }
eq "$(check 5061)" '{"right":true}'
eq "$(check 4417)" '{"right":false}'
eq "$(check none)" '{"error":"No PIN or password is set yet.","code":"failed"}'
eq "$(bash "$tmp/pin.sh" other </dev/null || true)" '{"error":"usage: change|check|status"}'
# nothing that was typed shows up in what the script prints, on stdout or stderr
out=$(change pin 5061 7384 7384; cat "$tmp/err"; change pin 4417 7384 7384; cat "$tmp/err"; check 4417; cat "$tmp/err")
[[ $out != *7384* && $out != *5061* && $out != *4417* ]] || { echo "FAIL: a PIN was printed" >&2; exit 1; }
# status: how the phone unlocks and whether the account has a password at all
cat > "$tmp/passwd" <<EOF
#!/bin/bash
[[ \${1:-} == -S ]] && { cat "$tmp/pwstatus"; exit 0; }
exit 1
EOF
chmod +x "$tmp/passwd"; mkpinsh "$tmp/set-pin"
status() { bash "$tmp/pin.sh" status 2>/dev/null || true; }
echo pin > "$tmp/type"; echo "lef P 2026-11-10 -1 -1 -1 -1" > "$tmp/pwstatus"
eq "$(status)" '{"type":"pin","hasPassword":true}'
echo password > "$tmp/type"
eq "$(status)" '{"type":"password","hasPassword":true}'
echo pin > "$tmp/type"; echo "lef NP 2026-11-10 -1 -1 -1 -1" > "$tmp/pwstatus"
eq "$(status)" '{"type":"pin","hasPassword":false}'
# fails closed: an answer that is neither pin nor password, a missing omamobile-set-pin, an empty passwd -S
echo "something odd" > "$tmp/type"; echo "lef P 2026-11-10 -1 -1 -1 -1" > "$tmp/pwstatus"
eq "$(status)" '{"error":"cannot tell how this phone unlocks"}'
echo pin > "$tmp/type"; : > "$tmp/pwstatus"
eq "$(status)" '{"error":"cannot tell how this phone unlocks"}'
echo "lef P 2026-11-10 -1 -1 -1 -1" > "$tmp/pwstatus"; mv "$tmp/set-pin" "$tmp/set-pin.off"
eq "$(status)" '{"error":"cannot tell how this phone unlocks"}'
eq "$(change pin 5061 7384 7384)" '{"error":"omamobile-set-pin is missing; nothing was changed","code":"failed"}'
eq "$(check 5061)" '{"error":"omamobile-set-pin is missing; nothing was changed","code":"failed"}'
mv "$tmp/set-pin.off" "$tmp/set-pin"
eq "$(status)" '{"type":"pin","hasPassword":true}'

# the repository's own helper, with a passwd stand-in that asks like passwd does and keeps what it was given
real="$src/../omamobile-shell/bin/omamobile-set-pin"
if [[ -f $real ]]; then
  export HOME=$tmp/home; mkdir -p "$HOME"; printf 5061 > "$tmp/secret"
  cat > "$tmp/passwd" <<'EOF'
#!/usr/bin/python3 -I
import getpass, os, sys, time
f = os.path.join(os.path.dirname(os.path.realpath(__file__)), "secret")
if sys.argv[1:] == ["-S"]: print("lef P 2026-11-10 -1 -1 -1 -1"); sys.exit(0)
print("Changing password for lef.")
if getpass.getpass("Current password: ") != open(f).read():
    print("passwd: Authentication failure\npasswd: password unchanged"); sys.exit(10)
a = getpass.getpass("New password: ")
b = getpass.getpass("Retype new password: ")
if a == "88888888":
    print("BAD PASSWORD: it is too simple\npasswd: password unchanged"); sys.exit(10)
if a == "77777777": time.sleep(20)
if a != b: sys.exit(11)
open(f, "w").write(a)
EOF
  chmod +x "$tmp/passwd"
  sed -e "s|^passwd=/usr/bin/passwd|passwd=$tmp/passwd|" "$real" > "$tmp/real-set-pin"; chmod +x "$tmp/real-set-pin"
  grep -q "^passwd=$tmp/passwd" "$tmp/real-set-pin"
  mkpinsh "$tmp/real-set-pin"
  eq "$(status)" '{"type":"pin","hasPassword":true}'
  eq "$(check 5061)" '{"right":true}'; eq "$(check 4417)" '{"right":false}'
  eq "$(change password 5061 'Ga te-27\x' 'Ga te-27\x')" '{"changed":true,"type":"password"}'
  eq "$(cat "$tmp/secret")" 'Ga te-27\x'; eq "$(status)" '{"type":"password","hasPassword":true}'
  eq "$(check 'Ga te-27\x')" '{"right":true}'
  eq "$(change pin 'Ga te-27\x' 5061 5061)" '{"changed":true,"type":"pin"}'; eq "$(status)" '{"type":"pin","hasPassword":true}'
  eq "$(change password 4417 Gate-27x Gate-27x)" '{"error":"passwd: Authentication failure\npasswd: password unchanged","code":"wrong","type":"password"}'
  eq "$(change pin 5061 88888888 88888888)" '{"error":"BAD PASSWORD: it is too simple\npasswd: password unchanged","code":"refused","type":"pin"}'
  eq "$(change pin 5061 123 123)" '{"error":"The PIN must be at least 4 digits, digits only.","code":"failed","type":"pin"}'
  eq "$(change password 5061 abc abc)" '{"error":"The password must be at least 6 characters.","code":"failed","type":"password"}'
  eq "$(cat "$tmp/secret")" 5061; eq "$(status)" '{"type":"pin","hasPassword":true}'
  # status 75 through the real helper: passwd hangs after the retype, set-pin gives up after 1 s and pin.sh
  # returns at once (the detached cat set-pin leaves behind does not hold the output open)
  start=$SECONDS
  out=$(OMAMOBILE_PIN_DONE_WAIT=1 change pin 5061 77777777 77777777)
  [[ $out == *'may or may not have changed'*'"code":"unknown","type":"pin","unknown":true}' ]] || { echo "FAIL: status 75: $out" >&2; exit 1; }
  (( SECONDS - start < 10 )) || { echo "FAIL: status 75 took too long" >&2; exit 1; }
else
  echo "pin backend: omamobile-set-pin not found next to this package, real-helper cases skipped"
fi
echo "pin backend: ok"
