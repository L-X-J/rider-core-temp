# Supplement the board Makefile. Reuse the exact target flags for the flash
# layout and image sections, without calling the SDK's USB download target.
ifeq ($(RIDER_FACTORY),1)
DEFINES += -DRIDER_FACTORY_V004=1
endif

.PHONY: rider-package-inputs
rider-package-inputs: $(OUT_ELF)
	$(QUIET) $(CC) $(CFLAGS) $(DEFINES) $(INCLUDES) -D__LD__ -E -P $(ROOT_PREFIX)/cpu/bd19/tools/isd_config_rule.c -o $(BUILD_DIR)/isd_config.ini
	$(QUIET) $(CC) $(CFLAGS) $(DEFINES) $(INCLUDES) -D__LD__ -E -P $(ROOT_PREFIX)/cpu/bd19/tools/download.c -o $(BUILD_DIR)/download.sh
