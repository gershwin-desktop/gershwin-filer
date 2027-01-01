# Filer

The file manager of the [Gershwin](https://github.com/gershwin-desktop)
desktop: the desktop with its icons, the Dock, and folder windows in icon,
list, column and Item Flow view, with searches, previews, network places and
file operations that can be undone.

Filer succeeds the earlier Workspace application.  It was written anew and is
under the BSD 2-Clause License.

## Building

Filer needs an installed Gershwin system (GNUstep with Gershwin's patches), as
[gershwin-developer](https://github.com/gershwin-desktop/gershwin-developer)
builds it.  There is no configure step.

```sh
. /System/Library/Makefiles/GNUstep.sh
gmake -j4
sudo -E gmake install
```

On Linux `make` is GNU make.  Everything installs into the SYSTEM domain
(`/System`), the application as `/System/Applications/Filer.app`.  The Item
Flow view is built in when the ItemFlow framework of gershwin-components is
installed.

sshfs, which Filer mounts SFTP servers with, is a git submodule that the build
clones and installs along with Filer.  It needs the development files of
libfuse 3, git and patch.  It is patched (`SSHFS/patches`) to do without
GLib.  It is left out on OpenBSD, NetBSD, NextBSD and Windows,
which have no libfuse 3.  sshfs is under its own license (`SSHFS/sshfs/COPYING`).

archivemount (archivemount-ng), which Filer mounts archives with, comes the
same way and also needs the development files of libarchive.

## Making it the desktop's file manager

The Gershwin session starts Filer at the next login.  Where another
application was picked before, this goes back to Filer:

```sh
defaults delete NSGlobalDomain GershwinWorkspaceApplication
```

Settings, Dock and folder views are shared with the earlier
Workspace: both use the defaults domain `org.gnustep.Workspace` and the same
folder settings files.

## Layout

- `CoreServices/` - system services GNUstep lacks (file aliases, type lookup)
- `Core/` - items, folders, settings, the file operations engine; no windows
- `Platform/` - all contact with the window system, volumes and the network
- `Filer/` - the application
- `Extensions/` - context menu and badge extensions (Git, Cloud)
- `Tools/` - `wopen`, `dsutil`, `eject`, `umount`
- `Documentation/specs/` - the rules the application follows, by number; code
  and tests name them (S-VIEW-011)
- `Tests/` - see below

## Tests

The unit suites need a built tree, and no display:

```sh
cd Tests
gnustep-tests CoreServices Core Platform Filer Extensions Tools
```

The contract suites drive the installed application as a user would, on a
private X server, in a scratch account (it changes files in the home folder):

```sh
useradd -m contract && touch /home/contract/.contract-scratch
runuser -u contract -- sh Tests/run-contract.sh
```

`Tests/Contract/README.md` says more.

## License

BSD 2-Clause, see `LICENSE`.  `THIRD-PARTY-LICENSES.md` lists the few parts
from elsewhere.
