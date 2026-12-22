use image::{DynamicImage, ImageDecoder, ImageFormat, ImageReader, codecs::jpeg::JpegEncoder};
#[cfg(unix)]
use std::os::unix::fs::{DirBuilderExt, MetadataExt};
use std::{
    fs,
    io::{self, Cursor, Read, Write},
    path::{Path, PathBuf},
    sync::atomic::{AtomicBool, Ordering},
};
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
const MAX_SOURCE: u64 = 96 << 20;
pub fn root() -> Option<PathBuf> {
    #[cfg(windows)]
    let root = PathBuf::from(std::env::var_os("LOCALAPPDATA")?);
    #[cfg(target_os = "macos")]
    let root = PathBuf::from(std::env::var_os("HOME")?).join("Library/Caches");
    #[cfg(all(unix, not(target_os = "macos")))]
    let root = std::env::var_os("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".cache")))?;
    root.is_absolute().then(|| root.join("kadrilux/thumbs-v1"))
}
#[cfg(windows)]
fn stamp(m: &fs::Metadata) -> (u64, u64, u64) {
    use std::os::windows::fs::MetadataExt;
    (m.len(), m.creation_time(), m.last_write_time())
}
#[cfg(unix)]
fn stamp(m: &fs::Metadata) -> (u64, u64, u64, i64, i64, i64, i64) {
    (
        m.dev(),
        m.ino(),
        m.len(),
        m.mtime(),
        m.mtime_nsec(),
        m.ctime(),
        m.ctime_nsec(),
    )
}
pub fn make(
    src: &Path,
    root: &Path,
    force: bool,
    cancelled: &AtomicBool,
) -> Result<(PathBuf, bool)> {
    let check = || {
        if cancelled.load(Ordering::Relaxed) {
            Err(io::Error::other("thumbnail cancelled"))
        } else {
            Ok(())
        }
    };
    check()?;
    // Let Qt image plugins read formats outside the native thumbnail pipeline.
    let ext = src
        .extension()
        .and_then(|x| x.to_str())
        .unwrap_or_default()
        .to_ascii_lowercase();
    if !matches!(
        ext.as_str(),
        "jpg"
            | "jpeg"
            | "jpe"
            | "jfif"
            | "png"
            | "webp"
            | "gif"
            | "bmp"
            | "tiff"
            | "tif"
            | "ico"
            | "tga"
            | "ppm"
            | "pgm"
            | "pbm"
            | "qoi"
    ) {
        return Err("system image plugin".into());
    }
    let f = fs::File::open(src)?;
    let m = f.metadata()?;
    if !m.is_file() || m.len() > MAX_SOURCE {
        return Err("source too large or not regular".into());
    }
    let mut data = Vec::with_capacity(m.len() as usize);
    let mut input = f.take(MAX_SOURCE + 1);
    let mut buf = [0; 65536];
    loop {
        check()?;
        let n = input.read(&mut buf)?;
        if n == 0 {
            break;
        }
        data.extend_from_slice(&buf[..n]);
    }
    if data.len() as u64 != m.len() || stamp(&fs::metadata(src)?) != stamp(&m) {
        return Err("source changed".into());
    }
    let key = blake3::hash(&data).to_hex().to_string();
    let sub = root.join(&key[..2]);
    let mut reader = ImageReader::new(Cursor::new(&data)).with_guessed_format()?;
    if ext == "tga" && reader.format().is_none() {
        reader.set_format(ImageFormat::Tga);
    }
    let png = match reader.format() {
        Some(
            ImageFormat::Png
            | ImageFormat::WebP
            | ImageFormat::Gif
            | ImageFormat::Bmp
            | ImageFormat::Tiff
            | ImageFormat::Ico
            | ImageFormat::Tga
            | ImageFormat::Pnm
            | ImageFormat::Qoi,
        ) => true,
        Some(ImageFormat::Jpeg) => false,
        _ => return Err("unsupported image".into()),
    };
    let dst = sub.join(format!("{}.{}", key, if png { "png" } else { "jpg" }));
    if !force
        && dst
            .symlink_metadata()
            .is_ok_and(|s| s.is_file() && s.len() > 0)
    {
        return Ok((dst, true));
    }
    check()?;
    let mut decoder = reader.into_decoder()?;
    let (w, h) = decoder.dimensions();
    if w == 0
        || h == 0
        || u64::from(w) * u64::from(h) > 48_000_000
        || decoder.total_bytes() > (192 << 20)
    {
        return Err("decode budget exceeded".into());
    }
    let orientation = decoder.orientation()?;
    let frame = DynamicImage::from_decoder(decoder)?;
    check()?;
    let mut thumb = frame.thumbnail(420, 420);
    drop(frame);
    check()?;
    thumb.apply_orientation(orientation);
    let mut builder = fs::DirBuilder::new();
    #[cfg(unix)]
    builder.mode(0o700);
    builder.recursive(true).create(&sub)?;
    let mut tmp = tempfile::NamedTempFile::new_in(&sub)?;
    if png {
        thumb.write_to(&mut tmp, ImageFormat::Png)?;
    } else {
        JpegEncoder::new_with_quality(&mut tmp, 84).encode_image(&thumb.to_rgb8())?;
    }
    tmp.flush()?;
    if stamp(&fs::metadata(src)?) != stamp(&m) {
        return Err("source changed before publish".into());
    }
    check()?;
    tmp.persist(&dst)?;
    Ok((dst, false))
}
/// Approximate eviction on a background thread. Only manage this version's cache files.
pub fn trim(root: &Path, limit: u64) -> io::Result<()> {
    let mut files = vec![];
    let mut total = 0;
    for bucket in fs::read_dir(root)?.flatten() {
        let name = bucket.file_name();
        let Some(prefix) = name
            .to_str()
            .filter(|s| s.len() == 2 && s.bytes().all(|b| b.is_ascii_hexdigit()))
        else {
            continue;
        };
        if !bucket.file_type()?.is_dir() {
            continue;
        }
        for entry in fs::read_dir(bucket.path())?.flatten() {
            let path = entry.path();
            if !matches!(
                path.extension().and_then(|x| x.to_str()),
                Some("jpg" | "png")
            ) || !path.file_stem().and_then(|s| s.to_str()).is_some_and(|s| {
                s.len() == 64 && s.starts_with(prefix) && s.bytes().all(|b| b.is_ascii_hexdigit())
            }) {
                continue;
            }
            if let Ok(m) = entry.metadata()
                && m.is_file()
            {
                total += m.len();
                files.push((
                    m.accessed()
                        .or_else(|_| m.modified())
                        .unwrap_or(std::time::UNIX_EPOCH),
                    m.len(),
                    path,
                ));
            }
        }
    }
    if total > limit {
        files.sort_unstable();
        for (_, bytes, path) in files {
            if total <= limit {
                break;
            }
            if fs::remove_file(path).is_ok() {
                total -= bytes
            }
        }
    }
    Ok(())
}
#[cfg(test)]
mod tests {
    use super::*;
    fn make(src: &Path, root: &Path, force: bool) -> Result<(PathBuf, bool)> {
        super::make(src, root, force, &AtomicBool::new(false))
    }
    #[test]
    fn cancelled_work_is_not_published() {
        let tmp = tempfile::tempdir().unwrap();
        let src = tmp.path().join("a.png");
        image::RgbImage::new(10, 10).save(&src).unwrap();
        assert!(super::make(&src, tmp.path(), false, &AtomicBool::new(true)).is_err());
        assert_eq!(tmp.path().read_dir().unwrap().count(), 1);
    }
    #[test]
    fn changed_same_time() -> Result<()> {
        let t = tempfile::tempdir()?;
        let src = t.path().join("a.jpg");
        let write = |c| -> Result<()> {
            let im = image::RgbImage::from_pixel(800, 600, image::Rgb(c));
            let mut buf = vec![];
            JpegEncoder::new_with_quality(&mut buf, 88).encode_image(&im)?;
            assert!(buf.len() < 20000);
            buf.resize(20000, 0);
            fs::write(&src, buf)?;
            Ok(())
        };
        write([255, 0, 0])?;
        let m = src.metadata()?;
        let (a, hit) = make(&src, t.path(), false)?;
        assert!(!hit);
        assert!(make(&src, t.path(), false)?.1);
        write([0, 255, 0])?;
        fs::File::options()
            .write(true)
            .open(&src)?
            .set_modified(m.modified()?)?;
        assert_eq!(src.metadata()?.modified()?, m.modified()?);
        assert_eq!(src.metadata()?.len(), m.len());
        let (b, hit) = make(&src, t.path(), false)?;
        assert_ne!(a, b);
        assert!(!hit);
        assert!(image::open(&b)?.to_rgb8().get_pixel(5, 5)[1] > 240);
        fs::write(&b, b"broken")?;
        assert!(!make(&src, t.path(), true)?.1);
        image::open(&b)?;
        trim(t.path(), 0)?;
        assert!(!b.exists());
        assert!(src.exists());
        Ok(())
    }
    #[test]
    fn bad_input() {
        let t = tempfile::tempdir().unwrap();
        let src = t.path().join("x.jpg");
        fs::write(&src, b"not a jpeg").unwrap();
        assert!(make(&src, t.path(), false).is_err());
        assert_eq!(fs::read_dir(t.path()).unwrap().count(), 1);
    }
}
