
# esp32-arduino-pm: power management and tickless idle (automatic light sleep).
# Appended to the lib-builder's configs/defconfig.esp32s3. Reviewed result: expected/sdkconfig.diff.
CONFIG_PM_ENABLE=y
CONFIG_FREERTOS_USE_TICKLESS_IDLE=y
CONFIG_PM_SLP_IRAM_OPT=y
CONFIG_PM_RTOS_IDLE_OPT=y
CONFIG_PM_LIGHT_SLEEP_CALLBACKS=y
CONFIG_ESP_WIFI_SLP_IRAM_OPT=y
CONFIG_ESP_WIFI_SLP_BEACON_LOST_OPT=y
CONFIG_USJ_NO_AUTO_LS_ON_CONNECTION=y
