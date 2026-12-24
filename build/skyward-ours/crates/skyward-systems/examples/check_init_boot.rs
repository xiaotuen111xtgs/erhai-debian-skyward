//! Offline check that a real system init_boot image can be wrapped by
//! Skyward's with_start/with_program and fits the init_boot partition.
use std::fs;
use std::path::PathBuf;
use skyward_block::area::Area;
use skyward_bootimg::BootImage;
use skyward_systems::boot::{with_program, with_start, Start};

fn main() -> anyhow::Result<()> {
    let a: Vec<String> = std::env::args().collect();
    if a.len() != 4 { anyhow::bail!("usage: check_init_boot <init_boot.img> <system-init> <out.img>"); }
    let own = fs::read(&a[1])?;
    let program = fs::read(&a[2])?;
    let area = Area { partition: "userdata".into(), file: PathBuf::from("/data/skyward/systems/debian.img"), id: "00112233445566778899aabbccddeeff".into(), size: 9_000_000_000, extents: vec![(1_048_576, 9_000_000_000)] };
    let start = Start { id: "debian".into(), filesystem: "ext4".into(), init: "/sbin/init".into(), root: area };
    let (image, own_len) = with_start(&own, &program, &start)?;
    let parsed = BootImage::parse(&image)?;
    println!("own_ramdisk={own_len} image={} ramdisk={} ver={} kernel={}", image.len(), parsed.ramdisk.len(), parsed.header.header_version(), parsed.kernel.len());
    anyhow::ensure!(parsed.header.header_version() == 4 && parsed.kernel.is_empty(), "not a v4 init_boot");
    anyhow::ensure!(image.len() <= 8 * 1024 * 1024, "image exceeds 8 MiB init_boot partition: {}", image.len());
    let rd = skyward_bootimg::Ramdisk::decode(&parsed.ramdisk[own_len as usize..])?;
    let names: Vec<&str> = rd.entries.iter().map(|e| e.name.as_str()).collect();
    println!("appended entries: {names:?}");
    anyhow::ensure!(names.iter().any(|n| *n == "skyward/map") && names.iter().any(|n| *n == "skyward/system.toml"), "missing map/start");
    fs::write(&a[3], &image)?;
    let original = BootImage::parse(&own)?;
    let again = with_program(&image, Some(own_len), b"new-program", &start)?;
    let p2 = BootImage::parse(&again)?;
    anyhow::ensure!(p2.ramdisk[..own_len as usize] == original.ramdisk[..], "own ramdisk not kept first");
    anyhow::ensure!(again.len() <= 8 * 1024 * 1024, "updated image exceeds 8 MiB: {}", again.len());
    println!("with_program image={} own_ramdisk={} ok", again.len(), own_len);
    Ok(())
}
