#!/usr/bin/env bash
# Keeps the package at the full pub.dev score (160/160). See the rule in CLAUDE.md.
#
#   tool/pub_score.sh          full score of the working tree with pana, the tool pub.dev uses.
#                              Takes about 2 minutes, longer on a busy computer. Run it before every publish.
#   tool/pub_score.sh --quick  only the formatting of the last commit (about a second).
#                              Run by .githooks/pre-push.
#
# Exit code 0 when everything is fine, 1 when points would be lost. It changes no file of the
# project; pana and the formatter are kept in .dart_tool/pub_score (ignored by git).
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD

# The formatter's style depends on the language version, which pub.dev takes from pubspec.yaml.
language=$(sed -nE 's/^  sdk: *"?[\^>=]*([0-9]+\.[0-9]+).*/\1/p' pubspec.yaml | head -1)
[ -n "$language" ] || { echo "Cannot read the Dart version from pubspec.yaml"; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

not_formatted() {
  echo "✗ These files are not formatted: pub.dev takes 10 points off."
  echo "  Run \`dart format .\`, then commit the result."
  exit 1
}

if [ "${1:-}" = "--quick" ]; then
  # The commit and not the working tree: a file can be formatted here but committed unformatted.
  git archive HEAD lib bin test | tar -x -C "$work"
  dart format --language-version="$language" --output=none --set-exit-if-changed "$work" || not_formatted
  echo "✓ Formatting is fine"
  exit 0
fi

tools=$root/.dart_tool/pub_score
mkdir -p "$tools"
printf 'name: pub_score_tools\nenvironment:\n  sdk: ^%s.0\ndependencies:\n  pana: any\n  dart_style: any\n' "$language" > "$tools/pubspec.yaml"
(cd "$tools" && dart pub upgrade > /dev/null)

# pana gets a copy, because it writes to the folder it scores.
git ls-files --cached --others --exclude-standard | while IFS= read -r file; do
  if [ -f "$file" ]; then echo "$file"; fi
done | tar -c -T - -f - | tar -x -C "$work"

echo "Formatting, with the newest formatter (pub.dev's can be newer than yours)…"
(cd "$tools" && dart run dart_style:format --language-version="$language" --output=none --set-exit-if-changed \
  "$work/lib" "$work/bin" "$work/test" 2> /dev/null) || not_formatted

echo "Scoring with pana, this takes a few minutes…"
log=$tools/pana.log
status=0
(cd "$tools" && dart run pana --no-warning --exit-code-threshold 0 "$work") > "$log" 2>&1 || status=$?
# The sections, and the checks that lost points.
grep -E '^## |^### \[[^*]\]|^Points:' "$log" || tail -20 "$log"
if grep -q 'could not complete in' "$log"; then
  echo "✗ The documentation check ran out of time, so this is not the real score."
  echo "  The computer was too busy. Run this again when other builds have finished."
  exit 1
fi
if [ "$status" -ne 0 ]; then
  echo "✗ Not the full score. Details: $log"
  exit 1
fi
echo "✓ Full pub.dev score"
