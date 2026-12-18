# esp32-arduino-pm

An Arduino core package for the ESP32-S3: Arduino-ESP32 3.3.12, with its ESP32-S3 libraries rebuilt with **power management and tickless idle** (automatic light sleep). Everything else is Espressif's release, unchanged.

| Package version | Based on | Changed | Index URL |
|---|---|---|---|
| `3.3.12-pm1` | Arduino-ESP32 3.3.12 (ESP-IDF v5.5.5) | `esp32s3-libs` only | `https://github.com/tineira/esp32-arduino-pm/releases/download/v3.3.12-pm1/package_esp32_pm_index.json` |

## Why

The [Hue Round switch](https://github.com/tineira/hue-round-switch) runs on a battery. Stock Arduino-ESP32 builds ESP-IDF without power management, so a sketch cannot use automatic light sleep: the chip stays awake between Wi-Fi beacons and between screen updates. With `CONFIG_PM_ENABLE` and `CONFIG_FREERTOS_USE_TICKLESS_IDLE`, a sketch can call `esp_pm_configure()` and the chip light-sleeps whenever every task is blocked. Tickless idle also steps the FreeRTOS tick by the time slept, so lwIP and FreeRTOS timeouts keep wall time.

These options are compiled into the libraries (`sdkconfig`), so a sketch cannot turn them on by itself.

## What differs from stock

Only `esp32s3-libs`. The platform (`esp32-core-3.3.12.zip`), the compilers, esptool and the libraries of the other chips are Espressif's files: the index points to Espressif's URLs with Espressif's checksums.

The ESP32-S3 libraries are built from the same inputs as Espressif's 3.3.12 (`shipped/3.3.12/versions.txt`: lib-builder, ESP-IDF, arduino-esp32, TinyUSB and every managed component at the shipped version), with these options added to the lib-builder's `configs/defconfig.esp32s3` ([`configs/defconfig.pm`](configs/defconfig.pm)):

| Option | Why |
|---|---|
| `CONFIG_PM_ENABLE=y` | Power management: `esp_pm_configure()`, PM locks, automatic light sleep. |
| `CONFIG_FREERTOS_USE_TICKLESS_IDLE=y` | Light sleep when all tasks are blocked. The tick is stepped by the time slept. |
| `CONFIG_PM_SLP_IRAM_OPT=y`, `CONFIG_PM_RTOS_IDLE_OPT=y` | Sleep and idle code in IRAM: shorter wake-up. |
| `CONFIG_PM_LIGHT_SLEEP_CALLBACKS=y` | Sleep entry and exit callbacks (sleep time, wake causes). |
| `CONFIG_ESP_WIFI_SLP_IRAM_OPT=y`, `CONFIG_ESP_WIFI_SLP_BEACON_LOST_OPT=y` | Wi-Fi sleep code in IRAM; recovery when a beacon is lost during sleep. |
| `CONFIG_USJ_NO_AUTO_LS_ON_CONNECTION=y` | No automatic light sleep while a computer is on the USB Serial/JTAG port. |

Not changed on purpose: `PM_SLP_DISABLE_GPIO` stays off (pins keep their state in sleep), `PM_PROFILING` stays off, `PM_POWER_DOWN_CPU_IN_LIGHT_SLEEP` stays as shipped.

The complete, reviewed difference of the resulting `sdkconfig` from Espressif's is [`expected/sdkconfig.diff`](expected/sdkconfig.diff): the options above and the options they select. A build fails if its difference is not exactly that list.

**Important for sketches:** the libraries only allow light sleep. Nothing sleeps until the sketch calls `esp_pm_configure()` with `light_sleep_enable = true`. Below 80 MHz the APB clock follows the CPU, so a sketch that lowers the minimum frequency must hold `ESP_PM_APB_FREQ_MAX` or `ESP_PM_CPU_FREQ_MAX` while it uses APB-clocked peripherals (SPI, LEDC, UART, I2C).

## Use it

In `sketch.yaml` (arduino-cli build profiles):

```yaml
profiles:
  xiao-s3:
    fqbn: esp32:esp32:XIAO_ESP32S3
    platforms:
      - platform: esp32:esp32 (3.3.12-pm1)
        platform_index_url: https://github.com/tineira/esp32-arduino-pm/releases/download/v3.3.12-pm1/package_esp32_pm_index.json
```

Then `arduino-cli compile --profile xiao-s3`. arduino-cli installs the platform from Espressif's archive and our `esp32s3-libs` archive, and checks each against the SHA-256 in the index.

In the Arduino IDE: add the index URL in **Preferences > Additional boards manager URLs**, then install **esp32** version `3.3.12-pm1` in the Boards Manager.

**Note on versions:** `3.3.12-pm1` is a SemVer pre-release of `3.3.12`, so it sorts *below* stock `3.3.12`. With Espressif's index also present, the Boards Manager and `arduino-cli core upgrade` offer stock `3.3.12` as an "update", which removes power management. Do not accept it. A `sketch.yaml` profile names the exact version and is not affected.

**Note on ESP-SR:** the archive has no `esp_sr/srmodels.bin`. A sketch that uses the `ESP_SR` library builds, but has no speech model to flash. Use stock 3.3.12 for ESP-SR sketches.

## How the build works

[`.github/workflows/build.yml`](.github/workflows/build.yml) runs [`scripts/build.sh`](scripts/build.sh) on every pull request and push, on `ubuntu-26.04` (the image is named, so the Python version stays the one the Python lock is for). The script:

1. **Checks the reference files.** It downloads Espressif's package index and `esp32s3-libs-3.3.12.zip`. `upstream/esp32-3.3.12.json` must equal the 3.3.12 entry of the live index. The zip must have the index's SHA-256, no symlinks, and the same memory variants as `shipped/3.3.12/`; its `versions.txt`, `sdkconfig`, `sdkconfig.h` files, `flags/` files and file list must equal `shipped/3.3.12/`.
2. **Fetches the sources at the pins** in [`pins.env`](pins.env), by full commit SHA: esp32-arduino-lib-builder, ESP-IDF (and its submodules at the recorded commits; the `IDF_TAG` tag must point to the pinned commit), arduino-esp32 and TinyUSB. It applies the lib-builder's own TinyUSB patch. The clones are shallow, so it sets each one's `core.abbrev` to the short-SHA length in the shipped `versions.txt`: the lib-builder writes these short SHAs into `versions.txt` and into every `sdkconfig.h` (`CONFIG_ARDUINO_IDF_COMMIT`).
3. **Pins every managed component** in the lib-builder's `main/idf_component.yml` to the exact version in `shipped/3.3.12/versions.txt` ([`scripts/pin_components.py`](scripts/pin_components.py)). `espressif/esp32-camera` comes from git and has no version in `versions.txt`: it is pinned to `master` as it was on the 3.3.12 release day. Then it **puts the reviewed [`expected/dependencies.lock`](expected/dependencies.lock) into the lib-builder** before any `idf.py` run. With it, the component manager downloads only the locked versions and stops with `InvalidComponentHashError` if the registry serves different content, before any component's CMake code runs.
4. **Installs the ESP-IDF tools** with `idf_tools.py install` (each download checked against IDF's `tools/tools.json` SHA-256), and **creates the ESP-IDF Python environment itself** from the hash-locked [`configs/python/wheels.lock`](configs/python/wheels.lock) and [`configs/python/sdists.lock`](configs/python/sdists.lock) (`pip install --require-hashes`, wheels only except esptool, which is built with the locked setuptools). It does not use `install-python-env`, which takes the newest allowed packages from PyPI without hashes. The constraints file that `export.sh` reads is the reviewed copy in `configs/`.
5. **Adds the PM options** and runs the lib-builder: `./build.sh -s -t esp32s3`.
6. **Guards.** The build fails if:
   - the venv's `pip freeze --all` is not exactly [`expected/python-packages.txt`](expected/python-packages.txt), or the constraints file is not the reviewed copy;
   - `versions.txt` differs from the shipped one in anything but branch labels ([`scripts/check_versions.py`](scripts/check_versions.py));
   - the `sdkconfig` difference from stock is not exactly [`expected/sdkconfig.diff`](expected/sdkconfig.diff); the memory variants are not stock's; or the full difference of a variant's `sdkconfig.h` is not exactly `expected/sdkconfig.h/<variant>.diff` ([`scripts/check_config.sh`](scripts/check_config.sh));
   - a `flags/` file differs from stock. `flags/includes` and `flags/ld_libs` may have stock's tokens in another order (the pins change the component order; the link puts `ld_libs` inside `--start-group`/`--end-group`);
   - `dependencies.lock` (every managed component's version and content hash) is not exactly `expected/dependencies.lock`;
   - the archive's file list differs from Espressif's except as in [`expected/files.diff`](expected/files.diff), or the tree has a symlink.
7. **Packages** `esp32s3-libs-3.3.12-pm1.tar.gz` ([`scripts/package.sh`](scripts/package.sh)): one root folder `esp32s3-libs/`, as in Espressif's zip, with the libraries, `sdkconfig`, `versions.txt`, `LICENSES/` and `BUILD-INFO.txt`. A source with no licence file gets a `LICENSE.spdx` with the licence its manifest declares. `BUILD-INFO.txt` names the commit and any shortcut used (`SKIP_BUILD`, `SKIP_UPSTREAM_CHECK`, `UPDATE_LOCK`). The tar is reproducible (sorted names, fixed owner and time, no gzip timestamp). It writes the SHA-256.
8. **Writes the index** `package_esp32_pm_index.json` ([`scripts/make_index.py`](scripts/make_index.py)) from `upstream/esp32-3.3.12.json`: the same platform entry with version `3.3.12-pm1`, every tool unchanged, and `esp32s3-libs 3.3.12-pm1` pointing to our archive with its SHA-256 and size. [`scripts/check_index.py`](scripts/check_index.py) checks it against the archive and the upstream entry.

The archive leaves out `esp_sr/` (the ESP-SR speech models, 3.3 MB). The Arduino build copies them only for sketches that use the `ESP_SR` library. The ESP-SR libraries stay: they are in the link flags of every sketch, and leaving out the `esp_sr` lib-builder feature would change the `sdkconfig` and the flash settings.

### Release

**Before the first tag, these repository settings must be on** (a maintainer sets them; the workflow cannot):
- **Immutable releases.** A published release and its assets cannot change. Two builds of one commit are not byte-identical (esp_matter compiles in its build time), so without this a deleted and re-made release would serve other bytes under the same version.
- **A tag ruleset for `v*`** that blocks updates and deletions, and **protection for `main`**.

Steps:
1. Merge the reviewed pull request.
2. Push the tag `v<PM_VERSION>` (from `pins.env`) on that commit of `main`.
3. The tag runs the same build. Then the `release` job checks that the event is a tag push, the tagged commit is on `main`, the tag is `v<PM_VERSION>`, the archive matches its `.sha256` file, `BUILD-INFO.txt` says `Shortcuts: none`, and the index is right (`scripts/check_index.py`). It creates the release as a draft with the archive, its `.sha256` file and the index, checks the three assets, and then publishes it. Only that job can write to the repository (`contents: write`). Every other job reads only.
4. Compare the released archive with the reviewed one (the CI artifact of the pull request):

   ```sh
   scripts/compare_archives.sh <reviewed>.tar.gz esp32s3-libs-<PM_VERSION>.tar.gz
   ```

   The files that are not libraries must be identical, except `BUILD-INFO.txt` and esp_matter's `FirmwareBuildTime.h`. Every `.a` and `.elf` must have identical disassembly, except `libespressif__esp_matter.a`. The script needs a built `work/` tree (or `OBJDUMP` set to `xtensa-esp32s3-elf-objdump`).

### Rebuild on your own computer

On Ubuntu 26.04 (or WSL2 with it), x86_64, with `git wget curl unzip jq flex bison gperf python3 python3-pip python3-venv cmake ninja-build ccache libffi-dev libssl-dev libusb-1.0-0` (the packages the workflow installs). The Python lock is for this Python (3.14) and platform:

```sh
scripts/build.sh
```

Output in `dist/`. A cold build takes about 20–50 minutes and needs about 15 GB in `work/`. `SKIP_BUILD=1` runs the guards, the packaging and the index again on the existing `work/` tree. `INDEX_URL_BASE` sets where the index says the archive is (with or without a final `/`).

## Bump to a new core

1. Copy the new release's `versions.txt`, `sdkconfig`, `<variant>/include/sdkconfig.h` files, `flags/` files and file list into `shipped/<new>/` (from Espressif's `esp32s3-libs-<new>.zip`), and run `scripts/extract_upstream.py <Espressif's package_esp32_index.json> <new> upstream/esp32-<new>.json`.
2. In `pins.env`, set `CORE_VERSION`, `PM_VERSION` (`<new>-pm1`), `IDF_TAG` (the ESP-IDF tag in the new `versions.txt`) and the SHAs from the new `versions.txt` (resolve each short SHA to the full one). Set `ESP32_CAMERA_SHA` to esp32-camera's `master` on the release day.
3. Check that each option in `configs/defconfig.pm` still exists in the new ESP-IDF's Kconfig.
4. If the ESP-IDF minor version changes: copy its `espidf.constraints.v<major.minor>.txt` (from `https://dl.espressif.com/dl/esp-idf/`) into `configs/`, write `expected/python-packages.txt` (a reviewed `pip freeze --all` of a venv made by the new IDF's `install.sh`), and run `scripts/lock_python.sh` to write `configs/python/*.lock`. Review the package list and versions.
5. Run the build with `UPDATE_LOCK=1` (the old lock does not fit the new components). The guards fail and write what they found to `dist/actual/`. Review each file. The `sdkconfig` difference must be only the PM options and what they select. Then copy `dist/actual/sdkconfig.diff`, `dist/actual/sdkconfig.h/*.diff` and `dist/actual/dependencies.lock` to the same names in `expected/` (not `versions.txt`, which is compared with the shipped one).
6. Run `SKIP_BUILD=1 UPDATE_LOCK=1 scripts/build.sh` again. If the file list differs, review `dist/files.diff` and copy it to `expected/files.diff`. Then run a full build without `UPDATE_LOCK`: it must pass with the new lock seeded.
7. Open a pull request. After review and merge, follow "Release".

## Licences

- The scripts and files of this repository: [MIT](LICENSE).
- The built libraries keep the licences of their sources: ESP-IDF (Apache-2.0, with third-party components under their own licences), arduino-esp32 (LGPL-2.1), TinyUSB (MIT), and each managed component under its own licence. The archive's `LICENSES/` folder holds the licence files of all of them, copied from the source trees.
- The other packages the index points to are Espressif's releases, under their own licences.
