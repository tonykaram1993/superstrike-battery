APP = Superstrike Battery.app
APPDIR ?= $(HOME)/Applications
BIN = superstrike-battery

.PHONY: build install uninstall clean

build:
	swift build -c release
	rm -rf ".build/$(APP)"
	mkdir -p ".build/$(APP)/Contents/MacOS"
	cp Info.plist ".build/$(APP)/Contents/"
	cp "$$(swift build -c release --show-bin-path)/$(BIN)" ".build/$(APP)/Contents/MacOS/"
	codesign --force --sign - ".build/$(APP)"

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
