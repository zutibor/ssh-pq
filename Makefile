# ssh-pq - development, test, Docker check environment and release tasks.
# Run `make` for the grouped list of targets.

.DEFAULT_GOAL := help
SHELL := /bin/sh

SCRIPTS := ssh-pq install.sh tests/fake-ssh \
           docker/server/entrypoint.sh docker/client/entrypoint.sh \
           docker/client/check.sh docker/client/check-install.sh \
           scripts/github-setup.sh
BATS    := tests/*.bats
VERSION := $(shell sed -n 's/^version=//p' ssh-pq)
SHELLS  ?= sh dash bash busybox
PREFIX  ?= /usr/local
DESTDIR ?=
COMPOSE := docker compose -f docker/docker-compose.yml
SH      ?= bash
REPO    ?= zutibor/ssh-pq

# Colors only on a terminal, and never with NO_COLOR set.
ifeq ($(NO_COLOR)$(shell test -t 2 || echo no),)
  ESC    := $(shell printf '\033')
  BOLD   := $(ESC)[1m
  DIM    := $(ESC)[2m
  RED    := $(ESC)[31m
  GREEN  := $(ESC)[32m
  YELLOW := $(ESC)[33m
  BLUE   := $(ESC)[34m
  CYAN   := $(ESC)[36m
  RESET  := $(ESC)[0m
endif

# $(call step,Text) prints a highlighted step header.
step = @printf '$(BLUE)$(BOLD)==> %s$(RESET)\n' "$(1)"
ok   = @printf '$(GREEN)$(BOLD)✔ %s$(RESET)\n' "$(1)"

# Fails with a hint unless the Docker environment is running.
define require_up
	@$(COMPOSE) ps --status running --services 2>/dev/null | grep -qx '$(1)' || { \
	  printf '$(RED)%s is not running.$(RESET) Start the environment with $(BOLD)make docker-up$(RESET)\n' '$(1)'; \
	  exit 1; }
endef

.PHONY: help lint fmt test test-unit test-install test-shells test-integration check \
        docker-build docker-up docker-down docker-status docker-logs docker-check docker-demo \
        client client-clean server \
        dist release-check version github-setup install uninstall clean

##@ Help

help: ## Show this help
	@printf '\n$(BOLD)ssh-pq$(RESET) $(DIM)v$(VERSION)$(RESET)\n\nUsage: $(CYAN)make$(RESET) $(YELLOW)<target>$(RESET)\n'
	@awk 'BEGIN { FS = ":.*## " } \
	  /^##@ / { printf "\n$(BOLD)%s$(RESET)\n", substr($$0, 5); next } \
	  /^[a-zA-Z0-9_-]+:.*## / { printf "  $(CYAN)%-20s$(RESET) %s\n", $$1, $$2 }' $(MAKEFILE_LIST)
	@printf '\n'

##@ Code quality

lint: ## Run shellcheck and the shfmt format check
	$(call step,shellcheck)
	@shellcheck -s sh $(SCRIPTS)
	@shellcheck $(BATS)
	$(call step,shfmt)
	@shfmt -d $(SCRIPTS) $(BATS)
	$(call ok,lint passed)

fmt: ## Format all shell sources with shfmt
	$(call step,shfmt -w)
	@shfmt -w $(SCRIPTS) $(BATS)

##@ Tests

test: test-unit test-install ## Unit and installer tests

test-unit: ## Unit tests of the wrapper, against a fake ssh
	$(call step,unit tests)
	@bats tests/ssh-pq.bats

test-install: ## Tests of install.sh and ssh-pq --update
	$(call step,installer tests)
	@bats tests/install.bats

test-shells: ## Unit tests under every shell in SHELLS that is installed
	@for s in $(SHELLS); do \
	  if [ "$$s" = busybox ]; then cmd="busybox sh"; else cmd=$$s; fi; \
	  if command -v $$s >/dev/null 2>&1; then \
	    printf '$(BLUE)$(BOLD)==> unit tests under %s$(RESET)\n' "$$cmd"; \
	    TEST_SHELL="$$cmd" bats tests/ssh-pq.bats || exit 1; \
	  else \
	    printf '$(YELLOW)==> %s not installed, skipped$(RESET)\n' "$$s"; \
	  fi; \
	done

test-integration: ## Integration tests against local unprivileged sshd servers
	$(call step,integration tests)
	@bats tests/integration.bats

check: lint test test-shells test-integration ## Everything CI runs (without Docker)
	$(call ok,all checks passed)

##@ Docker check environment (1 server, 2 clients)

docker-build: ## Build the server and client images (VERBOSE=1 shows the build log)
	$(call step,building images)
	@$(COMPOSE) build $(if $(VERBOSE),,--quiet)

docker-up: docker-build ## Start server, client and client-clean in the background
	$(call step,starting the environment)
	@$(COMPOSE) up -d --wait
	@printf '\n$(GREEN)$(BOLD)Environment is up.$(RESET)\n'
	@printf '  $(CYAN)make client$(RESET)         shell on the client $(DIM)with$(RESET) ssh-pq installed\n'
	@printf '  $(CYAN)make client-clean$(RESET)   shell on the client $(DIM)without$(RESET) ssh-pq\n'
	@printf '  then: $(YELLOW)ssh pq-server$(RESET) or $(YELLOW)ssh classic-server$(RESET)\n\n'

docker-down: ## Stop the environment and remove its key volume
	$(call step,stopping the environment)
	@$(COMPOSE) down -v --remove-orphans

docker-status: ## Show the containers of the environment
	@$(COMPOSE) ps

docker-logs: ## Follow the server and client logs
	@$(COMPOSE) logs -f

docker-check: docker-build ## Run the automated checks on both clients (leaves a running environment up)
	@running=$$($(COMPOSE) ps -q server); rc=0; \
	printf '$(BLUE)$(BOLD)==> client: ssh-pq against the PQ and the classic server$(RESET)\n'; \
	$(COMPOSE) run --rm -T client check || rc=1; \
	printf '$(BLUE)$(BOLD)==> client-clean: install, use, update, uninstall$(RESET)\n'; \
	$(COMPOSE) run --rm -T client-clean check-install || rc=1; \
	[ -n "$$running" ] || $(COMPOSE) down -v --remove-orphans >/dev/null 2>&1; \
	if [ $$rc = 0 ]; then printf '$(GREEN)$(BOLD)✔ Docker checks passed$(RESET)\n'; \
	else printf '$(RED)$(BOLD)✘ Docker checks failed$(RESET)\n'; fi; \
	exit $$rc

docker-demo: ## Show the report for both connections from the client
	$(call require_up,client)
	@printf '$(DIM)client$$ ssh pq-server hostname$(RESET)\n'
	@$(COMPOSE) exec -u demo client bash -ic 'ssh pq-server hostname' 2>&1 | grep -vE 'job control|terminal process group'
	@printf '\n$(DIM)client$$ ssh classic-server hostname$(RESET)\n'
	@$(COMPOSE) exec -u demo client bash -ic 'ssh classic-server hostname' 2>&1 | grep -vE 'job control|terminal process group'

##@ Docker shells (after make docker-up)

client: ## Shell on the client with ssh-pq installed (SH=zsh|fish|sh|mksh|tcsh, default bash)
	$(call require_up,client)
	@$(COMPOSE) exec -u demo client $(SH)

client-clean: ## Shell on the client without ssh-pq (SH=... as above)
	$(call require_up,client-clean)
	@$(COMPOSE) exec -u demo client-clean $(SH)

server: ## Root shell on the server
	$(call require_up,server)
	@$(COMPOSE) exec server sh

##@ Release

dist: ## Build the release files in dist/ (ssh-pq, install.sh, SHA256SUMS)
	$(call step,building dist/)
	@rm -rf dist && mkdir -p dist
	@cp ssh-pq install.sh dist/
	@cd dist && if command -v sha256sum >/dev/null 2>&1; then sha256sum ssh-pq install.sh; \
	  else shasum -a 256 ssh-pq install.sh; fi >SHA256SUMS
	@cat dist/SHA256SUMS

release-check: ## Check that TAG (e.g. TAG=v1.2.3) matches the version and CHANGELOG
	@[ -n "$(TAG)" ] || { printf '$(RED)usage: make release-check TAG=v1.2.3$(RESET)\n'; exit 1; }
	@[ "$(TAG)" = "v$(VERSION)" ] || { printf '$(RED)tag %s does not match version=%s in ssh-pq$(RESET)\n' "$(TAG)" "$(VERSION)"; exit 1; }
	@grep -q '^## \[$(VERSION)\]' CHANGELOG.md || { printf '$(RED)CHANGELOG.md has no section for %s$(RESET)\n' "$(VERSION)"; exit 1; }
	$(call ok,release $(TAG) is consistent)

version: ## Print the version in ssh-pq
	@printf '%s\n' "$(VERSION)"

##@ GitHub

github-setup: ## Enforce the CI checks on GitHub: ruleset, vulnerability reporting, Dependabot (REPO=owner/name)
	$(call step,configuring $(REPO))
	@scripts/github-setup.sh $(REPO)

##@ Install (system-wide, for packagers)

install: ## Install to $(DESTDIR)$(PREFIX)/bin; adds no alias
	install -d $(DESTDIR)$(PREFIX)/bin
	install -m 755 ssh-pq $(DESTDIR)$(PREFIX)/bin/ssh-pq

uninstall: ## Remove the system-wide install
	rm -f $(DESTDIR)$(PREFIX)/bin/ssh-pq

##@ Housekeeping

clean: ## Remove build output
	rm -rf dist
