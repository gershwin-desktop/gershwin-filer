# Third-party material

Filer is released under the BSD 2-Clause License (`LICENSE`).  Two parts
carry other, permissive licenses.  Nothing here is under a copyleft license,
and `Tools/license-guard.sh` keeps it that way.

| What | License | Notice |
|---|---|---|
| Preferences toolbar pictures, `Filer/Resources/GWPrefs*.tiff`, from Lucide | ISC, some icons MIT | `Filer/Resources/LICENSE-lucide`, installed with the application |
| The buddy allocator and B-tree writer of the test-only store engine, `Tests/Core/Interop/Reference/DSBuddyAllocator.{h,m}` and `DSStore.m`, ported from the ds_store package by Alastair Houghton | MIT | in those files |

The file system samples in `Tests/Fixtures/interop` were written by other
systems for tests of file formats; they are data, not code.

Filer uses the GNUstep libraries and other system libraries by linking to
them; none of their code is in this repository.
