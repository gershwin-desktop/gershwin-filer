# AGENTS.md

Filer, the file manager of the Gershwin desktop: GNUstep Objective-C, no
configure step.  Source `/System/Library/Makefiles/GNUstep.sh`, then `gmake
-j4`.  See `README.md` for the layout and how to run the tests.

## License

- Everything is BSD-2-Clause.  Never copy or adapt code under the GPL or the
  LGPL, and do not read the sources of GWorkspace or of the earlier Workspace
  application to write code here.  The one exception is `SSHFS/patches`,
  changes to sshfs under its GPL.
- New files start with `SPDX-License-Identifier: BSD-2-Clause` and a copyright
  line.  `sh Tools/license-guard.sh` checks this, and CI runs it.

## Code

- The build is plain GNUmakefiles.  No autoconf, no `configure`, no generated
  makefiles or headers; what is optional on a system is found at make time, with
  `pkg-config` or by looking for the file (`X11.make`, `Jpeg.make`).
- Zero warnings.  Builds on Linux, FreeBSD, OpenBSD, NetBSD and Windows.
- Write Unix calls with UTF-8 paths, on Windows too: `CoreServices/Windows/GWPosix.h`,
  included before every source there, provides them.  A call it lacks goes there, not
  behind an `#if` at the caller.
- No libdispatch, no GLib, no GTK.  D-Bus only through minibus and only where
  other programs require it.
- Only `Platform/GWWindowServer.m` includes X11 headers.
- Nothing that can block (disk, network, a dead mount) runs on the main thread.
- `git clang-format` on the lines you change; braces around every body;
  comments say why, not what.
- Wrap every string a user reads as `Localization/GWLocalization.h` describes
  and run `gmake update-strings`.
- Installs go to the SYSTEM domain only, never to `/Local`.

## Tests

- Write the failing test first (ObjectTesting, in the suite that mirrors the
  source folder).  `Tests/*/GNUmakefile` is generated; wire a test up in the
  suite's `GNUmakefile.preamble`.
- Behavior a user can see belongs in `Tests/Contract`, against a rule in
  `Documentation/specs`.
- A new contract test counts as 20 seconds until `Tests/contract-timings.txt`
  knows it.

## Names kept from the earlier application

The defaults domain `org.gnustep.Workspace`, the Distributed Objects name
`Workspace`, the test protocol `WorkspaceTestProtocol`, the service message
`openInWorkspace` and the extension protocol `GWorkspaceExtension` are
interfaces: other programs and the users' settings depend on them.
