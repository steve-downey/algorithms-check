# CMakeLists.txt                                                   -*-cmake-*-
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception

cmake_minimum_required(VERSION 3.28...4.3)

# C is enabled because LLVMConfig's transitive FindFFI and FindLibEdit run C
# compiler probes.
project(
    algorithms_check
    VERSION 0.1.0
    DESCRIPTION "clang-tidy checks that ask for the named algorithm"
    LANGUAGES C CXX
)

include(CTest)

# The LLVM the checks are built against. A plugin loads only into the
# clang-tidy of the LLVM whose headers it was compiled with, so the version
# is a request, not a floor: Clang's own ClangConfigVersion.cmake accepts
# only a matching major.minor, and the search reports every rejected
# candidate by version when it is missing. Moving to a new LLVM is one
# deliberate flag:
#   -DALGORITHMS_CHECK_LLVM_VERSION=24.1
# and -DClang_DIR=<prefix>/lib/cmake/clang still points at one installed off
# the default search path.
set(ALGORITHMS_CHECK_LLVM_VERSION
    "23.1"
    CACHE STRING
    "major.minor of the LLVM/Clang the checks are built against"
)
find_package(Clang ${ALGORITHMS_CHECK_LLVM_VERSION} REQUIRED CONFIG)
message(STATUS "algorithms-check: LLVM ${LLVM_PACKAGE_VERSION}")

# The clang-tidy that loads the plugin, from the same LLVM unless named: the
# Makefile names it with CLANG_TIDY. Whichever it is, its major must be the
# one the plugin is built against.
find_program(
    ALGORITHMS_CHECK_CLANG_TIDY
    clang-tidy
    PATHS ${LLVM_TOOLS_BINARY_DIR}
    NO_DEFAULT_PATH
)
if(NOT ALGORITHMS_CHECK_CLANG_TIDY)
    message(
        FATAL_ERROR
        "algorithms-check: no clang-tidy in ${LLVM_TOOLS_BINARY_DIR}; name one with -DALGORITHMS_CHECK_CLANG_TIDY="
    )
endif()
execute_process(
    COMMAND ${ALGORITHMS_CHECK_CLANG_TIDY} --version
    OUTPUT_VARIABLE _tidy_version
    RESULT_VARIABLE _tidy_status
)
if(
    NOT _tidy_status EQUAL 0
    OR NOT _tidy_version MATCHES "version ${LLVM_VERSION_MAJOR}\\."
)
    message(
        FATAL_ERROR
        "algorithms-check: ${ALGORITHMS_CHECK_CLANG_TIDY} is not clang-tidy ${LLVM_VERSION_MAJOR}:\n${_tidy_version}"
    )
endif()
unset(_tidy_version)
unset(_tidy_status)

# The clang-tidy headers come from clang-tools-extra, which some
# distributions package apart from Clang's own.
find_path(
    ALGORITHMS_CHECK_CLANG_TIDY_INCLUDE_DIR
    clang-tidy/ClangTidyCheck.h
    PATHS ${CLANG_INCLUDE_DIRS}
    NO_DEFAULT_PATH
)
if(NOT ALGORITHMS_CHECK_CLANG_TIDY_INCLUDE_DIR)
    message(
        FATAL_ERROR
        "algorithms-check: no clang-tidy/ClangTidyCheck.h under ${CLANG_INCLUDE_DIRS}; install clang-tools-extra's headers"
    )
endif()
message(
    STATUS
    "algorithms-check: ${ALGORITHMS_CHECK_CLANG_TIDY}; headers under ${ALGORITHMS_CHECK_CLANG_TIDY_INCLUDE_DIR}"
)

# The C++ runtime the plugin needs at load time. A plugin compiled by a
# newer GCC than the one clang-tidy was built with needs a newer libstdc++
# than the loader finds by default (GLIBCXX_3.4.36 for GCC 16 under a
# distribution's clang-tidy-23), and fails to load with a symbol-version
# error. Every edge that runs clang-tidy with the plugin puts this directory
# first on the loader's path, so nobody has to export LD_LIBRARY_PATH.
set(ALGORITHMS_CHECK_RUNTIME_DIR "")
if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    execute_process(
        COMMAND ${CMAKE_CXX_COMPILER} -print-file-name=libstdc++.so
        OUTPUT_VARIABLE _libstdcxx
        OUTPUT_STRIP_TRAILING_WHITESPACE
    )
    if(IS_ABSOLUTE "${_libstdcxx}")
        get_filename_component(_libstdcxx "${_libstdcxx}" REALPATH)
        get_filename_component(
            ALGORITHMS_CHECK_RUNTIME_DIR
            "${_libstdcxx}"
            DIRECTORY
        )
    endif()
    unset(_libstdcxx)
endif()

add_subdirectory(src)

if(BUILD_TESTING)
    add_subdirectory(tests)
endif()
