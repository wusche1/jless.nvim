.PHONY: test unit e2e build

test: unit e2e

unit:
	nvim -l tests/run.lua

e2e:
	tests/e2e.sh

build:
	./build.sh
