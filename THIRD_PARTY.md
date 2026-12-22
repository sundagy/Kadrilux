# Third-party components

Kadrilux uses [Qt 6](https://doc.qt.io/qt-6/gpl.html) and [Exiv2](https://exiv2.org/download) as shared libraries. Their original licenses and copyrights remain in effect. The Rust worker links the crates in Cargo.lock. See [RUST-NOTICES.txt](RUST-NOTICES.txt) for their license information. Regenerate it with Python 3 and `python3 packaging/notices.py` after updating the lockfile.

Before distributing binaries, include the notices, license terms and corresponding source for the versions actually shipped, including distribution patches, build scripts and bundled third-party libraries. Keep the Qt and Exiv2 libraries replaceable. The different platform build workflows produce development artifacts. Review their actual contents before publishing a release.
