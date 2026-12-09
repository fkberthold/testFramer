# testFramer

A rig of scripts, Claude skills and agents for building a test harness around
an unfamiliar repo in 90 minutes. You make the determinations and read every
diff. Agents do the rest.

```
./framer ~/repos/<dir> github.com/<owner>/<repo> --go early|late
```

That builds a working repo in the NixOS VM and starts the run. Add `--host`
first to run on the host instead.

Read [docs/manual.md](docs/manual.md) before the day. It covers a run from
machine prep to recovery.

## The rig's own tests

`devbox run test` runs the bats suite in parallel, one job per core up to 16.
Set `FRAMER_TEST_JOBS` to change the count. `devbox run test-serial` runs one
test at a time, for a failure that shows only in parallel. `devbox run lint`
runs shellcheck on every script.
