# CMake build of jemalloc: a port of configure.ac + Makefile.in.
#
# Usable standalone or via add_subdirectory(<jemalloc> EXCLUDE_FROM_ALL); the
# library target is `jemalloc` (static by default) with the alias
# `jemalloc::jemalloc`.  Options carry the names of configure's switches with
# a JEMALLOC_ prefix and the same defaults.  See README for what is ported and
# what is not.
cmake_minimum_required(VERSION 3.25)
project(jemalloc LANGUAGES C)

set(je_src "${CMAKE_CURRENT_SOURCE_DIR}")
set(je_bin "${CMAKE_CURRENT_BINARY_DIR}")
list(APPEND CMAKE_MODULE_PATH "${je_src}/cmake")

# ---------------------------------------------------------------------------
# Options (configure.ac switch in parentheses).
option(JEMALLOC_STATIC "Build the static library (--enable-static)" ON)
option(JEMALLOC_SHARED "Build the shared library (--enable-shared)" OFF)
option(JEMALLOC_PIC "Compile the static library position-independent (libjemalloc_pic.a)"
       ${CMAKE_POSITION_INDEPENDENT_CODE})
option(JEMALLOC_CXX "C++ integration: operator new/delete (--disable-cxx)" ON)
option(JEMALLOC_CXX_INFALLIBLE_NEW "Abort on OOM in throwing operator new (--enable-cxx-infallible-new)" OFF)
if(CMAKE_SYSTEM_NAME MATCHES "^(Windows|CYGWIN|MSYS|Darwin)$")
  set(je_default_prefix je_)   # configure.ac: abi macho or pecoff
else()
  set(je_default_prefix "")
endif()
set(JEMALLOC_PREFIX "${je_default_prefix}" CACHE STRING "Prefix prepended to all public APIs; empty overrides malloc (--with-jemalloc-prefix)")
set(JEMALLOC_MANGLING "" CACHE STRING "Mangle symbols in <map> (--with-mangling)")
set(JEMALLOC_PRIVATE_NAMESPACE_PREFIX "" CACHE STRING "Prefix prepended to all library-private APIs (--with-private-namespace)")
set(JEMALLOC_INSTALL_SUFFIX "" CACHE STRING "Suffix appended to installed files (--with-install-suffix)")
set(JEMALLOC_MALLOC_CONF "" CACHE STRING "Default config.malloc_conf (--with-malloc-conf)")
option(JEMALLOC_EXPORT "Export the public APIs (--without-export)" ON)
option(JEMALLOC_DEBUG "Build debugging code (--enable-debug)" OFF)
option(JEMALLOC_STATS "Statistics calculation/reporting (--disable-stats)" ON)
option(JEMALLOC_USER_CONFIG "Read malloc config from /etc/malloc.conf and MALLOC_CONF (--disable-user-config)" ON)
option(JEMALLOC_EXPERIMENTAL_SMALLOCX "Experimental smallocx API (--enable-experimental-smallocx)" OFF)
option(JEMALLOC_EXPERIMENTAL_FIBER_SAFE_TLS "Fiber-safe TLS access (--enable-experimental-fiber-safe-tls)" OFF)
option(JEMALLOC_PROF "Allocation profiling (--enable-prof)" OFF)
option(JEMALLOC_PROF_LIBUNWIND "Use libunwind for backtracing (--enable-prof-libunwind)" OFF)
option(JEMALLOC_PROF_LIBGCC "Use libgcc for backtracing (--disable-prof-libgcc)" ON)
option(JEMALLOC_PROF_GCC "Use gcc intrinsics for backtracing (--disable-prof-gcc)" ON)
option(JEMALLOC_DSS "Use sbrk(2) (--disable-dss)" ON)
option(JEMALLOC_FILL "Junk/zero filling (--disable-fill)" ON)
option(JEMALLOC_UTRACE "utrace(2)-based tracing (--enable-utrace)" OFF)
option(JEMALLOC_EXPERIMENTAL_SDT "systemtap USDT probes (--enable-experimental-sdt)" OFF)
option(JEMALLOC_XMALLOC "xmalloc option (--enable-xmalloc)" OFF)
option(JEMALLOC_CACHE_OBLIVIOUS "Cache-oblivious allocation alignment (--disable-cache-oblivious)" ON)
option(JEMALLOC_LOG "Debug logging (--enable-log)" OFF)
option(JEMALLOC_READLINKAT "Use readlinkat over readlink (--enable-readlinkat)" OFF)
option(JEMALLOC_FORCE_GETENV "Use getenv over secure_getenv (--enable-force-getenv)" OFF)
option(JEMALLOC_OPT_SAFETY_CHECKS "Low-overhead checks in opt mode (--enable-opt-safety-checks)" OFF)
option(JEMALLOC_OPT_SIZE_CHECKS "Sized-deallocation checks in opt mode (--enable-opt-size-checks)" OFF)
option(JEMALLOC_UAF_DETECTION "Sampled use-after-free detection (--enable-uaf-detection)" OFF)
option(JEMALLOC_DYNAMIC_PAGE_SIZE "Page size chosen at run time (--enable-dynamic-page-size)" OFF)
set(JEMALLOC_MIN_LG_PAGE "" CACHE STRING
    "Base 2 log of minimum dynamic page size, 12..16; empty = 12 (--with-min-lg-page)")
