# Team Git Workflow (EECS 4201 RV32I core)

## Ground rules
- The repo is **private**. Only teammates (and the instructor/TAs if required) are collaborators.
- `main` always compiles and passes the tests that passed before. Nobody commits directly to `main`.
- Work on a short-lived branch, open a Pull Request, get one teammate to review, then merge.
- Everyone commits under their own name/email, so history shows who did what (useful for the viva).

## Branch naming
`<stage>/<who>-<what>` e.g. `stage1/manan-igen`, `stage2/sara-hazard-unit`, `stage4/ali-branch-predictor`

## Daily loop
```bash
git checkout main && git pull            # start from the latest
git checkout -b stage1/<you>-<task>      # new branch
# ... edit, compile, test ...
git add -p                               # stage deliberately
git commit -m "igen: add B-type and J-type immediates"
git push -u origin HEAD                  # then open a PR on GitHub
```
Keep in sync while working: `git fetch && git rebase origin/main` (or merge, pick one and stick with it).

## Commit messages
`<module>: <what changed>` - e.g. `alu: fix SRA sign extension`, `tb: add igen unit test`.

## Avoiding conflicts
- One owner per file at a time (see the Owner column in `docs/STAGE1_LOGIC_HOLES.md`).
- `rv_core.sv` is touched by everyone: keep those PRs tiny and merge them fast.
- Never commit build output (`obj_dir`, `Sim`, `*.vcd`) - already in `.gitignore`.
- Do not edit anything in `verif/tests/` (provided tests). Add your own tests in a new folder, e.g. `verif/tests/custom/`.

## Milestone tags
`stage1-done`, `stage2-done`, ... Tag on `main` after the stage passes. Submission = zip of `code/` from the tagged commit.
