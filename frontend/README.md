# SketchDuel app

The Flutter client (web, Android, iOS) of [SketchDuel](../README.md).

```powershell
flutter pub get
flutter run -d chrome --dart-define-from-file=env.json         # your Supabase project
flutter run -d chrome --dart-define-from-file=env.local.json   # the local Docker stack
flutter analyze
flutter test
```

| Folder | What is in it |
|---|---|
| `lib/core/` | Configuration, theme, shared widgets, the Supabase session |
| `lib/data/` | API client, models, repositories. Screens never call HTTP directly. |
| `lib/features/` | One folder per feature: `auth`, `home`, `game`, `history`, `leaderboard` |
| `test/` | Models, API client, clock, drawing canvas and screens |

Configuration, release builds and signing are described in the main README.
