//! Parse a Skyward second-system zip with the real Skyward reader.
use std::fs::File;
use zip::ZipArchive;
fn main() -> anyhow::Result<()> {
    let a: Vec<String> = std::env::args().collect();
    if a.len() != 2 { anyhow::bail!("usage: check_package <zip>"); }
    let mut zip = ZipArchive::new(File::open(&a[1])?)?;
    anyhow::ensure!(skyward_systems::package::is_system(&zip), "not a system package");
    let c = skyward_systems::package::read(&mut zip)?;
    println!("id={} name={} version={} filesystem={} init={} minimum={}", c.manifest.id, c.manifest.name, c.manifest.version, c.manifest.filesystem, c.manifest.init, c.manifest.minimum);
    println!("boot={} init_boot={} vendor_boot={} root={} least={}", c.boot, c.init_boot, c.vendor_boot, c.root, c.least());
    anyhow::ensure!(c.manifest.id == "debian", "unexpected id");
    anyhow::ensure!(c.vendor_boot == 100_663_296, "vendor_boot size unexpected");
    anyhow::ensure!(c.init_boot && c.root == 8_000_000_000, "root size unexpected");
    Ok(())
}
