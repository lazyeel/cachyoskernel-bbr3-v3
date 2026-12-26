# CachyOS Server Kernel with Native BBRv3 & x86-64-v3

[**English**](README.md) | [**Русский**](README_RU.md)

[![Build Kernel & Push to Cachix](https://github.com/lazyeel/cachyoskernel-bbr3-v3/actions/workflows/build.yml/badge.svg)](https://github.com/lazyeel/cachyoskernel-bbr3-v3/actions/workflows/build.yml)

Automated builds of the **CachyOS Server** Linux kernel targeting **`x86-64-v3`**, with CachyOS's native **BBRv3 (`tcp_bbr3`)** built-in as default, **`fq`** default qdisc, **`EEVDF`**, **`300 Hz`**, **`NO_HZ_IDLE`**, **`PREEMPT=y` + `PREEMPT_DYNAMIC=y`**, and THP **`madvise`**.

Built on top of [`xddxdd/nix-cachyos-kernel`](https://github.com/xddxdd/nix-cachyos-kernel) (`release` branch, `overlays.pinned`) with zero vendored C files and zero custom kernel patch files — keeping maintenance minimal across upstream releases.

---

## Current Status & Metadata

* **Current Kernel Version:** `Linux 7.4.0-cachyos` (rolling latest, not LTS)
* **Target Architecture:** `x86-64-v3` (AMD Zen 2+ / Intel Haswell+)
* **Compiler & LTO:** GCC `-O2` (`ccHarder = false`, `lto = "none"`, `CONFIG_PAHOLE_VERSION=132`)
* **Binary Cache (NixOS / Nix):** [`https://cachyoskernel-bbr3-v3.cachix.org`](https://cachyoskernel-bbr3-v3.cachix.org)
* **Standalone Releases (Generic Linux):** `.tar.zst` archives with `install.sh` under [GitHub Releases](https://github.com/lazyeel/cachyoskernel-bbr3-v3/releases)
* **Automated CI Schedule:** Every 3 days at `03:00 UTC` (`cron: '0 3 */3 * *'`)

---

## Changes from Default `linux-cachyos-server`

| Option | Upstream `linux-cachyos-server` | This Build | Why |
| :--- | :--- | :--- | :--- |
| Microarchitecture | `x86-64-v1` (in Nix cache) | **`x86-64-v3`** (`CONFIG_X86_64_VERSION=3`) | Enables integer extensions (`BMI1`/`BMI2`/`LZCNT`/`MOVBE`) and modern instruction scheduling for modern CPUs. Note: normal kernel C code compiles with `-mno-sse -mno-avx`; AVX2 is only used in isolated `kernel_fpu_begin()/end()` assembly paths via runtime CPUID dispatch. |
| Default TCP CC | `cubic` (`tcp_bbr` & `tcp_bbr3` as `=m`) | **`bbr3`** (`TCP_CONG_BBR3=y`, `DEFAULT_BBR3=y`, `TCP_CONG_BBR=m`, `TCP_CONG_CUBIC=m`) | Native BBRv3 built-in as default without hitting `xddxdd`'s `bbr3 = true` flag (which currently enables vanilla BBRv1 `tcp_bbr`). |
| Default qdisc | `fq_codel` | **`fq`** (`NET_SCH_FQ=y`, `DEFAULT_FQ=y`, `DEFAULT_FQ_CODEL=no`, `NET_SCH_FQ_CODEL=m`) | Proper pacing qdisc for BBRv3; bypasses the `CONFIG_DEFAULT_FQ` prefix typo in `cachySettings.nix`. |
| Tickless Mode | `CONFIG_NO_HZ_FULL=y` | **`CONFIG_NO_HZ_IDLE=y`** | Without explicit `nohz_full=` / `isolcpus` on the kernel command line, `NO_HZ_FULL` adds syscall transition overhead with no isolation benefit on a general-purpose VPS. |
| Preemption | `PREEMPT=y` + `PREEMPT_DYNAMIC=y` (often overridden to `lazy` in `PKGBUILD`) | **`PREEMPT=y` + `PREEMPT_DYNAMIC=y`** | Keeps `full` as default for lowest scheduling jitter under mixed network + compute loads; still switchable at boot via `boot.kernelParams` (`preempt=full\|lazy\|voluntary\|none`) without rebuilding. |
| Optimization Level | `-O3` (`ccHarder = true`) | **`-O2` (`ccHarder = false`)** | Avoids GCC + `pahole < 1.33` `-O3` build issues (`xddxdd/nix-cachyos-kernel#122`). |
| Transparent Huge Pages | `CONFIG_TRANSPARENT_HUGEPAGE_ALWAYS=y` (`SHMEM`/`TMPFS` `advise`) | **`CONFIG_TRANSPARENT_HUGEPAGE_MADVISE=y`** | Reduces memory bloat and compaction stalls on moderate-RAM servers with `zram` and JVM workloads while allowing explicit hugepage opt-in. |
| CPU Scheduler / HZ | `EEVDF`, `300 Hz` | **`EEVDF`, `300 Hz`** (unchanged) | Predictable scheduling for sustained network forwarding and conservative timer tickrate for virtualized hosts. |

---

## About the Native `tcp_bbr3` Implementation

* Uses CachyOS's native `net/ipv4/tcp_bbr3.c` directly (verified against `google/bbr` `v3` branch, March 2025: identical algorithm, 46-line diff strictly for Linux 7.4 APIs — `tcp_ecn_mode_any()`, `u32 mss_now` with zero guard in `bbr_tso_segs()`, `bbr_cwnd_event_tx_start()`, `WRITE_ONCE`, and `.name = "bbr3"`).
* Uses loss bounding (`inflight_hi`, `inflight_lo`, `bw_hi`, `bw_lo`, `beta = 0.30`, `loss_thresh = 2%`, `inflight_headroom = 0.15`) to keep retransmit rates and queues lower than BBRv1. On certain high-loss or asymmetric links, BBRv1 can still push higher raw throughput at the cost of significantly higher retransmits.
* **ECN caveat:** in this `v3`-based code, sender-side ECN logic only activates when `TCP_ECN_LOW` is set **and** `min_rtt_us <= 5000` (`5 ms`). On typical WAN/VPN routes (50–150 ms), BBRv3 ECN is inactive.
* **BTF coexistence caveat:** `tcp_bbr` (v1) and `tcp_bbr3` (v3) are kept as `=m` and `=y` respectively to avoid link-time duplicate BTF kfunc set conflicts (`tcp_bbr_check_kfunc_ids`). If you manually run `modprobe tcp_bbr` to A/B-test BBRv1, check `dmesg | grep -i btf` for any registration warning or refusal; built-in `bbr3` is unaffected.

---

## Binary Cache (Cachix)

* **Cache URI:** `https://cachyoskernel-bbr3-v3.cachix.org`
* **Public Key:** `cachyoskernel-bbr3-v3.cachix.org-1:Q3mylku1OfgfK2qQtLSQMOz5DmiQKQomteH7FujeqH0=`

Every CI run builds and pushes `kernel`, `kernel.modules`, and `kernel.configfile` to Cachix, and publishes a standalone `.tar.zst` archive with `.sha256` checksum to GitHub Releases.

---

## Installation & Deployment

### Method A: Generic Linux (Debian, Ubuntu, Arch, Fedora) — No Nix Required

Download the latest archive directly from [GitHub Releases](https://github.com/lazyeel/cachyoskernel-bbr3-v3/releases) (automatically resolves the latest asset name):

```bash
# 1. Fetch the latest release tarball and its SHA-256 checksum
ASSET_URL=$(curl -fsSL https://api.github.com/repos/lazyeel/cachyoskernel-bbr3-v3/releases/latest \
  | grep -oE 'https://[^"]+\.tar\.zst"' | head -n 1 | tr -d '"')
curl -fsSLO "${ASSET_URL}"
curl -fsSLO "${ASSET_URL}.sha256"
sha256sum -c ./*.tar.zst.sha256

# 2. Extract and run the installer (copies bzImage/System.map/config/modules, runs depmod, builds initramfs, updates bootloader)
tar --zstd -xf linux-cachyos-server-bbr3-*.tar.zst
cd linux-cachyos-server-bbr3-*
sudo ./install.sh

# 3. Reboot into the new kernel
sudo reboot
```

---

### Method B: Generic Linux (Debian, Ubuntu, Arch, Fedora) — via Standalone Nix

```bash
# 1. Install Nix (if not installed)
curl -L https://nixos.org/nix/install | sh -s -- --daemon

# 2. Enable Cachix
nix-env -iA cachix -f https://cachix.org/api/v1/install
cachix use cachyoskernel-bbr3-v3

# 3. Fetch kernel and modules from cache (separate outputs in buildLinux)
KERNEL_OUT=$(nix build github:lazyeel/cachyoskernel-bbr3-v3#packages.x86_64-linux.kernel --no-link --print-out-paths)
MODULES_OUT=$(nix build github:lazyeel/cachyoskernel-bbr3-v3#packages.x86_64-linux.kernel.modules --no-link --print-out-paths)
KERNEL_VERSION=$(ls -1 "${MODULES_OUT}/lib/modules" | head -n 1)

# 4. Install into /boot and /lib/modules
sudo cp -f --no-preserve=mode,ownership "${KERNEL_OUT}/bzImage" "/boot/vmlinuz-${KERNEL_VERSION}"
sudo chmod 644 "/boot/vmlinuz-${KERNEL_VERSION}"
sudo rm -rf "/lib/modules/${KERNEL_VERSION}"
sudo mkdir -p "/lib/modules/${KERNEL_VERSION}"
sudo cp -rf --no-preserve=mode,ownership "${MODULES_OUT}/lib/modules/${KERNEL_VERSION}/." "/lib/modules/${KERNEL_VERSION}/"
sudo chmod -R u+w "/lib/modules/${KERNEL_VERSION}"
sudo rm -f "/lib/modules/${KERNEL_VERSION}/build" "/lib/modules/${KERNEL_VERSION}/source"
sudo depmod -a "${KERNEL_VERSION}"

# 5. Generate initramfs and update bootloader
# Debian/Ubuntu:
sudo update-initramfs -c -k "${KERNEL_VERSION}"
sudo update-grub
# Arch Linux:
# sudo mkinitcpio -k "${KERNEL_VERSION}" -g "/boot/initramfs-${KERNEL_VERSION}.img"
# sudo grub-mkconfig -o /boot/grub/grub.cfg
# Fedora/RHEL:
# sudo dracut --force "/boot/initramfs-${KERNEL_VERSION}.img" "${KERNEL_VERSION}"
# sudo grub2-mkconfig -o /boot/grub2/grub.cfg
```

---

### Method C: NixOS (Flake + Cachix)

#### 1. Add input to `flake.nix`

> **Important:** Do **not** set `inputs.nixpkgs.follows = "nixpkgs"` on `cachyos-bbr3-kernel`. Otherwise updating your host's `nixpkgs` changes the derivation hash, misses Cachix, and triggers a full local kernel compile.

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    cachyos-bbr3-kernel.url = "github:lazyeel/cachyoskernel-bbr3-v3";
  };

  outputs = { self, nixpkgs, cachyos-bbr3-kernel, ... }@inputs: {
    nixosConfigurations.<your-hostname> = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = { inherit inputs; };
      modules = [
        ./configuration.nix
      ];
    };
  };
}
```

#### 2. Configure `configuration.nix`

```nix
{ config, lib, pkgs, inputs, ... }:

{
  imports = [
    # Sets boot.kernelPackages + sysctl net.core.default_qdisc = fq & tcp_congestion_control = bbr3
    inputs.cachyos-bbr3-kernel.nixosModules.default
  ];

  # Trust this cache explicitly at the system level without trusting arbitrary flake nixConfig
  nix.settings = {
    substituters = [
      "https://cache.nixos.org"
      "https://cachyoskernel-bbr3-v3.cachix.org"
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "cachyoskernel-bbr3-v3.cachix.org-1:Q3mylku1OfgfK2qQtLSQMOz5DmiQKQomteH7FujeqH0="
    ];
    trusted-users = [ "root" "@wheel" ];
    accept-flake-config = false;
  };
}
```

*(Note: if you want to import the kernel without `nixosModules.default`, use `boot.kernelPackages = inputs.cachyos-bbr3-kernel.packages.${pkgs.stdenv.hostPlatform.system}.kernelPackages;` and do not define `boot.kernelPackages` twice. For VPN nodes, avoid pairing `init_on_free=1` with `init_on_alloc=1` if per-packet CPU overhead matters, and configure socket buffers/tuning explicitly in your host `boot.kernel.sysctl`.)*

#### 3. Apply

On first bootstrap (before the new `nix.conf` is active), pass the cache explicitly via `--option`:

```bash
sudo nixos-rebuild switch \
  --option extra-substituters "https://cachyoskernel-bbr3-v3.cachix.org" \
  --option extra-trusted-public-keys "cachyoskernel-bbr3-v3.cachix.org-1:Q3mylku1OfgfK2qQtLSQMOz5DmiQKQomteH7FujeqH0="
sudo reboot
```

Afterwards, plain `sudo nixos-rebuild switch` or `nh os switch` uses the cache automatically.

---

## Verification & Diagnostics

After rebooting into the new kernel:

```bash
# 1. Kernel release
uname -r
# Expected: 7.4.0-cachyos (or newer rolling release)

# 2. Active TCP congestion control and default qdisc
sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc
# Expected: bbr3 and fq

# 3. Verify built-in BBRv3 metadata (note: tcp_bbr3, not tcp_bbr)
modinfo tcp_bbr3 | grep -E 'version|author|description|filename'
# Expected: filename: (builtin), version: 3, 9 Google authors

# 4. Verify runtime Kconfig
zgrep -E 'CONFIG_TCP_CONG_BBR|CONFIG_DEFAULT_TCP_CONG|CONFIG_DEFAULT_FQ|CONFIG_HZ=|CONFIG_NO_HZ_IDLE|CONFIG_PREEMPT=|CONFIG_PREEMPT_DYNAMIC|CONFIG_TRANSPARENT_HUGEPAGE_MADVISE|CONFIG_X86_64_VERSION|CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE' /proc/config.gz

# 5. Verify BBRv3 symbols in runtime
sudo grep -E 'bbr_skb_marked_lost|bbr_main' /proc/kallsyms

# 6. Live socket telemetry (BBRv3 startup pacing_gain is ~2.77344, cwnd_gain in PROBE_UP is 2.25)
sudo ss -tin state established
```

---

## License

* **Linux kernel & BBRv3 code:** GPL-2.0 / Dual BSD/GPLv2 (matching upstream kernel and Google licenses).
* **Nix Flake & CI Infrastructure:** MIT License.
