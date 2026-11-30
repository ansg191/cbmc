"""A test rule running CBMC on C sources.

CBMC normally runs the system's `gcc` or `clang` to preprocess its inputs,
which fails in builds that use a hermetic C toolchain. `cbmc_test` instead
preprocesses the sources at build time with the C toolchain Bazel has
selected, and gives CBMC the preprocessed files, which it does not run a
compiler for.

Example:

```starlark
load("@cbmc//bazel:cbmc_test.bzl", "cbmc_test")

cbmc_test(
    name = "parser_proof",
    srcs = ["parser_harness.c"],
    args = ["--unwind", "10", "--bounds-check"],
    deps = [":parser_hdrs"],
)
```

`__CPROVER__` is defined while preprocessing, as CBMC itself would do. CBMC
assumes the architecture it was built for; when the C toolchain targets
another one, pass the matching `--arch`/`--os` in `args`.

IDEs only analyse C sources that belong to a `cc_*` target, so `cbmc_test`
also declares a `cc_library` named `<name>_cc` with the same sources,
dependencies and options. Besides making the sources known to the IDE, it
checks that they are accepted by the ordinary compiler (they are compiled
without `__CPROVER__`, which is what `@cbmc//:cprover_header` is for). Set
`ide_library = False` for sources that only CBMC can parse.
"""

load("@rules_cc//cc:action_names.bzl", "ACTION_NAMES")
load("@rules_cc//cc:cc_library.bzl", "cc_library")
load("@rules_cc//cc:find_cc_toolchain.bzl", "find_cc_toolchain", "use_cc_toolchain")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")

# Exit codes of cbmc.
_EXIT_CODES = {
    "success": 0,
    "failure": 10,
}

def _preprocess(ctx, cc_toolchain, feature_configuration, compilation_context, src):
    """Registers an action preprocessing `src`; returns the `.i` file."""
    out = ctx.actions.declare_file(
        "{}.cbmc/{}.i".format(ctx.label.name, src.short_path.replace("../", "").rsplit(".", 1)[0]),
    )

    variables = cc_common.create_compile_variables(
        feature_configuration = feature_configuration,
        cc_toolchain = cc_toolchain,
        source_file = src.path,
        output_file = out.path,
        # -E makes the compiler stop after preprocessing, whatever else the
        # toolchain puts on the command line of a compile action.
        user_compile_flags = ["-E", "-D__CPROVER__"] + ctx.attr.copts,
        include_directories = compilation_context.includes,
        quote_include_directories = depset(
            [".", ctx.bin_dir.path],
            transitive = [compilation_context.quote_includes],
        ),
        system_include_directories = depset(
            transitive = [
                compilation_context.system_includes,
                compilation_context.external_includes,
            ],
        ),
        framework_include_directories = compilation_context.framework_includes,
        preprocessor_defines = depset(
            ctx.attr.defines,
            transitive = [compilation_context.defines],
        ),
    )

    ctx.actions.run(
        executable = cc_common.get_tool_for_action(
            feature_configuration = feature_configuration,
            action_name = ACTION_NAMES.c_compile,
        ),
        # -E supersedes the toolchain's -c, which clang then warns about.
        arguments = [
            arg
            for arg in cc_common.get_memory_inefficient_command_line(
                feature_configuration = feature_configuration,
                action_name = ACTION_NAMES.c_compile,
                variables = variables,
            )
            if arg != "-c"
        ],
        env = cc_common.get_environment_variables(
            feature_configuration = feature_configuration,
            action_name = ACTION_NAMES.c_compile,
            variables = variables,
        ),
        inputs = depset(
            [src],
            transitive = [compilation_context.headers, cc_toolchain.all_files],
        ),
        outputs = [out],
        mnemonic = "CbmcPreprocess",
        progress_message = "Preprocessing %{input} for CBMC",
    )
    return out

def _shell_quote(arg):
    return "'" + arg.replace("'", "'\\''") + "'"

