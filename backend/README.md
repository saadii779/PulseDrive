# Backend (Supabase)

Postponed (scope decision, 11 Dec 2026): FYP-I builds data collection and model training only. Planned contents for later:

- `supabase/migrations/`: SQL for vehicles, recordings (compressed chunks), alerts,
  service records, workshop sharing, with row-level security so each owner sees
  only their own cars and a mechanic sees only vehicles shared with them.
- Login uses Firebase Authentication; Supabase stores the data.

Never put the Supabase service-role key in the app or in Git.
