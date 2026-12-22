# Packaging Kadrilux

The desktop ID is `io.github.sundagy.Kadrilux`. Use the same ID in Qt, desktop files, the application icon, AppStream metadata and the Flatpak manifest. Validate the installed desktop entry and metadata before submission.

## Flatpak

With flatpak-builder, Python 3.11+ and the Flathub remote available, run these commands from the source directory. Keep the build directory outside the checkout.

```sh
flatpak install --user flathub org.kde.Sdk//6.11 org.kde.Platform//6.11 org.freedesktop.Sdk.Extension.rust-stable//25.08
out=$(mktemp -d)
python3 packaging/flatpak/generate.py "$out/manifest"
cd "$out"
flatpak-builder --user --disable-rofiles-fuse --repo=repo out manifest/io.github.sundagy.Kadrilux.json
flatpak build-bundle repo Kadrilux.flatpak io.github.sundagy.Kadrilux
flatpak install --user --bundle Kadrilux.flatpak
flatpak run io.github.sundagy.Kadrilux
```

The app has read and write access to Pictures for file management. Use the file picker for folders elsewhere. A file shared through a portal may not grant access to its neighbors. The app does not request network access.

## Release checklist

1. Run the tests on X11, Wayland, Windows and macOS. Check filenames containing spaces and non-ASCII characters, the file picker, and a fresh user profile.
2. Check third-party notices and corresponding source. Sign release artifacts and verify their checksums. On macOS complete signing and notarization with the publisher's identity.
3. Publish reviewed sources and release assets. Verify homepage and screenshot links in the AppStream file. Test the public checkout in a clean build directory.
4. For [Flathub submission](https://docs.flathub.org/docs/for-app-authors/submission), generate a pinned manifest with `python3 packaging/flatpak/generate.py /tmp/kadrilux-flathub --commit "$(git rev-parse HEAD)"` at the public release commit. Build the two generated JSON files together, lint, then submit to the Flathub new-pr branch. The local development manifest references a directory and must stay local.
5. For [AlternativeTo](https://alternativeto.net/faq/), use the public homepage, a working download link and the screenshots in docs. Only select platforms verified on a native machine.

Suggested listing text

> Kadrilux is a local image viewer for browsing folders, comparing image dimensions and checking individual pixels. Choose a grid of thumbnails or a sortable file table with a single preview. View EXIF data, play slideshows and organize selections without importing a photo library. The current interface is in Russian.
