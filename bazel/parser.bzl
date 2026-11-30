"""Rules running Bison and Flex with CBMC's naming conventions.

These mirror `generic_bison` and `generic_flex` in `src/CMakeLists.txt`: every
grammar is generated with a `yy<prefix>` symbol prefix, into
`<prefix>_y.tab.cpp` / `<prefix>_y.tab.h` and `<prefix>_lex.yy.cpp`
respectively.

Bison and Flex themselves are built from source by `rules_bison` and
`rules_flex`, so no system installation is used.
"""

load("@rules_bison//bison:bison.bzl", "BISON_TOOLCHAIN_TYPE", "bison_toolchain")
load("@rules_flex//flex:flex.bzl", "FLEX_TOOLCHAIN_TYPE", "flex_toolchain")
load("@rules_m4//m4:m4.bzl", "M4_TOOLCHAIN_TYPE", "m4_toolchain")

def _cbmc_bison_impl(ctx):
    bison = bison_toolchain(ctx)
    prefix = ctx.attr.prefix
    source = ctx.actions.declare_file(prefix + "_y.tab.cpp")
    header = ctx.actions.declare_file(prefix + "_y.tab.h")

    args = ctx.actions.args()
    args.add("-Werror")
    args.add("-pyy" + prefix)
    args.add("--defines=" + header.path)
    args.add("--output=" + source.path)
    args.add(ctx.file.src)

    ctx.actions.run(
        executable = bison.bison_tool,
        arguments = [args],
        inputs = [ctx.file.src],
        outputs = [source, header],
        env = bison.bison_env,
        mnemonic = "CbmcBison",
        progress_message = "Bison %{label}",
    )
    return [
        DefaultInfo(files = depset([source, header])),
        OutputGroupInfo(
            srcs = depset([source]),
            hdrs = depset([header]),
        ),
    ]

cbmc_bison = rule(
    implementation = _cbmc_bison_impl,
    doc = "Generates `<prefix>_y.tab.cpp` and `<prefix>_y.tab.h` from a Bison grammar.",
    attrs = {
        "src": attr.label(
            doc = "The Bison grammar.",
            allow_single_file = [".y"],
            mandatory = True,
        ),
        "prefix": attr.string(
            doc = "Name of the parser; symbols are prefixed with `yy<prefix>`.",
            mandatory = True,
        ),
    },
    toolchains = [BISON_TOOLCHAIN_TYPE, M4_TOOLCHAIN_TYPE],
)

def _cbmc_flex_impl(ctx):
    flex = flex_toolchain(ctx)
    m4 = m4_toolchain(ctx)
    prefix = ctx.attr.prefix
    source = ctx.actions.declare_file(prefix + "_lex.yy.cpp")

    args = ctx.actions.args()
    args.add("-Pyy" + prefix)
    args.add("--outfile=" + source.path)
    args.add(ctx.file.src)

    env = dict(flex.flex_env)
    if "M4" not in env:
        env["M4"] = m4.m4_tool.executable.path

    ctx.actions.run(
        executable = flex.flex_tool,
        arguments = [args],
        inputs = [ctx.file.src],
        outputs = [source],
        tools = [m4.m4_tool],
        env = env,
        mnemonic = "CbmcFlex",
        progress_message = "Flex %{label}",
    )
    return [DefaultInfo(files = depset([source]))]

cbmc_flex = rule(
    implementation = _cbmc_flex_impl,
    doc = "Generates `<prefix>_lex.yy.cpp` from a Flex scanner definition.",
    attrs = {
        "src": attr.label(
            doc = "The Flex scanner definition.",
            allow_single_file = [".l"],
            mandatory = True,
        ),
        "prefix": attr.string(
            doc = "Name of the scanner; symbols are prefixed with `yy<prefix>`.",
            mandatory = True,
        ),
    },
    toolchains = [FLEX_TOOLCHAIN_TYPE, M4_TOOLCHAIN_TYPE],
)