set(JEMALLOC_MAX_LG_PAGE "" CACHE STRING
    "Base 2 log of maximum dynamic page size, 12..16; empty = 16 (--with-max-lg-page)")
set(JEMALLOC_LG_QUANTUM "" CACHE STRING "Base 2 log of minimum allocation alignment (--with-lg-quantum)")
set(JEMALLOC_LG_SLAB_MAXREGS "" CACHE STRING "Base 2 log of maximum regions in a slab (--with-lg-slab-maxregs)")
set(JEMALLOC_LG_PAGE "detect" CACHE STRING "Base 2 log of system page size (--with-lg-page)")
set(JEMALLOC_LG_HUGEPAGE "" CACHE STRING "Base 2 log of system huge page size (--with-lg-hugepage)")
set(JEMALLOC_LG_VADDR "detect" CACHE STRING "Number of significant virtual address bits (--with-lg-vaddr)")
option(JEMALLOC_LIBDL "Use libdl (--disable-libdl)" ON)
set(JEMALLOC_LAZY_LOCK "" CACHE STRING "Lazy locking: ON, OFF, or empty for the platform default (--enable-lazy-lock)")
option(JEMALLOC_SYSCALL "Use syscall(2) (--disable-syscall)" ON)
option(JEMALLOC_INITIAL_EXEC_TLS "Initial-exec TLS model (--disable-initial-exec-tls)" ON)
option(JEMALLOC_PAGEID "Named pages (--enable-pageid)" OFF)
option(JEMALLOC_TSAN "Thread sanitizer (--enable-tsan)" OFF)
option(JEMALLOC_UBSAN "Undefined behavior sanitizer (--enable-ubsan)" OFF)
set(JEMALLOC_EXPERIMENTAL_SYS_PROCESS_MADVISE "" CACHE STRING
    "Force process_madvise with this syscall number (--with-experimental-sys-process-madvise)")
set(JEMALLOC_VERSION "" CACHE STRING
    "Version <major>.<minor>.<bugfix>-<nrev>-g<gid>; empty = git describe, else VERSION file (--with-version)")
option(JEMALLOC_BUILD_TESTS "Build jemalloc's own test suite and register it with CTest" OFF)
option(JEMALLOC_INSTALL "Generate install rules" ${PROJECT_IS_TOP_LEVEL})

if(JEMALLOC_CXX)
  enable_language(CXX)
endif()
if(NOT JEMALLOC_STATIC AND NOT JEMALLOC_SHARED)
  message(FATAL_ERROR "Please enable one of shared or static builds")
