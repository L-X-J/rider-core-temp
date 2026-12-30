# OpenCoreBodyTemp · AC632N (bd19)
# The board Makefile owns compiler flags, linking and SDK post-build steps.
# Linux q32s tools live in /opt/jieli. Allow enough descriptors for the linker
# (ulimit -n 8192). The vendor post-build step may access a connected programmer.
.PHONY: all clean ac632n_rider_core_temp clean_ac632n_rider_core_temp

all: ac632n_rider_core_temp
	@echo +ALL DONE

clean: clean_ac632n_rider_core_temp
	@echo +CLEAN DONE

ac632n_rider_core_temp:
	$(MAKE) -C apps/rider_core_temp/board/bd19 -f Makefile

clean_ac632n_rider_core_temp:
	$(MAKE) -C apps/rider_core_temp/board/bd19 -f Makefile clean
