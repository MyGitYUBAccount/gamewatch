#!/bin/bash
# Builds the unsigned TensorFold iPhone app on a GitHub-hosted Mac from two public repositories at fixed commits.
# The workflow runs the stages in this order: facts, sources, engine, app, package, report.
# Nothing from those repositories is stored on this branch and none of their files is changed.
set -euo pipefail

ROOT="${GITHUB_WORKSPACE:?}"
BR="$ROOT/branch"       # this branch, checked out by the workflow
APP="$ROOT/app"         # ThinkOffApp/tensorfold-iphone at APP_COMMIT
ENGINE="$ROOT/engine"   # ThinkOffApp/TensorFold at ENGINE_COMMIT
OUT="$ROOT/out"
mkdir -p "$OUT"

note() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" | tee -a "$OUT/stages.txt"; }

fetch_at() { # url sha dir
  git init -q "$3"
  git -C "$3" remote add origin "$1"
  git -C "$3" fetch -q --depth 1 origin "$2"
  git -C "$3" -c advice.detachedHead=false checkout -q FETCH_HEAD
  got=$(git -C "$3" rev-parse HEAD)
  [ "$got" = "$2" ] || { echo "wanted $2, got $got" >&2; exit 1; }
}

case "${1:?stage}" in

facts)
  note "run $GITHUB_RUN_ID attempt $GITHUB_RUN_ATTEMPT on $(sw_vers -productName) $(sw_vers -productVersion) $(uname -m)"
  sysctl -n hw.ncpu hw.memsize machdep.cpu.brand_string || true
  df -h "$ROOT" || true
  xcode-select -p
  xcodebuild -version
  xcrun --sdk iphoneos --show-sdk-path
  xcrun --sdk iphoneos --show-sdk-version
  xcodebuild -showsdks || true
  ls /Applications | grep -i xcode || true
  zig version
  zig env
  note "xcode $(xcodebuild -version | tr '\n' ' ')iphoneos-sdk $(xcrun --sdk iphoneos --show-sdk-version) zig $(zig version)"
  ;;

sources)
  fetch_at "$APP_REPO" "$APP_COMMIT" "$APP"
  fetch_at "$ENGINE_REPO" "$ENGINE_COMMIT" "$ENGINE"
  note "sources fetched: app $APP_COMMIT engine $ENGINE_COMMIT"
  ;;

engine)
  ZIG=$(command -v zig)
  LIB=$("$ZIG" env | sed -n -e 's/.*"lib_dir": "\(.*\)".*/\1/p' -e 's/.*\.lib_dir = "\(.*\)".*/\1/p')
  LIB=${LIB%%$'\n'*}
  [ -n "$LIB" ] || { echo "could not read zig lib_dir" >&2; exit 1; }
  "$ENGINE/tools/ios/zig_lib_ios.sh" "$LIB" "$OUT/zig-lib-ios"
  note "zig lib dir patched for iOS (source: $LIB)"
  start=$(date +%s)
  ( cd "$ENGINE" && /usr/bin/time -l "$ZIG" build qwen4-app-lib -Dios-zig-lib="$OUT/zig-lib-ios" --summary all )
  ls -l "$ENGINE/zig-out/ios"
  [ -f "$ENGINE/zig-out/ios/libtfqwen4.a" ] && [ -f "$ENGINE/zig-out/ios/tfqwen4.h" ]
  note "engine library built in $(( $(date +%s) - start )) s: libtfqwen4.a $(stat -f %z "$ENGINE/zig-out/ios/libtfqwen4.a") bytes"
  ;;

app)
  mkdir -p "$APP/vendor/ios"
  cp "$ENGINE/zig-out/ios/libtfqwen4.a" "$ENGINE/zig-out/ios/tfqwen4.h" "$APP/vendor/ios/"
  command -v xcodegen >/dev/null 2>&1 || brew install xcodegen
  xcodegen --version
  ( cd "$APP" && xcodegen generate )
  xcodebuild -list -project "$APP/TensorFold.xcodeproj" || true
  note "xcode project generated"
  if xcodebuild -project "$APP/TensorFold.xcodeproj" -scheme TensorFold -configuration Release \
       -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$OUT/dd" \
       PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" CODE_SIGNING_ALLOWED=NO build; then
    PRODUCT="$OUT/dd/Build/Products/Release-iphoneos/TensorFold.app"
    note "xcodebuild ok: scheme build, the same call as upstream scripts/build_ios.sh"
  else
    note "scheme build failed; trying the target build"
    xcodebuild -project "$APP/TensorFold.xcodeproj" -target TensorFold -configuration Release \
       -sdk iphoneos SYMROOT="$OUT/sym" OBJROOT="$OUT/obj" \
       PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" CODE_SIGNING_ALLOWED=NO build
    PRODUCT="$OUT/sym/Release-iphoneos/TensorFold.app"
    note "xcodebuild ok: target build"
  fi
  [ -d "$PRODUCT" ] && [ -f "$PRODUCT/TensorFold" ]
  rm -rf "$OUT/TensorFold.app"
  ditto "$PRODUCT" "$OUT/TensorFold.app"
  ;;

