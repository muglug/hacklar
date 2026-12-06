HH_BIN ?= hh
HHVM_BIN ?= hhvm
HAKANA_BIN ?= ../hakana/target/release/hakana
export HHVM_BIN HAKANA_BIN

HHBC_FLAGS = -vRepo.Authoritative=true -vRepo.Path="$(CURDIR)/build/hhvm.hhbc" -vServer.SourceRoot="$(CURDIR)"

.PHONY: verify check-format check-hh check-hakana test test-models test-runtime test-mysql models hhbc migrate serve

verify: check-format check-hh check-hakana test

models:
	bin/models

hhbc:
	mkdir -p build
	"$(HHVM_BIN)" --hphp --input-dir . --output-dir build --dir src --dir generated --dir example --dir tests --inputs artisan.hack

migrate: hhbc
	"$(HHVM_BIN)" $(HHBC_FLAGS) artisan.hack migrate

serve: hhbc
	"$(HHVM_BIN)" -m server $(HHBC_FLAGS) -vServer.Type=proxygen -vServer.IP=127.0.0.1 \
		-vServer.Port=8080 -vAdminServer.Port=0 -vServer.GlobalDocument=/example/public/index.php

check-format:
	@# Hakana prints unformatted paths and exits successfully when it finds them.
	@files=$$("$(HAKANA_BIN)" format --check-formatting .) && \
		if [ -n "$$files" ]; then printf 'Files needing hakana format:\n%s\n' "$$files"; exit 1; fi
	@for fixture in tests/invalid/*.hack.bad; do \
		"$(HAKANA_BIN)" format < "$$fixture" | diff -u "$$fixture" - || exit 1; \
	done

check-hh:
	"$(HH_BIN)" check .
	HH_BIN="$(HH_BIN)" tests/type-errors hh

check-hakana:
	"$(HAKANA_BIN)" analyze --standalone --no-cache
	tests/type-errors hakana

test: test-models test-runtime

test-models:
	bin/models --check
	python3 tests/models.py

test-runtime: hhbc
	DB_CONNECTION=sqlite "$(HHVM_BIN)" $(HHBC_FLAGS) tests/integration.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/migrations.hack
	python3 tests/http_server.py

test-mysql: hhbc
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/integration.hack
