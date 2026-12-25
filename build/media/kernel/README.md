# Patched Iris kernel module (AV1)

`qcom-iris-av1.ko` — built from the pinned erhai kernel source
`e87020348141086978e542fcd9661fbf4359e82a` + patches `build/media/patches/0001..0003`
with the erhai config; stripped 262 KB; vermagic
`7.4.0-rc2-erhai-dev-ge87020348141-af979cf31 SMP preempt mod_unload aarch64`;
same 149 undefined symbols as stock; CONFIG_MODVERSIONS=n/ MODULE_SIG=n;
sha256 `88f1ec551c58a71c6d7b1d42c3e35943371fd96dba4a1356b9c84b8389cc73c3`.
`qcom-iris-stock.ko` is the unmodified module (`1fe8bec8…e42d8e`), used by
`erhai-media-av1 disable`.

Build record: `module_build.log`, `configure.log`, `env.sh`; modpost ran with
`KBUILD_MODPOST_WARN=1` because a full vmlinux/Module.symvers was not built
(not needed with MODVERSIONS off); the undefined-symbol set is identical to the
stock module. Not device-tested; AV1 must be qualified on the tablet.