endif()
if(JEMALLOC_BUILD_TESTS AND NOT JEMALLOC_SHARED)
  message(FATAL_ERROR "JEMALLOC_BUILD_TESTS links the integration and stress tests "
          "against the shared library, as upstream does: set JEMALLOC_SHARED=ON")
endif()

# ---------------------------------------------------------------------------
# Version (configure.ac "jemalloc version").
set(jemalloc_version "${JEMALLOC_VERSION}")
if(jemalloc_version STREQUAL "")
  find_package(Git QUIET)
  if(GIT_FOUND AND EXISTS "${je_src}/.git")
    foreach(pattern "[0-9].[0-9].[0-9]" "[0-9].[0-9].[0-9][0-9]"
                    "[0-9].[0-9][0-9].[0-9]" "[0-9].[0-9][0-9].[0-9][0-9]"
                    "[0-9][0-9].[0-9].[0-9]" "[0-9][0-9].[0-9].[0-9][0-9]"
                    "[0-9][0-9].[0-9][0-9].[0-9]" "[0-9][0-9].[0-9][0-9].[0-9][0-9]")
      execute_process(COMMAND "${GIT_EXECUTABLE}" describe --long --abbrev=40 --match=${pattern}
                      WORKING_DIRECTORY "${je_src}"
                      OUTPUT_VARIABLE out RESULT_VARIABLE rc ERROR_QUIET
                      OUTPUT_STRIP_TRAILING_WHITESPACE)
      if(rc EQUAL 0)
        set(jemalloc_version "${out}")
        break()
      endif()
    endforeach()
  endif()
endif()
if(jemalloc_version STREQUAL "")
  if(EXISTS "${je_src}/VERSION")
    file(STRINGS "${je_src}/VERSION" jemalloc_version LIMIT_COUNT 1)
  else()
    message(STATUS "Missing VERSION file, and unable to generate it; creating bogus VERSION")
    set(jemalloc_version "0.0.0-0-g000000missing_version_try_git_fetch_tags")
  endif()
endif()
if(NOT jemalloc_version MATCHES "^([0-9]+)\\.([0-9]+)\\.([0-9]+)-([0-9]+)-g([0-9a-z_]+)$")
  message(FATAL_ERROR "${jemalloc_version} does not match <major>.<minor>.<bugfix>-<nrev>-g<gid>")
endif()
set(jemalloc_version_major ${CMAKE_MATCH_1})
set(jemalloc_version_minor ${CMAKE_MATCH_2})
set(jemalloc_version_bugfix ${CMAKE_MATCH_3})
set(jemalloc_version_nrev ${CMAKE_MATCH_4})
set(jemalloc_version_gid ${CMAKE_MATCH_5})
file(WRITE "${je_bin}/VERSION" "${jemalloc_version}\n")
message(STATUS "jemalloc version: ${jemalloc_version}")

# ---------------------------------------------------------------------------
# Checks (configure.ac).
include(JemallocGenerate)
include(JemallocChecks)

# ---------------------------------------------------------------------------
# Generated headers (configure's cfghdrs_out / cfgoutputs_out and the
# AC_CONFIG_COMMANDS that run include/jemalloc/*.sh).
set(je_inc "${je_bin}/include")
file(MAKE_DIRECTORY "${je_inc}/jemalloc/internal" "${je_bin}/test/include/test")

# public_symbols.txt: the --with-mangling map, then every public symbol
# (minus the mapped ones) with JEMALLOC_PREFIX.
set(je_public_pairs "")
set(je_unmapped_syms ${je_public_syms})
string(REPLACE "," ";" mangling "${je_mangling_map}")
foreach(nm IN LISTS mangling)
  string(REPLACE ":" ";" nm "${nm}")
  list(GET nm 0 n)
  list(GET nm 1 m)
  list(APPEND je_public_pairs "${n}:${m}")
  list(REMOVE_ITEM je_unmapped_syms "${n}")
endforeach()
foreach(sym IN LISTS je_unmapped_syms)
  list(APPEND je_public_pairs "${sym}:${JEMALLOC_PREFIX}${sym}")
