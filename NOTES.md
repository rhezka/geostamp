# Notes

Working log for GeoStamp, newest entries at the bottom of each section. Times are WIB
(UTC+7).

## How it started

The first version was built inside the Assistant workspace, as a way to get around an
App Store app that demanded iOS 17.6 while the phone was stuck on 17.0. Stacking an
overlay ourselves turned out to be simpler than fighting the version gate, and the result
looked close enough to the app that inspired it.

## Decisions we settled on

The stamp sits in a dark translucent panel, alpha 150 out of 255, with the map square on
the left, a bold region line, then the address, the coordinates, and finally the day,
date, time and GMT offset. The Indonesian flag is drawn as two small rectangles rather
than an emoji, because the emoji does not render reliably on every platform.

Size follows the photo's height, `k = height / 2100`, and the panel is never allowed to
take more than thirty percent of the frame. In the web page that base size is multiplied
by 1.25, which is what the slider calls one hundred percent.

The default map is satellite imagery at zoom 19, with automatic fallback when tiles are
missing. Arial is used everywhere, matching Liberation Sans on the server so both paths
produce the same output.

Every result has its EXIF rewritten: GPS latitude and longitude, DateTimeOriginal,
DateTimeDigitized, and the plus seven offset.

## Change log

**28-10-2026.** First build, then dozens of small corrections. Size originally keyed off
width, which made the panel enormous on landscape photos; switched to height. The
browser's system font made headings grow on their own; switched to Arial. Satellite tiles
came back blank around Sanggau; added a variance check and a fallback chain. Address lines
lost the regency because city and village were mixed up; fixed. Downloads landed in Files
instead of Photos; replaced with the share sheet.

The project moved out of the Assistant workspace into this repository. The GitHub name
changed from `geotag-editor` to `geostamp`, and the local folder followed. One stale entry
remains in the Manager's repository list because its API has no delete call.

The interface was rewritten in English, then trimmed: numbered labels out, stray hints
out, native file inputs hidden so no "Choose File" text appears. Header gained a gradient,
the icon moved to the left, the title grew, and "by rhezka" sits underneath.

Map Style and Map Position became two side-by-side boxes, each with a small label and the
current value, opening the same bottom sheet as Add Photo. Zoom controls moved to the
bottom right after they overlapped the sticky header.

Locations are remembered, but only when a stamp is actually created — pin taps and
searches no longer pollute the list. Fifteen recent points are kept, favourites stay
forever. Storage is `localStorage`, deliberately separate from the cache that holds tiles.

Offline support arrived last. The service worker keeps two separate tile caches: one for
CORS requests (used by the canvas) and one for opaque requests (used by Leaflet). Mixing
them taints the canvas and breaks saving, which is why the split exists.

A hit counter was added through hits.sh. It counts page openings, not unique visitors;
the number is visible at https://hits.sh/rhezka.github.io/geostamp/

**28-10-2026, satellite gaps.** Some photos came out with an empty map box while the
street map worked. Measuring tiles by hand explained it: around Sanggau the zoom 19 Esri
tile scores 3.6 on colour variance, a grey placeholder, while zoom 18 scores 36.7. Real
imagery sits between 17 and 41. So the app now rejects any tile below 8, loads at most six
at a time with one retry, and steps down through 19, 18 and 17 before falling back to the
street map. A map is only accepted when at least eighty-five percent of its tiles are real.

The repository description on GitHub was still Indonesian; changed to English, homepage
and topics added.

**28-10-2026, water mistaken for holes.** A photo from Jungkat, Mempawah, came back with
grey blocks in the map box. The cause was the tile filter itself: a sea tile is almost
perfectly uniform, so it looked like a placeholder. Measuring both settled it — a missing
Esri tile averages 205 brightness with a spread of 3.6, while water averages 33 with a
spread of 0. The filter now only discards tiles that are both very flat and very light.
Street maps keep a higher score threshold than satellite, since a patch of open sea is a
legitimate, featureless image.

**28-10-2026, zoom choice.** Ship inspections often happen at sea or at Jungkat, where
high zoom satellite is patchy. Added a Map Zoom row with three settings: Close tries 19
then 18, Auto tries 19, 18 and 17, and Wide starts at 17 and can drop to 15 so the
coastline stays in frame.

**28-10-2026, still grey boxes.** The Jungkat photo still had light rectangles. Checking
the tiles by hand showed why: at zoom 19 every tile is a flat placeholder (mean 205), and
at zoom 18 the placeholders average 145–155 — close enough to a sandbar that a brightness
test cannot separate them.

Two fixes. The service worker now fetches the page from the network first, so a new build
reaches the phone on the next open instead of being served from cache indefinitely; that
alone explained most of the "still broken" reports. And a satellite map is only accepted
when every tile is real, otherwise the app steps down a zoom or switches to the street map.

**28-10-2026, search clear.** Added a round × button inside the search field. It only
appears while there is text, empties the box and closes the result list, and leaves the
cursor ready for a new query.

**28-10-2026, quieter empty state.** The line "Tap the map to set a point" is gone, and the
coordinate box now stays hidden until a point exists. The result card is also hidden until
the first stamp is made, so the page ends cleanly instead of showing an empty panel.

**28-10-2026, Clear always visible.** The Clear button used to appear only after a photo was
chosen, which made it look missing. It now sits under the photo preview from the start,
dimmed until there is something to clear.

**28-10-2026, two different Clears.** I had confused them. The photo Clear now only shows
once a photo is loaded, as before. The search box keeps its round × on the right, appears
as soon as there is text, and Safari's own cancel button is suppressed so there is only
one.

