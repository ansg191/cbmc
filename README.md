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

`cbmc` and `goto-cc` run `gcc` or `clang` from `PATH`, both to preprocess C
sources and to preprocess CBMC's models of C library functions (`malloc`,
`strlen`, ...). Without a compiler the latter fails quietly: CBMC prints
"preprocessing failed" and treats those functions as having no body.

Where there is no compiler on `PATH` (hermetic C toolchains), use `cbmc_test`.
It preprocesses the sources and resolves the library models at build time
with the C toolchain Bazel selected, and runs `cbmc` on the resulting goto
binary:

```starlark
load("@cbmc//bazel:cbmc_test.bzl", "cbmc_test")

cbmc_test(
    name = "parser_proof",
    srcs = ["parser_harness.c"],
    args = ["--unwind", "10", "--bounds-check"],
    deps = [
        ":parser_hdrs",
        "@cbmc//:cprover_header",
    ],
)
```

`deps` only provide headers, include paths and defines; nothing is linked.
Use `expected_result = "failure"` for proofs that must find a violation.
`args` are passed to `cbmc` running on a goto binary, so options that affect
parsing (`-D`, `--arch`, ...) have no effect there; use `copts`/`defines`.
`cbmc` is run with `--no-library`, so it never runs a compiler at test time,
even where one is installed; a library function still lacking a body is
reported by its "no body for callee" check.

`cbmc_test` also declares a `cc_library` named `<name>_cc` with the same
sources, so that IDEs analyse them and the ordinary compiler checks them. Pass
`ide_library = False` for sources that only CBMC can parse.

This branch can also be used as a registry directly, for testing:

```
common --registry=https://raw.githubusercontent.com/ansg191/cbmc/registry
common --registry=https://bcr.bazel.build
```

## Not included

JBMC, the unit and regression test suites, `memory-analyzer` outside x86-64
Linux, and SAT back-ends other than MiniSat 2. Only a few smoke tests are
provided (`@cbmc//bazel/tests/...`).
