# Ядро CachyOS Server с нативным BBRv3 и x86-64-v3

[**English**](README.md) | [**Русский**](README_RU.md)

[![Build Kernel & Push to Cachix](https://github.com/lazyeel/cachyoskernel-bbr3-v3/actions/workflows/build.yml/badge.svg)](https://github.com/lazyeel/cachyoskernel-bbr3-v3/actions/workflows/build.yml)

Автоматические сборки серверного ядра **CachyOS Server** под микроархитектуру **`x86-64-v3`** с нативным встроенным **BBRv3 (`tcp_bbr3`)** по умолчанию, **`fq`**, **`EEVDF`**, **`300 Гц`**, **`NO_HZ_IDLE`**, **`PREEMPT=y` + `PREEMPT_DYNAMIC=y`** и THP **`madvise`**.

Построено поверх [`xddxdd/nix-cachyos-kernel`](https://github.com/xddxdd/nix-cachyos-kernel) (ветка `release`, `overlays.pinned`) без завендоренных C-файлов и без собственных патчей ядра — чтобы обслуживание на новых версиях было минимальным.

---

## Текущий статус и метаданные

* **Текущая версия ядра:** `Linux 7.4.0-cachyos` (свежая rolling-ветка, не LTS)
* **Целевая микроархитектура:** `x86-64-v3` (AMD Zen 2+ / Intel Haswell+)
* **Компилятор и LTO:** GCC `-O2` (`ccHarder = false`, `lto = "none"`, `CONFIG_PAHOLE_VERSION=132`)
* **Бинарный кэш (NixOS / Nix):** [`https://cachyoskernel-bbr3-v3.cachix.org`](https://cachyoskernel-bbr3-v3.cachix.org)
* **Готовые релизы (обычный Linux):** архивы `.tar.zst` со скриптом `install.sh` в [GitHub Releases](https://github.com/lazyeel/cachyoskernel-bbr3-v3/releases)
* **Расписание CI:** каждые 3 дня в `03:00 UTC` (`cron: '0 3 */3 * *'`)

---

## Отличия от базового `linux-cachyos-server`

| Параметр | Базовый `linux-cachyos-server` | Эта сборка | Зачем |
| :--- | :--- | :--- | :--- |
| Микроархитектура | `x86-64-v1` (в Nix-кэше) | **`x86-64-v3`** (`CONFIG_X86_64_VERSION=3`) | Включает целочисленные расширения (`BMI1`/`BMI2`/`LZCNT`/`MOVBE`) и современное планирование инструкций. Оговорка: обычный Си-код ядра компилируется с `-mno-sse -mno-avx`; AVX2 используется только в изолированном ассемблере под `kernel_fpu_begin()/end()` через рантайм-проверку CPUID. |
| Дефолтный TCP CC | `cubic` (`tcp_bbr` и `tcp_bbr3` как `=m`) | **`bbr3`** (`TCP_CONG_BBR3=y`, `DEFAULT_BBR3=y`, `TCP_CONG_BBR=m`, `TCP_CONG_CUBIC=m`) | Нативный BBRv3 встроен по умолчанию в обход флага `bbr3 = true` в `xddxdd` (который сейчас включает ванильный BBRv1 `tcp_bbr`). |
| Дефолтный qdisc | `fq_codel` | **`fq`** (`NET_SCH_FQ=y`, `DEFAULT_FQ=y`, `DEFAULT_FQ_CODEL=no`, `NET_SCH_FQ_CODEL=m`) | Нужный пейсер для BBRv3; обходит опечатку префикса `CONFIG_DEFAULT_FQ` в `cachySettings.nix`. |
| Режим tickless | `CONFIG_NO_HZ_FULL=y` | **`CONFIG_NO_HZ_IDLE=y`** | Без явных `nohz_full=` / `isolcpus` в параметрах загрузки `NO_HZ_FULL` лишь добавляет оверхед на переходы syscall на универсальной VPS. |
| Преемпция | `PREEMPT=y` + `PREEMPT_DYNAMIC=y` (в `PKGBUILD` часто ставят `lazy`) | **`PREEMPT=y` + `PREEMPT_DYNAMIC=y`** | Оставляет `full` по умолчанию ради минимального джиттера под смешанной сетевой и вычислительной нагрузкой; переключается при загрузке через `boot.kernelParams` (`preempt=full\|lazy\|voluntary\|none`) без пересборки. |
| Уровень оптимизации | `-O3` (`ccHarder = true`) | **`-O2` (`ccHarder = false`)** | Избегает багов сборки GCC + `pahole < 1.33` под `-O3` (`xddxdd/nix-cachyos-kernel#122`). |
| Transparent Huge Pages | `CONFIG_TRANSPARENT_HUGEPAGE_ALWAYS=y` (`SHMEM`/`TMPFS` `advise`) | **`CONFIG_TRANSPARENT_HUGEPAGE_MADVISE=y`** | Снижает раздувание памяти и паузы компакции на серверах с умеренной RAM, `zram` и JVM, сохраняя явный opt-in по `madvise`. |
| Планировщик / HZ | `EEVDF`, `300 Гц` | **`EEVDF`, `300 Гц`** (без изменений) | Предсказуемое планирование для постоянного сетевого транзита и умеренный тикрейт для виртуализированных хостов. |

---

## О нативной реализации `tcp_bbr3`

* Используется родной файл CachyOS `net/ipv4/tcp_bbr3.c` (сверен с веткой `google/bbr` `v3` от марта 2025: идентичный алгоритм, 46 строк отличий строго под API Linux 7.4 — `tcp_ecn_mode_any()`, `u32 mss_now` с проверкой на ноль в `bbr_tso_segs()`, `bbr_cwnd_event_tx_start()`, `WRITE_ONCE` и `.name = "bbr3"`).
* Использует границы по потерям (`inflight_hi`, `inflight_lo`, `bw_hi`, `bw_lo`, `beta = 0.30`, `loss_thresh = 2%`, `inflight_headroom = 0.15`), удерживая ретрансмиты и очереди ниже, чем BBRv1. На некоторых каналах с высокими потерями или асимметрией BBRv1 всё ещё может выжимать выше сырую скорость ценой заметно большего процента ретрансмитов.
* **Оговорка по ECN:** в этой кодовой базе на основе `v3` ECN-логика отправителя включается только при наличии `TCP_ECN_LOW` **и** `min_rtt_us <= 5000` (`5 мс`). На типичных WAN/VPN-маршрутах (50–150 мс) ECN в BBRv3 не активен.
* **Оговорка по BTF:** `tcp_bbr` (v1) и `tcp_bbr3` (v3) собраны как `=m` и `=y` соответственно, чтобы избежать конфликта дублирующегося BTF kfunc-сета при линковке (`tcp_bbr_check_kfunc_ids`). При ручной загрузке `modprobe tcp_bbr` для A/B-теста проверьте `dmesg | grep -i btf` на возможный варнинг/отказ регистрации; на работу встроенного `bbr3` это не влияет.

---

## Бинарный кэш (Cachix)

* **URI кэша:** `https://cachyoskernel-bbr3-v3.cachix.org`
* **Публичный ключ:** `cachyoskernel-bbr3-v3.cachix.org-1:Q3mylku1OfgfK2qQtLSQMOz5DmiQKQomteH7FujeqH0=`

Каждый прогон CI собирает и пушит в Cachix выходы `kernel`, `kernel.modules` и `kernel.configfile`, а также публикует самостоятельный архив `.tar.zst` с контрольной суммой `.sha256` в GitHub Releases.

---

## Установка и развёртывание

### Вариант А: Обычный Linux (Debian, Ubuntu, Arch, Fedora) — без Nix

Скачайте последний архив напрямую из [GitHub Releases](https://github.com/lazyeel/cachyoskernel-bbr3-v3/releases) (имя файла подставляется автоматически):

```bash
# 1. Скачиваем архив последнего релиза и его SHA-256 сумму
ASSET_URL=$(curl -fsSL https://api.github.com/repos/lazyeel/cachyoskernel-bbr3-v3/releases/latest \
  | grep -oE 'https://[^"]+\.tar\.zst"' | head -n 1 | tr -d '"')
curl -fsSLO "${ASSET_URL}"
curl -fsSLO "${ASSET_URL}.sha256"
sha256sum -c ./*.tar.zst.sha256

# 2. Распаковываем и запускаем установщик (копирует bzImage/System.map/config/modules, запускает depmod, собирает initramfs, обновляет загрузчик)
tar --zstd -xf linux-cachyos-server-bbr3-*.tar.zst
cd linux-cachyos-server-bbr3-*
sudo ./install.sh

# 3. Перезагружаемся в новое ядро
sudo reboot
```

---

### Вариант Б: Обычный Linux (Debian, Ubuntu, Arch, Fedora) — через автономный Nix

```bash
# 1. Установка Nix (если ещё не установлен)
curl -L https://nixos.org/nix/install | sh -s -- --daemon

# 2. Подключение Cachix
nix-env -iA cachix -f https://cachix.org/api/v1/install
cachix use cachyoskernel-bbr3-v3

# 3. Скачивание ядра и модулей из кэша (в buildLinux это разные выходы)
KERNEL_OUT=$(nix build github:lazyeel/cachyoskernel-bbr3-v3#packages.x86_64-linux.kernel --no-link --print-out-paths)
MODULES_OUT=$(nix build github:lazyeel/cachyoskernel-bbr3-v3#packages.x86_64-linux.kernel.modules --no-link --print-out-paths)
KERNEL_VERSION=$(ls -1 "${MODULES_OUT}/lib/modules" | head -n 1)

# 4. Копирование в /boot и /lib/modules
sudo cp -f --no-preserve=mode,ownership "${KERNEL_OUT}/bzImage" "/boot/vmlinuz-${KERNEL_VERSION}"
sudo chmod 644 "/boot/vmlinuz-${KERNEL_VERSION}"
sudo rm -rf "/lib/modules/${KERNEL_VERSION}"
sudo mkdir -p "/lib/modules/${KERNEL_VERSION}"
sudo cp -rf --no-preserve=mode,ownership "${MODULES_OUT}/lib/modules/${KERNEL_VERSION}/." "/lib/modules/${KERNEL_VERSION}/"
sudo chmod -R u+w "/lib/modules/${KERNEL_VERSION}"
sudo rm -f "/lib/modules/${KERNEL_VERSION}/build" "/lib/modules/${KERNEL_VERSION}/source"
sudo depmod -a "${KERNEL_VERSION}"

# 5. Генерация initramfs и обновление загрузчика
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

### Вариант В: NixOS (Flake + Cachix)

#### 1. Подключение в `flake.nix`

> **Важно:** **не** прописывайте `inputs.nixpkgs.follows = "nixpkgs"` у `cachyos-bbr3-kernel`. Иначе обновление `nixpkgs` на хосте изменит хэш деривации, вызовет промах по Cachix и запустит полную локальную компиляцию ядра.

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    cachyos-bbr3-kernel.url = "github:lazyeel/cachyoskernel-bbr3-v3";
  };

  outputs = { self, nixpkgs, cachyos-bbr3-kernel, ... }@inputs: {
    nixosConfigurations.<имя-хоста> = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = { inherit inputs; };
      modules = [
        ./configuration.nix
      ];
    };
  };
}
```

#### 2. Настройка `configuration.nix`

```nix
{ config, lib, pkgs, inputs, ... }:

{
  imports = [
    # Выставляет boot.kernelPackages + sysctl net.core.default_qdisc = fq и tcp_congestion_control = bbr3
    inputs.cachyos-bbr3-kernel.nixosModules.default
  ];

  # Явное доверие к кэшу на уровне системы без доверия к произвольному nixConfig флейков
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

*(Примечание: если подключаете ядро без `nixosModules.default`, используйте `boot.kernelPackages = inputs.cachyos-bbr3-kernel.packages.${pkgs.stdenv.hostPlatform.system}.kernelPackages;` и не дублируйте `boot.kernelPackages`. На VPN-нодах не сочетайте `init_on_free=1` с `init_on_alloc=1`, если критичны расходы CPU на пакет, а буферы сокетов и прочий тюнинг задавайте явно в `boot.kernel.sysctl` хоста.)*

#### 3. Применение

При первом переключении (до активации нового `nix.conf`) передайте кэш явно через `--option`:

```bash
sudo nixos-rebuild switch \
  --option extra-substituters "https://cachyoskernel-bbr3-v3.cachix.org" \
  --option extra-trusted-public-keys "cachyoskernel-bbr3-v3.cachix.org-1:Q3mylku1OfgfK2qQtLSQMOz5DmiQKQomteH7FujeqH0="
sudo reboot
```

После этого обычные `sudo nixos-rebuild switch` или `nh os switch` используют кэш автоматически.

---

## Проверка и диагностика

После перезагрузки в новое ядро:

```bash
# 1. Версия ядра
uname -r
# Ожидается: 7.4.0-cachyos (или более свежий релиз)

# 2. Активный TCP CC и дефолтный qdisc
sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc
# Ожидается: bbr3 и fq

# 3. Метаданные встроенного BBRv3 (именно tcp_bbr3, не tcp_bbr)
modinfo tcp_bbr3 | grep -E 'version|author|description|filename'
# Ожидается: filename: (builtin), version: 3, 9 авторов Google

# 4. Проверка Kconfig в рантайме
zgrep -E 'CONFIG_TCP_CONG_BBR|CONFIG_DEFAULT_TCP_CONG|CONFIG_DEFAULT_FQ|CONFIG_HZ=|CONFIG_NO_HZ_IDLE|CONFIG_PREEMPT=|CONFIG_PREEMPT_DYNAMIC|CONFIG_TRANSPARENT_HUGEPAGE_MADVISE|CONFIG_X86_64_VERSION|CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE' /proc/config.gz

# 5. Символы BBRv3 в рантайме
sudo grep -E 'bbr_skb_marked_lost|bbr_main' /proc/kallsyms

# 6. Телеметрия живых сокетов (в BBRv3 startup pacing_gain ≈ 2.77344, cwnd_gain в PROBE_UP = 2.25)
sudo ss -tin state established
```

---

## Лицензия

* **Код ядра Linux и BBRv3:** GPL-2.0 / Dual BSD/GPLv2 (в соответствии с лицензиями апстрима ядра и Google).
* **Nix Flake и инфраструктура CI:** MIT License.