**28-10-2026, reading the photo's own EXIF.** A photo from the library usually already
knows where and when it was taken, so the app now reads that and pre-fills the point and
the date. exifr (MIT, 76 KB) is vendored locally rather than pulled from a CDN so it works
offline and adds no third-party request. Dates are shown in WIB. Camera captures still use
the current moment, and a photo without EXIF simply leaves the defaults alone.

**28-10-2026, pasting coordinates.** The search box now accepts a coordinate pair directly.
Decimal pairs like `-0.347755,109.4402867` and hemisphere forms like `0.347S 109.44E` are
recognised before any lookup is attempted, so nothing is sent to Nominatim for a point we
already have. The order is latitude first, and values outside valid ranges are ignored.

**28-10-2026, create did nothing.** The result card was hidden by the previous change and
never shown again — the stamp was drawn but stayed invisible, which looked exactly like a
failure. Fixed, and two related hazards removed: tile loads now give up after seven
seconds instead of hanging forever, and the button reports which stage it is in while a
large photo is processed.

**28-10-2026, one coordinate format.** The app now speaks a single dialect everywhere:
`Lat -0.347711, Long 109.440144`, six decimals, latitude first. That is what the stamp
prints, what the saved-places list shows, and what tapping the coordinate box copies to
the clipboard. Pasting that same line back into the search box resolves it, because the
parser strips the words and reads the pair.

**28-10-2026, copy button.** The coordinate line got a small clipboard icon on the right,
so copying no longer depends on tapping the whole box. The text is rebuilt from the stored
point, which keeps the format identical to what the stamp prints.

**28-10-2026, clearing saved places.** The list footer now has Clear and Close on one row.
Clear drops every entry that is not starred, so a favourite can only be removed by
unstarring it first — a deliberate guard against wiping a place that matters by accident.

**28-10-2026, map position ignored.** Choosing Right did nothing visible because the map
square was always drawn at the left edge of the panel, even though the panel itself spans
the full width. The map and the text column now swap places when Right is selected.

**28-10-2026, attribution prefix removed.** The Ukrainian flag in the corner came from
Leaflet itself — its default attribution prefix carries it — not from Esri. The prefix is
now empty, so only the tile provider line remains.

**28-10-2026, a second template.** Added Card: the map square sits at the top left with a
thin white edge, and the lower left carries a white time badge in blue, the date in bold,
then the address and the coordinate pair, all running beside a thin yellow rule. Text uses
a soft shadow instead of a panel, so more of the photo stays visible. The template is
picked from a new row on the page; Panel remains the default and is unchanged.

**28-10-2026, Card typography.** The Card template now uses the system font, which is what
the reference image used, instead of the Arial kept for the Panel template. Text is also
constrained to roughly the left half of the frame, so the address wraps into two or three
short lines and the right side of the photo stays clear.

**28-10-2026, Card removed.** The second template did not look right and was deleted at
the owner's request. Notes for the future: the reference app gives each template its own
typeface rather than the system font, so a template is a font and layout pair, not just a
different arrangement.

**29-10-2026, first install feedback.** Three findings from the phone. The IPA placed in the
workspace would not open, but the one from the release link installed fine, so the release
is the path to use. Saving reported success while nothing reached Photos: the page sent the
blob URL instead of image data, so the native side received an unusable string. It now
converts the finished JPEG to base64 and sends that. The home screen icon stayed white
because the source PNG had transparent corners, which iOS renders as blank; the app icon
is flattened onto a solid dark background.

**29-10-2026, Android build.** Added an Android app with the same idea as the iOS one: a
WebView that serves the bundled page through WebViewAssetLoader, so it runs from a real
https origin instead of file:// and avoids the usual local-file restrictions. Two native
bridges exist, one per platform, for saving the finished image straight into the gallery.
The APK is signed with a throwaway key generated during the build, which is enough for
sideloading but means every rebuild is a fresh identity.

**29-10-2026, HEIC without the wait.** Android browsers cannot decode HEIC, which is why
the same page worked on an iPhone and failed on a Galaxy S21. A HEIC converter is now part
of the page and loads only when needed. The first version hung with the spinner running, so
photo loading was rewritten: HEIC is converted before decoding rather than after a failure,
each step has a time limit, and the status line names the step. A photo that genuinely has
no GPS, confirmed in the Samsung gallery, now simply leaves the point empty.

**29-10-2026, the real cause of empty coordinates.** Since Android 10 the system redacts
location tags inside photos from any app that does not hold ACCESS_MEDIA_LOCATION. We never
asked for it, so ExifInterface and the MediaStore latitude column always came back empty —
no amount of re-reading the file could fix that. The manifest now declares
ACCESS_MEDIA_LOCATION and the gallery read permission, both are requested at runtime, and
the app says so on screen ("Foto tidak menyimpan lokasi") instead of failing silently when
a photo genuinely has no location.

**29-10-2026, NaN coordinates.** The Samsung file carries GPS tags filled with zeros, which
decode as NaN rather than null. The old check (`typeof x === "number"`) passes for NaN, so
the app tried to pin a non-existent point and the result looked empty. All three paths —
browser EXIF, Android bridge, and native reader — now share one rule: finite numbers and
not 0,0, otherwise the photo is reported as having no location and the point stays manual.

**29-10-2026, full audit.** Read every file end to end. Findings worth fixing:

1. The service worker deleted the offline tile caches on every update, so "offline maps"
   quietly stopped working after each deploy. Tile caches are now preserved.
2. A slow address lookup could overwrite the address of a newer point. Both the lookup
   and the EXIF reader now carry a sequence token and ignore stale answers.
3. `heic2any.min.js` was never cached, so HEIC conversion failed offline. Added.
4. Android decoded the photo on the UI thread — a big photo could freeze the app (ANR).
   Decoding now runs on a background thread.
