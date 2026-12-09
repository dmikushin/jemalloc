# jemalloc's own test suite, ported from Makefile.in (TESTS_UNIT,
# TESTS_INTEGRATION[_CPP], TESTS_ANALYZE, TESTS_STRESS[_CPP], the jet library
# and the per-flavor test libraries) and run through upstream's harness
# test/test.sh, which applies each test's <name>.sh MALLOC_CONF settings.
#
# CTest labels mirror the make targets: "check" = check_unit +
# check_integration + check_integration_decay (+ check_integration_prof when
# profiling is enabled), "stress" = make stress, "analyze" = make analyze.

# The jet library: the allocator compiled with -DJEMALLOC_JET and the jet_
# private namespace (Makefile.in C_JET_OBJS, C_JET_SYM_OBJS).
je_private_namespace(jet "${je_inc}/jemalloc/internal/private_namespace_jet.h"
                     "${je_export_syms_jet}" JEMALLOC_JET)
add_library(jemalloc_jet OBJECT ${je_c_srcs})
je_setup(jemalloc_jet)
target_compile_definitions(jemalloc_jet PRIVATE JEMALLOC_JET)
add_dependencies(jemalloc_jet jemalloc_jet_private_namespace)

# Generated test headers first: an in-tree configure can leave stale copies in
# the source tree, which must not shadow the ones generated for this build.
set(je_test_inc "${je_bin}/test/include" "${je_src}/test/include")

# Test libraries (C_TESTLIB_SRCS) per flavor.
set(je_testlib_srcs btalloc btalloc_0 btalloc_1 math mtx sleep SFMT test thd timer)
list(TRANSFORM je_testlib_srcs PREPEND "${je_src}/test/src/")
list(TRANSFORM je_testlib_srcs APPEND ".c")
foreach(flavor unit integration analyze stress)
  set(t jemalloc_testlib_${flavor})
  add_library(${t} OBJECT ${je_testlib_srcs})
  je_setup(${t})
  target_include_directories(${t} PRIVATE ${je_test_inc})
  if(flavor STREQUAL "unit")
    target_compile_definitions(${t} PRIVATE JEMALLOC_UNIT_TEST)
    add_dependencies(${t} jemalloc_jet_private_namespace)
  elseif(flavor STREQUAL "integration")
    target_compile_definitions(${t} PRIVATE JEMALLOC_INTEGRATION_TEST)
    add_dependencies(${t} jemalloc_main_private_namespace)
  elseif(flavor STREQUAL "analyze")
    target_compile_definitions(${t} PRIVATE JEMALLOC_ANALYZE_TEST)
    add_dependencies(${t} jemalloc_jet_private_namespace)
  else()
    target_compile_definitions(${t} PRIVATE JEMALLOC_STRESS_TEST JEMALLOC_STRESS_TESTLIB)
    add_dependencies(${t} jemalloc_jet_private_namespace)
  endif()
endforeach()

# C_UTIL_INTEGRATION_SRCS: allocator sources the integration tests use
# directly, since the shared library hides them.
add_library(jemalloc_util_integration OBJECT
  "${je_src}/src/nstime.c" "${je_src}/src/malloc_io.c" "${je_src}/src/ticker.c")
je_setup(jemalloc_util_integration)
add_dependencies(jemalloc_util_integration jemalloc_main_private_namespace)

# LIBS with -lm moved to the end ($(filter-out -lm,$(LIBS)) $(LM)).
set(je_test_libs ${JE_LIBS})
list(REMOVE_ITEM je_test_libs m)
list(APPEND je_test_libs ${JE_LM})
# Integration tests: $(filter -lrt -pthread -lstdc++,$(LIBS)) $(LM).
set(je_integration_libs "")
foreach(lib IN LISTS JE_LIBS)
  if(lib MATCHES "^(rt|-pthread|stdc\\+\\+)$")
    list(APPEND je_integration_libs ${lib})
  endif()
endforeach()
list(APPEND je_integration_libs ${JE_LM})

# test.sh from test.sh.in; srcroot is absolute here, objroot the binary dir.
set(abi "${je_abi}")
set(abs_objroot "${je_bin}/")
set(srcroot "${je_src}/")
set(abs_srcroot "${je_src}/")
set(enable_fill ${je_enable_fill})
set(enable_prof ${je_enable_prof})
if(JEMALLOC_XMALLOC)
  set(enable_xmalloc 1)
else()
  set(enable_xmalloc 0)
endif()
set(exe "")
je_config_file("${je_src}/test/test.sh.in" "${je_bin}/test/test.sh"
               abi abs_objroot JEMALLOC_CPREFIX srcroot enable_fill enable_xmalloc
               enable_prof exe abs_srcroot)

