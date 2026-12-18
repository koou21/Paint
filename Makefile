ARCHS = armv7 arm64
TARGET := iphone:clang:12.4:7.0
THEOS_PLATFORM_DEB_COMPRESSION_TYPE = gzip
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Paint

Paint_FILES = src/Tweak.xm src/CIPreferences.m src/CIconProcessor.m src/CIColorBarView.m src/CIHomeEditor.m
Paint_CFLAGS = -fobjc-arc -Iheaders -Isrc
Paint_FRAMEWORKS = UIKit Foundation CoreFoundation CoreGraphics QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
