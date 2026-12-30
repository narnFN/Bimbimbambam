export ARCHS = arm64
export TARGET = iphone:clang:latest:14.0

include $(THEOS)/makefiles/common.mk

# library.mk (а не tweak.mk): без линковки CydiaSubstrate, работает без джейлбрейка
LIBRARY_NAME = TikTokBadges

TikTokBadges_FILES = Tweak.x
TikTokBadges_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
TikTokBadges_FRAMEWORKS = UIKit Foundation CoreGraphics
TikTokBadges_LOGOS_DEFAULT_GENERATOR = internal

include $(THEOS_MAKE_PATH)/library.mk
