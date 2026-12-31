APP = Superstrike Battery.app
APPDIR ?= $(HOME)/Applications
BIN = superstrike-battery

.PHONY: build icon install uninstall clean

build:
	swift build -c release
	rm -rf ".build/$(APP)"
	mkdir -p ".build/$(APP)/Contents/MacOS" ".build/$(APP)/Contents/Resources"
	cp Info.plist ".build/$(APP)/Contents/"
	cp "$$(swift build -c release --show-bin-path)/$(BIN)" ".build/$(APP)/Contents/MacOS/"
	cp AppIcon.icns ".build/$(APP)/Contents/Resources/"
	codesign --force --sign - ".build/$(APP)"

# Redraws AppIcon.icns after a change to the script.
icon:
	swift scripts/make-icon.swift AppIcon.icns

install: build
	mkdir -p "$(APPDIR)"
	-pkill -x $(BIN)
	rm -rf "$(APPDIR)/$(APP)"
	cp -R ".build/$(APP)" "$(APPDIR)/"
	open "$(APPDIR)/$(APP)"

uninstall:
	-pkill -x $(BIN)
	rm -rf "$(APPDIR)/$(APP)"

clean:
	rm -rf .build
