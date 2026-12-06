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
to be the active session on the seat**. That is what this module does: it
starts mango as a real logind session on seat0 on its own VT and switches to
it — exactly like fast user switching, GDM keeps running in the background —
and gives the remote session a headless output to live on. wayvnc could get away with not owning the seat because it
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

1. The client runs `remote-studio start` over SSH (the mac does it via
   `client/amdra-studio`). A polkit rule lets `${user}` start/stop the unit
   without a password (`passwordless`), so the SSH key is the gate.
2. `remote-studio.service` records the VT currently in front (GDM's greeter,
   or a locked local session), then starts
   `mango -c ~/.config/mango/remote-config.conf` as `${user}` with
   `PAMName=login` on `/dev/tty7` → a proper logind session on seat0.
   `ExecStartPost` runs `chvt 7` so the session becomes *active* (logind only
   grants DRM master + input devices to the active session). GDM and any
   local session stay alive, just inactive.
3. Mango always creates a secondary headless *backend*, but no output on it:
   `remote-session.sh` (via `exec-once`, inside the session) creates
   `HEADLESS-1` with `mmsg dispatch create_virtual_output`. The remote config
   gives it a `monitorrule` (resolution/scale/position 0,0).
4. `remote-session.sh` then turns every
   non-`HEADLESS` output off with `wlr-randr` (physical monitors go dark),
   exports `WAYLAND_DISPLAY` to the user manager and starts `pipewire`,
   `wireplumber` and `sunshine` as user services.
5. Mango runs with the user's normal config (sourced), so waybar, wallpaper,
   keybinds etc. are identical to a local session.
6. Moonlight starts the `Desktop` app; its prep command resizes `HEADLESS-1`
   to the client's resolution/fps (`SUNSHINE_CLIENT_*`). Sunshine captures it
   with `capture = wlr` (wlr-screencopy) and encodes with VAAPI (`encoder =
   vaapi`: no silent software fallback). Input arrives via uinput → kernel →
   libinput → mango.
7. Ending the session is **explicit**: `remote-studio stop` (the mac script
   does it when Moonlight exits) or exiting mango. `ExecStopPost` switches
   back to the recorded VT and stops sunshine. A bare moonlight disconnect
   does NOT end the session.

Note on why physical outputs are disabled at runtime instead of via
`monitorrule=...,disable:1`: mango applies the **first** matching rule
(`src/mango.c`: "只应用第一个匹配规则" / only the first matching rule applies),
so disable rules appended after `source` would never win over the monitor
rules already present in the main config. Runtime `wlr-randr --off` is
name-agnostic and also covers monitors plugged in later.

## One-time setup

1. On the host, set sunshine's web UI credentials (as `${user}`):
   ```sh
   sunshine --creds <user> <password>
   ```
2. Start a session once (`remote-studio start`), open
   `https://<host>:47990` and log in.
3. In Moonlight on the mac, add the host (tailscale name) and pair: Moonlight
   shows a PIN, enter it in the web UI's *PIN* page.
4. In Moonlight's settings: video codec HEVC (AV1 decode needs M3+), and
   pick resolution/fps/bitrate — `HEADLESS-1` follows them.
5. Copy `client/amdra-studio` to the mac's `PATH`, check `ssh amdra` works
   with a key.

Then `amdra-studio` does start → stream → stop.

Note: because `services.sunshine.settings`/`applications` are set, the web
UI's settings and apps pages are read-only; credentials and pairing still
work.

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
  session is not active on the seat → check `chvt` / `fgconsole`.
- sunshine logs an empty `Wayland monitor list` / "Unable to initialize
  capture method": `HEADLESS-1` was not created — check `wlr-randr` inside
  the session and the `remote-session` lines in `journalctl -u remote-studio`.
  Encoder probes then all fail too (the `CAP_SYS_ADMIN` lines are harmless:
  only KMS capture needs it).
- Web UI "CSRF Protection Error": the origin you opened it from is not in
  `webUiHosts`.
- If input from moonlight does nothing: check the uinput device exists
  (`ls /dev/uinput`, `uinput` module loaded — `hardware.uinput.enable` comes
  from the sunshine module), check group membership
  (`id simon` — should include `input`), and that *our* mango is the active
  session on seat0.
- If quality is bad: `sunshine` logs the negotiated encoder/codec; verify
  the client requested HEVC. Bitrate is set client-side in Moonlight. If the
  stream does not start at all, check the log for VAAPI init errors
  (`encoder = vaapi` is forced).
- amdra has two AMD GPUs (Ryzen iGPU + RX 9070 XT, `renderD128`/`renderD129`).
  sunshine's VAAPI uses `renderD128` unless `adapter_name` is set; check
  which one it is with
  `nix shell nixpkgs#libva-utils -c vainfo --display drm --device /dev/dri/renderD128`.
- If audio is missing: `systemctl --user status pipewire wireplumber` inside
  the session.

## Known trade-offs

- While a remote session runs it is the active session on the seat: the
  physical keyboard/mouse also drive it, and it has no lock screen. Accepted:
  this machine is in a private flat.
- Physical monitors are switched off by the session itself (not by GDM's
  blanking) and come back with the greeter / previous session on stop.
- sunshine and the session share the user's systemd manager with any local
  session of the same user; `WAYLAND_DISPLAY` there points at the remote
  session while it runs.
- Sunshine's KMS capture cannot see `HEADLESS-1` (no DRM connector), hence
  `capture = wlr` (wlr-screencopy). If latency ever needs revisiting, a
  forced-on connector with a custom EDID (`drm.edid_firmware=` +
  `video=<conn>:e`) would allow KMS capture instead.
- Color: the stream is 4:2:0 (AMD VCN has no 4:4:4 encode).

## Options

NixOS side (`extra.remoteStudio`):

| option | default | description |
| --- | --- | --- |
| `enable` | `false` | enable the whole feature |
| `user` | `"simon"` | user owning the session |
| `webUiHosts` | `[ hostName ]` | hosts the web UI may be opened as (`https://<host>:47990`, CSRF) |
| `passwordless` | `true` | polkit: `user` may start/stop the unit without a password |
| `vt` | `7` | VT taken over by the session (GDM: tty1, autovt gettys: tty2-6) |

home-manager side (`extra.remoteStudio`, in `users/simon/amdra`):

| option | default | description |
| --- | --- | --- |
| `enable` | `false` | generates remote mango config + session script |
| `monitor.width/height` | `2560`/`1600` | HEADLESS-1 resolution |
| `monitor.refresh` | `60` | HEADLESS-1 refresh rate |
| `monitor.scale` | `2` | HEADLESS-1 scale (fractional ok); runtime: `wlr-randr --output HEADLESS-1 --scale <s>` |
| `autostart` | `[]` | extra commands run inside the session (e.g. `darktable &`) |