endforeach()
string(REPLACE ";" "\n" text "${je_public_pairs}")
je_write_if_changed("${je_inc}/jemalloc/internal/public_symbols.txt" "${text}\n")

# Exported names, as private_symbols.sh receives them.
set(je_export_syms "")
set(je_export_syms_jet "")
foreach(sym IN LISTS je_public_syms)
  list(APPEND je_export_syms "${JEMALLOC_PREFIX}${sym}")
  list(APPEND je_export_syms_jet "jet_${sym}")
endforeach()
list(APPEND je_export_syms ${je_wrap_syms})
list(APPEND je_export_syms_jet ${je_wrap_syms})

je_config_header("${je_src}/include/jemalloc/jemalloc_defs.h.in"
                 "${je_inc}/jemalloc/jemalloc_defs.h" "include/jemalloc/jemalloc_defs.h")
je_config_header("${je_src}/include/jemalloc/internal/jemalloc_internal_defs.h.in"
                 "${je_inc}/jemalloc/internal/jemalloc_internal_defs.h"
                 "include/jemalloc/internal/jemalloc_internal_defs.h")
je_config_header("${je_src}/test/include/test/jemalloc_test_defs.h.in"
                 "${je_bin}/test/include/test/jemalloc_test_defs.h"
                 "test/include/test/jemalloc_test_defs.h")
je_config_file("${je_src}/include/jemalloc/jemalloc_macros.h.in"
               "${je_inc}/jemalloc/jemalloc_macros.h"
               jemalloc_version jemalloc_version_major jemalloc_version_minor
               jemalloc_version_bugfix jemalloc_version_nrev jemalloc_version_gid)
je_config_file("${je_src}/include/jemalloc/jemalloc_protos.h.in"
               "${je_inc}/jemalloc/jemalloc_protos.h" je_ install_suffix)
je_config_file("${je_src}/include/jemalloc/jemalloc_typedefs.h.in"
               "${je_inc}/jemalloc/jemalloc_typedefs.h")
je_config_file("${je_src}/include/jemalloc/internal/jemalloc_preamble.h.in"
               "${je_inc}/jemalloc/internal/jemalloc_preamble.h"
               install_suffix private_namespace)
je_config_file("${je_src}/test/include/test/jemalloc_test.h.in"
               "${je_bin}/test/include/test/jemalloc_test.h"
               install_suffix private_namespace)
# jemalloc_protos_jet.h: sed 's/@je_@/jet_/g' over the template.
set(je_saved "${je_}")
set(je_ "jet_")
je_config_file("${je_src}/include/jemalloc/jemalloc_protos.h.in"
               "${je_inc}/jemalloc/jemalloc_protos_jet.h" je_)
set(je_ "${je_saved}")
je_gen_public_namespace("${je_public_pairs}" "${je_inc}/jemalloc/internal/public_namespace.h")
je_gen_public_unnamespace("${je_public_pairs}" "${je_inc}/jemalloc/internal/public_unnamespace.h")
je_gen_rename("${je_public_pairs}" "${je_inc}/jemalloc/jemalloc_rename.h")
je_gen_mangle("${je_public_pairs}" je_ "${je_inc}/jemalloc/jemalloc_mangle.h")
je_gen_mangle("${je_public_pairs}" jet_ "${je_inc}/jemalloc/jemalloc_mangle_jet.h")
je_gen_jemalloc_h("${je_inc}/jemalloc" "${je_inc}/jemalloc/jemalloc${install_suffix}.h")

# ---------------------------------------------------------------------------
# Sources (Makefile.in C_SRCS / CPP_SRCS).
set(je_c_srcs
  jemalloc jemalloc_fork jemalloc_init arena arenas_management background_thread
  base bin bin_info bitmap buf_writer cache_bin ckh counter ctl decay div ecache
  edata edata_cache ehooks emap eset exp_grow extent extent_dss extent_mmap fxp
  san san_bump hpa hpa_central hpa_hooks hpa_shard_set hpa_utils hpdata inspect
  large log malloc_dispatch malloc_io conf mutex nstime pa pa_extra pac pages
  peak_event percpu_arena prof prof_data prof_log prof_recent prof_stats prof_sys psset rtree
  safety_check sc sec stats sz tcache test_hooks thread_event
  thread_event_registry ticker tsd util witness)
