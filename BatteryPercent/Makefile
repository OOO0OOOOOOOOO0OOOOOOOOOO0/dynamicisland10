TARGET = iphone:clang:latest:10.0
ARCHS = arm64
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = BatteryPercent
BatteryPercent_FILES = Tweak.x
BatteryPercent_FRAMEWORKS = UIKit QuartzCore CoreGraphics
BatteryPercent_CFLAGS = -fobjc-arc -fno-modules -Wno-error=deprecated-module-dot-map -Wno-deprecated-module-dot-map \
	-fobjc-runtime=ios-10.0 -fno-objc-convert-messages-to-runtime-calls -fno-objc-msgsend-selector-stubs
BatteryPercent_LDFLAGS = -Wl,-ld_classic
include $(THEOS_MAKE_PATH)/tweak.mk
