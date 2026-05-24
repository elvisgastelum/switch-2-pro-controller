SCRIPT := ./switch2-pro-controller-install.sh

.PHONY: help install start activate status verify logs uninstall reinstall

help:
	@printf '%s\n' "Targets: install start activate status verify logs uninstall reinstall"

install:
	@$(SCRIPT) install
	@$(SCRIPT) start

start:
	@$(SCRIPT) start

activate:
	@$(SCRIPT) activate

status:
	@$(SCRIPT) status

verify:
	@$(SCRIPT) verify

logs:
	@$(SCRIPT) logs

uninstall:
	@$(SCRIPT) uninstall

reinstall:
	@$(SCRIPT) uninstall || true
	@$(SCRIPT) install