5. Android received the finished photo as one multi-megabyte string, past the binder
   limit. The page now sends it in 400 KB chunks and the app reassembles it.
6. Cosmetics: page language set to English, duplicate header-icon and clear-button rules
   removed, dead styles dropped, version marker synced to v42.

Left alone on purpose: the iOS save path (proven working on the phone), the WIB-only
clock (correct for the owner), and the hand-rolled EXIF writer (verified byte-exact
earlier).

**29-10-2026, web cannot read Samsung locations.** A browser has no access to the Gallery
database or the Google account, so a Samsung photo whose file carries no GPS will never
autofill on the web — that is a platform limit, not a bug. The Android app covers it
through the MediaStore fallback. For the web, a "Use current location" button now appears
whenever the photo has no location, filling the point from the phone's GPS in one tap.

**29-10-2026, IPA frozen.** The installed IPA shows a blank map while the same page works
in Safari, and the owner asked that the IPA no longer be touched. The iOS workflow is
disabled (renamed to `ios.yml.disabled`), so future web or Android work cannot rebuild or
replace it. The release IPA stays exactly as it is. Suspected cause, not acted on: the app
bundles the page but still fetches map tiles from the internet, so a blank map in the
field most likely means no signal at that moment — needs confirmation from the phone.

**29-10-2026, blank map in the IPA.** The bundle was complete, so the cause was the
delivery, not the files: the page ran from `file://`, which WebKit restricts more than
Safari tabs. The app now serves its own page over `http://127.0.0.1` from a tiny built-in
server (no dependency), so tiles, search, cache and the service worker behave exactly like
the web version, with `file://` kept only as a fallback. `NSAllowsLocalNetworking` covers
the local HTTP. The page also shows an online/offline dot under the map, and an offline
stamp still prints coordinates and time instead of failing.

**30-10-2026, camera GPS never locks in the IPA.** Two faults, both mine. The app declared
the location usage text but never requested authorization, and WebView GPS often hangs
without ever calling back. The app now asks for location permission at startup and takes
the fix natively through CoreLocation, reporting back to the page over a `getLocation`
bridge with denied/timeout/unavailable states. The page uses the bridge only inside the
iOS app; web and Android paths are untouched.

**30-10-2026, slow GPS lock.** The first version asked for best accuracy from a cold
start, which can take half a minute. Changed to ten-meter accuracy, continuous warm-up
from app launch, instant answer from a fix younger than two minutes, first reasonable fix
(<=150 m) accepted instead of waiting for perfect, and the last fix sent on timeout rather
than an error. Swift only, so just the IPA rebuilds.

**20-11-2026, camera and repeat photos in the IPA.** Three reports, two causes. The camera
went through the WebView's file input, which in WKWebView reuses the same file reference,
so a second shot often produced no change event — the photo "was not recorded" and the
clock stayed at the first time. The camera is now native (UIImagePickerController), the
result is written to a temp file served by the built-in local server, and the page loads it
through a cache-busted URL, which also forces the clock to refresh on every shot. The third
report was real: saving through UIImage re-encoded the image and dropped EXIF. The save path
now writes the original JPEG bytes via PHAssetCreationRequest, so GPS and time survive.

**20-11-2026, clock stuck.** My bug: when I added the native GPS bridge I put its early
`return` above the clock code, so inside the iOS app the clock was only set once at page
load. It is now written first, before any GPS branch.

**20-11-2026, captures that never arrive.** Hardened the camera hand-off: the file name is
now unique per shot (the shared temp name could be overwritten while the page was still
reading it), the capture is read from `originalImage`, then `editedImage`, then the raw
`imageURL` bytes, and every failure now reports back to the page instead of returning
silently. The page waits until the camera sheet is fully dismissed before loading the file,
and old temp captures are cleaned up. Version 1.2.

**16-12-2026, multi-photo mode.** The web and Android library pickers now accept up to ten
photos. The iOS picker uses PHPicker with a ten-photo limit. Batch processing is
sequential to avoid holding many full-resolution bitmaps in memory; all photos use one
shared map point, while each keeps its own EXIF date/time. Each result has its own Save
button. Android/iOS native pickers send converted JPEGs through a local URL bridge.

**16-12-2026, batch support follow-up.** Native Android and iOS photo pickers support up
to ten selections. Photos are converted/served one at a time to avoid memory spikes; date
and time are preserved per file, while location is shared across the batch. Results show
one preview and Save button each. This release is version 1.5.

**17-12-2026, compact UI and batch fix.** The page was rebuilt as a short mobile flow:
compact sticky action bar, cropped photo preview with a thumbnail strip for batches,
shorter map, one-line address/coordinates, denser stamp controls, and two-column batch
results. The batch crash (`item.file.name` on native items, which carry URL data instead
of File objects) is fixed with one canonical name/index path; one failed photo no longer
discards the rest of the batch. Version 1.6.

**17-12-2026, modern compact shell (1.7).** Redesigned the page as a phone-native flow:
sticky translucent header with live connection pill, numbered Photos / Location / Stamp /
Result sections, direct Camera and Library segmented actions, thumbnail strip for batches,
shorter map, segmented map controls, a sticky create action, and a horizontal result tray.
Fixed the native-batch crash where results read `item.file.name` even though native items
carry a URL and name. One failed batch item no longer discards successful results.

**17-12-2026, main tabs (1.8).** Split the compact page into Create, Location, and Results
tabs in the sticky header. Create holds photos and stamp settings; Location holds search,
map, coordinates, and saved places; Results holds the finished image or batch tray and a
badge count. Missing GPS now guides the user straight to Location, and a finished stamp
opens Results. Leaflet is invalidated when the map tab becomes visible.

