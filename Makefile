.PHONY: test

test:
	nvim --headless -u tests/minimal_init.lua -c "PlenaryBustedDirectory tests/rummy/ { minimal_init = 'tests/minimal_init.lua' }"
