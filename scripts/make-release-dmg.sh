#!/bin/bash
set -euo pipefail
# RW DMG on /Volumes/… → .VolumeIcon.icns + SetFile -c icnC + SetFile -a C → Finder layout → UDZO.
# Finder’s AppleScript must use the mounted folder name (e.g. StreamDrop or StreamDrop 1), not -volname
# when the volume is not at a custom path—use -mountrandom /Volumes so `tell disk "<basename>"` works.
#
# Run this from Terminal.app the first time so macOS can allow “Automation” for Terminal → Finder
# (custom .dmg icon + window layout). Volume icon + app icon do not require Automation.
#
# Build Release first:
#   xcodebuild -scheme StreamDrop -configuration Release \
#     -derivedDataPath "$(pwd)/build/DerivedDataRelease" -destination 'platform=macOS' build

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/DerivedDataRelease/Build/Products/Release/StreamDrop.app"
RW_DMG="$ROOT/build/StreamDrop-temp-rw.dmg"
FINAL_DMG="$ROOT/build/StreamDrop-1.0.dmg"
VOLUME_ICNS="${STREAMDROP_VOLUME_ICNS:-$ROOT/StreamDrop/Resources/AppIcon.icns}"
VOL_LABEL="StreamDrop"
MOUNT_DIR=""

if [[ ! -d "$APP" ]]; then
  echo "Missing $APP — build Release first." >&2
  exit 1
fi

if [[ ! -f "$VOLUME_ICNS" ]]; then
  echo "Missing ICNS: $VOLUME_ICNS" >&2
  echo "Set STREAMDROP_VOLUME_ICNS=/path/to/icon.icns" >&2
  exit 1
fi

cleanup() {
  if [[ -n "$MOUNT_DIR" ]] && [[ -d "$MOUNT_DIR" ]]; then
    hdiutil detach "$MOUNT_DIR" -force 2>/dev/null || true
  fi
}
trap cleanup EXIT

rm -f "$RW_DMG" "$FINAL_DMG"

hdiutil create -size 900m -fs APFS -volname "$VOL_LABEL" -ov "$RW_DMG" >/dev/null

ATTACH_LOG=$(mktemp)
# -mountrandom /Volumes so Finder sees disk named basename(MOUNT_DIR) (create-dmg pattern)
hdiutil attach "$RW_DMG" -mountrandom /Volumes -nobrowse -readwrite -noverify -noautoopen 2>&1 | tee "$ATTACH_LOG"
MOUNT_DIR=$(awk -F'\t' '/\/Volumes\// {mp=$NF} END{gsub(/^[ \t]+|[ \t]+$/,"",mp); print mp}' "$ATTACH_LOG")
rm -f "$ATTACH_LOG"

if [[ -z "$MOUNT_DIR" ]] || [[ ! -d "$MOUNT_DIR" ]]; then
  echo "Could not determine /Volumes mount point from hdiutil attach." >&2
  exit 1
fi

VOL_NAME=$(basename "$MOUNT_DIR")
echo "Mounted at $MOUNT_DIR (Finder disk name: $VOL_NAME)"

ditto "$APP" "$MOUNT_DIR/StreamDrop.app"
ln -sf /Applications "$MOUNT_DIR/Applications"

PIX="$ROOT/build/dmg_pixel.png"
BG="$ROOT/build/dmg_background.png"
printf '%s' 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==' | base64 -D > "$PIX"
sips -z 520 900 --padColor 1a1d26 "$PIX" -o "$BG" >/dev/null
mkdir -p "$MOUNT_DIR/.background"
cp "$BG" "$MOUNT_DIR/.background/background.png"

cp "$VOLUME_ICNS" "$MOUNT_DIR/.VolumeIcon.icns"
/usr/bin/SetFile -c icnC "$MOUNT_DIR/.VolumeIcon.icns"

sleep 5
if /usr/bin/osascript - "$VOL_NAME" <<'APPLESCRIPT'
on run argv
	set volumeName to item 1 of argv
	tell application "Finder"
		tell disk volumeName
			open
			set x0 to 120
			set y0 to 100
			set w to 640
			set h to 440
			set x1 to x0 + w
			set y1 to y0 + h
			tell container window
				set current view to icon view
				set toolbar visible to false
				set statusbar visible to false
				set the bounds to {x0, y0, x1, y1}
			end tell
			tell icon view options of container window
				set icon size to 100
				set text size to 12
				set arrangement to not arranged
				try
					set background picture to file ".background:background.png"
				end try
			end tell
			try
				set position of item "StreamDrop.app" to {150, 240}
				set position of item "Applications" to {430, 240}
			end try
			close
			open
			delay 2
			tell container window
				set the bounds to {x0, y0, x1, y1}
			end tell
			delay 2
		end tell
	end tell
end run
APPLESCRIPT
then
  echo "Finder layout applied."
else
  echo "Note: Finder layout skipped (-1728 Automation or headless). Re-run from Terminal.app if you want the styled window." >&2
fi

/usr/bin/SetFile -a C "$MOUNT_DIR"
chmod -Rf go-w "$MOUNT_DIR" 2>/dev/null || true
rm -rf "$MOUNT_DIR/.fseventsd" 2>/dev/null || true

hdiutil detach "$MOUNT_DIR"
MOUNT_DIR=""

hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -ov -o "$FINAL_DMG"
rm -f "$RW_DMG"

if /usr/bin/osascript - "$VOLUME_ICNS" "$FINAL_DMG" <<'APPLESCRIPT'
on run argv
	set icnsPath to item 1 of argv
	set dmgPath to item 2 of argv
	tell application "Finder"
		set src to POSIX file icnsPath as alias
		set dest to POSIX file dmgPath as alias
		set icon of dest to src
	end tell
end run
APPLESCRIPT
then
  echo "DMG file icon set in Finder."
else
  echo "Note: .dmg file icon skipped (grant Terminal automation for Finder, or set manually)." >&2
fi

echo "DMG: $FINAL_DMG"
