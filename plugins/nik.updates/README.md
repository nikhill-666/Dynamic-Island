# Available Updates

An Omarchy panel that answers one question: **what would an upgrade install?**
It never upgrades, installs, or writes to the pacman database.

`SUPER + U` opens it; `Esc` closes it; `R` checks again.

**Update all** runs the standard Omarchy update (`omarchy-update -y`) without a
terminal: the panel starts it detached, sudo asks for the fingerprint through
PAM or, with no usable fingerprint, the panel grows a themed password field. In
both cases progress plus the result are written to
`~/.local/state/nik.updates/update.log`. Authorization and the update share one
PTY (sudo timestamps are per terminal), so **In progress** appears the moment
the print or password is accepted — a notification confirms it too — and a
failed authorization reports **Fingerprint not accepted** or **Password not
accepted** instead of sitting on the waiting message. The update is detached
from the shell and keeps going if the shell restarts halfway through it.
The panel shows **Started · waiting for fingerprint** (or **password**),
**In progress**, **Completed** or **Error** with an indeterminate progress line
and the finish time; the state is persisted in
`~/.local/state/nik.updates/status.json`, so it survives the shell restart the
update performs. In fingerprint mode the runner forces sudo's askpass path with
a refusing helper, so a missed print aborts safely instead of falling back to an
invisible password prompt. It is the full update — repos, AUR, migrations and
snapshots.

## Authorization

`bin/auth-mode` picks the shape before anything runs. Fingerprint needs all
three: `omarchy-hw-fingerprint` finds a reader, the sudo PAM stack includes
`pam_fprintd.so`, and `fprintd-list` shows an enrolled print. Anything less
falls back to the password path.

The password path keeps the same no-terminal feel. sudo runs
`bin/askpass-gui`, which publishes a token in
`~/.local/state/nik.updates/askpass.request` and waits on a private FIFO named
after it. The panel polls that token while the update is starting, shows a
password field with the shell's focus styling, and writes the answer to the
FIFO through `bin/askpass-answer`. The password is never an argument, never in
the environment, and never touches disk; closing or cancelling the panel closes
the FIFO so sudo aborts before anything is changed. A wrong password brings the
field back once sudo asks again.

While authorization is still pending, Esc cancels the run: `bin/cancel-update`
walks the runner's process tree (util-linux's `script` puts the PTY in its own
session) and writes `Authorization cancelled`. Once authorization lands,
`update-session` writes an `fingerprint-ok` marker; from then on Esc only closes
the panel and the update proceeds.

In fingerprint mode the runner relies on sudo's PAM stack asking for the
fingerprint. If that setup is lost, auth-mode reports `password` and the panel
prompts instead. To restore fingerprint authentication, run
`omarchy-setup-security-fingerprint`, or put these two lines above
`auth include system-auth`:

    auth      [success=1 default=ignore] pam_exec.so quiet /usr/bin/omarchy-hw-laptop-closed
    auth      sufficient pam_fprintd.so

Sources:

- `checkupdates` — Arch repository packages, using its temporary sync database
- `yay -Qua` — AUR packages

The check runs on open (results are reused for 60 seconds) and the panel shows
the repository and AUR groups with old → new versions. A failed source is
reported without hiding the results from the other one.
