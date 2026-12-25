# Rules for flutter_sharing_intent

## Keep the full pub.dev score (160/160)

Every published version must score 160/160 on pub.dev.

- Run `dart format .` after changing Dart code, and commit the formatted files. One unformatted file costs
  10 points.
- `flutter analyze` must report no issues, not even hints.
- Before publishing, run `tool/pub_score.sh`. Do not publish unless it ends with `✓ Full pub.dev score`.
- Run it on the exact files you publish. pub.dev scores the uploaded files, and a published version cannot
  be changed: a lost point can only be fixed with a new version.
- Give new public classes and methods a `///` comment (at least 20% of the public API needs one).
- Add a section to `CHANGELOG.md` for every new version in `pubspec.yaml`.
- Keep all six platforms, Swift Package Manager support and the `example/` app.
- Keep dependencies compatible with their latest stable versions, and with the lowest version each
  constraint in `pubspec.yaml` allows.

What checks it: `.githooks/pre-commit` (formats), `.githooks/pre-push` (`flutter analyze` and
`tool/pub_score.sh --quick`), and `.github/workflows/pr-checks.yml` (the full score on every pull request).
The hooks need `git config core.hooksPath .githooks` once per clone.
