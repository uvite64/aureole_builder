# aureole_builder

Build driver for Aureole Kernel, a generic kernel image (GKI) android12-5.10
tree for the itel S666LN: <https://github.com/uvite64/aureole>

It builds `Image.gz` with the Neutron clang and ThinLTO, checks the exported
application binary interface (ABI) of `vmlinux`, packs an AnyKernel3 zip and
reports to Telegram. `build.sh` only sequences the steps, each one is a
function in `lib/`.

This is [scalar_builder](https://github.com/lifeats666ln/scalar_builder) by
putraaxzy with its history, adapted to Aureole. The zip template is
[uvite64/AnyKernel3](https://github.com/uvite64/AnyKernel3).

| Branch | Content |
|---|---|
| `aureole_oplus` | with the OPLUS drivers (HybridSwap, zstdn, horae, ...) |
| `aureole` | without them |

## Flow

```text
setup                     for each variant
+-----------------+       +------------------+
| config_load     |       | kernel_prepare   |
| host_check      |       | kernel_configure |
| kernel_fetch    |------>| kernel_compile   |
| toolchain_setup |       | abi_check        |
+-----------------+       | package          |
                          | report_result    |
                          +------------------+

                any step fails
                       |
                       v
        +----------------------------+
        | on_exit: restore the tree, |
        | write failure log, notify  |
        +----------------------------+
```

| Step | What it does |
|---|---|
| `prepare` | checks out `aureole-build-<variant>` at `origin/$KERNEL_BRANCH`, applies the SUSFS patches for that variant, probes the KVM warning flag |
| `configure` | `gki_defconfig`, `LOCALVERSION`, LTO mode, the OPLUS fragment, `olddefconfig` |
| `compile` | `make headers`, `make Image.gz`, and `modules` with the OPLUS drivers |
| `abi_check` | compares symbol checksums with the ABI, see below |
| `package` | AnyKernel3 zip, tarball of the OPLUS modules, KernelSU module |

## ABI check

```text
+-----------------------------+      +---------------+
| android/abi_gki_aarch64.xml |      | vmlinux       |
| <elf-symbol name=S crc=0xC> |      | __crc_S = 0xD |
+-----------------------------+      +---------------+
               |                             |
               +--------- join on S ---------+
                              |
                              v
                +---------------------------+
                | S missing, or C differs   |
                | -> out/<variant>/abi.diff |
                | -> the build fails        |
                +---------------------------+
```

With `CONFIG_MODVERSIONS` genksyms hashes the type expansion of every exported
symbol into a cyclic redundancy check (CRC) and `ld` exports it as the
absolute symbol `__crc_<name>`. `modpost` copies that value into the
`__versions` section of each module, and `check_version()` in
`kernel/module.c` compares it with the kernel's `__kcrctab` at load time,
refusing the module with "disagrees about version of symbol". Vendor modules
are never rebuilt, so every value in the XML has to survive. The check cannot
see semantic changes behind an unchanged type.

## OPLUS modules

If the branch has `arch/arm64/configs/oplus_gki.fragment`, the drivers in it
are built as modules and packed into `...-modules.tar.gz`. The zip only flashes
the `boot` partition and does **not** install them.

HybridSwap has its own zram driver. It can't be loaded together with the stock
`zram.ko` from `vendor_dlkm`, so replace that one in the ROM build. Load the
modules in this order:

```text
zsmalloc.ko  crypto_zstdn.ko  oplus_bsp_hybridswap_zram.ko
```

The default algorithm is `lzo-rle`. The stock `lzo.ko` and `lzo-rle.ko` still
provide it. `oplus_mem_proc.ko` comes before the other `oplus_bsp_*` modules.

`Documentation/admin-guide/blockdev/hybridswap.rst` in the kernel tree says how
to set it up.

The scheduler drivers are only in the branch `aureole_oplus_sched`. Load them
after the scheduler modules of MediaTek from `vendor_boot` and `vendor_dlkm`:

```text
oplus_bsp_frame_boost.ko  oplus_bsp_sched_assist.ko  ua_cpu_ioctl.ko
```

`oplus_bsp_dynamic_readahead.ko` comes after `oplus_bsp_sched_assist.ko`. The
first two can't be unloaded. `Documentation/scheduler/oplus-sched-assist.rst`
describes their files.

## KernelSU module

A build with the scheduler drivers also gets `...-KernelSU-module.zip`, made
from `kernelsu/`. It loads them at boot in the order of `modules.load`, after
the vendor modules and before the framework starts. It is not a kernel: flash
the kernel zip first, install this one in the KernelSU manager and reboot.

- The drivers are only loaded into the kernel of the same build. Install the
  new zip after each kernel update.
- If a boot does not finish, the module disables itself at the next one. This
  also happens when the phone is turned off less than 30 seconds after a boot.
- `sepolicy.rule` lets `surfaceflinger` and `system_server` use the files.
- `/data/adb/modules/aureole_oplus_sched/load.log` says what was loaded.

It does not need a metamodule.

## Toolchain

`neutron-clang-06092026` (LLVM 24) comes from the Neutron-Toolchains
`clang-build-catalogue` releases as a `.tar.zst`. The tarball is checked
against a pinned SHA-256 and removed on a mismatch. To bump it, change the tag,
URL and hash in `lib/toolchain.sh` and the cache key in both workflows.

## Build details

- Link time optimization (LTO): `thin` is the default. `full` links all bitcode in a single `ld.lld`
  job, ThinLTO splits it into parallel backends. `CONFIG_CFI_CLANG` (control
  flow integrity) needs one of them, so there is no option to turn LTO off. The
  build stops if the config ends up without the LTO mode, CFI or Neutron clang.
- `DEBUG_INFO` is disabled. DWARF is only read by the ABI tooling and
  dominates link time and memory.
- ccache covers the compile step. The LTO link always runs.
- `BRANCH` and `KMI_GENERATION` from `build.config.common` feed
  `setlocalversion` for the `-android12-<generation>-g<hash>` suffix.
  `LOCALVERSION` is passed empty so no `+` is appended, and
  `CONFIG_LOCALVERSION` carries `-Aureole-<codename>-<variant>`.
- `KBUILD_BUILD_USER`, `_HOST` and `_TIMESTAMP` pin the strings in
  `/proc/version`.
- The KVM Makefile is patched to probe `-Wuninitialized-const-pointer`
  instead of trusting the clang version, and restored on exit.
- Each variant must end up with the expected `CONFIG_KSU` and
  `CONFIG_KSU_SUSFS` (Vanilla 0/0, SUSFS 1/1) after `olddefconfig`, otherwise
  the build stops.

SUSFS is the tree plus KernelSU-Next and SUSFS patches from `$SUSFS_DIR`,
applied with `git am --3way` on a throwaway branch. The patches aren't
included, and the workflows only build Vanilla.

## Telegram

`TELEGRAM_CHAT` lists the targets, separated by commas or spaces:

| Target | Meaning |
|---|---|
| `123456789` | private chat, the user has to `/start` the bot first |
| `-1001234567890` | group, supergroup or channel by id |
| `@aureole_builds` | public channel |
| `-1001234567890/42` | topic 42 of a forum group |

The bot must be a member of a group and an administrator with "post messages"
in a channel. Ids show up in `getUpdates` after a message was sent to the bot
or the group.

Each target owns one message. It starts as `[BUILDING]`, is edited at every
stage and ends as `[SUCCESS]`, `[FAILED]` or `[CANCELLED]`. The summary and the
changelog of the last ten commits stay in it the whole time. The clone fetches
30 commits so there is history to list, merge commits are skipped.

```text
🔨 <b>Aureole Kernel Halo</b> - <code>BUILDING</code>

<blockquote>📅 2026-11-16 14:10 WIB
🌿 aureole_oplus @ 4b749c7
🛠 neutron-clang-06092026 - LTO thin - 4 CPU
🧪 Vanilla
🏷️ Status weekly build</blockquote>

⏳ Vanilla: compile, 37m 12s
<code>LTO     vmlinux.o</code>

📋 <b>Changelog</b>
<blockquote expandable>• 4b749c7 BACKPORT: erofs: Use ARM64 v8 ASM ...</blockquote>
```

The title emoji marks the state: 🔨 building, ✅ success, ❌ build error,
🚫 cancelled. Each terminal state replaces the stage block with its own card:

```text
✅ ... SUCCESS
📲 5.10.276-Aureole-Halo-Vanilla-android12-9-g4f2a7381f169
🏷️ Status weekly build - ABI OK - ⏱ 37m 12s - 💾 25M
🔑 sha256 5139fea704c34853

❌ ... FAILED
❌ Build error - Vanilla (exit 2)
🐞 2 error line(s): error: something broke
📄 Log: build-failed-Vanilla-20261116-1410.txt

🚫 ... CANCELLED
🚫 Build cancelled - Vanilla
⏹ Signal: TERM - stage: Vanilla
📄 Partial log: build.log
```

The zip gets the success card as its caption, the failure log is attached to
the error message. `INT`, `TERM` and `HUP` during the build are reported as
`CANCELLED` with the signal and the current stage, so a GitHub Actions
cancellation or the 360-minute timeout no longer leaves the message stuck on
`[BUILDING]` or gets misreported as a failure.

The calls behind it:

```text
   build.sh                               Telegram
   |                                          |
   |--- sendMessage ------------------------->|  once per target, returns id
   |--- editMessageText(id) ----------------->|  at every stage change
   |--- editMessageText(id) ----------------->|  every 60 s: time, last line
   |--- sendDocument ------------------------>|  zip or log, then by file id
   |                                          |
```

The file is uploaded once and the other targets get it by file id. A target
that fails does not stop the build or the other targets. Edits with identical
text are rejected with 400 and ignored. Uploads are limited to 50 MB. Without
`TELEGRAM_TOKEN` or targets every call is skipped.

## Configuration

Settings come from `config.env` (see `config.env.example`) or the
environment. `LTO`, `CODENAME` and `CLEAN` are asked for when unset and stdin
is a terminal.

| Variable | Meaning |
|---|---|
| `CODENAME` | 1-14 of `[A-Za-z0-9._-]`, release string and build host |
| `LTO` | `thin` (default) or `full` |
| `CLEAN` | `y` wipes `out/<variant>` first |
| `JOBS` | `make -j`, default `nproc` |
| `KERNEL_BRANCH` | kernel branch, default `aureole_oplus` |
| `KERNEL_REPO`, `KERNEL_DIR` | where to clone from, or an existing tree |
| `ANYKERNEL_REPO` | AnyKernel3 template |
| `SUSFS_DIR` | directory of `*.patch`, builds the SUSFS variant too |
| `TELEGRAM_TOKEN`, `TELEGRAM_CHAT` | bot token and targets |

Output:

| Path | Content |
|---|---|
| `release/Aureole-<codename>-<variant>-<version>-<date>.zip` | flashable zip |
| `release/Aureole-<codename>-<variant>-<version>-<date>-Image.gz` | the kernel image alone |
| `release/Aureole-<codename>-<variant>-<version>-<date>-modules.tar.gz` | the OPLUS modules |
| `release/Aureole-<codename>-<variant>-<version>-<date>-KernelSU-module.zip` | loads the scheduler drivers at boot |
| `release/build-failed-<stage>-<date>.txt` | stage, exit status, commit, matching error lines, `abi.diff`, full log |
| `out/<variant>/` | objects, `abi.expected`, `abi.actual`, `abi.diff` |
| `build.log` | output of the last run |

Host: bash 4.4+, git, curl, tar, make, bc, bison, flex, perl, python3, zip,
lz4, cpio, sha256sum, OpenSSL and libelf headers, optionally ccache.

## Local build

```sh
cp config.env.example config.env
./build.sh
```

## GitHub Actions

`Build` and `ABI check` are started by hand (`workflow_dispatch`) with
`codename`, `lto` and `branch`: `aureole_oplus`, `aureole` or `both`.
`other_branch` overrides `branch`. A first step checks the branch with
`git ls-remote` and fails at once if it is missing. The kernel and the
AnyKernel3 repository have to be public, the workflow clones them without a
token.

They run on `ubuntu-24.04`. The toolchain is cached, ccache is keyed by branch
and LTO mode with a fallback to the `aureole_oplus` cache. `TELEGRAM_TOKEN` and
`TELEGRAM_CHAT` are optional repository secrets. Artifacts are named after the
branch and kept 14 days, failure logs 7. Keep `lto` on `thin` there: a full LTO
link can starve the 16 GB runner even with 32 GB of swap.

After a successful build `release.sh` publishes `release/` as a GitHub release
tagged `<codename>-<release_type>-<date>-r<run>-<branch>`, a prerelease unless
the type is `stable`. The notes open with a `weekly build` / `stable build`
status heading and a branch, toolchain and LTO line, list each file with its
SHA256, then the `git shortlog` since the previous release of the same branch.
That previous kernel head is kept in a hidden
`<!-- head <branch> <type> <sha> -->` line.
