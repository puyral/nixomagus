# remote-login

GNOME Remote Login on a GDM machine: an RDP client connects, gets a GDM login
screen, and logs into a **headless** GNOME session. The physical seat is not
touched — the greeter on the monitor keeps blanking as usual, and another
user's local session keeps running.

Compared to `remote-studio` (sunshine/moonlight): no seat takeover, no GDM
juggling, input goes through mutter's remote desktop API instead of uinput.
The price is RDP instead of Moonlight, and a GNOME session instead of mango.
The two modules are mutually exclusive (remote-studio stops GDM).

## How it works

1. `gnome-remote-desktop.service` (system daemon, user
   `gnome-remote-desktop`) listens on 3389.
2. The client authenticates with the **system RDP credentials** (a shared
   gate, not a unix account).
3. The daemon asks GDM for a remote display; GDM spawns a headless greeter and
   the client is redirected to the `gnome-remote-desktop-handover` user
   service running in it.
4. Logging in at that greeter starts a headless GNOME session for the user;
   the client is redirected once more to the handover daemon of that session.

Disconnecting leaves the session running; reconnecting resumes it.

## One-time setup (on the host)

The TLS key/cert is generated automatically (self-signed, in
`/var/lib/gnome-remote-desktop/`). The system credentials are not managed by
nix:

```sh
sudo grdctl --system rdp set-credentials   # prompts for username + password
sudo grdctl --system status --show-credentials
```

Do not use `grdctl --system rdp enable/disable`: they try to `systemctl
enable` the unit, which fails on NixOS; `enabled` is set declaratively in
`/etc/gnome-remote-desktop/grd.conf`.

The credentials are stored in
`/var/lib/gnome-remote-desktop/.local/share/gnome-remote-desktop/credentials.ini`
(no TPM is used: the service user cannot open `/dev/tpmrm0`).

## Client (macOS)

Microsoft *Windows App*: add a PC with the host name (tailscale), enter the
system credentials, accept the certificate, then log in at the GDM screen.
In the PC settings, enable *Optimize for Retina displays* and *Update the
session resolution on resize*.

## Debugging

- `journalctl -u gnome-remote-desktop -e` (system daemon)
- `grdctl --system status` — RDP enabled, port, cert/key paths
- in the remote session: `journalctl --user -u gnome-remote-desktop-handover -e`
- `loginctl list-sessions` — remote sessions have no seat
- encoder: the handover daemon logs whether it uses VAAPI/Vulkan or falls
  back to software encoding

## Known limitations

- Remote login does not attach to a session the user already has running
  locally; logging in remotely as the same user may terminate the local
  session (gnome-remote-desktop#350). Log out locally first.
- Only sessions that can run headless (GNOME) are offered at the remote
  greeter — not mango/sway.

## Options (`extra.remoteLogin`)

| option | default | description |
| --- | --- | --- |
| `enable` | `false` | enable remote login |
| `port` | `3389` | RDP port |
| `openFirewall` | `false` | open `port` everywhere (trusted interfaces such as tailscale0 already reach it) |
