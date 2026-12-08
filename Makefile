TARGET := iphone:clang:latest:14.0
ARCHS := arm64 arm64e
INSTALL_TARGET_PROCESSES := SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := Snowman
Snowman_FILES := Tweak.xm
Snowman_FRAMEWORKS := UIKit CoreMotion QuartzCore
Snowman_CFLAGS := -fobjc-arc -Wno-deprecated-declarations
Snowman_CCFLAGS := -std=c++17

include $(THEOS_MAKE_PATH)/tweak.mk
