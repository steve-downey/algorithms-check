<!-- SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception -->
<!-- markdownlint-disable MD013 -->

# algorithms-check

clang-tidy checks that ask for the named algorithm instead of the raw loop or the raw `switch`.

A raw loop says how, and leaves the reader to work out what.
A named algorithm says what.
These checks make every loop either a named algorithm or a loop that says, in a marker comment, why it is not one.

The checks come from [steve-downey/specgen](https://github.com/steve-downey/specgen), where they gate the tree, and were moved here with their history so that other projects can use them.
The plan for the move is specgen's `docs/plans/clang-tidy-extraction.md`.

## The checks

**`algorithms-no-raw-loops`.**
Every `for`, range-`for`, `while` and `do` is a finding unless a marker comment is on the loop's line or in the comment block directly above it:

```cpp
for (std::size_t begin = line_begin; begin > 0;) { // substrate generic algorithm: cursor scan over the lines above
```

The marker's reason opens with the kind of loop it is: `implements <name>` (the loop is the body of a named algorithm), `scatter`, `effect walk`, `tree walk`, `cursor scan` or `awaiting rewrite`.
A loop in a template is reported once, where it is written, and a loop a macro produces is reported at the macro's use.

**`algorithms-no-raw-switch`.**
A `switch` whose condition is an enumeration is a finding unless it carries the marker `// enumeration eliminator: <reason>`.
An exhaustive table or match over the enumerators makes a missing enumerator a compile error; `-Wswitch` makes it a warning that a `default:` silences.
A `switch` over an integer or a character is not an enumeration's and is not reported.

**`algorithms-census`.**
Not a gate: a report of every loop with its marker's reason, every `std::views::iota`, every `for_each` and the variables its lambda writes, and every subscript at a constant offset from an index.
`tools/census-report.py` turns what it prints into a table.

## Options

| Check | Option | Default |
| --- | --- | --- |
| `algorithms-no-raw-loops` | `Marker` | `substrate generic algorithm` |
| | `Kinds` | `implements;scatter;effect walk;tree walk;cursor scan;awaiting rewrite`; empty means a marker needs no kind |
| | `ImplementsKind` | `implements`, the kind that must name what the loop implements |
| `algorithms-no-raw-switch` | `Marker` | `enumeration eliminator` |
| | `Suggestion` | `use an exhaustive table or match over the enumerators so that a missing enumerator is a compile error` |
| `algorithms-census` | `Marker` | `substrate generic algorithm` |

A project sets them in its `.clang-tidy`:

```yaml
CheckOptions:
  algorithms-no-raw-switch.Suggestion: 'use foundation::table or foundation::match so that a missing enumerator is a compile error'
```

## Building

The checks are a clang-tidy plugin, and a plugin loads only into the clang-tidy of the LLVM it was built against.
They are built against LLVM 23.1, and need its CMake package and the clang-tidy headers from clang-tools-extra.

```sh
make                                  # configure, build, run the probes
make TOOLCHAIN=clang-23               # the same, built by Clang 23
make CLANG_TIDY=/opt/llvm23/bin/clang-tidy
```

`TOOLCHAIN` names a file in `etc/`; `CLANG_TIDY` names the clang-tidy that loads the plugin, by default `clang-tidy-23`, and configure fails if its major is not the plugin's.
A plugin built by a newer GCC than the one that built clang-tidy needs that GCC's `libstdc++` at load time; the tests put it on the loader's path themselves.

To run a check by hand:

```sh
clang-tidy --load .build/build-gcc-16/src/smd/algorithms_check/libalgorithms_check.so \
  '--checks=-*,algorithms-no-raw-loops' file.cpp -- -std=c++23
```

## Tests

Each probe under `tests/probes/` is a freestanding source with the findings it must produce beside it, compared byte for byte; a probe with a `.config` runs under the options that file sets.
`algorithms-check.loads` proves the plugin loads and registers.

## Status

The checks build and pass their probes here.
The CMake under `cmake/` that runs them as build edges over a whole project is still specgen's, carried as it was; making it a package a project can call is the next step.
