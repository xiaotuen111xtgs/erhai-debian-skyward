Custom Android boot images (optional)
=====================================

Drop custom Android boot images in this folder to make `skyward-to-android`
use them when returning to Android. Files are optional; missing ones fall back
to the bundled stock LineageOS 24 set in ../android/.

  boot.img          custom boot.img (kernel + header) -- enough for a custom
                    kernel if init_boot/vendor_boot stay stock
  init_boot.img     optional custom init_boot (generic ramdisk)
  vendor_boot.img   optional custom vendor_boot (DTB + early firmware/modules)
  dtbo.img          optional custom dtbo
  SHA256SUMS        optional; if present, every custom image it lists must
                    match (the script generates its own manifest for the
                    merged set)

Recommended capture: boot Android with the custom kernel and run the
`skyward-backup-android` helper as root; it writes boot.img, init_boot.img,
vendor_boot.img, dtbo.img and SHA256SUMS to
/sdcard/Download/skyward-android-backup. Copy that directory here.

`skyward-to-android` resolution order:
  1. --from DIR (used as-is)
  2. --from-store (Android boot set saved by Skyward in userdata)
  3. this folder (overlay; missing files from ../android/)
  4. Skyward's saved Android boot set, if state has one
  5. bundled ../android/

Notes:
  * `skyward-to-android` requires exact partition sizes unless --force is
    given; images from `skyward-backup-android` are whole partitions.
  * Skyward's own store does not contain dtbo; a merged set using the bundled
    dtbo leaves the installed dtbo unchanged when the custom folder has none.
  * If you install a custom kernel while Android is running and then switch
    to Debian through Skyward's UI, Skyward saves that custom boot set; the
    script's automatic store fetch uses it. A custom folder here always wins
    over the store, so remove stale files when the kernel changes.