# je_add_test(<kind> <source> <C|CXX>)
function(je_add_test kind source lang)
  get_filename_component(name "${source}" NAME_WE)
  string(REPLACE "/" "_" kind_id "${kind}")
  set(target jemalloc_test_${kind_id}_${name})
  add_executable(${target} "${je_src}/test/${kind}/${source}")
  je_setup(${target})
  target_include_directories(${target} PRIVATE ${je_test_inc})
  set_target_properties(${target} PROPERTIES
    OUTPUT_NAME ${name}
    RUNTIME_OUTPUT_DIRECTORY "${je_bin}/test/${kind}")
  target_compile_options(${target} PRIVATE -fno-builtin)
  target_link_options(${target} PRIVATE ${JE_LDFLAGS})
  if(kind STREQUAL "unit")
    target_compile_definitions(${target} PRIVATE JEMALLOC_UNIT_TEST)
    target_link_libraries(${target} PRIVATE jemalloc_jet jemalloc_testlib_unit ${je_test_libs})
  elseif(kind STREQUAL "integration")
    target_compile_definitions(${target} PRIVATE JEMALLOC_INTEGRATION_TEST)
    target_link_libraries(${target} PRIVATE jemalloc_testlib_integration
                          jemalloc_util_integration jemalloc_shared ${je_integration_libs})
  elseif(kind STREQUAL "integration/cpp")
    target_compile_definitions(${target} PRIVATE JEMALLOC_INTEGRATION_CPP_TEST)
    set(libs ${JE_LIBS})
    list(REMOVE_ITEM libs m stdc++)
    target_link_libraries(${target} PRIVATE jemalloc_testlib_integration
                          jemalloc_util_integration jemalloc_shared ${libs} m)
  elseif(kind STREQUAL "analyze")
    target_compile_definitions(${target} PRIVATE JEMALLOC_ANALYZE_TEST)
    target_link_libraries(${target} PRIVATE jemalloc_jet jemalloc_testlib_analyze ${je_test_libs})
  elseif(kind STREQUAL "stress")
    target_compile_definitions(${target} PRIVATE JEMALLOC_STRESS_TEST)
    target_link_libraries(${target} PRIVATE jemalloc_jet jemalloc_testlib_stress
                          jemalloc_shared ${je_test_libs})
  elseif(kind STREQUAL "stress/cpp")
    target_compile_definitions(${target} PRIVATE JEMALLOC_STRESS_CPP_TEST)
    target_link_libraries(${target} PRIVATE jemalloc_jet jemalloc_testlib_stress
                          jemalloc_shared ${je_test_libs})
  endif()
  set(${kind_id}_tests ${${kind_id}_tests} "test/${kind}/${name}" PARENT_SCOPE)
endfunction()

# CTest: one test per (suite, program), run through test.sh in the binary dir.
function(je_register suite label rel)
  cmake_parse_arguments(R "" "MALLOC_CONF" "" ${ARGN})
  add_test(NAME "jemalloc/${suite}/${rel}"
           COMMAND sh "${je_bin}/test/test.sh" "${rel}"
           WORKING_DIRECTORY "${je_bin}")
  set_tests_properties("jemalloc/${suite}/${rel}" PROPERTIES
    LABELS "jemalloc;${label}"
    SKIP_REGULAR_EXPRESSION "skip: 1/1")
  if(DEFINED R_MALLOC_CONF)
    set_tests_properties("jemalloc/${suite}/${rel}" PROPERTIES
      ENVIRONMENT "${JEMALLOC_CPREFIX}MALLOC_CONF=${R_MALLOC_CONF}")
  endif()
endfunction()

set(je_tests_unit
  a0 arena_reset arenas_management atomic background_thread
  background_thread_enable background_thread_init base bin binshard bitmap
  bit_util buf_writer cache_bin ckh conf conf_init_0 conf_init_1
  conf_init_confirm conf_parse counter decay div double_free edata_cache emap
  emitter eset extent_dss extent_quantize fb fork fxp san san_prof san_bump
  hash hpa hpa_central hpa_shard_set hpa_shard_set_conf hpa_shard_set_route
  hpa_shard_set_stats hpa_sec_integration hpa_sec_stats hpa_thp_always
  hpa_vectorized_madvise hpa_vectorized_madvise_large_batch
  hpa_background_thread hpa_background_thread_sets hpa_pageslab_packing hpdata
  extent_alloc_flags huge inspect jemalloc_init junk junk_alloc junk_free
  json_stats json_stats_sets large_ralloc log
  mallctl malloc_conf_2 malloc_dispatch malloc_io math mpsc_queue mq mtx
  nstime ncached_max oversize_threshold pa pac pac_decay pac_sec_integration
  pack pages peak percpu_arena_init percpu_arena_map percpu_arena_resume ph prng prof_accum prof_active
  prof_gdump prof_hook prof_idump prof_log prof_mdump prof_recent prof_reset
  prof_small prof_stats prof_tctx prof_thread_name prof_sys_thread_name psset
  ql qr rb retained rtree safety_check sc sec SFMT size_check size_classes
  slab smoothstep spin stats stats_print sz tcache_init tcache_max
  tcache_max_disabled tcache_gc
  tcache_ncached_target test_hooks thread_event ticker tsd uaf witness zero
  zero_realloc_abort zero_realloc_free zero_realloc_alloc zero_reallocs)
