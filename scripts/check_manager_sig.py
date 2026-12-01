#!/usr/bin/env python3
"""Replicate KSUN kernel apk_sign.c check_v2_signature in userspace.

Extracts the first certificate of the first APK v2 signing block pair
(id 0x7109871a) and prints size + sha256, so they can be passed to the
kernel build as KSU_NEXT_MANAGER_SIZE / KSU_NEXT_MANAGER_HASH.
"""
import hashlib
import struct
import sys


def u16(b, o):
    return struct.unpack_from("<H", b, o)[0]


def u32(b, o):
    return struct.unpack_from("<I", b, o)[0]


def u64(b, o):
    return struct.unpack_from("<Q", b, o)[0]


def main(path):
    data = open(path, "rb").read()
    n = len(data)

    # EOCD: scan from tail like the kernel does (comment_size == i)
    eocd = None
    for i in range(0xFFFF + 1):
        p = n - i - 2
        if p < 0:
            break
        comment_size = u16(data, p)
        if comment_size == i:
            # kernel: read_exact advanced pos by 2, then pos -= 22
            magic = u32(data, p - 20)
            if magic == 0x06054B50:
                eocd = p - 20
                break
    assert eocd is not None, "EOCD not found"

    # reject ZIP64
    if eocd >= 20 and u32(data, eocd - 20) == 0x07064B50:
        sys.exit("ZIP64 apk rejected (same as kernel)")

    cd_size = u32(data, eocd + 12)
    cd_offset = u32(data, eocd + 16)
    assert cd_size == eocd - cd_offset, "cd size mismatch"
    assert cd_offset >= 0x20

    # signing block: [size][pairs][size]["APK Sig Block 42"] right before cd
    magic = data[cd_offset - 0x10: cd_offset]
    assert magic == b"APK Sig Block 42", f"magic={magic!r}"
    size_of_block = u64(data, cd_offset - 0x18)
    assert size_of_block == u64(data, cd_offset - size_of_block - 8)

    pairs_start = cd_offset - size_of_block  # AOSP: size covers pairs + 24
    pairs_end = cd_offset - 0x18
    pos = pairs_start
    cert = None
    while pos < pairs_end:
        pair_size = u64(data, pos)
        pair_end = pos + 8 + pair_size
        pid = u32(data, pos + 8)
        if pid == 0x7109871A:  # v2 signature block
            # mirror kernel check_block(): inner length prefixes are u32
            o = pos + 12  # skip pair len(8) + id(4)

            def lp32(off):
                """consume u32 length prefix, return value end offset"""
                length = u32(data, off)
                return off + 4 + length

            signers_end = lp32(o)           # pos -> o+4 (signers value start)
            signer_end = lp32(o + 4)        # pos -> o+8 (first signer value start)
            sd_end = lp32(o + 8)            # pos -> o+12 (signed data value start)
            digests_end = lp32(o + 12)      # pos -> o+16 (digests value start)
            certs_seq_end = lp32(digests_end)  # certificates seq value end
            # kernel: pos now sits at certs value start (= digests_end + 4)
            cert_size = u32(data, digests_end + 4)
            cert = data[digests_end + 8: digests_end + 8 + cert_size]
            assert cert_size <= 1024, "cert length overlimit (kernel CERT_MAX_LENGTH)"
            assert cert_size <= certs_seq_end - digests_end - 8  # fits in certs seq
            break
        pos = pair_end
    assert cert is not None, "no v2 signing pair found"
    print(f"apk: {path}")
    print(f"apk_size: {n}")
    print(f"cert_size: {len(cert)} (0x{len(cert):x})")
    print(f"KSU_NEXT_MANAGER_SIZE=0x{len(cert):x}")
    print(f'KSU_NEXT_MANAGER_HASH="{hashlib.sha256(cert).hexdigest()}"')


if __name__ == "__main__":
    main(sys.argv[1])
