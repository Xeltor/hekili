# Merge upstream into the Forever fork

Merge `zmsl/hekili:forever` into the fork’s `forever` branch. Push only to `origin` (the fork). Upstream owns the sustained max-level damage priority and its pinned WoWSims baseline. The fork adds learned-spell fallbacks, leveling, outdoor and party behavior. Choose the implementation that produces the intended recommendation in each context.

## 1. Find out what changed

Use one shell from the repository root. Record the fork and upstream SHAs.

```sh
git status --short --branch
git worktree list
git remote -v
git fetch origin refs/heads/forever:refs/remotes/origin/forever
git fetch upstream refs/heads/forever:refs/remotes/upstream/forever
git rev-list --left-right --count forever...origin/forever
```

The counts are local-only and origin-only commits, respectively. If only origin is ahead, run `git merge --ff-only origin/forever` in the clean `forever` checkout. Keep local-only commits. If both counts are positive, reconcile the fork histories first. Preserve staged, unstaged and untracked work. Checkpoint pending edits first if the user wants them included.

```sh
fork_tip=$(git rev-parse forever)
upstream_tip=$(git rev-parse upstream/forever)
base=$(git merge-base "$fork_tip" "$upstream_tip")
git rev-list --count "$fork_tip..$upstream_tip"
git log --oneline --first-parent "$fork_tip..$upstream_tip"
git diff --stat "$base" "$upstream_tip"
```

For a status check, report the count and stop. Zero incoming commits needs no merge or tests. Otherwise start at `$fork_tip` in a clean checkout. If the game reads the primary checkout or someone is using it, use an isolated worktree at that SHA. With Git, for example, use `git worktree add --detach ../hekili-merge "$fork_tip"` with an unused path and change into it. If a matching merge is already in progress, resume it from `git status`.

## 2. Resolve behavior first, then regenerate

```sh
test "$(git rev-parse HEAD)" = "$fork_tip" &&
    test -z "$(git status --porcelain)" &&
    git merge --no-ff --no-commit "$upstream_tip"
git diff --name-only --diff-filter=U
```

A conflict leaves the merge open. Resolve it there. To abandon a merge you started in a clean scratch checkout, use `git merge --abort`. For a disputed file, compare `git diff "$base" "$fork_tip" -- path` with `git diff "$base" "$upstream_tip" -- path`. Also review cleanly merged callers of a changed setting, API or generator.

| Overlap | Resolution |
| --- | --- |
| Same behavior implemented twice | Use the simpler implementation that passes the relevant cases. Replace a fork workaround when upstream now covers its purpose. |
| Upstream priority plus fork leveling or utility | Keep the upstream sustained priority. Port the fork rule onto the current recipe/API and test where the rule should activate and where it should stay inactive. Outdoor rules can apply in parties. |
| Recipe, generated APL, or embedded pack | Resolve the recipe and any handwritten class logic first. Rebuild the generated sections. Preserve handwritten code in the same class file. |
| Fixture, timing row, or threshold | Find the first changed recommendation and what the client knew at that moment. Compare the fork, upstream and candidate using the same level, loadout, encounter, seed and settings. Record a new expectation only after the behavior is explained. |

For a changed recipe, run `.lua/bin/lua tools/wowsims/export.lua pack SPEC` with the actual spec key, or `make wowsims-packs` for a shared generator change. Run `make wowsims-settings` when setting declarations or generated headers changed, then `make packs`. Reuse the checked-in simulator data unless the pin or its inputs changed. For changed UI text, run `python3 tools/locales.py` and check the translations. [Pack authoring](wowsims-packs.md)

