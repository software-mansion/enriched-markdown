# Maintainer scripts

Repo-level tooling, mostly for releases. Not needed for regular contribution work — see [CONTRIBUTING.md](../CONTRIBUTING.md) for that.

## generate-changelog.mjs

Prints GitHub-release-style markdown for all commits since a tag, with PR links, author handles, and a New Contributors section. Commits are grouped by conventional-commit prefix: `feat` → New Features, `fix`/`perf` → Fixes & Improvements, `refactor` → Refactors, `test` → Tests, `docs`/`chore`/`build`/`ci` → Docs & Chores, and anything else → Other Changes.

```sh
./scripts/generate-changelog.mjs v0.7.0 | pbcopy          # everything since v0.7.0
./scripts/generate-changelog.mjs v0.6.0 v0.7.0            # explicit range
```

Author handles and the New Contributors section are resolved through an authenticated [GitHub CLI](https://cli.github.com/); without it the script falls back to plain commit author names.

## prepare-npm-publish.sh

`prepack`/`postpack` hooks for the library package: swaps the `cpp` symlink for a real copy of `packages/core/cpp` while packing. Run automatically by npm, not by hand.

## fetch-md4c.sh

Syncs `packages/core/cpp/enrmrkd` from our MD4C fork [software-mansion-labs/md4c](https://github.com/software-mansion-labs/md4c), whose parser carries an `ENRMRKD_`/`enrmrkd_` prefix so it cannot clash with another embedded MD4C copy. Run via `yarn workspace react-native-enriched-markdown sync-md4c`.

## test-core-parser.sh

Host-compiled checks for `packages/core/cpp`, run in CI by the `core-parser` job whenever that directory (or this script, or `fetch-md4c.sh`) changes. It builds the vendored parser and `MD4CParser` with the system toolchain and then:

- asserts the vendored parser exports nothing but `enrmrkd_*`, so it cannot collide with another embedded MD4C copy ([#846](https://github.com/software-mansion/enriched-markdown/issues/846));
- compares the serialized AST of `packages/core/cpp/tests/fixtures/*.md`, under five flag variants, against the golden dump in `packages/core/cpp/tests/golden/ast.txt`;
- links the parser beside upstream `mity/md4c` (pinned tag) in one binary and runs both.

```sh
./scripts/test-core-parser.sh            # verify
./scripts/test-core-parser.sh --update   # re-record the golden dump after an intended change
```

The last check downloads upstream MD4C, and a failed download fails the run - a required check that passes when the network is down guards nothing. Offline, and only outside CI, `ENRM_SKIP_COEXISTENCE_CHECK=1` skips that one step.

A `sync-md4c` that changes parsing shows up here as a golden diff to review, rather than reaching a release unnoticed.

The `core-parser` job also runs `yarn lint-clang:core-parser`, the only thing that checks the formatting of the parser sources in `packages/core/cpp`: the `clang-format` pre-commit hook is local and skippable.

## ios/test-rn-app.sh and ios/generate-rn-test-sources.sh

Run the React Native library's iOS XCTest suites (`packages/react-native-enriched-markdown/__tests__/ios`) in an example app: `test:ios` in `apps/react-native-example` (CocoaPods) and `test:ios-spm` in `apps/react-native-spm-example` (Swift Package Manager). The generator runs as a build phase of each app's test target. See that directory's README.

## test-web-bundle.mjs

Loads the committed `packages/react-native-enriched-markdown/src/web/wasm/md4c.js` and compares the AST it produces for the same fixtures against the same golden dump, for the two flag variants the WASM entry point can reach.

```sh
node scripts/test-web-bundle.mjs
```

That bundle is a build artifact, and nothing rebuilds it on install, `prepare` or `prepack` - a change under `packages/core/cpp` reaches native at once and web only when someone runs `yarn build:wasm`. It had fallen a feature behind before this check existed, so web silently parsed documents differently from native. If it fails, rebuild the bundle and commit it.

## check-ci-gate.mjs

Checks that the jobs in `.github/workflows/ci.yml` are wired to the `changes` job, which decides from the changed paths which jobs run. The `ci-success` job runs it on every CI run.

```sh
node scripts/check-ci-gate.mjs
```

It fails when a path list in `changes` has no output, when a job does not depend on `changes` with the standard `if`, or when `ci-success` does not wait for a job. It also fails on a job header or a path list line it cannot read, such as a quoted job name, so nothing is left unchecked. GitHub evaluates a reference to a missing output as an empty string, so without this check a renamed path list would switch a job off while CI stays green.

## check-ci-filters.mjs

Checks that the path lists in the `changes` job of `.github/workflows/ci.yml` agree with the `inputs` of the turbo tasks in `turbo.json`. The `rn-lint` job runs it. The path list of that job has the `package.json` of every workspace, because those files decide which tasks turbo runs. The script calls `yarn turbo`, so it needs the dependencies installed.

```sh
node scripts/check-ci-filters.mjs
```

A job that runs a turbo task depends on both. The path list decides whether the job starts, and turbo replays the cached result when none of the task's inputs changed. The script reads from `ci.yml` which turbo tasks the jobs behind each path list run, asks turbo with `--dry=json` which files those tasks hash, and fails in two cases:

- A task hashes a file that its path list does not match. A change to that file would not start the job. This includes the files turbo hashes for every task, such as `.nvmrc`.
- A path list matches a file that none of its tasks hashes. The job would start and turbo would replay the cached result.

The second case leaves out files that turbo does not hash by design: everything under `.github/`, the files on the `shared-toolchain` list, symbolic links, and files that a task excludes with a `!` pattern in its `inputs`. It compares a path list with all of its tasks together, so it does not notice a file that one task reads but only another task behind the same list hashes. It also compares only the files that exist. A turbo glob that is wider than the path list shows up once a file lands in the gap.

A job names its tasks in a `turbo run` call or through a root `package.json` script that wraps one, such as `yarn test:ios`. The script fails when a job runs turbo and names no task from `turbo.json`. It also reads the `--filter` values of each call and fails when a task does not exist in any of the packages the call selects, because turbo would run nothing there and still succeed. A `--filter` value has to be the name of a workspace package. The script does not see a turbo call that sits inside a script file.

The script evaluates the path patterns itself and supports `*`, `**` and `{a,b}`. It fails on any other syntax. `ci-workflow.mjs` is the reader for `ci.yml` that this script shares with `check-ci-gate.mjs`.