package)
  A="$OUT/TensorFold.app"
  plutil -p "$A/Info.plist"
  lipo -info "$A/TensorFold"
  xcrun vtool -show-build "$A/TensorFold" || true
  codesign -dv "$A" 2>&1 || true   # expected: not signed at all
  du -sh "$A"
  echo "files in the app: $(find "$A" -type f | wc -l)"
  OPENSSL="$(brew --prefix openssl@3 2>/dev/null || true)/bin/openssl"
  [ -x "$OPENSSL" ] || OPENSSL=/usr/bin/openssl
  "$OPENSSL" version
  R="$OUT/result"
  rm -rf "$R"
  mkdir -p "$R"
  : > "$R/manifest.txt"

  pack() { # app-dir name : zip it as an .ipa, then lock it so only the holder of the tower's private key can open it
    rm -rf "$OUT/pkg"
    mkdir -p "$OUT/pkg/Payload"
    ditto "$1" "$OUT/pkg/Payload/TensorFold.app"
    ipa="$OUT/$2.ipa"
    rm -f "$ipa"
    ( cd "$OUT/pkg" && zip -qry "$ipa" Payload )
    sha=$(shasum -a 256 "$ipa" | awk '{print $1}')
    bytes=$(stat -f %z "$ipa")
    "$OPENSSL" smime -encrypt -binary -aes-256-cbc -in "$ipa" -out "$OUT/$2.p7m" -outform DER "$BR/build/tower_cert.pem"
    split -b 40m "$OUT/$2.p7m" "$R/$2.ipa.p7m.part-"
    lsha=$(shasum -a 256 "$OUT/$2.p7m" | awk '{print $1}')
    lbytes=$(stat -f %z "$OUT/$2.p7m")
    printf '%s ipa_bytes=%s ipa_sha256=%s locked_bytes=%s locked_sha256=%s\n' "$2" "$bytes" "$sha" "$lbytes" "$lsha" >> "$R/manifest.txt"
    note "$2.ipa: $bytes bytes, sha256 $sha; locked $lbytes bytes"
  }

  # 1. plain: exactly what xcodebuild made, no signature at all
  pack "$A" TensorFold-plain

  # 2. entitled: the same files plus a placeholder signature (ad hoc, no certificate) that carries the app's own
  #    entitlements file. A sideloading tool replaces the signature, but it reads which entitlements the app asks for
  #    from the one it replaces; an unsigned app has none to read.
  E="$OUT/entitled/TensorFold.app"
  rm -rf "$OUT/entitled"
  mkdir -p "$OUT/entitled"
  ditto "$A" "$E"
  cat "$APP/Resources/TensorFold.entitlements"
  codesign --force --sign - --entitlements "$APP/Resources/TensorFold.entitlements" --generate-entitlement-der "$E"
  codesign --verify --strict "$E"
  codesign -dv "$E" 2>&1 || true
  codesign -d --entitlements - "$E" 2>&1 || true
  pack "$E" TensorFold-entitled

  ls -l "$R"
  cat "$R/manifest.txt"
  ;;

report)
  set +e
  R="$BR/result"
  rm -rf "$R"
  mkdir -p "$R"
  if [ -d "$OUT/result" ]; then cp "$OUT/result"/* "$R/"; fi
  note "job status: ${JOB_STATUS:-unknown}"
  cp "$OUT/stages.txt" "$R/stages.txt"
  cd "$BR" || exit 1
  git add -A result
  git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
    commit -q -m "build result: run $GITHUB_RUN_ID, ${JOB_STATUS:-unknown}"
  for i in 1 2 3; do
    if git push -q origin "HEAD:refs/heads/$GITHUB_REF_NAME"; then exit 0; fi
    git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
      pull -q --rebase origin "$GITHUB_REF_NAME"
  done
  exit 1
  ;;

*)
  echo "unknown stage: $1" >&2
  exit 2
  ;;
esac