def _cbmc_test_impl(ctx):
    cc_toolchain = find_cc_toolchain(ctx)
    feature_configuration = cc_common.configure_features(
        ctx = ctx,
        cc_toolchain = cc_toolchain,
        requested_features = ctx.features,
        # Features that only make sense when producing object code.
        unsupported_features = ctx.disabled_features + [
            "layering_check",
            "module_maps",
            "parse_headers",
            "use_header_modules",
        ],
    )
    compilation_context = cc_common.merge_compilation_contexts(
        compilation_contexts = [
            dep[CcInfo].compilation_context
            for dep in ctx.attr.deps
        ],
    )

    preprocessed = [
        _preprocess(ctx, cc_toolchain, feature_configuration, compilation_context, src)
        for src in ctx.files.srcs
    ]

    # Paths are relative to the test's working directory, the main
    # repository's directory in the runfiles tree.
    command = [ctx.executable._cbmc.short_path] + [f.short_path for f in preprocessed]
    runner = ctx.actions.declare_file(ctx.label.name + ".sh")
    ctx.actions.write(
        output = runner,
        is_executable = True,
        content = """#!/bin/sh
{command} "$@"
status=$?
if [ "$status" -ne {expected} ]; then
  echo "{label}: expected cbmc to exit with {expected} (verification {result}), got $status" >&2
  exit 1
fi
""".format(
            command = " ".join([_shell_quote(arg) for arg in command]),
            expected = _EXIT_CODES[ctx.attr.expected_result],
            label = ctx.label,
            result = ctx.attr.expected_result,
        ),
    )

    runfiles = ctx.runfiles(files = preprocessed + ctx.files.data)
    runfiles = runfiles.merge(ctx.attr._cbmc[DefaultInfo].default_runfiles)
    for data in ctx.attr.data:
        runfiles = runfiles.merge(data[DefaultInfo].default_runfiles)

    return [
        DefaultInfo(
            executable = runner,
            runfiles = runfiles,
        ),
        OutputGroupInfo(preprocessed = depset(preprocessed)),
    ]

_cbmc_test = rule(
    implementation = _cbmc_test_impl,
    doc = """Verifies C sources with CBMC.

The sources are preprocessed with the C toolchain selected by Bazel, so no
compiler is needed when the test runs. The test passes if CBMC's verdict
matches `expected_result`. Options for CBMC go into `args`.""",
    attrs = {
        "srcs": attr.label_list(
            doc = "C sources to verify; all of them are passed to one cbmc invocation.",
            allow_files = [".c"],
            mandatory = True,
        ),
        "deps": attr.label_list(
            doc = "`cc_library` targets whose headers, include paths and defines are needed to preprocess `srcs`. They are not linked: functions without a definition in `srcs` are treated by CBMC as returning arbitrary values.",
            providers = [CcInfo],
        ),
        "copts": attr.string_list(
            doc = "Additional compiler options for preprocessing.",
        ),
        "defines": attr.string_list(
            doc = "Additional preprocessor definitions, as `NAME` or `NAME=value`.",
        ),
        "data": attr.label_list(
            doc = "Files needed when the test runs.",
            allow_files = True,
        ),
        "expected_result": attr.string(
            doc = "Whether verification is expected to succeed or to find a property violation.",
            default = "success",
            values = _EXIT_CODES.keys(),
        ),
        "_cbmc": attr.label(
            default = Label("//:cbmc"),
            executable = True,
            cfg = "target",
        ),
    },
    fragments = ["cpp"],
    toolchains = use_cc_toolchain(),
    test = True,
)

def cbmc_test(
        name,
        srcs,
        deps = [],
        copts = [],
        defines = [],
        ide_library = True,
        **kwargs):
    """Verifies C sources with CBMC.

    The sources are preprocessed with the C toolchain selected by Bazel, so
    no compiler is needed when the test runs. The test passes if CBMC's
    verdict matches `expected_result`. Options for CBMC go into `args`.

    Args:
      name: name of the test.
      srcs: C sources to verify; all are passed to one cbmc invocation.
      deps: `cc_library` targets whose headers, include paths and defines are
        needed to preprocess `srcs`. They are not linked: functions without a
        definition in `srcs` are treated by CBMC as returning arbitrary
        values.
      copts: additional compiler options for preprocessing.
      defines: additional preprocessor definitions (`NAME` or `NAME=value`).
      ide_library: whether to also declare the `cc_library` `<name>_cc`
        holding `srcs`, which makes them known to IDEs and compiles them with
        the ordinary compiler.
      **kwargs: `expected_result` ("success" or "failure"), `data`, and
        attributes common to all tests (`args`, `size`, `tags`, ...).
    """
    _cbmc_test(
        name = name,
        srcs = srcs,
        deps = deps,
        copts = copts,
        defines = defines,
        **kwargs
    )

    if ide_library:
        cc_library(
            name = name + "_cc",
            srcs = srcs,
            copts = copts,
            local_defines = defines,
            tags = kwargs.get("tags", []),
            target_compatible_with = kwargs.get("target_compatible_with", []),
            testonly = True,
            visibility = ["//visibility:private"],
            deps = deps,
        )