**17-12-2026, readable controls and automatic stamp size (1.9).** The settings grid was
cramped at phone width and the sticky Create button could remain disabled after a native
batch selection. Controls now use two comfortable columns, batch preview no longer
duplicates the thumbnail strip, and every selection path re-enables Create. Stamp size is
automatic by source and orientation: camera 100%, gallery portrait 85%, gallery landscape
150%; it reapplies per photo during batch rendering. Version 1.9 is verified with a
two-photo portrait batch (slider 85%, Create enabled, two results, no console errors).

**17-12-2026, mixed batch sizing and reliable saving (1.10).** Batch rendering now reapplies
the source/orientation stamp-size rule to every photo: native camera 100%, gallery portrait
85%, gallery landscape 150%, unless the user manually moves the slider for that selection.
Native saves report completion back to the page, individual results show Saving/Saved or
Retry, and a Save all photos action saves the whole batch in sequence on native apps (or one
multi-file share sheet on web where supported).

**17-12-2026, roomier modern UI (1.11).** Applied one spacing and type scale across the
app: 16 px page rhythm, 16 px panel padding, 54 px primary controls, 50 px search, 38 px
segmented buttons, and 14–16 px control text. Settings moved to comfortable two-column
rows, the map and preview gained breathing room, and the sticky action remains one tap
away. Batch behaviour and auto-sizing from 1.10 are unchanged.

**17-12-2026, result viewer and coordinate source (1.12).** Results now open in a preview
viewer with Save and Edit; editing reloads that source photo into Create and replaces only
that result. Batch coordinates can use one shared map point (optionally jittered within
0/10/25/50 m) or each photo's own EXIF GPS, falling back to the shared point when needed.
Selected batch thumbnails can be reselected or removed. The sticky bottom action is
contextual: Create on the Create tab, hidden on Location, and Save all/Save on Results
instead of a second save button. All field labels, including Size, use the same small
title style. Verified in Chromium with mixed portrait/landscape files, radius jitter,
EXIF-mode distinct coordinates/times, viewer/edit flow, thumbnail removal, and no console
errors.

**17-12-2026, one contextual bottom action (1.12.1).** The sticky bottom button is now the
only save-all control: Create on the Create tab, hidden on Location, and Save all/Save on
Results. The separate in-panel Save all button is suppressed, as is the duplicate single
Save button while Results is active.

**17-12-2026, landscape panel and EXIF-first batch (1.13).** Landscape stamps no longer
stretch edge-to-edge: panel width is capped from photo height so text and map stay
proportional. Batch coordinate source defaults to each photo's EXIF GPS, with the shared
map point as fallback; map-point mode includes a 0-10/25/50 m random disk (default 25 m,
not a fixed ring). Selected thumbnails can be reselected, previewed, or removed; result
viewers support previous/next buttons, swipe, and arrow keys. Stale async photo loads are
token-guarded after Clear, and a single render waits for its address lookup before drawing.

**17-12-2026, exact-duplicate points and centred landscape (1.13.1).** Batch Photo EXIF is
now the default. Results record whether their point came from EXIF, the shared map point,
or a fallback scatter; when several photos lack GPS, their shared fallback is scattered
inside the selected radius instead of repeating one coordinate exactly. Android photo
picker reads use `setRequireOriginal` plus MediaStore fallbacks so picker copies do not
strip per-photo GPS. Landscape stamp panels are centred horizontally and width-capped
from photo height. Clear now invalidates stale async photo loads, thumbnails open the
source viewer, and the result viewer supports previous/next buttons, swipe, and arrow keys.

**17-12-2026, identical batch points traced (1.13.2).** Two `effectivePoint` definitions
existed; because function declarations hoist, the later copy silently replaced the first
and ignored the Photo-EXIF fallback jitter option, so several no-GPS photos could receive
the exact shared point. Removed the duplicate helpers/handlers. Photo EXIF is now the
default, with shared-point fallback only for missing GPS and a 0-25 m scatter when more
than one photo needs it; result previews label the point source. Android picker reads now
request the original media URI and MediaStore fallback is restricted to the matching media
ID/date, instead of accepting an arbitrary first row. Landscape panels are centred.


**17-12-2026, iOS gallery coordinates read from PHAsset (1.13.3).** Photos picked
from the iOS gallery could report no coordinates even when the photo itself has
a location. The picker never requested Photo Library read access, so PHPicker
results carried no assetIdentifier and the app only received the file copy from
`loadFileRepresentation(public.image)`, whose location metadata iOS may strip
or transcode away, especially for HEIC. The app now requests read access before
opening the picker, takes latitude, longitude, and creation date from
`PHAsset.location` and `PHAsset.creationDate` as the primary source, and keeps
file EXIF GPS as fallback. If access is denied or limited, the picker still
opens and photos without coordinates fall back to the shared map point as
before. The picker also asks for the current asset representation instead of
automatic transcoding. Android behaviour is unchanged.

**18-12-2026, last identical-point path closed (1.13.4).** Fallback scatter used
to require more than one no-GPS photo in the batch (`missingGpsCount > 1`), and
the shared point is auto-filled from the first readable photo GPS, so a single
unreadable photo received that first photo's exact coordinate. Radius 0 also
made every fallback point identical, and random scatter could land arbitrarily
close to the shared point. Fallback photos now always scatter per photo with a
minimum distance visible at stamp precision (fallback radius at least 10 m even
when 0 is selected), and each scattered point is checked against every other
point in the batch at 6-decimal precision so no two results share an exact
coordinate from the fallback path. Photos with real GPS keep their own
coordinate untouched. Result labels now read "GPS foto", "titik bersama +
sebaran", or "titik bersama". Verified by extracting the batch logic and
simulating mixed batches: before, one no-GPS photo duplicated the first photo
exactly and radius 0 duplicated all; after, 4000 simulated batches across
radius 0/10/25/50 produced no duplicate points.

