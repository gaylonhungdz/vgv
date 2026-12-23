TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
INSTALL_TARGET_PROCESSES := VideoStar

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME := VSUnlock40
VSUnlock40_FILES := VSUnlock40.m
VSUnlock40_CFLAGS := -fobjc-arc -O2 -w
VSUnlock40_FRAMEWORKS := Foundation UIKit StoreKit

include $(THEOS_MAKE_PATH)/library.mk
