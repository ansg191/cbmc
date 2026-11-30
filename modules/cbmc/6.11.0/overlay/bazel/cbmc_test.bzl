"""A test rule running CBMC on C sources.

CBMC normally runs the system's `gcc` or `clang`, both to preprocess its
inputs and to preprocess its models of C library functions (`malloc`,
`strlen`, ...) when the program calls them. That fails in builds that use a
hermetic C toolchain, and for the library models it fails quietly: CBMC
reports "preprocessing failed" and carries on with those functions left
without a body.

`cbmc_test` therefore does both steps at build time with the C toolchain
Bazel has selected: the sources are preprocessed and compiled into a goto
binary, to which the library models are added. The test then runs CBMC on
that goto binary with `--no-library`, so that it never looks for further
models and hence never runs a compiler, whether or not one happens to be
installed. A library function that is still without a body at that point is
reported by CBMC's "no body for callee" check.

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

# CBMC itself preprocesses with nothing but -D__CPROVER__. Toolchains commonly
# add _FORTIFY_SOURCE, which makes libc headers redirect calls such as memcpy
# to compiler-specific checking variants; that is of no use to a verifier.
_PREPROCESSOR_FLAGS = ["-D__CPROVER__", "-U_FORTIFY_SOURCE"]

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
        user_compile_flags = ["-E"] + _PREPROCESSOR_FLAGS + ctx.attr.copts,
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

def _native_compiler_shims(ctx, cc_toolchain, feature_configuration):
    """Creates `gcc` and `clang` executables that run the toolchain's compiler.

    The CBMC tools run their preprocessor by one of these names, looked up on
    PATH. The shims add the flags the toolchain needs to find its headers.
    Their paths are relative to the execution root, which is where the tools
    are run from.

    Returns:
      A struct with the shims' directory, the shims and the environment the
      compiler has to be run in.
    """
    variables = cc_common.create_compile_variables(
        feature_configuration = feature_configuration,
        cc_toolchain = cc_toolchain,
        user_compile_flags = _PREPROCESSOR_FLAGS,
    )
    command = [cc_common.get_tool_for_action(
        feature_configuration = feature_configuration,
        action_name = ACTION_NAMES.c_compile,
    )] + [
        flag
        for flag in cc_common.get_memory_inefficient_command_line(
            feature_configuration = feature_configuration,
            action_name = ACTION_NAMES.c_compile,
            variables = variables,
        )
        if flag != "-c"
    ]
    content = "#!/bin/sh\nexec {} \"$@\"\n".format(
        " ".join([_shell_quote(arg) for arg in command]),
    )

    shims = []
    for name in ["gcc", "clang"]:
        shim = ctx.actions.declare_file("{}.cbmc/bin/{}".format(ctx.label.name, name))
        ctx.actions.write(shim, content, is_executable = True)
        shims.append(shim)

    return struct(
        directory = shims[0].dirname,
        files = shims,
        env = cc_common.get_environment_variables(
            feature_configuration = feature_configuration,
            action_name = ACTION_NAMES.c_compile,
            variables = variables,
        ),
    )

def _goto_binary(ctx, cc_toolchain, feature_configuration, preprocessed):
    """Registers an action compiling `preprocessed` into a goto binary.

    The goto binary includes CBMC's models of the C library functions used.
    """
    shims = _native_compiler_shims(ctx, cc_toolchain, feature_configuration)
    compiled = ctx.actions.declare_file("{0}.cbmc/{0}.nolib.gb".format(ctx.label.name))
    out = ctx.actions.declare_file("{0}.cbmc/{0}.gb".format(ctx.label.name))
    log = ctx.actions.declare_file("{0}.cbmc/{0}.log".format(ctx.label.name))

    args = ctx.actions.args()
    args.add(shims.directory)
    args.add(log)
    args.add(ctx.executable._goto_cc)
    args.add(ctx.executable._goto_instrument)
    args.add(compiled)
    args.add(out)
    args.add_all(preprocessed)

    ctx.actions.run_shell(
        command = """
shims=$1 log=$2 goto_cc=$3 goto_instrument=$4 compiled=$5 out=$6
shift 6
PATH="$PWD/$shims:/bin:/usr/bin"
export PATH
if ! { "$goto_cc" -o "$compiled" "$@" &&
       "$goto_instrument" --add-library "$compiled" "$out"; } > "$log" 2>&1; then
  cat "$log" >&2
  exit 1
fi
# The tools only report a failure to preprocess the library models; the
# functions concerned would silently be left without a body.
if grep -q "preprocessing failed" "$log"; then
  cat "$log" >&2
  echo "error: CBMC's models of C library functions could not be preprocessed" >&2
  exit 1
fi
""",
        arguments = [args],
        env = shims.env,
        inputs = depset(
            preprocessed + shims.files,
            transitive = [cc_toolchain.all_files],
        ),
        outputs = [compiled, out, log],
        tools = [ctx.executable._goto_cc, ctx.executable._goto_instrument],
        mnemonic = "CbmcGotoBinary",
        progress_message = "Compiling goto binary %{output}",
    )
    return out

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

    goto_binary = _goto_binary(ctx, cc_toolchain, feature_configuration, preprocessed)

    # Paths are relative to the test's working directory, the main
    # repository's directory in the runfiles tree.
    #
    # The library models were added when the goto binary was built.
    # --no-library keeps cbmc from looking for more of them, which would make
    # it run whatever gcc or clang is on PATH and so make the result depend on
    # the machine the test runs on.
    command = [ctx.executable._cbmc.short_path, "--no-library", goto_binary.short_path]
    runner = ctx.actions.declare_file(ctx.label.name + ".sh")
    ctx.actions.write(
        output = runner,
        is_executable = True,
        content = """#!/bin/sh
output="${{TEST_TMPDIR:-/tmp}}/cbmc_output.$$"
{command} "$@" > "$output" 2>&1
status=$?

# --no-library should make this impossible, but should cbmc ever try and fail
# to preprocess a library model, it only says so and continues with the
# function left without a body. Treat that as an error.
preprocessing_failed=0
while IFS= read -r line; do
  printf '%s\\n' "$line"
  case "$line" in
    *"preprocessing failed"*) preprocessing_failed=1 ;;
  esac
done < "$output"

if [ "$preprocessing_failed" -ne 0 ]; then
  echo "{label}: cbmc could not preprocess its models of C library functions; the result above is not reliable" >&2
  exit 1
fi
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

    runfiles = ctx.runfiles(files = [goto_binary] + ctx.files.data)
    runfiles = runfiles.merge(ctx.attr._cbmc[DefaultInfo].default_runfiles)
    for data in ctx.attr.data:
        runfiles = runfiles.merge(data[DefaultInfo].default_runfiles)

    return [
        DefaultInfo(
            executable = runner,
            runfiles = runfiles,
        ),
        OutputGroupInfo(
            goto_binary = depset([goto_binary]),
            preprocessed = depset(preprocessed),
        ),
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
        # All three tools are built for the execution platform, also cbmc,
        # which is run by the test rather than by a build action: it analyses
        # the program instead of being part of it, and takes the description
        # of the architecture from the goto binary. Using one configuration
        # for all of them also means CBMC is built only once.
        "_cbmc": attr.label(
            default = Label("//:cbmc"),
            executable = True,
            cfg = "exec",
        ),
        "_goto_cc": attr.label(
            default = Label("//:goto-cc"),
            executable = True,
            cfg = "exec",
        ),
        "_goto_instrument": attr.label(
            default = Label("//:goto-instrument"),
            executable = True,
            cfg = "exec",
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
