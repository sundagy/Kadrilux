# Packaging Kadrilux

The desktop ID is `io.github.sundagy.Kadrilux`. Use the same ID in Qt, desktop files, the application icon, AppStream metadata and the Flatpak manifest. Validate the installed desktop entry and metadata before submission.

## Arch Linux and CachyOS

The [PKGBUILD](arch/PKGBUILD) builds the pinned public preview using the system Qt and Exiv2 libraries. It checks the source archive and each bundled Rust crate against the lockfile. The recipe runs the Rust tests and starts the viewer offscreen to test thumbnail generation.

Install the Arch build tools (`base-devel`) first. Run the following in a disposable build directory as an ordinary user. Review the recipe before running it. The `-s` option asks pacman to install any missing build dependencies.

```sh
work=$(mktemp -d)
cp packaging/arch/PKGBUILD "$work/"
(cd "$work" && makepkg -s)
ls "$work"/*.pkg.tar.zst
```

This recipe can be built locally without a package repository. Its presence here does not indicate inclusion in AUR or CachyOS. When updating a release, regenerate `.SRCINFO` with `makepkg --printsrcinfo > .SRCINFO` from the recipe directory.

## Standalone Flatpak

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

## Desktop preview downloads

GitHub Actions build artifacts do not appear in the Assets section of a release automatically. Use the same application commit for every platform. For a universal macOS preview, dispatch [Package macOS release](../.github/workflows/mac-package.yml) with the full commit hash on both Apple Silicon and Intel. Each run produces a ZIP with both architectures and tests the native one.

Attach the reviewed Windows ZIP, universal macOS ZIP, Linux Flatpak, any distribution-specific packages, corresponding sources and `SHA256SUMS` to the release. Preserve the macOS bundle structure and symlinks. Check the published downloads against the checksums without signing in. Run [Test a published desktop ZIP](../.github/workflows/test-download.yml) with the release tag and the local ZIP digest on each supported Windows and Mac architecture. Update the download tables in both guides and the release description.

## Release checklist

1. Run the tests on X11, Wayland, Windows and macOS. Check filenames containing spaces and non-ASCII characters, the file picker, and a fresh user profile.
2. Check third-party notices and corresponding source. Sign release artifacts and verify their checksums. On macOS complete signing and notarization with the publisher's identity.
3. Publish reviewed sources and release assets. Verify homepage and screenshot links in the AppStream file. Test the public checkout in a clean build directory.
4. The manifest generator is for standalone builds. Its output includes AI-assisted material and cannot be submitted to Flathub. See the [Flathub requirements](https://docs.flathub.org/docs/for-app-authors/requirements#generative-ai-policy) for the manual submission process and required disclosure. AI assistance was used extensively in the code, tests, documentation and packaging.
5. For [AlternativeTo](https://alternativeto.net/faq/), use the public homepage, a working download link and the screenshots in docs. Only select platforms verified on a native machine.

Suggested listing text

> Kadrilux is a free, open-source alternative to XnView for browsing and organizing local images. Choose a grid of thumbnails or a sortable file table with a single preview. View EXIF data, play slideshows and organize selections without importing a photo library. Switch between English and Russian without restarting.
