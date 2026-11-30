# Bazel registry entry for CBMC

This branch holds a Bazel registry entry for [CBMC](https://github.com/diffblue/cbmc).
The sources are fetched from the upstream release archive; the Bazel build
files are layered on top as an overlay.

## Contents

- `modules/cbmc/` — the registry entry. Copy this directory into the
  `modules/` directory of a registry.
- `tools/make_cbmc_entry.py` — regenerates the entry from a CBMC checkout in
  which the Bazel files live on a branch based on the release tag
  (`bazel-<version>` in this fork).

## Use

```starlark
bazel_dep(name = "cbmc", version = "6.11.0")
```

Public targets:

| Target | What |
| --- | --- |
| `@cbmc//:cbmc`, `@cbmc//:goto-cc`, `@cbmc//:goto-instrument`, ... | command-line tools |
| `@cbmc//:goto-gcc`, `@cbmc//:goto-ld` | `goto-cc` under its gcc/ld names |
| `@cbmc//:cprover-api-cpp` | the C++ API (`#include "api.h"`) |
| `@cbmc//:cprover_header` | `<cprover.h>`: declares `__CPROVER_assume` etc. for ordinary compilers and IDEs |
| `@cbmc//:cprover.h` | that header as a file, to pass its directory to `cbmc -I` |

`cbmc` and `goto-cc` run the system C compiler to preprocess C sources, so
actions that pass them `.c` files need a compiler on `PATH`.

This branch can also be used as a registry directly, for testing:

```
common --registry=https://raw.githubusercontent.com/ansg191/cbmc/registry
common --registry=https://bcr.bazel.build
```

## Not included

JBMC, the unit and regression test suites, `memory-analyzer` outside x86-64
Linux, and SAT back-ends other than MiniSat 2. Only a few smoke tests are
provided (`@cbmc//bazel/tests/...`).
