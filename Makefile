.PHONY: install install-zellij dns check

install: install-zellij
	./scripts/install.sh

install-zellij:
	./scripts/install-zellij.sh

dns:
	./scripts/dns.sh

check:
	bash -n scripts/install.sh scripts/install-zellij.sh scripts/dns.sh
