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

## How the build works

[`.github/workflows/build.yml`](.github/workflows/build.yml) runs [`scripts/build.sh`](scripts/build.sh) on every pull request and push. The script:

1. **Checks the reference files.** It downloads Espressif's package index and `esp32s3-libs-3.3.12.zip`. `upstream/esp32-3.3.12.json` must equal the 3.3.12 entry of the live index. The zip must have the index's SHA-256, and its `versions.txt`, `sdkconfig`, `sdkconfig.h` files and file list must equal `shipped/3.3.12/`.
2. **Fetches the sources at the pins** in [`pins.env`](pins.env), by full commit SHA: esp32-arduino-lib-builder, ESP-IDF (and its submodules at the recorded commits; the `v5.5.5` tag must point to the pinned commit), arduino-esp32 and TinyUSB. It applies the lib-builder's own TinyUSB patch. The clones are shallow, so it sets each one's `core.abbrev` to the short-SHA length in the shipped `versions.txt`: the lib-builder writes these short SHAs into `versions.txt` and into every `sdkconfig.h` (`CONFIG_ARDUINO_IDF_COMMIT`).
3. **Pins every managed component** in the lib-builder's `main/idf_component.yml` to the exact version in `shipped/3.3.12/versions.txt` ([`scripts/pin_components.py`](scripts/pin_components.py)). Without pins, the component manager takes the newest match. `espressif/esp32-camera` comes from git and has no version in `versions.txt`: it is pinned to `master` as it was on the 3.3.12 release day.
4. **Adds the PM options** and runs the lib-builder: `./build.sh -s -t esp32s3`.
5. **Guards.** The build fails if:
   - `versions.txt` differs from the shipped one in anything but branch labels ([`scripts/check_versions.py`](scripts/check_versions.py));
   - the `sdkconfig` difference from stock is not exactly [`expected/sdkconfig.diff`](expected/sdkconfig.diff), or the `sdkconfig.h` difference of a memory variant is not exactly `expected/sdkconfig.h/<variant>.diff` ([`scripts/check_config.sh`](scripts/check_config.sh));
   - `dependencies.lock` (every managed component's version and content hash) is not exactly [`expected/dependencies.lock`](expected/dependencies.lock);
   - the archive's file list differs from Espressif's except as in [`expected/files.diff`](expected/files.diff).
6. **Packages** `esp32s3-libs-3.3.12-pm1.tar.gz` ([`scripts/package.sh`](scripts/package.sh)): one root folder `esp32s3-libs/`, as in Espressif's zip, with the libraries, `sdkconfig`, `versions.txt`, `LICENSES/` and `BUILD-INFO.txt`. The tar is reproducible (sorted names, fixed owner and time, no gzip timestamp). It writes the SHA-256.
7. **Writes the index** `package_esp32_pm_index.json` ([`scripts/make_index.py`](scripts/make_index.py)) from `upstream/esp32-3.3.12.json`: the same platform entry with version `3.3.12-pm1`, every tool unchanged, and `esp32s3-libs 3.3.12-pm1` pointing to our archive with its SHA-256 and size.

The archive leaves out `esp_sr/` (the ESP-SR speech models, 3.3 MB). The Arduino build copies them only for sketches that use the `ESP_SR` library. The ESP-SR libraries stay: they are in the link flags of every sketch, and leaving out the `esp_sr` lib-builder feature would change the `sdkconfig` and the flash settings.

### Release

A tag `v<PM_VERSION>` (from `pins.env`) on a reviewed commit of `main` runs the same build. Then the `release` job checks the tag, the archive's SHA-256 and the index, and publishes the GitHub release with the archive, its `.sha256` file and the index. Only that job can write to the repository (`contents: write`). Every other job reads only.

### Rebuild on your own computer

On Linux (or WSL2) with `git curl unzip jq python3 python3-venv cmake ninja-build ccache flex bison gperf`:

```sh
scripts/build.sh
```

Output in `dist/`. A cold build takes about 20–40 minutes and needs about 15 GB in `work/`. `SKIP_BUILD=1` runs the guards, the packaging and the index again on the existing `work/` tree. `INDEX_URL_BASE` sets where the index says the archive is.

## Bump to a new core

1. Copy the new release's `versions.txt`, `sdkconfig`, `<variant>/include/sdkconfig.h` files and file list into `shipped/<new>/` (from Espressif's `esp32s3-libs-<new>.zip`), and run `scripts/extract_upstream.py <Espressif's package_esp32_index.json> <new> upstream/esp32-<new>.json`.
2. In `pins.env`, set `CORE_VERSION`, `PM_VERSION` (`<new>-pm1`) and the SHAs from the new `versions.txt` (resolve each short SHA to the full one). Set `ESP32_CAMERA_SHA` to esp32-camera's `master` on the release day.
3. Check that each option in `configs/defconfig.pm` still exists in the new ESP-IDF's Kconfig.
4. Run the build. The guards fail and write the actual differences to `dist/actual/`. Review them: the `sdkconfig` difference must be only the PM options and what they select. Then copy them to `expected/`.
5. Open a pull request. After review and merge, push the tag `v<PM_VERSION>`.

## Licences

- The scripts and files of this repository: [MIT](LICENSE).
- The built libraries keep the licences of their sources: ESP-IDF (Apache-2.0, with third-party components under their own licences), arduino-esp32 (LGPL-2.1), TinyUSB (MIT), and each managed component under its own licence. The archive's `LICENSES/` folder holds the licence files of all of them, copied from the source trees.
- The other packages the index points to are Espressif's releases, under their own licences.
