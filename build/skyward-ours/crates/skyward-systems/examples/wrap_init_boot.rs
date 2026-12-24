//! Rebuild the Skyward-wrapped init_boot for a Debian install from:
//!   raw init_boot.img (from the package), Skyward's system-init program, and
//!   the device's /metadata/skyward/systems.toml.
//! Use only when the raw package init_boot was flashed by mistake and Skyward
//! cannot switch back.  Boot.img is not modified by Skyward and must not change.
use anyhow::Context;
use skyward_bootimg::BootImage;
use skyward_bootimg::Ramdisk;
use skyward_systems::boot::{starts_from_data, with_start};
use skyward_systems::State;
use std::fs;
use std::path::Path;

fn sha(b: &[u8]) -> String {
    use sha2::{Digest, Sha256};
    Sha256::digest(b).iter().map(|x| format!("{x:02x}")).collect()
}

fn main() -> anyhow::Result<()> {
    let a: Vec<String> = std::env::args().collect();
    if a.len() != 5 {
        anyhow::bail!("usage: wrap_init_boot <raw-init_boot.img> <system-init> <systems.toml> <out.img>");
    }
    let raw = fs::read(&a[1])?;
    let program = fs::read(&a[2])?;
    let state = State::load(Path::new(&a[3]))?;
    let system = state.system.as_ref().context("systems.toml has no [system] (not a Debian install)")?;
    anyhow::ensure!(system.id == "debian", "systems.toml system.id is {:?}, not debian", system.id);
    anyhow::ensure!(system.filesystem == "ext4", "system.filesystem is not ext4");
    anyhow::ensure!(!starts_from_data(&raw), "the input init_boot is already Skyward-wrapped; do not wrap it twice");
    let own = BootImage::parse(&raw)?;
    anyhow::ensure!(own.kernel.is_empty(), "not a v4 init_boot image (kernel present)");
    let own_len = own.ramdisk.len() as u64;
    if let Some(want) = system.own_ramdisk {
        anyhow::ensure!(want == own_len, "systems.toml own_ramdisk={want}, raw init_boot ramdisk={own_len}: not the same template; refusing");
    }
    let (image, wrapped_own) = with_start(&raw, &program, &system.start())?;
    anyhow::ensure!(image.len() <= 8 * 1024 * 1024, "wrapped image {} > 8 MiB init_boot partition", image.len());
    let p = BootImage::parse(&image)?;
    anyhow::ensure!(p.kernel.is_empty() && p.header.header_version() == 4, "bad wrapped header");
    // Check the appended archive really has map + start.
    let mut before = p.ramdisk.len();
    let mut found = false;
    while let Some(at) = p.ramdisk[..before].windows(4).rposition(|w| w == [0x02, 0x21, 0x4c, 0x18]) {
        if let Ok(rd) = Ramdisk::decode(&p.ramdisk[at..]) {
            let names: Vec<&str> = rd.entries.iter().map(|e| e.name.as_str()).collect();
            if names.contains(&"skyward/map") && names.contains(&"skyward/system.toml") {
                found = true; break;
            }
        }
        before = at;
    }
    anyhow::ensure!(found, "wrapped image lacks skyward/map + skyward/system.toml");
    fs::write(&a[4], &image)?;
    println!("wrapped own_ramdisk={wrapped_own} image={} sha256={} out={}", image.len(), sha(&image), &a[4]);
    println!("system={} root={} extents={:?}", system.id, system.root.file.display(), system.root.extents);
    Ok(())
}
