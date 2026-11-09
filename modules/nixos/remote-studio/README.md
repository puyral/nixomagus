# remote-studio

A **fancy remote desktop** for `amdra`, replacing the old `remote-darktable`
module (headless sway + wayvnc, which looked terrible over TigerVNC and had no
audio).

The stream host is [Sunshine](https://github.com/LizardByte/Sunshine) and the
expected client is Moonlight — that combination gives GPU-encoded HEVC/AV1
(Moonlight on macOS: use HEVC; AV1 only decodes on M3+), explicit bitrate
control and audio, which VNC could not.

## Why it is built this way (read before changing anything)

The previous attempt ran sunshine/moonshine *next to* GDM and input never
worked. That failure is structural, not a bug:

- sunshine injects input through **uinput**, i.e. kernel-level virtual devices
  in `/dev/input`;
- logind assigns those devices to **seat0**, and the session that owns seat0
  grabs them (GDM's mutter grabs keyboards);
- a headless compositor started over SSH, or anything run "inside"/next to the
  greeter, therefore never sees the injected input.

So the only reliable way to make sunshine input work is for **our compositor
to own the seat**. That is what this module does: it stops GDM, starts mango
as a real logind session on seat0, and gives the remote session a headless
output to live on. wayvnc could get away with not owning the seat because it
injects input via Wayland virtual-keyboard/pointer protocols — sunshine cannot.

## Architecture

Two halves, both gated by `extra.remoteStudio.enable`:

- **NixOS side** (this directory): `systemd.services.remote-studio`,
  `services.sunshine`, the `remote-studio` client script, udev/firewall bits.
- **home-manager side** (`modules/home-manager/remote-studio/`): generates
  `~/.config/mango/remote-config.conf` (sources the *normal* mango config,
  i.e. waybar/keybinds/wallpaper all carry over) and
  `~/.config/mango/remote-session.sh` (blanks physical outputs, starts
  sunshine + pipewire as user services).

Session lifecycle:

1. User SSHes into the machine and runs `remote-studio` (= start). The sudo
   password prompt is the PAM gate.
2. `remote-studio.service` (`Conflicts=display-manager.service`) stops GDM,
   then starts `mango -c ~/.config/mango/remote-config.conf` as
   `${user}` with `PAMName=login` on `/dev/tty7` → a proper logind session on
   seat0. `ExecStartPost` runs `chvt 7` so the session becomes *active*
   (logind only grants DRM master + input devices to the active session).
3. Mango's built-in secondary headless backend provides `HEADLESS-1`
   (unconditional in mango's source: `src/mango.c`, `wlr_headless_backend_create`).
   The remote config gives it a `monitorrule` (resolution/scale/position 0,0).
4. `remote-session.sh` (via `exec-once`, inside the session) turns every
   non-`HEADLESS` output off with `wlr-randr` (physical monitors go dark) and
   starts `pipewire`, `wireplumber` and `sunshine` as user services.
5. Mango runs with the user's normal config (sourced), so waybar, wallpaper,
   keybinds etc. are identical to a local session.
6. Moonlight connects to sunshine (`capture = wlr`, i.e. wlr-screencopy of
   `HEADLESS-1`). Input arrives via uinput → kernel → libinput → mango.
7. Ending the session is **explicit**: exit mango (`mmsg`-bound exit keybind,
   `systemctl --user stop ...`? no — `sudo systemctl stop remote-studio`) or
   `remote-studio stop`. `ExecStopPost` runs `chvt 1` and restarts
   `display-manager.service`, so the greeter comes back on tty1.
   A moonlight disconnect does NOT end the session — it is a desktop, not a
   game stream; decide when to leave.

Note on why physical outputs are disabled at runtime instead of via
`monitorrule=...,disable:1`: mango applies the **first** matching rule
(`src/mango.c`: "只应用第一个匹配规则" / only the first matching rule applies),
so disable rules appended after `source` would never win over the monitor
rules already present in the main config. Runtime `wlr-randr --off` is
name-agnostic and also covers monitors plugged in later.

## One-time setup

Pair Moonlight once while on a trusted network:

```sh
sunshine --creds <user> <password>   # web UI credentials, stored in sunshine_state.json
# then pair Moonlight using sunshine's web UI: https://<host>:47990
# (PIN confirmation happens in the web UI)
```

Note: because `services.sunshine.settings` is set (capture/output_name), the
web UI's *settings* page is read-only; credentials and app list still work.

## Debugging (for an agent on amdra)

- Unit / compositor logs: `journalctl -u remote-studio -e`
- sunshine: `journalctl --user -u sunshine -e` (as simon)
- Session state: `loginctl list-sessions`, `loginctl show-session <id> -p State -p Active -p Type` —
  the remote session must show `Type=tty`-ish logind session on `seat0`,
  `Active=yes` (if not: `chvt` didn't run or the VT was busy).
- Outputs: `wlr-randr` (needs `WAYLAND_DISPLAY` — run inside the session,
  e.g. via ssh into the session or `machinectl`; or use
  `MANGO_INSTANCE_SIGNATURE` + `mmsg get all-monitors`).
- DRM master errors in mango ("failed to become DRM master" etc.) mean the
  session is not active on the seat → check `chvt`, check GDM actually
  stopped (`systemctl status display-manager`).
- If input from moonlight does nothing: check the uinput device exists
  (`ls /dev/uinput`, `uinput` module loaded — `hardware.uinput.enable` comes
  from the sunshine module), check group membership
  (`id simon` — should include `input`), and that *our* mango is the active
  session on seat0.
- If quality is bad: `sunshine` logs the negotiated encoder/codec; verify it
  picked VAAPI (AMD/VCN) and that the client requested HEVC. Bitrate is set
  client-side in Moonlight.
- If audio is missing: `systemctl --user status pipewire wireplumber` inside
  the session.

## Known trade-offs

- While a remote session runs, **GDM is stopped** and anything that was on the
  console (a locked GNOME session with unsaved work) is killed. Accepted:
  this machine is in a private flat and idles at the greeter.
- Physical input (keyboard/mouse at the machine) also drives the remote
  session — it is the active session on seat0. Same reasoning as above.
- Sunshine's KMS capture cannot see `HEADLESS-1` (no DRM connector), hence
  `capture = wlr` (wlr-screencopy). On a headless output that is fine; if
  quality/latency ever needs revisiting, this is the knob.
- The session resolution/scale is fixed per rebuild
  (`extra.remoteStudio.monitor.*` on the home-manager side).

## Options

NixOS side (`extra.remoteStudio`):

| option | default | description |
| --- | --- | --- |
| `enable` | `false` | enable the whole feature |
| `user` | `"simon"` | user owning the session |
| `vt` | `7` | VT taken over by the session (GDM: tty1, autovt gettys: tty2-6) |

home-manager side (`extra.remoteStudio`, in `users/simon/amdra`):

| option | default | description |
| --- | --- | --- |
| `enable` | `false` | generates remote mango config + session script |
| `monitor.width/height` | `2560`/`1600` | HEADLESS-1 resolution |
| `monitor.refresh` | `60` | HEADLESS-1 refresh rate |
| `monitor.scale` | `2` | HEADLESS-1 scale (retina-ish) |
| `autostart` | `[]` | extra commands run inside the session (e.g. `darktable &`) |
