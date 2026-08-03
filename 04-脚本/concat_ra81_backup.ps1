$ErrorActionPreference = "Stop"

$base = ".\ra81-current-mtd-backup"
$smallArchive = Join-Path $base "ra81-mtd-small-20260621-041531.tar.gz"
$extract = Join-Path $base "extracted-small"
$small = Join-Path $extract "ra81-mtd-small"
$out = Join-Path $base "ra81-current-full-mtd-concat-20260621.bin"

if (Test-Path $extract) {
    Remove-Item -LiteralPath $extract -Recurse -Force
}
New-Item -ItemType Directory -Path $extract | Out-Null

tar -xzf $smallArchive -C $extract

$ordered = @(
    (Join-Path $small "mtd00_0_SBL1.bin"),
    (Join-Path $small "mtd01_0_MIBIB.bin"),
    (Join-Path $small "mtd02_0_BOOTCONFIG.bin"),
    (Join-Path $small "mtd03_0_BOOTCONFIG1.bin"),
    (Join-Path $small "mtd04_0_QSEE.bin"),
    (Join-Path $small "mtd05_0_QSEE_1.bin"),
    (Join-Path $small "mtd06_0_DEVCFG.bin"),
    (Join-Path $small "mtd07_0_DEVCFG_1.bin"),
    (Join-Path $small "mtd08_0_CDT.bin"),
    (Join-Path $small "mtd09_0_CDT_1.bin"),
    (Join-Path $small "mtd10_0_APPSBLENV.bin"),
    (Join-Path $small "mtd11_0_APPSBL.bin"),
    (Join-Path $small "mtd12_0_APPSBL_1.bin"),
    (Join-Path $small "mtd13_0_ART.bin"),
    (Join-Path $small "mtd14_0_TRAINING.bin"),
    (Join-Path $small "mtd15_bdata.bin"),
    (Join-Path $small "mtd16_crash.bin"),
    (Join-Path $small "mtd17_crash_syslog.bin"),
    (Join-Path $base "mtd18_rootfs.bin"),
    (Join-Path $base "mtd19_rootfs_1.bin"),
    (Join-Path $base "mtd20_overlay.bin"),
    (Join-Path $small "mtd21_rsvd0.bin")
)

foreach ($path in $ordered) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Missing partition dump: $path"
    }
}

if (Test-Path -LiteralPath $out) {
    Remove-Item -LiteralPath $out -Force
}

$output = [System.IO.File]::Open($out, [System.IO.FileMode]::CreateNew)
try {
    foreach ($path in $ordered) {
        $input = [System.IO.File]::OpenRead($path)
        try {
            $input.CopyTo($output)
        }
        finally {
            $input.Dispose()
        }
    }
}
finally {
    $output.Dispose()
}

$readme = @"
RA81 current flash backup - 2026-06-21

This folder preserves the currently working RA81 OpenWrt setup used for the campus-network test.

Important:
- ra81-current-full-mtd-concat-20260621.bin is a raw concatenation of mtd0 through mtd21 in /proc/mtd order.
- It is NOT a LuCI/sysupgrade firmware image and should not be uploaded through LuCI's firmware upgrade page.
- The individual mtd*.bin files are raw partition dumps for low-level recovery/reference.
- For ordinary recovery, prefer flashing the same RA81 OpenWrt/sysupgrade firmware, then restoring:
  .\ra81-openwrt-config-ua3f-20260621-035305.tar.gz
- Raw MTD restore should only be done when the exact partition and device are known. Writing the wrong MTD can brick the router.

Key files:
- ra81-mtd-small-20260621-041531.tar.gz: mtd0-mtd17 and mtd21, including ART and bdata.
- mtd18_rootfs.bin: rootfs slot 0.
- mtd19_rootfs_1.bin: rootfs slot 1.
- mtd20_overlay.bin: writable overlay containing installed packages/config changes.
- proc_mtd.txt: partition map captured from the router.
"@

Set-Content -LiteralPath (Join-Path $base "README-RA81-MTD-BACKUP.txt") -Value $readme -Encoding ASCII

$hashTargets = @(
    "ra81-current-full-mtd-concat-20260621.bin",
    "ra81-mtd-small-20260621-041531.tar.gz",
    "mtd18_rootfs.bin",
    "mtd19_rootfs_1.bin",
    "mtd20_overlay.bin",
    "proc_mtd.txt"
)

$hashLines = foreach ($name in $hashTargets) {
    $path = Join-Path $base $name
    $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLowerInvariant()
    "$hash  $name"
}

Set-Content -LiteralPath (Join-Path $base "SHA256SUMS.txt") -Value $hashLines -Encoding ASCII

Get-Item -LiteralPath $out, (Join-Path $base "README-RA81-MTD-BACKUP.txt"), (Join-Path $base "SHA256SUMS.txt") |
    Select-Object FullName, Length
