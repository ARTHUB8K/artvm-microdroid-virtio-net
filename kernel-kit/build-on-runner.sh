#!/usr/bin/env bash
set -euo pipefail

: "${GITHUB_WORKSPACE:?This script is intended to run in GitHub Actions}"
KERNEL_TAG="${KERNEL_TAG:-android15-6.6-2026-01_r1}"
MANIFEST_BRANCH="common-android15-6.6"
ROOT="$GITHUB_WORKSPACE/kernel-worktree"
PATCH="$GITHUB_WORKSPACE/kernel-kit/microdroid-virtio-net.patch"
ARTIFACTS="$GITHUB_WORKSPACE/artifacts"

mkdir -p "$ROOT" "$ARTIFACTS"
cd "$ROOT"

if [[ ! -x /usr/local/bin/repo ]]; then
  echo "ERROR: repo tool is not installed" >&2
  exit 2
fi

repo init -u https://android.googlesource.com/kernel/manifest \
  -b "$MANIFEST_BRANCH" --depth=1
repo sync -c --no-tags --no-clone-bundle -j2

# repo-managed projects commonly use a .git *file* that points into
# .repo/projects/, not a .git directory. Ask Git whether the checkout works.
if ! git -C common rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "ERROR: kernel/common project was not synced or is not a Git worktree" >&2
  ls -la common >&2 || true
  exit 3
fi

# repo init creates the manifest-declared remote (normally named "aosp"),
# not necessarily "origin". Fetch the pinned common-kernel tag directly from
# its canonical upstream URL so this step does not depend on a local remote name.
KERNEL_COMMON_URL="${KERNEL_COMMON_URL:-https://android.googlesource.com/kernel/common}"
echo "Fetching ${KERNEL_TAG} from ${KERNEL_COMMON_URL}"
git -C common fetch --depth=1 "$KERNEL_COMMON_URL" \
  "refs/tags/${KERNEL_TAG}:refs/tags/${KERNEL_TAG}"
git -C common checkout --detach "refs/tags/${KERNEL_TAG}"

echo "Kernel tag: $KERNEL_TAG"
echo "Kernel commit: $(git -C common rev-parse HEAD)"

git -C common apply --check "$PATCH"
git -C common apply "$PATCH"
DEFCONFIG=common/arch/arm64/configs/microdroid_defconfig
for item in \
  'CONFIG_NET=y' \
  'CONFIG_INET=y' \
  'CONFIG_PACKET=y' \
  'CONFIG_NETDEVICES=y' \
  'CONFIG_NET_CORE=y' \
  'CONFIG_VIRTIO_NET=y' \
  'CONFIG_VIRTIO_BLK=y'; do
  if ! grep -qx "$item" "$DEFCONFIG"; then
    echo "ERROR: required option missing from defconfig: $item" >&2
    exit 4
  fi
done

echo "Patched Microdroid ARM64 defconfig:"
grep -E '^CONFIG_(NET|INET|PACKET|NETDEVICES|NET_CORE|VIRTIO_NET|VIRTIO_BLK|VIRTIO_PCI)=' "$DEFCONFIG" || true

./tools/bazel clean
./tools/bazel run --config=fast \
  //common:kernel_aarch64_microdroid_dist -- --destdir=out/dist

IMAGE="$ROOT/out/dist/Image"
if [[ ! -s "$IMAGE" ]]; then
  echo "ERROR: expected kernel image not found: $IMAGE" >&2
  echo "Available dist files:" >&2
  find "$ROOT/out" -maxdepth 5 -type f -printf '%p (%s bytes)\n' | head -100 >&2 || true
  exit 5
fi

EXTRACT="$ROOT/common/scripts/extract-ikconfig"
if [[ ! -f "$EXTRACT" ]]; then
  echo "ERROR: scripts/extract-ikconfig not found" >&2
  exit 6
fi
chmod +x "$EXTRACT" || true
if ! "$EXTRACT" "$IMAGE" > "$ARTIFACTS/ARTVM-kernel.config"; then
  echo "ERROR: could not extract embedded kernel config" >&2
  exit 7
fi

for key in NETDEVICES NET_CORE PACKET VIRTIO_NET INET VIRTIO_BLK VIRTIO_PCI; do
  if ! grep -qx "CONFIG_${key}=y" "$ARTIFACTS/ARTVM-kernel.config"; then
    echo "ERROR: built Image does not contain CONFIG_${key}=y; do not import it" >&2
    grep -E "^(CONFIG_${key}=|# CONFIG_${key} is not set)" "$ARTIFACTS/ARTVM-kernel.config" || true
    exit 8
  fi
done

cp "$IMAGE" "$ARTIFACTS/microdroid-kernel-virtio-net-6.6.118.Image"
cat > "$ARTIFACTS/BUILD-METADATA.txt" <<META
ARTVM Microdroid ARM64 VirtIO Network Kernel
Kernel manifest branch: $MANIFEST_BRANCH
Kernel common tag: $KERNEL_TAG
Kernel common commit: $(git -C common rev-parse HEAD)
Build target: //common:kernel_aarch64_microdroid_dist
Required built-in config: NETDEVICES, NET_CORE, PACKET, VIRTIO_NET, INET, VIRTIO_BLK, VIRTIO_PCI
Modules: left at upstream Microdroid setting; virtio_net must be built-in (=y)
META
(
  cd "$ARTIFACTS"
  sha256sum microdroid-kernel-virtio-net-6.6.118.Image ARTVM-kernel.config BUILD-METADATA.txt > SHA256SUMS
)

echo "SUCCESS: Kernel image and verified config are in $ARTIFACTS"
ls -lh "$ARTIFACTS"