if(je_enable_prof)
  list(APPEND je_tests_unit arena_reset_prof)
endif()
set(je_tests_integration
  aligned_alloc alloc_errno allocated extent free_sized libc_malloc_threads
  malloc mallocx MALLOCX_ARENA
  overflow posix_memalign rallocx sdallocx slab_sizes thread_arena
  thread_tcache_enabled xallocx)
if(JEMALLOC_EXPERIMENTAL_SMALLOCX)
  list(APPEND je_tests_integration smallocx)
endif()
set(je_tests_integration_cpp "")
set(je_tests_stress_cpp "")
if(je_enable_cxx)
  enable_language(CXX)
  set(je_tests_integration_cpp basic)
  if(je_enable_cxx_exceptions)
    if(je_enable_cxx_infallible_new)
      list(APPEND je_tests_integration_cpp infallible_new)
    else()
      list(APPEND je_tests_integration_cpp failing_new)
    endif()
  endif()
  set(je_tests_stress_cpp microbench)
endif()
set(je_tests_analyze prof_bias rand sizes)
set(je_tests_stress fill_flush large_microbench mallctl microbench)

foreach(t IN LISTS je_tests_unit)
  je_add_test(unit ${t}.c C)
endforeach()
foreach(t IN LISTS je_tests_integration)
  je_add_test(integration ${t}.c C)
endforeach()
foreach(t IN LISTS je_tests_integration_cpp)
  je_add_test(integration/cpp ${t}.cpp CXX)
endforeach()
foreach(t IN LISTS je_tests_analyze)
  je_add_test(analyze ${t}.c C)
endforeach()
foreach(t IN LISTS je_tests_stress)
  je_add_test(stress ${t}.c C)
endforeach()
foreach(t IN LISTS je_tests_stress_cpp)
  je_add_test(stress/cpp ${t}.cpp CXX)
endforeach()

# tcache_fiber_migration needs ELF, a static library, ucontext, fiber-safe TLS
# and -flto in CFLAGS; it links the static library whole-archive.
if(je_abi STREQUAL "elf" AND JEMALLOC_STATIC AND je_have_ucontext
   AND JEMALLOC_EXPERIMENTAL_FIBER_SAFE_TLS AND "${CMAKE_C_FLAGS} ${JE_CFLAGS}" MATCHES "-flto")
  add_executable(jemalloc_test_integration_tcache_fiber_migration
                 "${je_src}/test/integration/tcache_fiber_migration.c")
  je_setup(jemalloc_test_integration_tcache_fiber_migration)
  target_include_directories(jemalloc_test_integration_tcache_fiber_migration PRIVATE ${je_test_inc})
  target_compile_definitions(jemalloc_test_integration_tcache_fiber_migration PRIVATE JEMALLOC_INTEGRATION_TEST)
  target_compile_options(jemalloc_test_integration_tcache_fiber_migration PRIVATE -fno-builtin)
  set_target_properties(jemalloc_test_integration_tcache_fiber_migration PROPERTIES
    OUTPUT_NAME tcache_fiber_migration RUNTIME_OUTPUT_DIRECTORY "${je_bin}/test/integration")
  target_link_libraries(jemalloc_test_integration_tcache_fiber_migration PRIVATE
    "$<LINK_LIBRARY:WHOLE_ARCHIVE,jemalloc>" -pthread ${je_test_libs})
  list(APPEND integration_tests "test/integration/tcache_fiber_migration")
endif()

# make check
foreach(rel IN LISTS unit_tests)
  je_register(unit check "${rel}")
endforeach()
foreach(rel IN LISTS integration_tests integration_cpp_tests)
  je_register(integration check "${rel}")
  je_register(integration_decay_off check "${rel}" MALLOC_CONF "dirty_decay_ms:-1,muzzy_decay_ms:-1")
  je_register(integration_decay_0 check "${rel}" MALLOC_CONF "dirty_decay_ms:0,muzzy_decay_ms:0")
  if(je_enable_prof)
    je_register(integration_prof check "${rel}" MALLOC_CONF "prof:true")
    je_register(integration_prof_inactive check "${rel}" MALLOC_CONF "prof:true,prof_active:false")
  endif()
endforeach()
# make stress / make analyze
foreach(rel IN LISTS stress_tests stress_cpp_tests)
  je_register(stress stress "${rel}")
endforeach()
foreach(rel IN LISTS analyze_tests)
  if(je_enable_prof)
    je_register(analyze analyze "${rel}" MALLOC_CONF "prof:true")
  else()
    je_register(analyze analyze "${rel}")
  endif()
endforeach()
