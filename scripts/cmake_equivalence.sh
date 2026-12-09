#!/bin/bash
# Check that the CMake build generates what configure generates.
#
# Usage: scripts/cmake_equivalence.sh <work-dir> <cc> <cxx|-> <name> \
#            "<configure args>" "<cmake args>"
#
# Copies the tracked files of this checkout to <work-dir>/<name>/src, runs
# autoconf and configure (out of tree, in .../ac) and cmake (in .../cm) with
# the same compiler and the given equivalent options, builds the private
# namespace headers with both, then compares:
#   - every generated header and public_symbols.txt / test.sh: byte for byte,
#     except the "Generated from ... by configure/CMake." banner of the three
#     config headers (autoheader's first line), and in test.sh the build
#     directory it names;
#   - CONFIGURE_CFLAGS, CONFIGURE_CXXFLAGS, CPPFLAGS and LIBS, as token lists
#     (CMake lists bare library names, configure -l<name>; configure carries
#     the C++ standard switch in CXX, CMake in its CXXFLAGS).
# Prints "<name>: OK" or the differences, and exits non-zero on a difference.
# Passing "-" as <cxx> leaves CXX unset.
set -eu

work=$1 cc=$2 cxx=$3 name=$4 ac_args=$5 cm_args=$6
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
dir="$work/$name"
rm -rf "$dir"
mkdir -p "$dir/src" "$dir/ac" "$dir/cm"
(cd "$here" && git ls-files -z | xargs -0 cp --parents -t "$dir/src")
version=$(cd "$here" && git describe --long --abbrev=40 --match '[0-9]*.[0-9]*.[0-9]*')
echo "$version" > "$dir/src/VERSION"
(cd "$dir/src" && autoconf) > "$dir/autoconf.log" 2>&1

if [ "$cxx" = - ]; then
    envset="CC=$cc"
else
    envset="CC=$cc CXX=$cxx"
fi

# configure, out of tree
# shellcheck disable=SC2086
(cd "$dir/ac" && env $envset "$dir/src/configure" $ac_args) > "$dir/configure.log" 2>&1 ||
    { echo "$name: configure failed, see $dir/configure.log"; exit 1; }
(cd "$dir/ac" && make include/jemalloc/internal/private_namespace.h \
    include/jemalloc/internal/private_namespace_jet.h) > "$dir/make.log" 2>&1 ||
    { echo "$name: make (private namespace) failed, see $dir/make.log"; exit 1; }

# cmake
cmcxx=""
[ "$cxx" = - ] || cmcxx="-DCMAKE_CXX_COMPILER=$cxx"
# shellcheck disable=SC2086
cmake -S "$dir/src" -B "$dir/cm" -DCMAKE_C_COMPILER="$cc" $cmcxx \
    -DJEMALLOC_VERSION="$version" -DJEMALLOC_SHARED=ON -DJEMALLOC_BUILD_TESTS=ON \
    $cm_args > "$dir/cmake.log" 2>&1 ||
    { echo "$name: cmake failed, see $dir/cmake.log"; exit 1; }
cmake --build "$dir/cm" --target jemalloc_main_private_namespace \
    jemalloc_jet_private_namespace > "$dir/cmake-build.log" 2>&1 ||
    { echo "$name: cmake build (private namespace) failed, see $dir/cmake-build.log"; exit 1; }

status=0
files="include/jemalloc/jemalloc.h
include/jemalloc/jemalloc_defs.h
include/jemalloc/jemalloc_macros.h
include/jemalloc/jemalloc_protos.h
include/jemalloc/jemalloc_protos_jet.h
include/jemalloc/jemalloc_typedefs.h
include/jemalloc/jemalloc_rename.h
include/jemalloc/jemalloc_mangle.h
include/jemalloc/jemalloc_mangle_jet.h
include/jemalloc/internal/jemalloc_internal_defs.h
include/jemalloc/internal/jemalloc_preamble.h
include/jemalloc/internal/public_namespace.h
include/jemalloc/internal/public_unnamespace.h
include/jemalloc/internal/public_symbols.txt
include/jemalloc/internal/private_namespace.h
include/jemalloc/internal/private_namespace_jet.h
test/include/test/jemalloc_test_defs.h
test/include/test/jemalloc_test.h
test/test.sh"
for f in $files; do
    a="$dir/ac/$f" c="$dir/cm/$f"
    if [ ! -f "$a" ] || [ ! -f "$c" ]; then
        echo "$name: $f missing (configure: $([ -f "$a" ] && echo yes || echo no), cmake: $([ -f "$c" ] && echo yes || echo no))"
        status=1
        continue
    fi
    if [ "$f" = test/test.sh ]; then
        sed "s|$dir/ac/|$dir/cm/|g" "$a" > "$dir/test.sh.ac"
        a="$dir/test.sh.ac"
    fi
    if ! diff -q "$a" "$c" > /dev/null; then
        # The banner of the config headers may differ, nothing else.
        if head -1 "$a" | grep -q 'Generated from .* by configure' &&
            head -1 "$c" | grep -q 'Generated from .* by CMake' &&
            diff -q <(tail -n +2 "$a") <(tail -n +2 "$c") > /dev/null 2>&1; then
            :
        else
            echo "$name: $f differs:"
            diff "$a" "$c" | head -20
            status=1
        fi
    fi
done

# Flags: configure's Makefile variables vs CMake's status lines.
mkvar() { sed -n "s/^$1 := //p" "$dir/ac/Makefile" | tr ' ' '\n' | grep -v '^$' || true; }
cmvar() { sed -n "s/^-- jemalloc: $1 *= //p" "$dir/cmake.log" | tr ';' '\n' | grep -v '^$' || true; }
libs_norm() { sed 's/^\([^-]\)/-l\1/'; }
cmp_tokens() {
    if [ "$2" != "$3" ]; then
        echo "$name: $1 differs:"
        echo "  configure: $(echo "$2" | tr '\n' ' ')"
        echo "  cmake:     $(echo "$3" | tr '\n' ' ')"
        status=1
    fi
}
cmp_tokens CFLAGS "$(mkvar CONFIGURE_CFLAGS)" "$(cmvar CFLAGS)"
if [ "$cxx" != - ]; then
    cmp_tokens CXXFLAGS "$( (mkvar CXX | tail -n +2; mkvar CONFIGURE_CXXFLAGS) )" "$(cmvar CXXFLAGS)"
fi
cmp_tokens CPPFLAGS "$(mkvar CPPFLAGS)" "$(cmvar CPPFLAGS)"
cmp_tokens LIBS "$(mkvar LIBS)" "$(cmvar LIBS | libs_norm)"

if [ $status = 0 ]; then
    echo "$name: OK ($(echo "$files" | wc -l) files, CFLAGS/CXXFLAGS/CPPFLAGS/LIBS equal)"
fi
exit $status
