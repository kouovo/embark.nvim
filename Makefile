.PHONY: test lint

# Plugin checkouts for the adapter specs; specs whose plugin is missing are skipped.
PLUGINS ?= $(HOME)/.local/share/nvim/lazy

test:
	@PLUGINS="$(PLUGINS)" timeout 120 nvim --clean --headless --cmd "set rtp^=$(CURDIR) columns=120 lines=40" -l tests/run.lua

lint:
	@stylua --check lua tests