**18-12-2026, per-photo batch settings (1.13.5).** Tapping a batch thumbnail
now selects that photo (it no longer opens the source viewer) and shows a
"Foto terpilih" panel under the preview. Each photo can override the batch:
point source (follow batch, photo GPS, shared point with scatter, shared
point exactly, or a manual latitude/longitude, including "Pakai titik peta"
to copy the current map point), stamp date and time, and stamp size. A
"Kembali ke batch" button clears the override. Overrides apply only to the
selected photo; batch rendering, the point-source label ("titik manual foto
ini", "titik bersama persis (foto ini)", and friends), the shared-point
requirement, and duplicate avoidance all honour them. Verified by extracting
the point logic and simulating a mixed batch: manual, exact-shared, scatter,
fallback, and GPS photos each landed on their chosen point with honest labels
and no other photo changed.

**18-12-2026, per-photo panel fixes, first-photo point, auto time (1.13.6).** The
selected-photo panel in the Create tab no longer overflows phone width: source
choices wrap inside the panel, long file names wrap, and the manual coordinate
and date fields stay inside the screen (verified at 390 px, no horizontal
overflow). Manual latitude/longitude now start from the selected photo's own
GPS or the shared point, never an unrelated default, and date/time start from
the photo's original time; photos without EXIF leave them empty to fill in.
New per-photo source "Ikuti koordinat foto pertama": the photo uses the first
batch photo's coordinate with a random scatter inside a 0-25 m radius, at
least about 5 m away and never exactly equal to the first photo or any other
batch point, labelled "koordinat foto pertama + sebaran 0-25m"; the choice is
disabled with a note when the first photo also has no coordinate. New stamp
time mode: Manual per photo as before, or Auto, where time starts from the
first photo or the set time and each following photo shifts randomly 3 to 7
minutes in batch order, never equal to the previous photo.

## Where things live

`index.html` holds the whole app. `tools/stempel_foto.py` is the batch version.
`tools/exif-writer.js` is the EXIF writer that also gets inlined into the page.
`manifest.json` and `sw.js` make it installable and cacheable. Icons come in five sizes.

## Rolling back

Every change is a commit. To return to an earlier state, check out that commit and push.
The site rebuilds from `main` within a minute.

## Quick check

```bash
.venv/bin/python tools/stempel_foto.py --image contoh-foto-uji.jpg --out /tmp/uji.jpg \
  --lat -0.019964 --lon 109.337110 --datetime "2026-10-28 08:11"

.venv/bin/python -c "import piexif;print(piexif.load('/tmp/uji.jpg')['GPS'])"
```

**18-12-2026, simplified batch defaults (1.13.7).** Create now shows four
batch settings only: date, time, coordinate, address. One batch date for
every photo, filled from the first photo and editable once. One batch
coordinate, filled from the first photo, editable or set on the map; every
photo gets a random point inside a 0-25 m radius with a visible minimum
distance, never exactly equal to another photo. The address follows the
batch coordinate and is the same for every photo, refreshed from that
coordinate, so small per-photo scatter cannot change it. Stamp time
defaults to Auto, shifting randomly 3 to 7 minutes per photo in batch
order from the start time, with Manual available. The confusing source
buttons (batch/GPS/scatter/shared/manual/first photo) no longer sit in the
main flow; per-photo settings remain collapsed as an escape hatch and
photos without EXIF stay marked. Stamp font size rules are unchanged.
Clarified the same day: those batch defaults are mainly for photos without
EXIF. A photo with EXIF keeps its own date, time, coordinate, and address
unless changed; only missing data is filled from the batch settings, which
are seeded from the first photo with data or set by the owner.

**18-12-2026, main photo anchor, cleaner UI (1.13.8).** Long explanatory
text was removed from the Create batch and selected-photo panels; short
labels only. Any photo in the batch can be made the main photo from the
selected-photo panel ("Jadikan foto utama"); its thumbnail is marked
"★ Utama". Batch defaults for photos without EXIF (date, coordinate with
0-25 m scatter, address, auto start time) now follow the main photo
instead of always the first in order. Removing the main photo moves the
anchor to the next photo with data. EXIF photos still keep their own
metadata unless changed, and stamp font size rules are unchanged.

**18-12-2026, clear main photo, drag order (1.13.9).** The owner reported
the main-photo choice was unclear and other photos did not follow its date
and time spacing. Cause in 1.13.8: the "Jadikan foto utama" button sat
inside the collapsed selected-photo panel, the main mark was small caption
text truncated with the file name, and auto time only advanced between
photos without a date, so the sequence did not follow batch order. Now the
main photo has a large amber outline, "UTAMA" badge, and star button on
its thumbnail, plus a visible "Utama: foto N" bar with a set-main button
above the strip. Thumbnails show order numbers and can be dragged (touch
or mouse) to reorder the batch; the auto time sequence (random 3-7 minutes
per step) and result order follow the new order, anchored on the main
photo's date and start time. Manual per-photo settings are still honoured
and marked "manual". No long explanatory text; stamp font size rules are
unchanged.

**18-12-2026, easy reorder (1.13.10).** The owner reported dragging was
very hard. Cause in 1.13.9: 68px thumbnails with touch-action none, so the
strip could not scroll from a thumbnail, a 14px threshold with only the
dragged thumbnail moving and no sibling shift or edge auto-scroll, small
star/remove targets, and a click firing after drag. Now thumbnails are
84px, each has a large drag handle that lifts immediately, long-pressing a
thumbnail also lifts it with a scale and shadow, siblings shift to show the
drop place, the strip auto-scrolls at the edges, and the click after a drag
is suppressed. Big "◀ Geser" and "Geser ▶" buttons under the strip move the
selected photo one step per tap, no drag needed. Order numbers stay
visible and the auto time sequence (random 3-7 minutes) follows the new
order. Tested in headless Chromium at 390px: handle drag moved a photo two
places with siblings shifting, move buttons moved it left and right, and
document width stayed 390. No long explanatory text; stamp font size rules
are unchanged.

**18-12-2026, first photo is the anchor, bigger clean thumbnails,
date/time fix (1.13.11).** The owner reported thumbnails were too small
and crowded with icons, and most seriously that changing the date and
time did not change the stamp. Cause of the date/time bug: photos saved
from WhatsApp into the gallery still carry a creation date, so every
batch item had a date and the render always used the photo's own date,
ignoring the panel date and start time the owner set; the single-photo
render also overwrote the panel date with the photo date on every run.
Reproduced headless: panel set to 20 Dec 2026 10:00, results still
stamped 17 Dec with the old times. Now editing the panel date or time
marks it as owner-set: photos without GPS follow the panel date with
auto spacing of a random 3-7 minutes in batch order, complete-EXIF
photos keep their original metadata, and per-photo manual dates are
still honoured. Same test after the fix: no-GPS photos stamped
20 Dec 10:07 and 10:11, the EXIF photo unchanged. The first photo in
batch order is now automatically the anchor; manual main-photo choice
(star buttons, main bar, set-main buttons, UTAMA badge) is removed, and
moving another photo to first moves the anchor with it. Thumbnails are
116px and clean: only the order number, a "tanpa EXIF" caption when
there is no GPS, and the small remove button. Reordering is tap the
photo, then the big "◀ Geser" / "Geser ▶" buttons; long-press drag
still works. Tested headless at 390px: thumbnails 116px, no star,
handle, or main bar, tapping the third photo and moving it to first
moved the panel date, time, and coordinates to that photo, document
width stayed 390. No long explanatory text; stamp font size rules are
unchanged.

**18-12-2026, panel date/time really wins, touch drag, camera hang
(1.13.12).** The owner reported three things on 1.13.11: photos saved
from WhatsApp into the gallery that morning still stamped with today's
date and the photo's own time after he set yesterday in the panel,
dragging to reorder did not work, and taking a photo with the camera
stuck forever on "Loading photo…". Causes, all reproduced: (1) the
panel manual flag only listened for the "input" event, which the iOS
native date/time picker in WKWebView does not reliably fire, so the
gallery save date (PHAsset creationDate, sent as millis even without
GPS) kept winning; reproduced headless with a change-only event, panel
17 Dec 10:00, results still 18 Dec 08:01-08:03. The page now also
listens for "change" and, more robustly, compares the panel value with
the last value the app itself filled in, so any owner edit wins
regardless of events. Same test after the fix: 17 Dec 10:00, 10:06,
10:10 in batch order. (2) Touch drag never lifted: the thumbnail strip
scrolled horizontally and any movement over 10px before the 240ms
long-press cancelled the drag. Thumbnails now use touch-action pan-y
and a horizontal move lifts the photo immediately; verified with real
touch events in headless Chromium, order changed and the auto time
sequence followed the new order. Move buttons remain. (3) The camera
path referenced an undefined variable in the image onload handler, so
it threw before hiding the loading text; the photo never attached.
Fixed, with a 20-second load timeout that reports an error instead of
hanging, and the Swift side now encodes and downscales the camera
photo (max 3000px) off the main thread. Camera test in the harness:
photo attached, loading hidden, Create enabled. The real iPhone
camera cannot be exercised from here; the Swift change compiles in the
build-ipa workflow. Stamp font size rules unchanged.
The per-photo panel also no longer shows its data when a photo is
tapped: tapping only selects the photo for reordering, the four batch
settings stay primary, and per-photo settings hide behind one small
"Atur foto ini" button, closed again on every selection.
The four batch settings (date, time, coordinates, address) now show
prominently in the Create tab above the preview and the Create button,
for a single photo as well as a batch, without tapping a photo or
opening any folded panel.

**18-12-2026, grid like arranging PDF pages, photo window (1.13.13).**
The owner reported on 1.13.12 that he could not scroll to see the other
photos and dragging still did not work, and that the preview of the
first photo appeared far below. Cause: thumbnails used touch-action
pan-y inside a horizontal strip, which kills horizontal scrolling of
the strip, and a horizontal move immediately became a drag, so scroll
and drag fought each other. At his suggestion the strip is gone:
photos now sit in a wrapping three-column grid like arranging PDF
pages, all reachable with ordinary page scrolling, no horizontal
scroll at all. A plain swipe scrolls the page; a long press (380ms)
lifts the photo, dragging moves it in two dimensions across rows
while the others shift to make room, releasing drops it; move buttons
remain. Tapping a thumbnail opens a full-screen photo window with a
clear close button, "Foto N dari M" position, and left/right move
buttons to reorder from inside the window; closing returns to the
grid with the new order. The preview now sits directly under the grid,
above the move buttons and the four batch settings. Verified with
touch events in headless Chromium at 390px with eight photos: grid
3 columns x 3 rows, strip scroll width equals client width (328),
document width 390, preview top 680 bottom 812 inside the 844px first
screen, swipe scrolled the page to scrollY 341 with order unchanged,
long-press drag moved photo 1 from row one to row two (order wa-2,
wa-3, wa-4, wa-5, wa-1, wa-6, wa-7, wa-8), tap opened the window,
its move button reordered, close returned to the grid, and the move
buttons under the grid also reordered. Stamp font size rules
unchanged.

**18-12-2026, save date must not win, simple camera (1.13.14).**
The owner reported the stamp still always used the save date and save
time of WhatsApp photos stored in the gallery, despite 1.13.12 and
1.13.13. Root cause: Swift sent PHAsset.creationDate as `millis` for
every library photo, and the page treated it as the photo's own date,
so panel edits only won when edit detection happened to fire. Now
Swift sends the gallery save date separately as `savedMillis`, only as
the panel's initial fill; `millis` is set only when the photo has GPS
or a real EXIF date. The page likewise gives a photo a `date` only
when it has GPS; photos without EXIF always follow the panel date and
start time with the 3-7 minute auto spacing, whatever events the iOS
picker fires. Inside the native app the page no longer registers the
service worker and clears old page caches, and Swift loads
index.html with a version query, so an old cached page cannot be
served after an update. Camera photos are now simple: no batch
heading, no auto time spacing choice, no first-photo coordinate
button, no per-photo panel, no move bar; just photo, date, time,
coordinates, address, create. Scatter and 3-7 minute spacing remain
gallery-batch only. Verified headless at 390px with the exact iOS
payload shape: three WhatsApp photos saved 18 Dec 08.01-08.03, panel
set to 17 Dec 10.00 with no input/change events, stamped
2026:12:17 10:00, 10:03, 10:08; EXIF-complete photos kept
2026:12:15 10:30 and 10:40 despite the panel; camera mode hid all
batch controls. Stamp font size rules unchanged.

**18-12-2026, one date/time location, per-photo edit only in Results
(1.13.15).** The owner reported date and time still did not change
after being set. Proven root cause: date/time settings existed in two
places in Create, the batch panel and the per-photo panel, and batch
render prioritised the per-photo date, then the photo's own date, and
only then the batch panel, so the panel the owner set could lose to
the other panel. Swift could also still send the gallery save date
(PHAsset.creationDate) as `millis` for GPS photos. Now Create has
exactly one date/time location (Date, Start time, Latitude/Longitude,
Address); the per-photo panel is removed from Create and per-photo
editing lives only in Results behind an English "Edit this photo"
button on each result card, after the result is visible. All UI
labels are English again. Render reads the panel at the moment the
create button is pressed and a user-changed panel always wins over
any photo date; the panel shows the stamp date/start that will be
used. Swift never sends creationDate as `millis`; `millis` is only a
real EXIF date from the file, `savedMillis` is only the panel's
initial fill. Panel wall time is WIB and stored as its UTC instant,
so EXIF and preview agree whatever the device time zone. Verified
end-to-end in headless Chromium at 390px with the iOS payload shape:
three WhatsApp photos without GPS saved 18 Dec 08.01-08.03, second
photo selected and preview window opened, panel then set to 17 Dec
10.00 with no input/change events; final EXIF dates read back from
the stamped files were 2026:12:17 10:00, 10:06, 10:13 (gaps 6 and 7
minutes), no save date/time leaked. Exactly one date and one time
input exist in Create and no Indonesian UI labels remain. "Edit this
photo" on result 2, set to 16 Dec 09.30 with no events, changed only
that result to 2026:12:16 09:30. Stamp font size rules unchanged.

**19-12-2026, single-photo point, camera mode, offline pill, EXIF carry (1.13.16).**
Code review turned up four verified defects. (1) A single gallery photo chosen in
the native apps (or a batch whittled down to one) ignored the point the owner set:
`render()` overwrote `lat`/`lon` with `item.gps` whenever `coordMode === "photo"`
or not editing, and `coordMode` can never be `"photo"` since that selector was
removed in 1.13.7. Now the photo's own GPS is only a fallback when no valid point
exists, so map taps, typed coordinates, search, and marker drags stick. Verified
headless: photo at -0.1/109.4, changed to -1.234567/110.123456, result EXIF reads
-1.234567/110.123456. (2) Simplified camera mode only applied to the iOS native
camera: `loadPhoto(f, true)` never set `cameraSingle`, and Android camera photos
arrive through `geostampSetBatch` which always reset it to false. Now both paths
detect `source === "camera"` (single), hiding batch controls and the auto-time
choice; verified headless that the web camera shows "2. Time" with no batch heading
or auto time. (3) The offline pill carried a 335 px sentence inside a nowrap flex
item, collapsing the brand to 0-11 px at 390/360/320 px and overflowing at 320.
It now reads "● Offline" with the explanation in the tooltip; brand is 150 px wide
at all three widths and no horizontal overflow. (4) The EXIF writer could round
seconds to 600000/10000 (60 seconds) on coordinates ending near :59.99999; it now
rounds to 4 decimals and carries 60s/60m up. Verified 0 overflow across the samples
and inline writer still byte-identical to tools/exif-writer.js. Also left-over
Indonesian search messages ("mencari…", "tidak ditemukan", "pencarian gagal") are
English again, `selectBatchItem` revokes the previous photo object URL and no
longer lets a stale selection hide the newer one's loading state, and the single
photo point-source label no longer claims "map point + ±25m scatter" for a photo's
own GPS. Version 1.13.16. Rollback: `git revert` this commit.

**19-12-2026, hasil batch jadi Blob, cache alamat/tile, tombol Save all, kamera native (1.13.17).**
Batch 2 of the review. (a) Fixes the 1.13.16 follow-up: the Android camera flag was
read before `photoBatch` was replaced, so `source === "camera"` single photos still
showed batch controls. The check now runs after the batch is populated, and a headless
test with `geostampSetSingleUrl(..., "camera")` confirms the simple layout and
`Create Stamps` hidden batch fields. (b) Batch results are no longer kept as base64
strings plus data URLs: each output now holds a `Blob` and one object URL, and base64
is only produced on demand inside `saveBatchImage` for the Android/iOS native bridges.
Old URLs are revoked when a selection, batch, output or edit is replaced (single
render, batch render, `finishEditIfNeeded`, `clearAll`, `loadPhoto`, `loadPhotoBatch`,
`geostampSetPhotoUrl`, `geostampSetBatch`). Verified 2-photo batch renders both images
as `blob:` URLs, opens the viewer, edits the first card (new blob URL, second card URL
untouched), and still reloads the card images. `renderSingle` also keeps a lazy single
`lastBlob` for the single-result Save/share path. (c) `#saveall` had `display:none
!important`, so the explicit Save all button under batch cards could never appear even
though JS toggled it; removed `!important` so results-tab card saving shows it (the
fixed action bar still has its Save all button too). Verified computed display `block`
and non-zero size in a 2-photo batch. (d) Network: `reverse()` now has an in-memory
address cache for points within ~150 m (max 120 entries) and skips Nominatim while
offline; a 3-photo GPS batch near two areas made 3 lookups before (initial + 3) and now
only 1 extra lookup after the initial seed (verified `delta === 1`). `cacheTiles` now
caches only the zoom levels of the active `Zoom` mode (Close 19+18, Wide 17+16+15, Auto
19+18+17), skips `saveData`, fetches four tiles in parallel, and trims Cache Storage to
600 tiles (oldest first). `loadTile` timeout is 4.5 s and no longer retries on timeout;
it retries only fast network errors, and `bestMap` remembers the successful
zoom/basemap combo per 1 km area (so batches over the same area skip failed combos).
Headless tile-route test confirms cache entries for zooms 19, 18 and 17 and all map
renders still succeed without JS errors. Version 1.13.17, service worker cache
`geostamp-v73`. Rollback: `git revert` this commit.


**19-12-2026, hardening iOS/Android, versi seragam, uji smoke Playwright (1.13.18).**
Batch 3 closes the review's safety and process gaps. (a) iOS `LocalServer` now binds
`NWListener` only to loopback via `NWParameters.requiredLocalEndpoint =
127.0.0.1:<port>` (previously all interfaces on 18923-18925), and `/__photo/` only
serves `geostamp-*.jpg` names with no slash, backslash or `..` (403 otherwise).
Photos picked from PHPicker are staged as `stage-*` files, decoded one at a time on a
serial `photoQueue` and downscaled/rotated by ImageIO to max 3000 px
(`CGImageSourceCreateThumbnailAtIndex`) instead of loading each full-resolution
bitmap; the intermediate `.photo` temp file is removed, stale `stage-*` cleaned, and
`CGImageDestinationFinalize` is checked. (b) Android `prepare()` now recycles both the
decoded bitmap and the rotated copy in `finally`, deletes the `source-*.tmp` copy
after use, restricts `PhotoPathHandler` to `picked-*.jpg`, removes unused `kirimMeta`,
and clears `picked-*`/`source-*` cache files older than a day. (c) Web accessibility
cleanup: removed `maximum-scale=1` so pinch-zoom works again, thumbnail button
aria-label now says "Preview <name>" (it opens the preview window, not a selector),
and deleted a duplicated `console.error`. (d) Version now has one source (`VERSION`)
checked by `tools/check-version.sh` against `index.html` meta+header, Swift `?v=`,
`app/project.yml` `MARKETING_VERSION` and Android `versionName`; both native workflows
run that check after checkout, and their path filters now include `sw.js` and the
check script. Aligned stale native versions: iOS project 1.13.18 (build 72), Android
versionName 1.13.18 / versionCode 72. (e) Added `tests/smoke.js` (Playwright headless,
local server, fake PNG tiles, fake Nominatim JSON, service worker blocked so network
is deterministic): checks version display, offline pill at 390/360/320 px, web camera
simple mode + EXIF, native camera simple layout, user-chosen coordinates surviving in
single gallery/camera renders, 2-photo batch blob URLs + Save all + viewer + edit
replacement, and 3-photo GPS batch address cache + 75-tile cache. `.github/workflows/
tests.yml` runs it on pushes/PRs touching web/tests files. Local run: all checks passed
(`node tests/smoke.js`). Version 1.13.18, service worker cache `geostamp-v74`.
GitHub Actions for commit 40d00fb all passed: `build-apk`, `build-ipa`, `smoke-test`,
and `pages-build-deployment`.
Rollback: `git revert` this commit.

**19-12-2026, naik versi ke 2.0.0.**
Batch 1–3 (Blob output + cache jaringan, hardening iOS/Android, uji smoke) cukup besar
untuk disebut rilis mayor. `VERSION`, meta/header web, query Swift, `MARKETING_VERSION`
iOS, `versionName` Android kini `2.0.0`; build number iOS/Android 73, service worker
cache `geostamp-v75`. Sudah diuji otomatis lewat `node tests/smoke.js` dan
`sh tools/check-version.sh`; uji manual di perangkat asli belum dilakukan.
CI untuk commit 0e89235 (`smoke-test`, `build-apk`, `build-ipa`, `pages-build-deployment`) semuanya lulus.
Rollback: `git revert` commit ini.

**20-12-2026, rilis GitHub v2.0.0 dibuat.**
Unduhan artifact Actions gagal dibuka sebagian pengguna, jadi APK/IPA 2.0.0 dari run
`0e89235` diunggah juga sebagai aset rilis `v2.0.0` (`GeoStamp-2.0.0.apk`,
`GeoStamp-2.0.0.ipa`) agar bisa diunduh langsung tanpa masa kedaluwarsa artifact.
Tautan aset terverifikasi HTTP 200. Rollback: hapus rilis `v2.0.0` di GitHub.
