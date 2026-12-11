TARGET = iphone:clang:latest:10.0
ARCHS = arm64
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = HomeBar
HomeBar_FILES = Tweak.x
HomeBar_FRAMEWORKS = UIKit QuartzCore CoreGraphics
HomeBar_CFLAGS = -fobjc-arc -fno-modules -Wno-error=deprecated-module-dot-map -Wno-deprecated-module-dot-map \
	-fobjc-runtime=ios-10.0 -fno-objc-convert-messages-to-runtime-calls -fno-objc-msgsend-selector-stubs
HomeBar_LDFLAGS = -Wl,-ld_classic
include $(THEOS_MAKE_PATH)/tweak.mk
