# SCRUM-441 — Tester-Notizen

- [2026-11-30 22:3x] Tester branch/worktree: `wt-441t` (DETACHED on `feature/SCRUM-441-rueckruf-insert`, head ffce863 = PR #216). Repo root = `.../Salesforce/FirstSalesforceProject`; worktree add from the *parent* dir fails (exit 1).
- [measured] Test-Org deploy `0AfWU00000dW4wT0AS`: SCRUM441RueckrufwunschInsertTest + SCRUM441RueckrufwunschInsertFlsTest → **9 tests, 0 failures** (`--test-level RunSpecifiedTests --tests <Class>` twice — one `--tests` per class).
- [measured] Test-Org deploy `0AfWU00000dW4Ev0AK`: my new `SCRUM441RueckrufwunschInsert2000Test` → **1 test, 0 failures**: 2000 `Database.SaveResult` entries, 2000 successes, 0 failures, 2000 Tasks joined on `r.getId()`, 2000 distinct WhatIds, exactly 1 Task per record, `Limits.getQueries()` delta asserted in (1,15].
- [pitfall] There is NO Apex class `DataLoader` and no bare `SaveResult`: `sf apex run` probe → "Invalid type: DataLoader". The Apex shape is `Database.SaveResult[] = Database.insert(list, false)`; `Database.SaveResult` compiles (verified by probe), `getId()` gives the written record Id.
- [pitfall] `Limits.EmailStatements` does NOT compile ("Variable does not exist: Limits" at that line) although `Limits.getQueries()` does. Dropped the email delta from the 2000-test.
- [pitfall] Task `Subject LIKE` needs the wildcard (`'Rückruf: TEST-441-2000-%'`) — LIKE without `%` is an exact match, the sweep found 0 and the Task count read 0 (red assertion, first run).
- [pitfall] SOQL cannot bind an inline expression (`WHERE Subject = ('x' + o.Name)`) → "Unexpected token '('" at that line; bind a local `String subj` with `:subj`.
- [pitfall] `scripts/apex-gate.sh --base origin/master` on a *feature branch* reddens stage 1 (0% coverage on the production classes of that ticket) and stage 3 rejects dotted `Class.Class` names ("This class name's value is invalid"). For Tester runs on someone else's branch: direct `sf project deploy start --test-level RunSpecifiedTests --tests <Class>` is the working route.
- [measured] PR #216 CI run `46378741286`: all five jobs green on head ffce863 (Architect's report, matches `gh pr checks`).
