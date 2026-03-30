.PHONY: test e2e scenarios

test:
	timeout 60 nvim --headless -u tests/minimal_init.lua -c "PlenaryBustedDirectory tests/rummy/ { minimal_init = 'tests/minimal_init.lua' }"

e2e:
	XDG_CONFIG_HOME=/tmp/rummy-e2e-config XDG_DATA_HOME=/tmp/rummy-e2e-data timeout 300 nvim --headless -u tests/minimal_init.lua -c "PlenaryBustedFile tests/live_e2e_spec.lua"

scenarios:
	XDG_CONFIG_HOME=/tmp/rummy-scenario-config XDG_DATA_HOME=/tmp/rummy-scenario-data timeout 600 nvim --headless -u tests/minimal_init.lua -c "PlenaryBustedFile tests/scenario_e2e_spec.lua"
