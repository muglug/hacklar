HH_BIN ?= hh
HHVM_BIN ?= hhvm
HAKANA_BIN ?= ../hakana/target/release/hakana
export HHVM_BIN

.PHONY: verify check-hh check-hakana test test-mysql models

verify: check-hh check-hakana test

models:
	bin/models

check-hh:
	"$(HH_BIN)" check .
	HH_BIN="$(HH_BIN)" tests/type-errors hh

check-hakana:
	"$(HAKANA_BIN)" analyze --standalone --no-cache
	HAKANA_BIN="$(HAKANA_BIN)" tests/type-errors hakana

test:
	bin/models --check
	python3 tests/models.py
	DB_CONNECTION=sqlite "$(HHVM_BIN)" tests/integration.hack
	"$(HHVM_BIN)" tests/migrations.hack
	python3 tests/http_server.py

test-mysql:
	DB_CONNECTION=mysql "$(HHVM_BIN)" tests/integration.hack
