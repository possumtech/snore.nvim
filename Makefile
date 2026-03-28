.PHONY: test e2e

test:
	timeout 60 nvim --headless -u tests/minimal_init.lua -c "PlenaryBustedDirectory tests/rummy/ { minimal_init = 'tests/minimal_init.lua' }"

e2e:
	XDG_CONFIG_HOME=/tmp/rummy-e2e-config XDG_DATA_HOME=/tmp/rummy-e2e-data timeout 120 nvim --headless -u tests/minimal_init.lua -c "PlenaryBustedFile tests/live_e2e_spec.lua"
