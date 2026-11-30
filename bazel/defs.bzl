"""Build definitions shared by all CBMC packages.

The `cbmc_cc_*` macros are thin wrappers around the `rules_cc` rules that apply
the project's warning flags, C++ standard and include paths, mirroring what the
CMake build does in the top-level `CMakeLists.txt` and `generic_includes`.
"""

load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@rules_cc//cc:cc_library.bzl", "cc_library")
load("@rules_cc//cc:cc_test.bzl", "cc_test")

# Warnings match CMAKE_CXX_FLAGS for GCC and Clang. As in the other build
# systems, NDEBUG is never defined: invariants stay enabled in optimised
# builds. DEBUG is undefined as well, because some toolchains (e.g. Apple's)
# define it in non-optimised builds, whereas CBMC uses `#ifdef DEBUG` to guard
# tracing code that is only enabled by editing individual source files.
CBMC_COPTS = select({
    "@rules_cc//cc/compiler:msvc-cl": [
        "/D_CRT_SECURE_NO_WARNINGS",
    ],
    "@rules_cc//cc/compiler:gcc": [
        "-Wall",
        "-Wpedantic",
        "-Werror",
        "-Wswitch-enum",
        "-Wno-deprecated-declarations",
        "-Wno-maybe-uninitialized",
        "-UNDEBUG",
        "-UDEBUG",
    ],
    "//conditions:default": [
        "-Wall",
        "-Wpedantic",
        "-Werror",
        "-Wswitch-enum",
        "-Wno-deprecated-declarations",
        "-UNDEBUG",
        "-UDEBUG",
    ],
})

CBMC_CXXOPTS = select({
    "@rules_cc//cc/compiler:msvc-cl": ["/std:c++17"],
    "//conditions:default": ["-std=c++17"],
})

def package_include_copts(package = None):
    """Returns -I flags for a package's source and output directory.

    Sources include generated files (and generated files include sources) of
    their own directory by bare file name, so both locations need to be on the
    include path. These are private to the target being compiled.

    Args:
      package: label of any target in the package; defaults to the current one.
    """
    label = native.package_relative_label(package or ":all")
    path = "/".join([p for p in [label.workspace_root, label.package] if p]) or "."
    return ["-I" + path, "-I$(BINDIR)/" + path]

def cbmc_cc_library(
        name,
        copts = [],
        strip_include_prefix = "/src",
        **kwargs):
    """A `cc_library` using CBMC's compiler flags.

    Headers are exported relative to `src/`, so that they are included as
    `<module/header.h>` throughout the code base.

    Args:
      name: target name.
      copts: additional compiler options.
      strip_include_prefix: prefix removed from the path of `hdrs`.
      **kwargs: forwarded to `cc_library`.
    """
    cc_library(
        name = name,
        copts = CBMC_COPTS + package_include_copts() + copts,
        cxxopts = CBMC_CXXOPTS,
        strip_include_prefix = strip_include_prefix,
        **kwargs
    )

def cbmc_cc_binary(name, copts = [], **kwargs):
    """A `cc_binary` using CBMC's compiler flags.

    Args:
      name: target name.
      copts: additional compiler options.
      **kwargs: forwarded to `cc_binary`.
    """
    cc_binary(
        name = name,
        copts = CBMC_COPTS + package_include_copts() + copts,
        cxxopts = CBMC_CXXOPTS,
        **kwargs
    )

def cbmc_cc_test(name, copts = [], **kwargs):
    """A `cc_test` using CBMC's compiler flags.

    Args:
      name: target name.
      copts: additional compiler options.
      **kwargs: forwarded to `cc_test`.
    """
    cc_test(
        name = name,
        copts = CBMC_COPTS + package_include_copts() + copts,
        cxxopts = CBMC_CXXOPTS,
        **kwargs
    )

def cbmc_tool(name, main, lib_srcs = None, hdrs = None, deps = [], **kwargs):
    """A command-line tool, split into a library and a thin executable.

    Creates `<name>-lib` holding everything but `main` (so that unit tests and
    other tools can link against it) and the executable `<name>`.

    Args:
      name: name of the executable.
      main: the source file defining `main`.
      lib_srcs: sources of the library; defaults to all other `.cpp` files.
      hdrs: headers of the library; defaults to all `.h` files.
      deps: dependencies of the library.
      **kwargs: forwarded to both targets (e.g. `target_compatible_with`).
    """
    if lib_srcs == None:
        lib_srcs = native.glob(["**/*.cpp"], exclude = [main])
    if hdrs == None:
        hdrs = native.glob(["**/*.h"])
    cbmc_cc_library(
        name = name + "-lib",
        srcs = lib_srcs,
        hdrs = hdrs,
        visibility = ["//visibility:public"],
        deps = deps,
        **kwargs
    )
    cbmc_cc_binary(
        name = name,
        srcs = [main],
        visibility = ["//visibility:public"],
        deps = [":" + name + "-lib"],
        **kwargs
    )

def file_to_inc(name, src, out, tool, line_marker = True):
    """Converts a text file into a C character-array initialiser.

    Args:
      name: target name.
      src: the file to convert.
      out: the `.inc` file to generate.
      tool: label of the `file_converter` executable.
      line_marker: whether to emit a `#line` marker naming the input.
    """
    native.genrule(
        name = name,
        srcs = [src],
        outs = [out],
        cmd = "$(execpath {}) {}$< > $@".format(tool, "--line " if line_marker else ""),
        tools = [tool],
    )

def _executable_symlink_impl(ctx):
    out = ctx.actions.declare_file(ctx.attr.out or ctx.label.name)
    ctx.actions.symlink(
        output = out,
        target_file = ctx.executable.actual,
        is_executable = True,
    )
    return [DefaultInfo(
        executable = out,
        files = depset([out]),
        runfiles = ctx.attr.actual[DefaultInfo].default_runfiles,
    )]

executable_symlink = rule(
    implementation = _executable_symlink_impl,
    doc = """Makes an executable available under a second name.

Used for tools such as `goto-cc`, which change their behaviour depending on
the name they are invoked as.""",
    attrs = {
        "actual": attr.label(
            doc = "The executable to link to.",
            executable = True,
            cfg = "target",
            mandatory = True,
        ),
        "out": attr.string(doc = "Name of the link; defaults to the target name."),
    },
    executable = True,
)
