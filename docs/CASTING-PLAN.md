# Screen casting plan

Status: 2026-12-17. Plan only, nothing here is merged. Asked for in [#1373](https://github.com/derekross/omamobile/issues/1373) before any casting PR. Each fact below is marked **tested** (seen on the Pixel 8 Pro) or **untested**. Where the package goes is the maintainer's call and is still open.

## Goal

Show the phone's screen on a TV from the phone itself, the way Android's "Cast screen" does.

- **First: Chromecast** (Google Cast receivers, e.g. an Android TV box). It goes over the normal Wi-Fi network and needs no driver changes. This is what worked in #1373.
- **Later: Miracast** (Wi-Fi Direct / WFD, built into many TVs). It needs brcmfmac P2P on the 8 Pro, which needs kernel patches. It comes after Chromecast and doesn't block it.

Both use the same sender app, so the picker, firewall and heat work below is shared.

## The pieces

| Piece | What | State |
|---|---|---|
| Sender | GNOME Network Displays (GND) 0.99.0, built for aarch64 (AUR recipe + `arch=('aarch64')`, + `gst-libav` for AAC). Deps all come from the Arch Linux ARM repos (gst-plugins-bad, gst-rtsp-server, gst-plugin-pipewire, ...), 20 packages in total on a set-up phone. | Built, cast once (tested) |
| Encoder settings | GND has no encoder options: the Chromecast path is fixed at 1080p30 with x264 and no bitrate set. A small patch reads a profile (low / medium / high) from `~/.config/omamobile/cast.conf` on each cast. | Built and reviewed, not run on the phone (untested) |
| Settings row | Display > "Screen cast quality" (Low / Medium / High) in omamobile-settings writes `cast.conf`. | Built, installed on my phone, not used for a cast yet (untested) |
| Screen picker | xdg-desktop-portal-hyprland (xdph) calls `custom_picker_binary`. Omarchy's `hyprland-preview-share-picker` only shows "Select region" on the phone, and a tap selects nothing. Needs a phone picker that asks (see below). | Test picker without a prompt (tested), asking picker not written |
| Firewall | ufw is on. The Chromecast receiver pulls the stream over HTTP from the phone, on a random port. | Per-IP rule by hand (tested), automatic rule not written |
| Wi-Fi Direct (Miracast only) | brcmfmac P2P patches in linux-omamobile, wpa_supplicant with P2P + WFD (Arch's build has `CONFIG_P2P=y` and `CONFIG_WIFI_DISPLAY=y`), NetworkManager's wifi-p2p device. iwd is not used for this: GND goes through NetworkManager's Wi-Fi P2P support, and NetworkManager uses wpa_supplicant for that. | Discovery tested with the patches, no Miracast cast yet |

## How each of the maintainer's asks is met

### The picker asks on each request and names the app

- A new `omamobile-share-picker`, set as xdph's `custom_picker_binary`. It offers the whole screen only (no windows, no regions).
- On every call it shows a yes/no sheet: "<App name> wants to share your screen" with Share / Don't share. Share prints `[SELECTION]/screen:<output>`. Don't share, closing the sheet, or a timeout prints nothing and exits non-zero, so xdph cancels.
- The app's name: I don't know yet whether xdph 1.5.0 tells the picker which app is asking. Checking that in the xdph source is the first step of the picker PR (open question 1). If no name comes through, the sheet says "An app wants to share your screen" rather than guessing, and I'll say so in the PR.
- A yes is for that one request only. Omarchy's `xdph.conf` also sets `allow_token_by_default = true`, which lets an app reuse a grant without asking again. The phone config turns that off, so every request asks.
- The draft I had before (always answers the screen, no prompt) won't be sent.

### The firewall opens only while casting, only to the receiver

- A small root helper, `omamobile-cast-firewall open <receiver-ip>` / `close`, run by polkit for the logged-in user only. It adds one ufw rule: TCP from that receiver address to this phone, nothing else, and tags it with a comment so `close` removes exactly that rule.
- GND (our patch) calls `open` once it knows which receiver was picked, and `close` when the stream ends, fails or the app quits. A systemd unit also runs `close` at boot and at logout, so a crash or reboot doesn't leave the rule behind.
- No rule for the whole network, no rule between casts.
- Miracast needs more than one rule (RTSP 7236/tcp and DHCP 67/udp on the P2P group interface), so it gets the same open/close pair scoped to the group interface while the group is up. Exact ports get settled in the Miracast PR.
- Open: whether the HTTP port can be fixed instead of random (open question 3). The per-receiver rule works either way.

### The brcmfmac P2P patches go in their own linux-omamobile PR, and the 7 Pro stays as it is

- The patches in #1373 (fallback when the firmware sends no interface event for the P2P device; P2P scan request built with the same versioned scan layout as normal scans) go to linux-omamobile as one PR, with nothing else in it.
- The 7 Pro (BCM4389) uses the same driver. The PR will show:
  - which code paths the changes reach on BCM4389: the fallback only runs when the IF event never arrives, and the scan change only changes anything for firmware that reports a newer scan version;
  - a before/after run on a 7 Pro: Wi-Fi connects, scans, survives suspend and resume, and `dmesg` has no new brcmfmac errors;
  - if anything reaches BCM4389 that I can't test, it gets gated to BCM4398 and the PR says so.
- I don't have a 7 Pro, so the 7 Pro run needs someone who has one (open question 4).

## Migration for phones already set up

`xdph.conf` comes from Omarchy and is copied to `~/.config/hypr` at setup. A once-only step in `omamobile-setup-user`:

- replaces `custom_picker_binary = hyprland-preview-share-picker` with `omamobile-share-picker`, and sets `allow_token_by_default = false`;
- only touches a regular file that still has Omarchy's line. Someone's own picker or a symlink is left alone;
- tries again at the next login if the file is missing or the write fails;
- takes effect at the next login (xdph reads the file when it starts).

## Default encoder settings (heat)

The video is encoded in software (x264enc), and that's where the heat comes from. With GND's defaults (1080p30) the SoC went from 55 °C to a 58.9 °C average and 61 °C peak in about 50 s, and my 60 °C guard stopped the cast.

First guesses, to be measured, not settled numbers:

| Profile | Size | fps | Bitrate (x264, CBR) |
|---|---|---|---|
| Low (default) | 854x480 | 15 | 1000 kbit/s |
| Medium | 1280x720 | 24 | 2500 kbit/s |
| High | 1920x1080 | 30 | 4000 kbit/s |

On the Miracast path the TV picks the resolution, so the profile only caps the bitrate there (less heat relief).

## Order of PRs

1. **Phone share picker that asks**, plus the `xdph.conf` migration (omamobile-shell). Useful on its own for any screen sharing app.
2. **Cast firewall helper** (open/close per receiver, cleanup at boot and logout).
3. **GND package** with the profile patch and the firewall calls, wherever the maintainer wants it.
4. **Settings row** for cast quality.
5. **brcmfmac P2P** in linux-omamobile, its own PR with the 7 Pro check.
6. **Miracast**: firewall rules for the P2P group and a full cast test. Only after 5 is merged.

1-4 give Chromecast casting. 5-6 can wait.

## Test plan

On the 8 Pro, for each PR:

- **Picker:** a cast asks, with the app's name; Don't share, closing the sheet and the timeout all cancel; a second cast asks again; a phone set up before the change gets the new line after one login, and a custom picker is left alone.
- **Firewall:** `ufw status numbered` before, during and after a cast. During: one rule, only from the receiver. After a normal stop, a killed GND and a reboot: no cast rule left.
- **Heat:** one cast per profile to the Android TV box, with the same guard as before (stop on 60 °C three readings in a row, or 65 °C once), screen brightness fixed, starting at or under 55 °C. Record average and peak, and whether the picture is watchable.
- **Audio:** check whether sound reaches the TV (GND logged a PulseAudio sink error in the first test).
- **Miracast (after the kernel PR):** P2P find, connect to a Miracast TV, cast with the Low profile, disconnect; the P2P group and its firewall rules are gone afterwards.

On the 7 Pro, for the kernel PR: stock kernel vs the patched one, Wi-Fi connect, scan, suspend/resume, `dmesg | grep brcmf` compared. Done by a 7 Pro owner.

## Verified on the 8 Pro so far

- **Tested:** GND 0.99.0 aarch64 build installs (20 packages) and finds the Android TV box over normal Wi-Fi.
- **Tested:** a cast to that box over Chromecast showed the phone screen on the TV for under a minute, stock Wi-Fi driver. It buffered a couple of times.
- **Tested:** the receiver's HTTP pulls are dropped by ufw without a rule; a TCP rule for the box's address only fixed it (removed afterwards).
- **Tested:** Omarchy's picker doesn't work on the phone; a picker that prints the screen selection gets GND straight to the receiver list.
- **Tested:** heat at GND defaults (numbers above).
- **Tested:** with the two brcmfmac patches loaded, the P2P device gets created and P2P discovery finds nearby TVs (before the scan patch, the firmware rejected every P2P scan with BCME_VERSION).
- **Untested:** whether those TVs take a Miracast stream; no Miracast cast done.
- **Untested:** P2P group (GO/client) creation, and running the station link and a P2P group at the same time.
- **Untested:** the encoder profile patch and the Settings row in an actual cast; the heat at Low.
- **Untested:** audio.
- **Untested:** an asking picker, the firewall helper and the migration (not written yet).
- **Untested:** anything on the 7 Pro.

## Open questions

1. Does xdph 1.5.0 pass the requesting app's ID to `custom_picker_binary`, and does GND send one? If not, where can the sheet get the name from?
2. Where the GND package goes (our repo or elsewhere). The maintainer's call.
3. Can GND's Chromecast HTTP server use a fixed port? Not needed for the per-receiver rule, but it would make the rule narrower.
4. Who can run the 7 Pro check on the kernel PR?
5. Is Low cool enough to cast for minutes, not seconds? Unknown until measured.
6. Do the P2P patches also need the fork-only BCM4398 commits to apply upstream? For linux-omamobile they apply as is; upstream is a separate question.
