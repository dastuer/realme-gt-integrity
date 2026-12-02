#!/bin/bash
# Clean stale build artifacts before a config-change rebuild.
# Rationale (notes-u.md:198-235): stale .o with deleted .cmd makes make treat
# objects as up-to-date so genksyms never reruns -> CRC zeros in Module.symvers.
# MUST preserve: .config and backups, arch/arm64/boot/Image (rollback), toolchain.
set -e
KDIR=/Users/huah/Desktop/WorkSpace/realme-gtneo-integrity/susfs-kernel-u/kernel-src
cd "$KDIR" || exit 1

echo "=== Before ==="
echo "  .symversions count: $(find . -name '*.symversions' | wc -l | tr -d ' ')"
echo "  .o count:           $(find . -name '*.o' | wc -l | tr -d ' ')"

# Remove compiled objects, archives, command files, symversions, and link products
find . \( -name "*.o" -o -name "*.a" -o -name ".*.cmd" -o -name "*.symversions" \) -type f -delete
rm -f vmlinux vmlinux.o .vmlinux.cmd Module.symvers modules.order \
      arch/arm64/boot/Image 2>/dev/null || true
rm -rf .thinlto-cache .tmp_* 2>/dev/null || true

echo "=== After ==="
echo "  .symversions count: $(find . -name '*.symversions' | wc -l | tr -d ' ')"
echo "  .o count:           $(find . -name '*.o' | wc -l | tr -d ' ')"
echo "  Image present:      $([ -f arch/arm64/boot/Image ] && echo yes || echo no)"
echo "  .config present:    $([ -f .config ] && echo yes || echo no)"
echo "CLEAN_DONE"