list(TRANSFORM je_c_srcs PREPEND "${je_src}/src/")
list(TRANSFORM je_c_srcs APPEND ".c")
set(je_cpp_srcs "")
if(je_enable_cxx)
  set(je_cpp_srcs "${je_src}/src/jemalloc_cpp.cpp")
endif()

# Common compilation settings: configure's CFLAGS/CXXFLAGS/CPPFLAGS and the
# include path -I$(objroot)include -I$(srcroot)include (Makefile.in's
# INTERNAL_CPPFLAGS: CMake puts include directories before the flags, so the
# in-tree headers come first, as there).  The language standard
# is in the flags, so the targets' C/CXX_STANDARD stays unset.
function(je_setup target)
  target_include_directories(${target} PRIVATE "${je_inc}" "${je_src}/include")
  target_compile_options(${target} PRIVATE
    "$<$<COMPILE_LANGUAGE:C>:${JE_CFLAGS}>"
    "$<$<COMPILE_LANGUAGE:CXX>:${JE_CXXFLAGS}>"
    ${JE_CPPFLAGS})
  # Unset any C/CXX_STANDARD inherited from CMAKE_<LANG>_STANDARD.
  set_property(TARGET ${target} PROPERTY C_STANDARD)
  set_property(TARGET ${target} PROPERTY CXX_STANDARD)
endfunction()

# configure's LIBS for linking a consumer; -lstdc++ is left to the C++ link
# language CMake propagates from jemalloc_cpp.cpp.
set(je_link_libs ${JE_LIBS})
list(REMOVE_ITEM je_link_libs stdc++)

# private_namespace[_jet].h from the symbols of objects compiled with
# -DJEMALLOC_NO_PRIVATE_NAMESPACE (Makefile.in C_SYM_OBJS / C_JET_SYM_OBJS).
# configure: AC_CHECK_TOOL(NM, nm) -- the host's nm, i.e. the toolchain's own
# nm when cross-compiling, else plain nm.  (llvm-nm and GNU nm list ties in a
# different order, so this choice decides the define order in the header.)
if(CMAKE_CROSSCOMPILING AND CMAKE_NM)
  set(JE_NM "${CMAKE_NM}")
else()
  find_program(JE_NM NAMES nm)
  if(NOT JE_NM)
    set(JE_NM "${CMAKE_NM}")
  endif()
endif()
function(je_private_namespace flavor header exports)
  set(sym_target jemalloc_${flavor}_sym)
  add_library(${sym_target} OBJECT ${je_c_srcs})
  je_setup(${sym_target})
  target_compile_definitions(${sym_target} PRIVATE JEMALLOC_NO_PRIVATE_NAMESPACE ${ARGN})
  if(je_dllexport)
    target_compile_definitions(${sym_target} PRIVATE DLLEXPORT)
  endif()
  set(list_file "${je_bin}/CMakeFiles/${flavor}_exported_symbols.txt")
  string(REPLACE ";" "\n" text "${exports}")
  je_write_if_changed("${list_file}" "${text}\n")
  set(stamp "${je_bin}/CMakeFiles/${flavor}_private_namespace.stamp")
  add_custom_command(
    OUTPUT "${stamp}"
    BYPRODUCTS "${header}" "${header}.gen"
    COMMAND "${CMAKE_COMMAND}" "-DNM=${JE_NM}"
            "-DOBJECTS=$<JOIN:$<TARGET_OBJECTS:${sym_target}>,|>"
            "-DEXPORTED_FILE=${list_file}" "-DSYM_PREFIX=${je_sym_prefix}"
            "-DOUT=${header}"
            -P "${je_src}/cmake/JemallocPrivateNamespace.cmake"
    COMMAND "${CMAKE_COMMAND}" -E touch "${stamp}"
    DEPENDS ${sym_target} "$<TARGET_OBJECTS:${sym_target}>" "${list_file}"
            "${je_src}/cmake/JemallocPrivateNamespace.cmake"
    COMMENT "jemalloc: generating ${header}"
    VERBATIM)
  add_custom_target(jemalloc_${flavor}_private_namespace DEPENDS "${stamp}")
