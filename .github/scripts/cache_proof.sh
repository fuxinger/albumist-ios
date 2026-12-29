#!/bin/bash
# A263 (29.12.2026), only on a proof branch: what Xcode's content-based compilation caching brings to the Release archive.
# Rounds on one Mac, each with fresh derived data: no cache, cache empty, same sources, one app file changed, one core file
# changed. The changed files carry a class whose name must be in the finished app: a cache may never hand out old code.
set -u
cd App && xcodegen generate --quiet
CAS="$RUNNER_TEMP/cas"
round() { # name, cache on/off, word that must be in the app
  local name=$1 cache=$2 word=$3 begun status size hits miss found settings=()
  rm -rf "$RUNNER_TEMP/dd" "$RUNNER_TEMP/a.xcarchive"
  if [ "$cache" = on ]; then
    settings=(COMPILATION_CACHE_ENABLE_CACHING=YES "COMPILATION_CACHE_CAS_PATH=$CAS" COMPILATION_CACHE_ENABLE_DIAGNOSTIC_REMARKS=YES)
  fi
  begun=$(date +%s)
  xcodebuild archive -project Albumist.xcodeproj -scheme Albumist -configuration Release -destination generic/platform=iOS \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= ALBUMIST_OWN_BUILD=ALBUMIST_OWNER \
    ALBUMIST_COMMIT=unsigned CURRENT_PROJECT_VERSION=1 -derivedDataPath "$RUNNER_TEMP/dd" -archivePath "$RUNNER_TEMP/a.xcarchive" \
    -showBuildTimingSummary ${settings[@]+"${settings[@]}"} > "$RUNNER_TEMP/$name.txt" 2>&1
  status=$?
  size=$(du -sm "$CAS" 2>/dev/null | cut -f1)
  hits=$(grep -ciE 'cache hit|replayed' "$RUNNER_TEMP/$name.txt"); miss=$(grep -ciE 'cache miss' "$RUNNER_TEMP/$name.txt")
  found=-
  if [ -n "$word" ]; then found=$(strings - "$RUNNER_TEMP"/a.xcarchive/Products/Applications/Albumist.app/Albumist | grep -c "$word"); fi
  echo "CACHE_ROUND name=$name status=$status seconds=$(( $(date +%s) - begun )) cas_mb=${size:-0} hits=$hits miss=$miss word=$word found=$found" \
    | tee -a "$GITHUB_STEP_SUMMARY"
  grep -E 'error:' "$RUNNER_TEMP/$name.txt" | sort -u | head -5
  sed -n '/Build Timing Summary/,$p' "$RUNNER_TEMP/$name.txt" | grep -E 'seconds|sekunden' | head -14
  grep -iE 'cache hit|cache miss|cacheable' "$RUNNER_TEMP/$name.txt" | cut -c1-160 | sort | uniq -c | sort -rn | head -4
}
round off off ""
round cold on ""
round same on ""
printf '\nimport Foundation\n@objc(A263ZeichenApp) final class A263ZeichenApp: NSObject {}\n' >> Albumist/App/AlbumistApp.swift
round app on A263ZeichenApp
printf '\n#if canImport(ObjectiveC)\nimport Foundation\n@objc(A263ZeichenKern) public final class A263ZeichenKern: NSObject {}\n#endif\n' >> ../Sources/AlbumistCore/"$1"
round core on A263ZeichenKern
