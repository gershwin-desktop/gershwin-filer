# Contract tests

Black-box tests that drive a running Filer through its test protocol
(`WTP.h`; the name is the application's earlier one).

The application vends the protocol under the Distributed Objects name
`WorkspaceTestProtocol`, only when started with `-d`.  A test that finds no
application on that name skips, so a normal `gnustep-tests` run stays green.

## Running against a live application

1. Start the application with `-d` on a display of your own (never a
   user's desktop), with a scratch HOME.  Distributed Objects names are per
   user, so a second user's session does not collide with the first:

       . /System/Library/Makefiles/GNUstep.sh
       export HOME=/tmp/wtp-home DISPLAY=:77
       mkdir -p $HOME
       Xvfb :77 -screen 0 1024x768x24 -nolisten tcp &
       dbus-run-session -- Filer.app/Filer -d &

2. In the same environment (same user, same GNUstep setup) run a suite:

       cd Tests
       gnustep-tests Contract/Smoke/t_WTPSmoke.m

   or all contract tests with `gnustep-tests Contract`.

Tests create their fixtures under `$TMPDIR` and remove them again.

## Layout

- `WTP.h` - the protocol; the one thing the application implements for the tests.
- `WTPClient.h/.m` - connects with a timeout and has typed helpers
  (`windowForPath:`, `itemNamed:inWindow:`, ...).  It names no class of
  the application.  A call gets no answer for more than two minutes
  (`waitUntilIdle:` its timeout on top) raises, so a test against an
  application that hangs fails instead of waiting until the CI job's time
  limit; the tests after it then find no application that answers.
- `WTPExpect.h` - `WTP_RULE_HOLDS`, a check of one numbered rule
  (`Documentation/specs`); a failure names the rule.
- `StoreEngine.m` - a second engine for folder settings files, so the
  tests do not check the application's engine with itself.
- `Smoke/` - the first scenario: open a folder, select, switch view,
  Cut and undim, full screen enabled, close.

New tests go in `Tests/Contract/<Area>/` with a `GNUmakefile.preamble`
copied from `Smoke/` and an empty `TestInfo` marker.  Never edit the
generated `GNUmakefile`.

A suite that needs the application started differently names the extra
arguments in a file `AppArguments` in its directory; `run-contract.sh`
passes them on.  `Scale/` starts it with `-GSScaleFactor 1.5`, since a
scale factor holds from the start.

## The hanging mount test

`Viewers/t_HangingMount.m` checks that the application stays responsive
while a network folder it shows stops answering.  It needs a
mount it can freeze, which only root can set up, so it skips everywhere
else.  As root, with a scratch account as above:

    sh Tests/run-hanging-mount.sh contracthang

The script mounts an sshfs share in a private mount namespace, so no other
process sees it, starts its own Xvfb on a display from :170 up, and runs
the test there through `run-contract.sh` (`CONTRACT_WS` and
`CONTRACT_KEEP` are passed on; `HANG_PRELOAD` sets `LD_PRELOAD` for an
application built in a tree that was not installed).
