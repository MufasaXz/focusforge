# Android updates

For an approved Play release, use `tool/shorebird_android.sh release VERSION+BUILD` with the new Play version code. This registers a release and generates a matching local APK for testing. It uses Flutter 3.50.2 unless FOCUSFORGE_FLUTTER_VERSION is set. Upload the exact signed AAB reported by Shorebird to Play. Keep its symbols private. Neither a regular Flutter build nor the existing secure Flutter bundle script produces a patchable binary.

Test on an internal Play track first. Verify updater availability on that installation. Use `tool/shorebird_android.sh patch VERSION+BUILD` only for a separately approved Dart patch against that exact release. The commands contact Shorebird and may publish artifacts. Verify the destination in the CLI prompt. Stop on unexpected native or asset differences.

The Play configuration disables the GitHub release dialog and manual release link. Dart widgets, animations, text, routing and login UI can be patched. Native code, SDKs, manifests, bundled assets and permission changes require a fresh store release. Keep changes within Play policies and the reviewed app purpose. Do not bypass review or change data collection without appropriate disclosures and consent.

The app checks after the first frame and on later resumes. A staged patch takes effect on the next cold start. A standard Flutter installation needs a store update to the Shorebird build before it can receive patches.
