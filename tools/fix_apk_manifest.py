#!/usr/bin/env python3
"""Fix Godot 4.8-stable non-Gradle Android APK duplicate provider authority bug.

Godot 4.8-stable's binary AndroidManifest.xml rewriter accidentally writes
`<package>.fileprovider` to BOTH `androidx.core.content.FileProvider` AND
`androidx.startup.InitializationProvider`. Android's PackageInstaller rejects
any APK declaring two providers with the same `android:authorities`.

This tool patches the second UTF-16LE `.fileprovider` string-pool entry in
`AndroidManifest.xml` to `.initprovider` (identical 12-character length so all
AXML chunk sizes and offsets remain untouched), strips stale `META-INF/*`
signatures, preserves uncompressed/compressed zip entry storage, and outputs a
ready-to-zipalign-and-sign APK.
"""
import os
import sys
import zipfile


OLD_SUFFIX = ".fileprovider".encode("utf-16le")
NEW_SUFFIX = ".initprovider".encode("utf-16le")
assert len(OLD_SUFFIX) == len(NEW_SUFFIX)


def patch_manifest(raw: bytes) -> bytes:
    first = raw.find(OLD_SUFFIX)
    if first == -1:
        print("No .fileprovider entry found in AndroidManifest.xml; skipping patch.")
        return raw
    second = raw.find(OLD_SUFFIX, first + len(OLD_SUFFIX))
    if second == -1:
        print("Only one .fileprovider entry found (already clean); skipping patch.")
        return raw
    patched = raw[:first] + NEW_SUFFIX + raw[first + len(OLD_SUFFIX):]
    print(f"Patched duplicate InitializationProvider authority at byte offset {first} (.fileprovider -> .initprovider)")
    return patched


def fix_apk(in_apk: str, out_apk: str) -> None:
    with zipfile.ZipFile(in_apk, "r") as zin, zipfile.ZipFile(out_apk, "w") as zout:
        for item in zin.infolist():
            # Drop old signature files so apksigner can cleanly re-sign after zipalign
            if item.filename.startswith("META-INF/") and (
                item.filename.endswith(".SF")
                or item.filename.endswith(".RSA")
                or item.filename.endswith(".DSA")
                or item.filename.endswith(".EC")
                or item.filename == "META-INF/MANIFEST.MF"
            ):
                continue
            data = zin.read(item.filename)
            if item.filename == "AndroidManifest.xml":
                data = patch_manifest(data)
            info = zipfile.ZipInfo(item.filename, date_time=item.date_time)
            info.compress_type = item.compress_type
            info.external_attr = item.external_attr
            info.create_system = item.create_system
            zout.writestr(info, data)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(f"Usage: {sys.argv[0]} <input.apk> <output_unsigned.apk>")
        sys.exit(1)
    fix_apk(sys.argv[1], sys.argv[2])
    print("Wrote patched unsigned APK:", sys.argv[2])
