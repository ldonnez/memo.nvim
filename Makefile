IMAGE_NAME := memo-nvim
CONTAINER_NAME := $(IMAGE_NAME)
VOLUME_MOUNT := -v $(shell pwd):/opt
MEMO_PATH := $(shell which memo)
VOLUME_MOUNT_MEMO := -v $(shell readlink -f $(MEMO_PATH)):/root/.local/bin/memo
OS ?= $(shell uname -s | tr '[:upper:]' '[:lower:]')

ifeq ($(shell uname -m),arm64)
    ARCH ?= arm64
else
    ARCH ?= x64
endif


EMMYLUA_REF := 0.25.1
EMMYLUA_RELEASE_URL := https://github.com/EmmyLuaLs/emmylua-analyzer-rust/releases/download/$(EMMYLUA_REF)/emmylua_check-$(OS)-$(ARCH).tar.gz
EMMYLUA_RELEASE_TAR := .deps/emmylua_check-$(EMMYLUA_REF)-$(OS)-$(ARCH).tar.gz
EMMYLUA_DIR := .deps/emmylua
EMMYLUA_BIN := $(EMMYLUA_DIR)/emmylua_check

# Neovim test harness, pinned to the version under test.
NVIM_TEST_VERSION ?= v0.13.0
include scripts/plugin_test.mk

# Download the harness for the pinned Neovim version (tests and EmmyLua).
.PHONY: .deps/test-harness
.deps/test-harness: $(TEST_DEPS)

# The harness only downloads itself; the picker tests also need fzf-lua.
test: .deps/fzf-lua

# Run a single test file: make test_file FILE=test/gpg_spec.lua
test_file: .deps/fzf-lua
	$(MAKE) test TEST_FILE=$(FILE)

# Install all development dependencies and symlink to vim.pack runtimepath
dev: .deps/memo .deps/emmylua_check .deps/fzf-lua $(TEST_DEPS)
	mkdir -p ~/.local/share/nvim/site/pack/local/opt
	ln -sfn "$(CURDIR)" ~/.local/share/nvim/site/pack/local/opt/$(notdir $(CURDIR))

# Download 'fzf-lua' for the picker tests (it has no release tags)
.deps/fzf-lua:
	@mkdir -p .deps
	git clone --depth 1 https://github.com/ibhagwan/fzf-lua $@

.deps/memo:
	@echo "Installing memo..."
	@mkdir -p $(HOME)/.local/bin
	@git clone --depth 1 https://github.com/ldonnez/memo /tmp/memo && \
	install -m 0755 /tmp/memo/memo.sh $(HOME)/.local/bin/memo && \
	rm -rf /tmp/memo

# Download 'emmylua_check' to lint
.deps/emmylua_check:
	@mkdir -p .deps
	mkdir -p $(EMMYLUA_DIR)
	curl -L $(EMMYLUA_RELEASE_URL) -o $(EMMYLUA_RELEASE_TAR)
	tar -xzf $(EMMYLUA_RELEASE_TAR) -C $(EMMYLUA_DIR)
	rm $(EMMYLUA_RELEASE_TAR)

docker/build-image:
	@docker build -t $(IMAGE_NAME) .

docker/shell:
	@if docker ps --filter "name=$(CONTAINER_NAME)" --filter "status=running" | grep -q $(CONTAINER_NAME); then \
		docker exec -it $(CONTAINER_NAME) /bin/bash; \
	else \
		docker run --rm -it --name $(CONTAINER_NAME) $(VOLUME_MOUNT) $(VOLUME_MOUNT_MEMO) $(IMAGE_NAME) /bin/bash; \
	fi

docker/test: docker/build-image
	@docker rm -f $(CONTAINER_NAME) 2>/dev/null || true
	@docker run --rm --name $(CONTAINER_NAME) $(VOLUME_MOUNT) $(VOLUME_MOUNT_MEMO) $(IMAGE_NAME) make test

# Run single test file in docker
docker/test_file: docker/build-image
	@docker rm -f $(CONTAINER_NAME) 2>/dev/null || true
	@docker run --rm --name $(CONTAINER_NAME) $(VOLUME_MOUNT) $(VOLUME_MOUNT_MEMO) $(IMAGE_NAME) make test_file FILE=$(FILE)

EMMYLUA_CFG := $(CURDIR)/.emmyrc.json
NVIM_RUNTIME := /usr/share/nvim/runtime

# Conditional assignment for macOS
ifeq ($(OS),darwin)
    # Darwin is the kernel name for macOS
    NVIM_RUNTIME := /usr/local/share/nvim/runtime/
endif

emmylua_check: $(EMMYLUA_BIN) $(TEST_DEPS) .deps/fzf-lua
	env VIMRUNTIME=$(NVIM_RUNTIME) \
		$(EMMYLUA_BIN) \
		--config $(EMMYLUA_CFG) \
		.
