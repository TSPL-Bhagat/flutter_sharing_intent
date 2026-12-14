#!/usr/bin/env bash
#
# Keeps two app identities for the example iOS app:
#
#   on this machine (what you build and run)   com.bhagatsingh.flutterSharingIntentExample
#                                              group.com.bhagatsingh.flutterSharingIntentExample
#   in git (what gets committed and pushed)    com.techind.flutterSharingIntentExample
#                                              group.com.techind.flutterSharingIntentExample
#
# It uses a git "clean / smudge" filter, so nothing has to be switched by hand:
#   clean  runs when a file is staged / committed  -> bhagatsingh becomes techind
#   smudge runs when a file is checked out / pulled -> techind becomes bhagatsingh
# Your working files are never rewritten by the filter while you edit; Xcode and `flutter run`
# always see the bhagatsingh identity, and everything that reaches the remote has techind.
#
# The filter is set up in your LOCAL git config and `.git/info/attributes` only. Nothing about it
# is committed, so other people's clones are not affected.
#
#   tool/app_identity.sh install     set the filter up on this machine (safe to repeat)
#   tool/app_identity.sh status      show what the working tree, the index and HEAD contain
#   tool/app_identity.sh verify      fail (exit 1) if the index or HEAD still has the bhagatsingh id
#   tool/app_identity.sh uninstall   remove the filter again
#
# Only the three iOS files below carry the id. The macOS and Android example apps already use
# com.techind and are left alone.

set -euo pipefail

LOCAL='com.bhagatsingh.flutterSharingIntentExample'
SHARED='com.techind.flutterSharingIntentExample'
DRIVER='fsiid'
FILES=(
  'example/ios/Runner/Runner.entitlements'
  'example/ios/Share Extension/Share Extension.entitlements'
  'example/ios/Runner.xcodeproj/project.pbxproj'
)
BEGIN='# >>> flutter_sharing_intent app identity (tool/app_identity.sh)'
END='# <<< flutter_sharing_intent app identity'

cd "$(git rev-parse --show-toplevel)"
ATTRS="$(git rev-parse --git-path info/attributes)"

esc() { printf '%s' "$1" | sed 's/\./\\./g'; }

remove_block() {
  [ -f "$ATTRS" ] || return 0
  local tmp
  tmp="$(mktemp)"
  awk -v b="$BEGIN" -v e="$END" '$0==b{skip=1} !skip{print} $0==e{skip=0}' "$ATTRS" > "$tmp"
  cat "$tmp" > "$ATTRS"
  rm -f "$tmp"
}

count() { # count <label> <git-show-spec or path>
  local n
  if [ -f "$2" ]; then n=$(grep -c "$LOCAL" "$2" || true); else n=$(git show "$2" 2>/dev/null | grep -c "$LOCAL" || true); fi
  printf '  %-9s %s\n' "$1" "$n x bhagatsingh"
}

case "${1:-}" in
  install)
    git config "filter.$DRIVER.clean"  "sed 's/$(esc "$LOCAL")/$SHARED/g'"
    git config "filter.$DRIVER.smudge" "sed 's/$(esc "$SHARED")/$LOCAL/g'"
    mkdir -p "$(dirname "$ATTRS")"
    touch "$ATTRS"
    remove_block
    {
      echo "$BEGIN"
      for f in "${FILES[@]}"; do echo "\"$f\" filter=$DRIVER"; done
      echo "$END"
    } >> "$ATTRS"
    echo "Installed. Staging or committing these files now stores the $SHARED id:"
    printf '  %s\n' "${FILES[@]}"
    echo
    echo "Files you staged BEFORE this ran still have the old content in the index. Re-stage them once:"
    printf "  git add"; printf " '%s'" "${FILES[@]}"; echo
    echo "Then check with: tool/app_identity.sh verify"
    ;;

  status)
    for f in "${FILES[@]}"; do
      echo "$f"
      count 'worktree' "$f"
      count 'index'    ":$f"
      count 'HEAD'     "HEAD:$f"
    done
    ;;

  verify)
    bad=0
    for f in "${FILES[@]}"; do
      for spec in ":$f" "HEAD:$f"; do
        if git show "$spec" 2>/dev/null | grep -q "$LOCAL"; then
          echo "still has the bhagatsingh id: $spec"
          bad=1
        fi
      done
    done
    if [ "$bad" -ne 0 ]; then
      echo "Not safe to push. Run: tool/app_identity.sh install, then re-stage the files it lists." >&2
      exit 1
    fi
    echo "OK: the index and HEAD use $SHARED."
    ;;

  uninstall)
    git config --remove-section "filter.$DRIVER" 2>/dev/null || true
    remove_block
    echo "Filter removed. Your working files were not changed."
    ;;

  *)
    sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac
