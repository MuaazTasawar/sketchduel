# Contributing

1. Set the project up as described in the [README](README.md#quick-start). The Docker stack needs no
   Supabase account.
2. Create a branch, make your change, and add a test that fails without it.
3. Run the checks. They are the same ones CI runs:

   ```powershell
   .\scripts\verify.ps1            # lint, tests, analysis
   .\scripts\verify.ps1 -Stack     # the same, plus a full match on the Docker stack
   ```

4. Open a pull request that says what changed and why.

## House rules

- **The server decides.** Prompt, time, score, winner and identity never come from the client.
- **Never edit an applied migration.** Add `backend/migrations/00N_name.sql`, make it idempotent, and
  cover it in `backend/tests/test_migrations.py`. The API version that is already running has to keep
  working after the migration, because the migration is applied first.
- **Changing the SQL functions?** `FakeSupabase` in `backend/tests/conftest.py` mirrors them.
- **Prompts must be model categories.** The server refuses to start otherwise.
- **Python:** `ruff` must pass. **Dart:** `dart format` and `flutter analyze` must be clean.
- **Secrets** belong in `backend/.env`, `frontend/env.json` and `frontend/android/key.properties`. All
  three are git-ignored.