endfunction()
je_private_namespace(main "${je_inc}/jemalloc/internal/private_namespace.h" "${je_export_syms}")

# The library (Makefile.in STATIC_LIBS / DSOS).
set(je_targets "")
if(JEMALLOC_STATIC)
  add_library(jemalloc STATIC ${je_c_srcs} ${je_cpp_srcs})
  set_target_properties(jemalloc PROPERTIES OUTPUT_NAME jemalloc${install_suffix})
  if(JEMALLOC_PIC)
    # PIC_CFLAGS = -fPIC -DPIC
    set_target_properties(jemalloc PROPERTIES POSITION_INDEPENDENT_CODE ON)
    target_compile_definitions(jemalloc PRIVATE PIC)
  endif()
  list(APPEND je_targets jemalloc)
endif()
if(JEMALLOC_SHARED)
  add_library(jemalloc_shared SHARED ${je_c_srcs} ${je_cpp_srcs})
  set_target_properties(jemalloc_shared PROPERTIES
    OUTPUT_NAME jemalloc${install_suffix} VERSION 2 SOVERSION 2
    POSITION_INDEPENDENT_CODE ON)
  target_compile_definitions(jemalloc_shared PRIVATE PIC)
  target_link_options(jemalloc_shared PRIVATE ${JE_LDFLAGS})
  list(APPEND je_targets jemalloc_shared)
endif()
foreach(t IN LISTS je_targets)
  je_setup(${t})
  if(je_dllexport)
    target_compile_definitions(${t} PRIVATE DLLEXPORT)
  endif()
  add_dependencies(${t} jemalloc_main_private_namespace)
  target_include_directories(${t} INTERFACE "$<BUILD_INTERFACE:${je_inc}>"
                                            "$<INSTALL_INTERFACE:include>")
  target_link_libraries(${t} PRIVATE ${je_link_libs})
  if(t STREQUAL "jemalloc")
    target_link_libraries(${t} INTERFACE ${je_link_libs})
    target_link_options(${t} INTERFACE ${JE_LDFLAGS})
  endif()
endforeach()
if(JEMALLOC_STATIC)
  add_library(jemalloc::jemalloc ALIAS jemalloc)
else()
  add_library(jemalloc::jemalloc ALIAS jemalloc_shared)
endif()

if(JEMALLOC_INSTALL)
  include(GNUInstallDirs)
  install(TARGETS ${je_targets} EXPORT jemallocTargets
          ARCHIVE DESTINATION ${CMAKE_INSTALL_LIBDIR}
          LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR})
  install(FILES "${je_inc}/jemalloc/jemalloc${install_suffix}.h"
          DESTINATION ${CMAKE_INSTALL_INCLUDEDIR}/jemalloc)
endif()

if(JEMALLOC_BUILD_TESTS)
  enable_testing()
  include(JemallocTests)
endif()

message(STATUS "jemalloc: CFLAGS   = ${JE_CFLAGS}")
message(STATUS "jemalloc: CXXFLAGS = ${JE_CXXFLAGS}")
message(STATUS "jemalloc: CPPFLAGS = ${JE_CPPFLAGS}")
message(STATUS "jemalloc: LIBS     = ${JE_LIBS}")
message(STATUS "jemalloc: LG_PAGE ${LG_PAGE}, MIN_LG_PAGE ${MIN_LG_PAGE}, MAX_LG_PAGE ${MAX_LG_PAGE}, LG_HUGEPAGE ${LG_HUGEPAGE}, LG_VADDR ${LG_VADDR}, "
               "prof ${je_enable_prof}, cxx ${je_enable_cxx}, static ${JEMALLOC_STATIC}, shared ${JEMALLOC_SHARED}")
