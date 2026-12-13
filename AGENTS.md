# Agent instructions

## Workflow

- One branch and one pull request per issue. Commit messages use conventional commits.
- Agents may commit, push and open pull requests in this repository.
- Merge with squash once the `Installer checks` workflow is green and the manually dispatched `Live installer integration` workflow has passed for every affected mode (`native` with the changed app, `docker` with `all`). No separate owner approval is needed for that merge.
- Record what was actually run in `docs/VALIDATION.md` and add a `CHANGELOG.md` entry with a version bump in `SCRIPT_VERSION`.

## Tests

```bash
docker build -t servarr-tests -f tests/Dockerfile .
docker run --rm -v "$PWD:/work:ro" servarr-tests bats tests/installer.bats
docker run --rm -v "$PWD:/work:ro" -w /work koalaman/shellcheck:v0.11.0 -x servarr-install-script.sh tests/*.sh
bash tests/run-integration.sh native <app> debian:12
bash tests/run-integration.sh docker all debian:12
gh workflow run integration.yml --ref <branch> -f mode=native -f app=<app>
```

On Windows, run the integration harness with Git Bash and `MSYS_NO_PATHCONV=1`; the `bash` on PATH may be WSL without a distribution. PowerShell reports native stderr as errors, so judge a run by its exit code and `PASS:` lines.

## Adding an application

- Append to `APP_IDS` so existing menu numbers stay stable, and extend the tables beside it.
- Download clients get `DEFAULT_SAVE_DIR`; torrent clients also `DEFAULT_PEER_PORT`. Seed their configuration only when it is missing, so web UI changes survive reinstalls.
- Apps with their own interpreter or helper binaries belong in `runtime_app`; their environment is staged, backed up and rolled back with the app.
- Rebuildable caches go to `cache_dir`, outside the backed-up data directory.
- A health endpoint that answers 200 before the app is ready needs an entry in `READY_BODY`.
- Docker Desktop on WSL2 exposes a real `/dev/dri/renderD128` to privileged test containers; compare with the node's group (`render_gid`), not with a group name.
- Add the app to `tests/run-integration.sh` and the `app` options in `.github/workflows/integration.yml`.
