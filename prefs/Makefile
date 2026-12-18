ARCHS = armv7 arm64
TARGET := iphone:clang:12.4:7.0

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = PaintPrefs

PaintPrefs_FILES = CIPrefsRootListController.m ../src/CIPreferences.m ../src/CIconProcessor.m ../src/CIColorBarView.m
PaintPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation CoreGraphics QuartzCore
PaintPrefs_PRIVATE_FRAMEWORKS = Preferences
PaintPrefs_INSTALL_PATH = /Library/PreferenceBundles
PaintPrefs_CFLAGS = -fobjc-arc -I../src

include $(THEOS_MAKE_PATH)/bundle.mk

internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences$(ECHO_END)
	$(ECHO_NOTHING)cp entry.plist $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/Paint.plist$(ECHO_END)
