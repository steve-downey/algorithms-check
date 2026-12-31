# Makefile                                                       -*-makefile-*-
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Interface: exemplar-make/1
#   The shape Emacs (secretaire-make.el) and other tools read from this file:
#   goals documented as `goal: ## help', the configs in _configuration_types
#   with CONFIG's default, and toolchains as etc/<name>-toolchain.cmake.

export
MAKEFLAGS += --no-builtin-rules
.SUFFIXES:

NO_COLOR:=1

BUILD_DIR ?= .build
CMAKE_ARGS ?=

# The compiler that builds the plugin (etc/$(TOOLCHAIN)-toolchain.cmake; the
# system's c++ when set empty), and the clang-tidy that loads it. clang-tidy's
# major must be the LLVM the plugin is built against; configure checks.
TOOLCHAIN ?= gcc-16
CLANG_TIDY ?= clang-tidy-23
CLANG_TIDY_PATH := $(shell command -v $(CLANG_TIDY) 2> /dev/null)

PYEXECPATH ?= $(shell which python3.13 || which python3.12 || which python3.11 || which python3.10 || which python3.9 || which python3.8 || which python3)
PYTHON ?= $(notdir $(PYEXECPATH))
VENV := .venv
UV := $(shell command -v uv 2> /dev/null)
ACTIVATE := $(UV) run
PYEXEC := $(UV) run python
MARKER = .initialized.venv.stamp

PRE_COMMIT := $(UV) run pre-commit

# Not the template's Asan: clang-tidy carries no sanitizer runtime, so the
# plugin is never instrumented and an Asan build would only look like one.
CONFIG ?= RelWithDebInfo

export

ifeq ($(strip $(TOOLCHAIN)),)
	_build_name?=build-system/
	_build_dir?=$(BUILD_DIR)/
	_local_toolchain?=$(CURDIR)/etc/toolchain.cmake
else
	_build_name?=build-$(TOOLCHAIN)
	_build_dir?=$(BUILD_DIR)/
	_local_toolchain?=$(CURDIR)/etc/$(TOOLCHAIN)-toolchain.cmake
endif

_configuration_types ?= "RelWithDebInfo;Debug;Tsan;Asan;Gcov"

