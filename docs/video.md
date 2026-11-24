# Hardware video (the MFC), opt-in

The Pixel 7 (panther) and the Pixel 8 Pro (husky) have a Samsung MFC, the
block that decodes and encodes video so the CPU doesn't have to. The kernel
describes it (linux-omamobile [#250](https://github.com/derekross/linux-omamobile/pull/250)
for panther, [#289](https://github.com/derekross/linux-omamobile/pull/289)
for husky) but leaves it **off**. This page is for an owner who wants to turn
it on anyway.

## Why it's off

The MFC's System MMU and the S2MPU in front of it aren't described in the
kernel yet, so they stay as the bootloader leaves them. Google's closed
firmware, parsing whatever video an app hands it, can then reach all memory
below 4 GiB, the kernel's included. Only play video you trust with it on:
no browser, no files from strangers. Describing the System MMU and S2MPU
(`iommus`) is what would turn it on by default.

## What works

| | panther (MFC v15) | husky (MFC v16.6) |
| --- | --- | --- |
| Decode | H.264, HEVC, VP8, VP9 | H.264, HEVC, VP9 1080p, bit-exact against software; VP8 not tried |
| Encode | H.264, HEVC, VP8 | H.264 720p (43.4 dB PSNR); HEVC/VP8 not tried |
| 4K | not written down | no: ENOMEM in the 256 MiB pool |
| Several at once | not written down | four 1080p decodes: two got ENOMEM |

husky results are from one phone on 2026-11-22/23 with a test overlay
carrying the same pool, not yet with `overlays/mfc.dtso` as it is
([husky notes](../device/husky/NOTES.md)). On that phone 60 s of 1080p30
H.264 took 1.5 s of FFmpeg CPU time on the MFC against 53.3 s in software.

Not tested on husky: the module loading by itself at boot, suspend and
resume with it loaded, power in mA. husky also needs `pd_ignore_unused` on
its command line (it has it today): the MFC's power domain and clocks
aren't described, so it runs on what the bootloader leaves on.

## Turning it on

You need a build host with this repo (the [install guide](INSTALL.md)) and
your phone's own factory image.

1. Stage the firmware from your factory image. Omamobile can't ship it.

   ```
   tools/extract-vendor-firmware -d husky -o out/vendor-firmware <factory-image.zip>   # or -d panther
   tar -C out/vendor-firmware -cf - usr | tools/phone-ssh 'tar -C / -xf -'
   ```

   The MFC's file is `usr/lib/firmware/updates/s5p-mfc-v16.fw` (panther:
   `s5p-mfc-v15.fw`). The second line installs it with the rest of the
   staged firmware, as the tool's own help says.

2. Add `mfc` to `DTB_OVERLAYS` in `device/<codename>/device.conf` on the
   build host (a local change, don't commit it), then build and write the
   images as usual (`bin/omamobile images`, then `bin/omamobile push`). The
   images step prints `DTB overlays: mfc`.

3. After the restart, load the driver (it isn't loaded at boot yet on husky):

   ```
   sudo modprobe s5p_mfc
   ls /dev/video*
   ```

**Phone-side kernel updates drop it.** `omamobile-boot-update` builds the
images from the installed `device.conf`, which doesn't list `mfc`. If your
phone has `AUTO_WRITE=yes` in `/etc/omamobile/boot-update.conf`, the next
kernel update writes images without the overlay. Repeat step 2 afterwards.

**Turning it off:** remove `mfc` from `DTB_OVERLAYS`, build and push again.

## Using it

The driver is a stateful V4L2 memory-to-memory decoder, so apps reach it
through V4L2 M2M:

- FFmpeg: `ffmpeg -c:v h264_v4l2m2m -i clip.mp4 ...` (also `hevc_v4l2m2m`,
  `vp9_v4l2m2m`; encode with `-c:v h264_v4l2m2m`).
- mpv: `mpv --hwdec=v4l2m2m-copy clip.mp4`.
- GStreamer: `v4l2h264dec`.

Keep an eye on the heat: the tests above stopped at 60 C.
