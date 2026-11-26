# Ouchly

Your MacBook reacts out loud. Open the lid — it meows. Close it — it complains.
Move the lid slowly and it creaks. Slap the case and it yells. Plug in the
charger and it purrs.

Built for fun on an M2 MacBook Air. Free, open source, works offline, no
accounts, no telemetry, no network calls at all.

![demo](docs/ouchly-demo.gif)

## What it can do

| Event | What triggers it |
|---|---|
| Lid opened / closed | The hidden lid-angle sensor most MacBooks have had since 2019 |
| Lid moving | Same sensor — volume follows how fast you move the lid |
| Light / hard slap | The accelerometer inside Apple Silicon |
| Charger in / out | Power source changes |
| Pet Mode | Nothing — your Mac makes a small sound on its own now and then |

**Purring you can feel.** Turn on *Settings → Trackpad* and the trackpad
vibrates while the lid moves — 25 pulses per second, the rate of a real cat's
purr. Rest a finger on it and the Mac purrs back.

Four sound packs (cat, meme, creaky door, spicy), or **record your own voice**
right in the app and assign it to any event. Per-event volume, sensitivity for
slaps, quiet hours, mute on headphones, light/dark theme, menu bar toggle, and
export/import of your whole setup as one file.

## Requirements

- Apple Silicon Mac (M1 or newer)
- macOS 13 or newer
- Xcode installed (to build)

The lid-angle sensor is a lottery across models: present in most MacBooks since
2019, but not always readable by third-party apps. If yours isn't, Ouchly says
so in Settings → Diagnostics and everything else keeps working.

## Build and run

```bash
git clone https://github.com/VProjectslab/ouchly.git
cd ouchly
bash build.sh run
```

That's it — no dependencies, no package manager, nothing downloaded.

## Slaps need one extra step (and here's exactly what it does)

On Apple Silicon the accelerometer is only visible to root, so slap detection
needs a small privileged helper. The easy way: switch slaps on, and the Events
tab shows **Enable slaps…** — press it and macOS asks for your password once.
That button runs exactly the same script as the command below, which you can
also run yourself. **Read this before running either:**

```bash
bash install_slaps.sh
```

It does three things, and nothing else:

1. Copies a small helper binary to `/Library/PrivilegedHelperTools/ouchly-sensord`
   (system-owned folder, so it can't be tampered with by other apps).
2. Adds one line to `/etc/sudoers.d/ouchly` allowing **only that one file** to
   run without a password, pinned to its SHA-256 hash and with arguments
   forbidden. A modified binary will not run.
3. Prints proof: file ownership and what exactly your user is now allowed to do.

Verified on a real Mac, not just claimed: replacing the helper binary with a
different file and running it produces **sudo: a password is required** — macOS
checks the SHA-256 before executing. Try it yourself:

```bash
sudo -l | grep ouchly                                    # rule shows sha256:
sudo cp /bin/echo /Library/PrivilegedHelperTools/ouchly-sensord
sudo -n /Library/PrivilegedHelperTools/ouchly-sensord    # denied
```
(put the real binary back afterwards with `bash install_slaps.sh`)

The helper only runs while slap detection is actually switched on. Turn both
slap events off in the Events tab, or flip the master switch, and it shuts down
and hands the sensors back — you can watch it happen with
`pgrep -fl ouchly-sensord`. It has no network access, reads no files apart from
its own sensor snapshot, and exits when Ouchly exits.

**Two things worth knowing:**

The rule is pinned to the exact binary sitting in `dist/` at install time, and
that folder is writable by your account. So install right after building, on a
machine you trust — the same caveat applies to every project that grants a
helper passwordless root.

Rebuilt the app? Slaps keep working: Ouchly runs the installed copy in
`/Library/PrivilegedHelperTools`, not the one inside the app. If the helper's
own code changed, reinstall it (the button or `bash install_slaps.sh`) to pick
up the new version.

**To remove it:** Settings → Diagnostics → **Remove slap helper…**, or

```bash
bash uninstall_slaps.sh
```

Everything except slaps works without this step.

## Where your data lives

- `~/Library/Application Support/Ouchly/settings.json` — your settings
- `~/Library/Application Support/Ouchly/Custom/` — sounds you recorded or imported

Nothing leaves your Mac. To delete everything:

```bash
rm -rf ~/Library/Application\ Support/Ouchly
```

## Microphone

Ouchly asks for microphone access **only** when you press Record to make your
own sound. Recording is capped at 10 seconds, files stay in the folder above,
and nothing is uploaded anywhere.

## Sounds and licensing

The code is MIT (see `LICENSE`). **The sounds are not** — each file's origin and
license is tracked in [SOURCES.md](SOURCES.md). Most are CC0 or Public Domain
from Wikimedia Commons and Freesound.

The **spicy** pack is NSFW and ships under different terms — see SOURCES.md.

## Known limits

- Slap detection can't tell a light tap from the first keystroke after a pause —
  they're physically identical to the sensor. That's why light taps are silent
  by default.
- Sensors are read through undocumented Apple interfaces. A macOS update could
  break them.
- The app is signed ad-hoc, not notarized — that costs $99/year and this is a
  toy. macOS will refuse to open it on first launch: right-click the app icon
  and choose **Open**, then confirm. After that it launches normally. If macOS
  still blocks it, allow it once in System Settings → Privacy & Security.

## The cat

The Pet tab shows a pixel cat you can stroke with the trackpad. Its sprites are
**not in this repository** — the artist's licence forbids redistributing the
files, even modified.

Grab them yourself (name your price, zero is fine):
[Elthen's 2D Pixel Art Cat Sprites](https://elthen.itch.io/2d-pixel-art-cat-sprites),
then save the sheet as `Resources/Sprites/cat.png` and build again.

Without it everything still works — the Pet tab just shows a paw symbol instead
of the cat.
