# macOS commands for the fixture groups on Linux

`scripts/test-fixtures.sh` and `build.sh --stage-only` put this folder first on the `PATH` when
they don't run on macOS, and nothing else uses it: it is never in the app, and on macOS the system's
own commands run.

Each stand-in knows only the forms the portable groups use. Anything else stops with exit status 64
and says so, so a check never passes on an answer macOS wouldn't give. A group that needs more of
macOS than this belongs in `FX_GROUPS_MACOS` (`scripts/test-fixtures.sh`).

- `cp`: `-c` (an APFS clone) is an ordinary copy.
- `stat`: `-f` with `%i`, `%z`, `%m`, `%Fm` and `%Lp`; GNU `-c` goes through as it is.
- `plutil`: `-lint -s`, `-extract <key path> raw` and `-replace <key path> -string|-bool`, on JSON
  files and XML property lists; binary ones can only be read.
