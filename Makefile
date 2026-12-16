.PHONY: install dns check

install:
	./scripts/install.sh

dns:
	./scripts/dns.sh

check:
	bash -n scripts/install.sh scripts/dns.sh
