# ARTVM — สร้าง Microdroid Kernel ผ่าน GitHub Actions ด้วยโทรศัพท์ + Termux

ชุดนี้ให้โทรศัพท์เป็นตัวควบคุมและอัปโหลดสูตร Build ส่วน GitHub-hosted Linux x86_64 runner เป็นเครื่องคอมไพล์จริง คุณไม่ต้องมี PC/Notebook และไม่ต้องดาวน์โหลด Android kernel source ทั้งหมดลงมือถือ

## ทำไมไม่ Build บน Termux โดยตรง

- Termux เป็น Android environment ไม่ใช่ Linux x86_64 build host ตามเส้นทางมาตรฐานของ AOSP Kleaf
- Ubuntu ARM64 ผ่าน proot เปลี่ยน userspace เป็น Linux ARM64 แต่ไม่ได้ทำให้เป็น x86_64 host ที่ prebuilt host tools บางชุดคาดหวัง การฝืนใช้ emulator เพิ่มจะช้าและไม่ใช่เส้นทางที่ทดสอบแล้ว
- GitHub Actions `ubuntu-24.04` ให้ Linux x86_64 runner แล้ว cross-compile ผลลัพธ์เป็น ARM64 kernel

AOSP ระบุขั้นตอน Microdroid build ด้วย Kernel manifest `common-android15-6.6` และ Bazel target `//common:kernel_aarch64_microdroid_dist`. Tag `android15-6.6-2026-01_r1` ตรงกับ Linux 6.6.118 ซึ่งเป็นรุ่นฐานที่เราเลือกให้ตรงกับ Guest kernel เดิม

## ขั้นตอนทั้งหมดจาก Termux

### 1) ดาวน์โหลด ZIP นี้มาไว้ใน Download

เก็บไฟล์ `ARTVM-Microdroid-VirtIO-Net-GitHub-Actions-Kit.zip` ใน `/storage/emulated/0/Download/`

### 2) ติดตั้ง Git และ GitHub CLI

```bash
pkg update
pkg install git gh unzip -y
termux-setup-storage
```

### 3) แตกชุด Build

```bash
cd /storage/emulated/0/Download
unzip -o ARTVM-Microdroid-VirtIO-Net-GitHub-Actions-Kit.zip
cd ARTVM-Microdroid-VirtIO-Net-Cloud-Build
```

### 4) ลงชื่อเข้า GitHub จาก Termux

```bash
gh auth login --web --git-protocol https
gh auth status

If you have already completed GitHub CLI login in Termux, do not log in again; just run `gh auth status` and continue.
```

เลือก GitHub.com แล้วทำตามหน้าจอ จะมีหน้าเว็บให้ยืนยันตัวตนด้วยรหัสครั้งเดียว อย่าส่งรหัสหรือ token ให้ผู้อื่น

### 5) สร้าง Public Repository และอัปโหลดสูตร Build

```bash
git init -b main
git add .github kernel-kit README_TH.md
git commit -m "Add ARTVM Microdroid VirtIO network kernel build"
gh repo create artvm-microdroid-virtio-net --public --source=. --remote=origin --push
```

Repository นี้มีเพียง Workflow, patch และ script ไม่ได้ใส่ APK, ext4 disk หรือไฟล์ส่วนตัวของคุณ

### 6) เริ่ม Cloud Build

```bash
REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
gh workflow run build-microdroid-virtio-net.yml --repo "$REPO"
RUN_ID=$(gh run list --repo "$REPO" --workflow build-microdroid-virtio-net.yml --limit 1 --json databaseId --jq '.[0].databaseId')
echo "Build run ID: $RUN_ID"
gh run watch "$RUN_ID" --repo "$REPO"
```

ต้องจบด้วยข้อความ `SUCCESS: Kernel image and verified config are in ...` และ Run ต้องเป็น `completed/success`. ถ้า workflow ล้มเหลว ให้ส่ง log error ท้ายสุดมา ห้ามใช้ไฟล์ Kernel ที่ Build ไม่ผ่าน

### 7) ดาวน์โหลด Kernel Artifact กลับเข้าโทรศัพท์

