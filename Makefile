NAME = CrunzhLauncher
APP = .build/$(NAME).app
BINARY = $(APP)/Contents/MacOS/$(NAME)
SOURCES = $(wildcard Sources/*.swift)
STRINGS = $(wildcard Resources/*.lproj/Localizable.strings)
FLAGS = -module-cache-path .build/cache -target $(shell uname -m)-apple-macosx15.2
IDENTITY ?= -

.PHONY: build run test test-window archive
build: $(BINARY)

$(BINARY): $(SOURCES) $(STRINGS) Info.plist Makefile Assets/AppIcon.icns LICENSE
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	plutil -lint $(STRINGS)
	cp -R Resources/*.lproj $(APP)/Contents/Resources/
	cp Assets/AppIcon.icns LICENSE $(APP)/Contents/Resources/
	cp Info.plist $(APP)/Contents/
	swiftc $(FLAGS) -O $(SOURCES) -o $@
	codesign --force --options runtime --sign "$(IDENTITY)" $(APP)

run: build
	open $(APP)

test:
	mkdir -p .build
	swiftc $(FLAGS) $(filter-out Sources/Main.swift,$(SOURCES)) Tests/*.swift -o .build/tests
	.build/tests

test-window:
	mkdir -p .build
	swiftc $(FLAGS) -D WINDOW_TEST $(SOURCES) Tests/Window.swift -o .build/window-test
	.build/window-test

archive: build
	ditto -c -k --keepParent $(APP) .build/$(NAME).zip
	shasum -a 256 .build/$(NAME).zip
