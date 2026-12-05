#!/bin/sh
# SPDX-License-Identifier: MIT
# S6 (TEST ONLY, NOT RUN; device/husky/MODEM-PLAN.md): modem power-on plus ONE
# link_up try on the Pixel 8 Pro, through pcie-gs201-cp's debugfs steps.
# On hold until derekross gives the go on omamobile#472. Attended, USB in.
#
# Needs: the S4 image set's kernel (or a rebuild of husky-e1-modem-cpif plus
# the #187 stack) booted with overlays/modem-s2-lines.dtso (pcie_0, its PHY
# and the modem child on; /cpif and /cp-shmem stay disabled), cpif and
# shm_ipc NOT loaded, pcie-gs201-cp loaded with allow_hw=1 by this script.
# Same edges as S5e's E3 (cp_on = stock power_on_cp: pda-active 1, dump-noti
# 0, the off sequence, then pm-wrst, pwr-on, nreset, cp-wrst 10 ms apart).
#
# Run on the phone: nohup setsid sh /root/s6.sh [expected-uname-r] &
# Log: /root/s6.log. Exit 0 = ran to the end with everything off again.
#
# Never here: cpif, cbd, rfsd, firmware, umts_boot0, atu/id/bus, link_up 3,
# a second link_up, a reboot with any line high.
set -u
D=${S6_DEBUGFS:-/sys/kernel/debug/gs201-pcie-cp}
U=${S6_UFS:-/sys/kernel/debug/ufshcd/13200000.ufs/stats}
O=${S6_LOG:-/root/s6.log}
DT=${S6_DT:-/proc/device-tree}
ON_MAX=${S6_ON_MAX:-60}		# seconds the lines may stay high, hard cap
SETTLE=${S6_SETTLE:-0.2}	# cp_on to link_up, as cheetah M2.2 and stock
KREL=${1:-}
: > "$O"
log() { echo "$(date +%T) $*" >> "$O"; }
ctl() {
	if echo "$1" > "$D/ctl"; then r=0; else r=1; fi
	log "ctl $1 rc=$r"
	return $r
}
# sum of the levels of the lines whose names start with $1 (ap2cp / cp2ap)
lines() { awk -v p="$1" 'index($1, p) == 1 && $NF ~ /^[01]$/ {s += $NF} END {print s + 0}' "$D/status"; }
nerr() { dmesg | grep -c 'ufshcd_err_handler started'; }
ufsbad() { [ "$(grep -vc ': 0$' "$U")" != 0 ] || [ "$(nerr)" != "$N0" ]; }
snap() { log "$1 ap2cp=$(lines ap2cp) cp2ap=$(lines cp2ap) ufs=$(grep -vc ': 0$' "$U")"; }
POWERED=0
# safe off: link down, power off, then pda-active low only if the CP2AP
# lines are all 0. Nothing after this may reboot unless all 11 read 0.
safe_off() {
	[ "$POWERED" = 1 ] || return 0
	ctl link_down
	ctl cp_off
	sleep 2
	if [ "$(lines cp2ap)" = 0 ]; then
		ctl pda_off
	else
		log "CP2AP STILL HIGH: pda-active left high; DO NOT REBOOT; read status every 10 s"
	fi
	cat "$D/status" >> "$O"
	if [ "$(lines ap2cp)" = 0 ] && [ "$(lines cp2ap)" = 0 ]; then
		log "ALL 11 LINES 0"
		POWERED=0
	else
		log "LINES NOT ALL 0: DO NOT REBOOT"
	fi
}
refuse() { log "REFUSED: $*"; exit 2; }
trap 'log TRAP; safe_off; log ABORTED-BY-SIGNAL; exit 1' INT TERM HUP

# --- gates, all read-only ---
tr -d '\0' < "$DT/compatible" | grep -q 'google,zuma-husky' || refuse "not a husky"
[ -z "$KREL" ] || [ "$(uname -r)" = "$KREL" ] || refuse "kernel $(uname -r), expected $KREL"
for m in cpif shm_ipc; do
	grep -q "^$m " /proc/modules && refuse "$m is loaded (S6 uses the link driver's lines)"
done
pgrep -x cbd > /dev/null && refuse "cbd runs"
pgrep -x rfsd > /dev/null && refuse "rfsd runs"
pgrep -x ModemManager > /dev/null && refuse "ModemManager runs"
[ -e /root/THERMAL-PAUSE ] && refuse "THERMAL-PAUSE"
for z in /sys/class/thermal/thermal_zone*/temp; do
	[ "$(cat "$z")" -le 62000 ] || refuse "$z over 62 C"
done
[ "$(grep -vc ': 0$' "$U")" = 0 ] || refuse "UFS counters not 0 at start"
N0=$(nerr)
log "start $(uname -r) N0=$N0"

grep -q '^pcie_gs201_cp ' /proc/modules || modprobe pcie-gs201-cp allow_hw=1 ||
	refuse "modprobe pcie-gs201-cp failed"
[ "$(cat /sys/module/pcie_gs201_cp/parameters/allow_hw)" = Y ] || refuse "allow_hw is not Y"
[ -w "$D/ctl" ] || refuse "no $D/ctl"
cat "$D/status" >> "$O"
[ "$(lines ap2cp)" = 0 ] || refuse "an AP2CP line is high before cp_on"
[ "$(lines cp2ap)" = 0 ] || refuse "a CP2AP line is high before cp_on"

# --- S6: cp_on, settle, one link_up at Gen1 ---
POWERED=1
ctl cp_on || { safe_off; exit 1; }
T0=$(date +%s)
sleep "$SETTLE"
snap "after-cp_on"
ctl link_up
LINK=$?
cat "$D/status" >> "$O"
dmesg | tail -20 >> "$O"
log "LINK_UP_RC=$LINK"

# watch until ON_MAX, stop early on a UFS error
while [ $(( $(date +%s) - T0 )) -lt "$ON_MAX" ]; do
	snap "on"
	if ufsbad; then log "STOP: UFS"; break; fi
	sleep 1
done
safe_off
snap "end"
[ "$POWERED" = 0 ] || exit 1
log DONE
exit 0