**Example.** Fury at level 40 has an 8.4-second sustained-fight check. The outdoor Battle Stance case waits up to 15.2 seconds for Slam’s cooldown and a safe swing. Keeping both scenarios catches regressions in either priority. To investigate an unexpected difference, rerun the one failing case first. If the cause is still unclear, compare the candidate with just the suspected change reverted in a disposable checkout. Classic display parity fixtures come from the pre-change display. [Fury tests](../../tests/Forever/wowsims_warrior_spec.lua) · [Fixture recording rules](layout.md#checks)

Use `git add -- <resolved paths>` to stage the reviewed changes. `git diff --name-only --diff-filter=U` must be empty. Review `git diff --cached --stat` and `git diff --cached --check`, then run `git commit --no-edit` to finish the merge locally. Record `git rev-parse HEAD`. `make packs-check` compares regenerated source to the index, so run it with the intended source changes already staged or committed.

## 3. Run the checks the change can affect

Use the provisioned local toolchain. GitHub Actions is disabled for this fork. Follow the workspace resource limits and defer broad checks while a game is running. Define this helper once:

```sh
local_check() {
    flock -n "$HOME/.cache/codex-local-tests.lock" nice -n 15 ionice -c 3 \
        env BUSTED_JOBS=1 "$@"
}
```

If the lock is busy, let the active job finish. Choose coverage from the **combined diff**, including conflict resolutions:

| What changed | Local validation |
| --- | --- |
| Documentation only | Check changed links, cited paths, commands and `git diff --check "$fork_tip" HEAD`. Use `make wiki-check` for affected generated wiki pages. |
| Settings, UI or locales only | Run the affected page/control, saved-settings and locale tests. Exercise the specific fork setting or display that shares the path. |
| Explained fixture-only follow-up | Review every changed row. Rerun the owning spec in normal assertion mode with recording disabled. |
| One class recipe or ability | Regenerate and run `make packs-check`, the affected leveling and field cases, the class’s pinned WoWSims replay, and its affected long loops in both modes. |
| Shared combat state, generator, targeting, timing, harness, or broad integration | Run the full local gate below on the resolved candidate. |

For a focused unit file, for example, run `local_check env LJ_JIT=off scripts/busted_lj.sh tests/Forever/wowsims_warrior_spec.lua`. Use `.lua/bin/busted --tags=puc` for PUC-specific cases. For a focused long loop use LuaJIT with the compiler on, select the actual tag and file, and run once with `HEKILI_AB` unset and once with `HEKILI_AB=shipped`. Check that the intended tests actually ran. A zero-test filter proves nothing about that case.

**Full local gate.** `check-full` forces parallel stages and `gate` overrides the worker count. Use the sequential equivalent below. Resolve focused failures before starting the full pass.

```sh
local_check flock -n "${GATE_LOCK:-/tmp/hekili-gate.lock}" bash -eu <<'CHECKS'
unset HEKILI_AB LJ_JIT TIMING ARMS_RECS ENUS_GOLDEN
make -j1 lint fmt-check typecheck test syntax api-check packs-check tools-test wiki-check
python3 tools/locales.py --check
tags=$(sed -n 's/^GATE_TAGS := //p' Makefile)
test -n "$tags"
export BUSTED=scripts/busted_lj.sh
scripts/busted_parallel.sh --tags="$tags"
mkdir -p .ab
: > .ab/shipped.tsv
HEKILI_AB=shipped scripts/busted_parallel.sh --tags="$tags"
CHECKS
```

`make test` includes short replays and the separate PUC pass. The two long runs cover default and shipped behavior. A completed gate covers the per-class loops and WoWSims tests. Extra provider arms and benchmarks are useful when investigating those features. Record the candidate SHA, command, counts and any skips. After a failure, reproduce it in the smallest affected spec. Rerun the affected checks after the fix. Repeat the full gate when the fix changes shared behavior. Reuse passing results when a later diff only changes an unrelated area, and name the later checks in the handoff.

## 4. Publish and verify

For an authorized push, repeat the two fetch commands from step 1. If either tip advanced, inspect the new commits. For a latest-upstream request, merge the new tip and test the added changes. A late settings change needs settings coverage. A new shared timing change needs the combat gate.

In the integration checkout, set `candidate=$(git rev-parse HEAD)`. In the **same shell**, change to the checkout listed beside `[forever]` in `git worktree list`. The guarded block also works when both checkouts are the same.

```sh
(
    set -eu
    test "$(git branch --show-current)" = forever
    test -z "$(git status --porcelain)"
    git merge-base --is-ancestor origin/forever "$candidate"
    git merge-base --is-ancestor upstream/forever "$candidate"
    git merge --ff-only "$candidate"
    test "$(git rev-parse HEAD)" = "$candidate"
    git push origin refs/heads/forever:refs/heads/forever
    published=$(git ls-remote --exit-code origin refs/heads/forever | cut -f1)
    test "$published" = "$candidate"
    git status --short --branch
)
```

If a guard or push fails, inspect the branch, edits and remote tips. Preserve new work, reconcile the difference, and recheck. Report the verified remote SHA, local checkout status, checks run and any skips. Pushing the branch and reloading the linked addon are separate operations.
