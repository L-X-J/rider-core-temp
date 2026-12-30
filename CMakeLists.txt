cmake_minimum_required(VERSION 3.20)

project(OpenCoreBodyTemp LANGUAGES C)

set(CMAKE_C_STANDARD 99)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

# The firmware remains Makefile-based; this target exists only for CLion indexing.
set(JL_EXTERNAL_INCLUDE_DIR "" CACHE PATH
    "Optional q32s toolchain include directory")
if(NOT JL_EXTERNAL_INCLUDE_DIR)
    foreach(candidate
        "/opt/jieli/q32s/include"
        "C:/JL/pi32/q32s-include"
    )
        if(IS_DIRECTORY "${candidate}")
            set(JL_EXTERNAL_INCLUDE_DIR "${candidate}" CACHE PATH
                "Optional q32s toolchain include directory" FORCE)
            break()
        endif()
    endforeach()
endif()

# Only index the Rider app. Keep the include paths in sync with the board
# Makefile. The host compiler cannot assemble q32s-specific SDK code.
set(JL_RIDER_INDEX_INCLUDE_DIRS
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/rider_core_temp/include"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/rider_core_temp/board/bd19"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/common/config/include"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/driver"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/driver/device"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/driver/cpu/bd19"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/system"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/system/generic"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/system/device"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/system/fs"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/btctrler"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/btctrler/port/bd19"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/update"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/btstack"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/btstack/third_party/common"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/btstack/third_party/rcsp"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/media/media_new"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/media/media_new/media"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/media/media_new/media/cpu/bd19"
    "${CMAKE_CURRENT_SOURCE_DIR}/include_lib/media/media_new/media/cpu/bd19/asm"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/common"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/common/include"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/common/device"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/common/device/usb"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/common/third_party_profile/common"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/common/third_party_profile/jieli"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/common/third_party_profile/jieli/JL_rcsp"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/common/third_party_profile/jieli/JL_rcsp/bt_trans_data"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/common/third_party_profile/jieli/JL_rcsp/rcsp_updata"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/common/third_party_profile/jieli/gatt_common"
    "${CMAKE_CURRENT_SOURCE_DIR}/cpu/bd19"
)

if(IS_DIRECTORY "${JL_EXTERNAL_INCLUDE_DIR}")
    list(APPEND JL_RIDER_INDEX_INCLUDE_DIRS "${JL_EXTERNAL_INCLUDE_DIR}")
endif()

file(GLOB_RECURSE JL_RIDER_INDEX_SOURCES CONFIGURE_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/rider_core_temp/include/*.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/rider_core_temp/config/*.c"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/rider_core_temp/config/*.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/rider_core_temp/board/bd19/*.c"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/rider_core_temp/board/bd19/*.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/rider_core_temp/app_main.c"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/rider_core_temp/version.c"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/rider_core_temp/modules/**/*.c"
    "${CMAKE_CURRENT_SOURCE_DIR}/apps/rider_core_temp/modules/**/*.h"
)

if(NOT JL_RIDER_INDEX_SOURCES)
    message(FATAL_ERROR "No AC632N OpenCoreBodyTemp sources found for CLion indexing")
endif()

add_library(ac632n_rider_core_temp_indexing STATIC EXCLUDE_FROM_ALL ${JL_RIDER_INDEX_SOURCES})
target_include_directories(ac632n_rider_core_temp_indexing PRIVATE ${JL_RIDER_INDEX_INCLUDE_DIRS})
target_compile_definitions(ac632n_rider_core_temp_indexing PRIVATE
    JL_CLION_INDEX
    SUPPORT_MS_EXTENSIONS
    CONFIG_RELEASE_ENABLE
    CONFIG_CPU_BD19
    CONFIG_FREE_RTOS_ENABLE
    CONFIG_EQ_SUPPORT_ASYNC
    EQ_DESIGN_IN_MASK
    SINE_MAKE_IN_MASK
    CONFIG_MMU_ENABLE
    CONFIG_AEC_M=256
    CONFIG_AUDIO_ONCHIP
    CONFIG_MEDIA_NEW_ENABLE
    __GCC_Q32S__
    __Q32S__
    CONFIG_NEW_ECC_ENABLE
    CONFIG_CRYPTO_TOOLBOX_OSIZE_IN_MASKROM
    EVENT_HANDLER_NUM_CONFIG=2
    EVENT_TOUCH_ENABLE_CONFIG=0
    EVENT_POOL_SIZE_CONFIG=256
    CONFIG_EVENT_KEY_MAP_ENABLE=0
    TIMER_POOL_NUM_CONFIG=10
    APP_ASYNC_POOL_NUM_CONFIG=0
    SDK_VERSION_CFG_DEFINE=0x240001
    SDK_VERSION_DATE_DEFINE=20241231
    VFS_ENABLE=1
    USE_SDFILE_NEW=1
    VFS_FILE_POOL_NUM_CONFIG=0
    SDFILE_VERSION=0x020000
    VM_MAX_SIZE_CONFIG=16*1024
    VM_ITEM_MAX_NUM=256
    CONFIG_TWS_ENABLE
    CONFIG_LITE_AEC_ENABLE=0
    CONFIG_LITE_AUDIO
    CONFIG_LMP_RESET_ENABLE
    CONFIG_LMP_REFRESH_ENCRYPTION_KEY_ENABLE
    CONFIG_LINK_DISTURB_SCAN_ENABLE=0
    CONFIG_BTCTRLER_TASK_DEL_ENABLE
    CONFIG_UPDATA_ENABLE
    CONFIG_OTA_UPDATA_ENABLE
    CONFIG_ITEM_FORMAT_VM
    TCFG_APP_BT_EN=1
    USB_PC_NO_APP_MODE
)
# The SDK's public sm.h contains one legacy declaration with an omitted type.
# q32s accepts it, but host Clang treats it as an error.  Keep this tolerance
# isolated to the non-firmware indexing target instead of modifying SDK files.
target_compile_options(ac632n_rider_core_temp_indexing PRIVATE
    -fms-extensions
    -Wno-implicit-int
)
source_group(TREE "${CMAKE_CURRENT_SOURCE_DIR}" FILES ${JL_RIDER_INDEX_SOURCES})

set(JL_MAKE_COMMAND "make" CACHE STRING "Make command used by firmware targets")
add_custom_target(firmware_ac632n_rider_core_temp
    COMMAND "${JL_MAKE_COMMAND}" ac632n_rider_core_temp -j
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
    USES_TERMINAL
)
add_custom_target(firmware_clean_ac632n_rider_core_temp
    COMMAND "${JL_MAKE_COMMAND}" clean_ac632n_rider_core_temp -j
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
    USES_TERMINAL
)