_build_path ?= $(_build_dir)/$(_build_name)
_build_path := $(subst //,/,$(_build_path))
_build_path := $(patsubst %/,%,$(_build_path))

_args=$(if $(CLANG_TIDY_PATH),-DALGORITHMS_CHECK_CLANG_TIDY=$(CLANG_TIDY_PATH))

CMAKE ?= $(UV) run cmake
CTEST ?= $(UV) run ctest

define run_cmake =
	$(CMAKE) \
	-G "Ninja Multi-Config" \
	-DCMAKE_CONFIGURATION_TYPES=$(_configuration_types) \
	-DCMAKE_EXPORT_COMPILE_COMMANDS=1 \
	-DCMAKE_C_COMPILER_LAUNCHER=ccache \
	-DCMAKE_CXX_COMPILER_LAUNCHER=ccache \
	-DCMAKE_TOOLCHAIN_FILE=$(_local_toolchain) \
	$(_args) \
	$(CMAKE_ARGS) \
	$(CURDIR)
endef

default: test
.PHONY: default

$(_build_path):
	mkdir -p $(_build_path)

$(_build_path)/CMakeCache.txt: | $(_build_path) $(VENV)
	cd $(_build_path) && $(run_cmake)

$(_build_path)/compile_commands.json: $(_build_path)/CMakeCache.txt

.PHONY: compile_commands.json
compile_commands.json: $(_build_path)/compile_commands.json
compile_commands.json: ## symlink the current compile commands db
	if [ "$(shell readlink compile_commands.json)" != "$(_build_path)/compile_commands.json" ] ; then \
		ln -sf $(_build_path)/compile_commands.json ; \
	fi

.PHONY: clean-compile-commands
clean-compile-commands: ## Delete the compile commands symlink
	-rm -f compile_commands.json

clean: clean-compile-commands

.PHONY: compile
compile: $(_build_path)/CMakeCache.txt compile_commands.json
compile: ## Compile the project
	$(CMAKE) --build $(_build_path)  --config $(CONFIG) --target all -- -k 0

.PHONY: style
style: compile ## Run the checks over the plugin's own sources
	$(CMAKE) --build $(_build_path)  --config $(CONFIG) --target style

.PHONY: ctest
ctest: $(_build_path)/CMakeCache.txt ## Run CTest on current build
	$(CTEST) --test-dir $(_build_path) --output-on-failure -C $(CONFIG)

.PHONY: ctest_
ctest_: compile style
	$(CTEST) --test-dir $(_build_path) --output-on-failure -C $(CONFIG)

.PHONY: test
test: ctest_ ## Rebuild, check the sources, and run tests

.PHONY: cmake
cmake: |  $(_build_path)
	cd $(_build_path) && ${run_cmake}

.PHONY: clean
clean: ## Clean the build artifacts without recreating the build tree
	if [ -f $(_build_path)/CMakeCache.txt ] ; then \
		$(CMAKE) --build $(_build_path) --config $(CONFIG) --target clean ; \
	fi

.PHONY: clean-reconf
clean-reconf: ## Delete the current configured build tree
	rm -rf $(_build_path)

.PHONY: reconf
reconf: clean-reconf cmake ## Recreate the current configured build tree

.PHONY: realclean
realclean: ## Delete the generated build infrastructure
	rm -rf $(_build_dir) build

.PHONY: env
env:
	$(foreach v, $(.VARIABLES), $(info $(v) = $($(v))))

.PHONY: all
all: compile

.PHONY: venv
venv: ## Create python virtual env
venv: $(VENV)/$(MARKER)

.PHONY: clean-venv
clean-venv: ## Delete python virtual env
	-rm -rf $(VENV)

.PHONY: clean-uv-lock
clean-uv-lock: ## Delete the generated uv lockfile
	-rm -f uv.lock

.PHONY: clean-python-artifacts
clean-python-artifacts: ## Delete Python test and lint caches
	-rm -rf .cache .mypy_cache .pytest_cache .ruff_cache .tox .nox htmlcov cover

realclean: clean-venv
realclean: clean-uv-lock
clean: clean-python-artifacts

.PHONY: show-venv
show-venv: venv
show-venv: ## Debugging target - show venv details
	$(PYEXEC) -c "import sys; print('Python ' + sys.version.replace('\n',''))"
	@echo venv: $(VENV)

uv.lock: pyproject.toml
	$(UV) lock

$(VENV):
	$(UV) venv --python $(PYTHON)

$(VENV)/$(MARKER): uv.lock | $(VENV)
	$(UV) sync
	touch $(VENV)/$(MARKER)

.PHONY: dev-shell
dev-shell: venv
dev-shell: ## Shell with the venv activated
	$(ACTIVATE) $(notdir $(SHELL))

.PHONY: bash zsh
bash zsh: venv
bash zsh: ## Run bash or zsh with the venv activated
	$(ACTIVATE) $@

.PHONY: check-toolchains
check-toolchains: ## Check every toolchain file supports the documented configs
	$(PYEXECPATH) scripts/check_toolchains.py

.PHONY: lint
lint: venv
lint: ## Run all configured tools in pre-commit
	$(PRE_COMMIT) run -a

.PHONY: lint-manual
lint-manual: venv
lint-manual: ## Run all manual tools in pre-commit
	$(PRE_COMMIT) run --hook-stage manual -a

.PHONY: coverage
coverage: ## Build and run the tests with the GCOV profile and process the results
coverage: venv $(_build_path)/CMakeCache.txt
	$(CMAKE) --build $(_build_path) --config Gcov --target all style
	$(ACTIVATE) ctest --build-config Gcov --output-on-failure --test-dir $(_build_path)
	$(CMAKE) --build $(_build_path) --config Gcov --target process_coverage

.PHONY: clean-coverage
clean-coverage: ## Delete generated coverage reports
	-rm -rf $(_build_path)/coverage
	-rm -f .coverage .coverage.* coverage.xml

clean: clean-coverage

.PHONY: view-coverage
view-coverage: ## View the coverage report
	sensible-browser $(_build_path)/coverage/coverage.html

COPIER_REF ?= HEAD

# --skip-tasks: the template's tasks commit, and vendor infra/ and
# papers/wg21, which this project leaves out. Copier leaves a deleted file
# deleted only when git sees it in a fresh render; the template's own
# .gitignore hides some of docs/ and papers/, so they are excluded by name.
.PHONY: copier-update
copier-update: ## Merge template changes into this project with copier
	$(ACTIVATE) copier update --trust --skip-tasks --exclude docs --exclude papers --vcs-ref=$(COPIER_REF)

ifeq ($(UV),)
define install_uv_cmd
pipx install uv
endef

define uv_error_message

'uv' command not found.
Please install uv or set the UV variable to the path of the uv binary.
The makefile target "install-uv" will run ``$(install_uv_cmd)''
endef

$(warn "$(uv_error_message)")
endif

.PHONY: install-uv
install-uv: ## install uv via `pipx install uv`
	$(install_uv_cmd)

# Help target
.PHONY: help
help: ## Show this help.
	@awk 'BEGIN {FS = ":.*?## "} /^[.a-zA-Z_-]+:.*?## / {printf "\033[36m%-30s\033[0m %s\n", $$1, $$2}'  $(MAKEFILE_LIST) | sort

.PHONY: help-targets
help-targets: ## Show this help.
	@awk 'BEGIN {FS = ":.*?## "} /^[.a-zA-Z_-]+:.*?## / {printf "%s\n", $$1}'  $(MAKEFILE_LIST) | sort