```bash
mkdir -p /storage/emulated/0/Download/ARTVM-kernel-virtio-net
RUN_ID=$(gh run list --repo "$REPO" --workflow build-microdroid-virtio-net.yml --limit 1 --json databaseId --jq '.[0].databaseId')
gh run download "$RUN_ID" --repo "$REPO" --name ARTVM-Microdroid-VirtIO-Net-Kernel-6.6.118 --dir /storage/emulated/0/Download/ARTVM-kernel-virtio-net
ls -lh /storage/emulated/0/Download/ARTVM-kernel-virtio-net
```

ถ้าคำสั่ง download แจ้งว่าไม่มี Artifact ให้ตรวจว่า Run ล่าสุดสำเร็จและชื่อ Artifact ตรงตามข้างต้นก่อน

## ไฟล์ผลลัพธ์ที่ต้องมี

- `microdroid-kernel-virtio-net-6.6.118.Image` — ARM64 Kernel
- `ARTVM-kernel.config` — Kernel config ที่ Extract กลับจาก Image
- `BUILD-METADATA.txt` — tag/commit/build target
- `SHA256SUMS` — checksums

อย่านำเข้า Kernel หาก workflow ไม่สำเร็จ หรือ config ไม่มี `CONFIG_NETDEVICES=y`, `CONFIG_NET_CORE=y`, `CONFIG_PACKET=y`, `CONFIG_VIRTIO_NET=y`.

## นำเข้า ARTVM อย่างปลอดภัย

1. เก็บ Kernel เดิมไว้เป็น fallback ห้ามลบหรือแทนที่
2. ใน ARTVM เลือก Import Kernel แล้วนำเข้า `microdroid-kernel-virtio-net-6.6.118.Image` เป็นรายการ Kernel ใหม่
3. ใช้ Initramfs 0.3.2 เดิมและ `guest-data.ext4` เดิม
4. Start Functional Linux Guest แล้วตรวจใน Guest Shell:

```sh
cat /sys/bus/virtio/devices/virtio5/device
ls -l /sys/bus/virtio/drivers/virtio_net
ls -l /sys/class/net
```

ต้องเห็น driver `virtio_net` bind กับ VirtIO device `0x0001` และมี interface เช่น `eth0` นอกเหนือจาก `lo` ก่อนจึงค่อยทดสอบ DHCP/DNS/Internet

## ข้อควรทราบเรื่องค่าใช้จ่ายและข้อจำกัด

- GitHub ระบุว่า standard hosted runners ฟรีและไม่จำกัดสำหรับ Public Repositories; `ubuntu-24.04` เป็น Linux x64 runner. <https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax>
- Standard runner มี 4 CPU, 16 GB RAM และพื้นที่ SSD 14 GB ตามตาราง GitHub. Workflow นี้ลบ SDK/cache ที่ไม่เกี่ยวข้องก่อน Build แต่หากพื้นที่ไม่พอ Run จะล้มเหลว และต้องใช้ runner ที่มีพื้นที่มากขึ้น. <https://docs.github.com/en/actions/reference/runners/github-hosted-runners>
- Repository แบบ Public หมายความว่า workflow, patch และ script มองเห็นได้สาธารณะ
- Artifact เก็บไว้ 30 วันตาม Workflow นี้ ให้ดาวน์โหลดและสำรองไว้ในโทรศัพท์
- Build สำเร็จและ config ถูกต้องยังไม่รับประกันว่า Kernel จะ Boot ได้กับ VM Config ของ Halla ทุกส่วน ต้องเก็บ Kernel เดิมไว้เพื่อย้อนกลับ

## Fix02 — AOSP kernel remote fetch

If a previous workflow failed with `fatal: 'origin' does not appear to be a git repository`, update `kernel-kit/build-on-runner.sh` from this kit. The `repo` manifest declares the AOSP remote (normally `aosp`), so the build script now fetches the pinned tag directly from `https://android.googlesource.com/kernel/common` rather than assuming a remote named `origin`.

After updating the file in the existing GitHub repository, commit and push the change, then dispatch the workflow again. This fix only corrects tag fetching; later build stages may reveal additional independent issues, which must be diagnosed from their logs.
