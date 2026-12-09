# Port of configure.ac: platform and compiler checks plus option handling.
#
# The sequence, the probe programs and the resulting defines follow
# configure.ac of the same jemalloc revision section by section; each block
# names the configure.ac construct it replaces.  Probe programs are compiled
# exactly as autoconf does: the accumulated defines (confdefs.h) first, then
# the test code, built with the accumulated CFLAGS/CPPFLAGS and linked with the
# accumulated LIBS.  The outcome of every check is cached as je_cv_<name>.
#
# Results consumed by CMakeLists.txt:
#   JE_CFLAGS / JE_CXXFLAGS / JE_LDFLAGS     configure's CONFIGURE_[C|CXX|LD]FLAGS
#   JE_CPPFLAGS                              configure's CPPFLAGS
#   JE_LIBS                                  configure's LIBS
#   JE_LM                                    configure's LM
#   JE_DEF_<NAME>, JE_DEFINED_<NAME>         AC_DEFINE results
#   je_abi, je_glibc, je_public_syms, je_wrap_syms, je_sym_prefix, ...

include_guard(GLOBAL)

set(JE_CFLAGS "")
set(JE_CXXFLAGS "")
set(JE_LDFLAGS "")
set(JE_CPPFLAGS "")
set(JE_LIBS "")
set(JE_CONFDEFS "")

# AC_DEFINE: record the define and add it to confdefs.h for later probes.
macro(je_ac_define name)
  set(_je_value "${ARGN}")
  je_define(${name} "${_je_value}")
  string(APPEND JE_CONFDEFS "#define ${name} ${_je_value}\n")
endmacro()

# je_probe(<cache var> LANG <C|CXX> MODE <compile|link|run>
#          SOURCE_VAR <name of the variable holding the program text>
#          [FLAGS <extra compile flags>...] [OUTPUT <var>])
#   (The text is passed by name: argument parsing would split it at ';'.)
#   One autoconf probe: AC_COMPILE_IFELSE / AC_LINK_IFELSE / AC_RUN_IFELSE.
#   For MODE run, OUTPUT receives the contents of conftest.out written by the
#   program (as configure reads it), or is unset.
function(je_probe var)
  cmake_parse_arguments(P "" "LANG;MODE;SOURCE_VAR;OUTPUT" "FLAGS" ${ARGN})
  if(DEFINED je_cv_${var})
    set(${var} "${je_cv_${var}}" PARENT_SCOPE)
    if(P_OUTPUT)
      set(${P_OUTPUT} "${je_cv_${var}_out}" PARENT_SCOPE)
    endif()
    return()
  endif()
  if(P_LANG STREQUAL "CXX")
    set(src_name conftest.cpp)
    set(flags ${JE_CXXFLAGS} ${JE_CPPFLAGS} ${P_FLAGS})
  else()
    set(src_name conftest.c)
    set(flags ${JE_CFLAGS} ${JE_CPPFLAGS} ${P_FLAGS})
  endif()
  set(text "/* confdefs.h */\n${JE_CONFDEFS}/* end confdefs.h.  */\n${${P_SOURCE_VAR}}")
  set(dir "${CMAKE_CURRENT_BINARY_DIR}/CMakeFiles/je_probe/${var}")
  file(MAKE_DIRECTORY "${dir}")
  if(P_MODE STREQUAL "compile")
    set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)
  else()
    set(CMAKE_TRY_COMPILE_TARGET_TYPE EXECUTABLE)
  endif()
  if(P_MODE STREQUAL "run")
    file(REMOVE "${dir}/conftest.out")
    try_run(run_rc compile_ok
            SOURCE_FROM_CONTENT ${src_name} "${text}"
            COMPILE_DEFINITIONS ${flags}
            LINK_OPTIONS ${JE_LDFLAGS}
            LINK_LIBRARIES ${JE_LIBS}
            WORKING_DIRECTORY "${dir}"
            COMPILE_OUTPUT_VARIABLE log
            RUN_OUTPUT_VARIABLE run_log)
    string(APPEND log "\n---- run rc=${run_rc}\n${run_log}")
    if(compile_ok AND run_rc EQUAL 0)
      set(ok 1)
    else()
      set(ok 0)
    endif()
    set(out "")
    if(ok AND EXISTS "${dir}/conftest.out")
      file(READ "${dir}/conftest.out" out)
    endif()
    set(je_cv_${var}_out "${out}" CACHE INTERNAL "")
    if(P_OUTPUT)
      set(${P_OUTPUT} "${out}" PARENT_SCOPE)
    endif()
  else()
    try_compile(ok
                SOURCE_FROM_CONTENT ${src_name} "${text}"
                COMPILE_DEFINITIONS ${flags}
                LINK_OPTIONS ${JE_LDFLAGS}
                LINK_LIBRARIES ${JE_LIBS}
                OUTPUT_VARIABLE log)
    if(ok)
      set(ok 1)
    else()
      set(ok 0)
    endif()
  endif()
  file(WRITE "${dir}/probe.log" "${text}\n----\n${log}\n")
  set(je_cv_${var} ${ok} CACHE INTERNAL "")
  set(${var} ${ok} PARENT_SCOPE)
  if(ok)
    message(STATUS "jemalloc: ${var} -- yes")
  else()
    message(STATUS "jemalloc: ${var} -- no")
  endif()
endfunction()

# AC_LANG_PROGRAM([$hcode], [$mcode]) for C.
function(je_program out hcode mcode)
  set(${out} "${hcode}\nint\nmain (void)\n{\n${mcode}\n  ;\n  return 0;\n}\n" PARENT_SCOPE)
endfunction()

# JE_COMPILABLE(label, hcode, mcode, rvar): link test.
function(je_compilable var hcode mcode)
  je_program(src "${hcode}" "${mcode}")
  je_probe(${var} LANG C MODE link SOURCE_VAR src ${ARGN})
  set(${var} ${${var}} PARENT_SCOPE)
endfunction()

# JE_CFLAGS_ADD / JE_CXXFLAGS_ADD: keep the flag if a trivial program compiles
# with it appended to the flags accumulated so far.
macro(je_cflags_add flag)
  string(MAKE_C_IDENTIFIER "cflag_${flag}" _je_id)
  je_program(_je_src "" "    return 0;")
  je_probe(${_je_id} LANG C MODE compile SOURCE_VAR _je_src FLAGS ${flag})
  if(${_je_id})
    list(APPEND JE_CFLAGS ${flag})
    set(je_cflags_added "${flag}")
  else()
    set(je_cflags_added "")
  endif()
endmacro()

# Without C++ (--disable-cxx) configure has no CXX, the probe cannot compile
# and the flag is never added; the C++ language is not enabled here then.
macro(je_cxxflags_add flag)
  if(je_enable_cxx)
    string(MAKE_C_IDENTIFIER "cxxflag_${flag}" _je_id)
    je_program(_je_src "" "    return 0;")
    je_probe(${_je_id} LANG CXX MODE compile SOURCE_VAR _je_src FLAGS ${flag})
    if(${_je_id})
      list(APPEND JE_CXXFLAGS ${flag})
    endif()
  endif()
endmacro()

macro(je_ldflags_add flag)
  string(MAKE_C_IDENTIFIER "ldflag_${flag}" _je_id)
  je_program(_je_src "" "    return 0;")
  set(_je_saved_ldflags ${JE_LDFLAGS})
  list(APPEND JE_LDFLAGS ${flag})
  je_probe(${_je_id} LANG C MODE link SOURCE_VAR _je_src)
  if(NOT ${_je_id})
    set(JE_LDFLAGS ${_je_saved_ldflags})
  endif()
endmacro()

# AC_CHECK_FUNC(function): autoconf's link test of a dummy prototype.
function(je_check_func var func)
  set(src "/* Define ${func} to an innocuous variant, in case <limits.h> declares ${func}.
   For example, HP-UX 11i <limits.h> declares gettimeofday.  */
#define ${func} innocuous_${func}

/* System header to define __stub macros and hopefully few prototypes,
   which can conflict with char ${func} (void); below.  */

#include <limits.h>
#undef ${func}

/* Override any GCC internal prototype to avoid an error.
   Use char because int might match the return type of a GCC
   builtin and then its argument prototype would still apply.  */
#ifdef __cplusplus
extern \"C\"
#endif
char ${func} (void);
/* The GNU C library defines this for functions which it implements
    to always fail with ENOSYS.  Some functions are actually named
    something starting with __ and the normal name is an alias.  */
#if defined __stub_${func} || defined __stub___${func}
choke me
#endif

int
main (void)
{
return ${func} ();
  ;
  return 0;
}
")
  je_probe(${var} LANG C MODE link SOURCE_VAR src)
  set(${var} ${${var}} PARENT_SCOPE)
endfunction()

# AC_CHECK_HEADERS(header): compile test with the default includes.
function(je_check_header var header)
  je_program(src "#include <${header}>" "")
  je_probe(${var} LANG C MODE compile SOURCE_VAR src)
  set(${var} ${${var}} PARENT_SCOPE)
endfunction()

# AC_SEARCH_LIBS / AC_CHECK_LIB: is <func> linkable as is, or with -l<lib>?
#   Sets <var>_lib to "none required", the library, or "" (not found).
function(je_search_libs var func)
  set(src "#ifdef __cplusplus
extern \"C\"
#endif
char ${func} (void);
int
main (void)
{
return ${func} ();
  ;
  return 0;
}
")
  je_probe(${var}_none LANG C MODE link SOURCE_VAR src)
  if(${var}_none)
    set(${var}_lib "none required" PARENT_SCOPE)
    return()
  endif()
  foreach(lib IN LISTS ARGN)
    set(saved ${JE_LIBS})
    list(PREPEND JE_LIBS ${lib})
    je_probe(${var}_${lib} LANG C MODE link SOURCE_VAR src)
    set(JE_LIBS ${saved})
    if(${var}_${lib})
      set(${var}_lib "${lib}" PARENT_SCOPE)
      return()
    endif()
  endforeach()
  set(${var}_lib "" PARENT_SCOPE)
endfunction()

function(je_check_lib var lib func)
  set(src "#ifdef __cplusplus
extern \"C\"
#endif
char ${func} (void);
int
main (void)
{
return ${func} ();
  ;
  return 0;
}
")
  set(saved ${JE_LIBS})
  list(PREPEND JE_LIBS ${lib})
  je_probe(${var} LANG C MODE link SOURCE_VAR src)
  set(${var} ${${var}} PARENT_SCOPE)
endfunction()

# ============================================================================
# Compiler: AC_PROG_CC sets $GCC for a compiler that defines __GNUC__; when it
# is not set, configure asks whether the compiler is MSVC (defines _MSC_VER).
# clang-cl, CMake's MSVC frontend variant of Clang, defines _MSC_VER and not
# __GNUC__, so configure takes its MSVC branches for it.
if(CMAKE_C_COMPILER_ID MATCHES "^(GNU|Clang|AppleClang|IntelLLVM)$" AND
   NOT CMAKE_C_COMPILER_FRONTEND_VARIANT STREQUAL "MSVC")
  set(je_gcc 1)
  set(je_msvc 0)
else()
  set(je_gcc 0)
  je_program(src "" "\n#ifndef _MSC_VER\n  int fail[-1];\n#endif\n")
  je_probe(msvc LANG C MODE compile SOURCE_VAR src)
  set(je_msvc ${msvc})
endif()
if(NOT je_gcc AND NOT je_msvc)
  message(FATAL_ERROR "jemalloc CMake port: the GCC and MSVC compiler branches "
          "of configure.ac are ported; '${CMAKE_C_COMPILER_ID}' (Cray) is not.")
endif()

if(je_gcc)
  je_cflags_add(-std=gnu11)
  if(je_cflags_added STREQUAL "-std=gnu11")
    je_ac_define(JEMALLOC_HAS_RESTRICT " ")
    set(je_c_std gnu11)
  else()
    je_cflags_add(-std=gnu99)
    if(je_cflags_added STREQUAL "-std=gnu99")
      je_ac_define(JEMALLOC_HAS_RESTRICT " ")
      set(je_c_std gnu99)
    endif()
  endif()
  foreach(flag -Werror=unknown-warning-option -Wall -Wextra -Wshorten-64-to-32
               -Wsign-compare -Wundef -Wno-format-zero-length -Wpointer-arith
               -Wno-missing-braces -Wno-missing-field-initializers
               -Wno-missing-attributes -pipe -g3)
    # configure.ac adds -g instead of -g3 on *-ibm-aix* (IBM APAR IJ51412);
    # AIX is not among the ported hosts (see the host case below).
    je_cflags_add(${flag})
  endforeach()
else()
  # CC="$CC -nologo": CMake's MSVC rules pass -nologo already.
  foreach(flag -Zi -MT -W3 -FS)
    je_cflags_add(${flag})
  endforeach()
  list(APPEND JE_CPPFLAGS -I${je_src}/include/msvc_compat)
endif()

# --disable-cxx
set(je_enable_cxx 0)
set(je_enable_cxx_exceptions 0)
if(JEMALLOC_CXX AND CMAKE_CXX_COMPILER)
  set(je_enable_cxx 1)
  # AX_CXX_COMPILE_STDCXX([17], [noext], [optional]), then 14: the switch is
  # carried by the targets' CXX_STANDARD / CXX_EXTENSIONS OFF.
  je_program(src "" "    return 0;")
  string(REPLACE "int\nmain (void)" "#if __cplusplus < 201703L\n#error not C++17\n#endif\nint\nmain (void)" src17 "${src}")
  je_probe(cxx17 LANG CXX MODE compile SOURCE_VAR src17 FLAGS -std=c++17)
  if(cxx17)
    set(je_cxx_std 17)
  else()
    string(REPLACE "int\nmain (void)" "#if __cplusplus < 201402L\n#error not C++14\n#endif\nint\nmain (void)" src14 "${src}")
    je_probe(cxx14 LANG CXX MODE compile SOURCE_VAR src14 FLAGS -std=c++14)
    if(cxx14)
      set(je_cxx_std 14)
    endif()
  endif()
  if(DEFINED je_cxx_std)
    list(APPEND JE_CXXFLAGS -std=c++${je_cxx_std})
    foreach(flag -Wall -Wextra -Wno-missing-braces -Wno-missing-field-initializers -g3)
      je_cxxflags_add(${flag})
    endforeach()
    # libstdc++ probe (with_cxx_stdlib unset): keep -lstdc++ if it links.
    set(saved ${JE_LIBS})
    list(APPEND JE_LIBS stdc++)
    je_compilable(libstdcxx "\n#include <stdlib.h>\n"
      "\tint *arr = (int *)malloc(sizeof(int) * 42);\n\tif (arr == NULL)\n\t\treturn 1;\n")
    if(NOT libstdcxx)
      set(JE_LIBS ${saved})
    endif()
  else()
    set(je_enable_cxx 0)
  endif()
endif()
if(je_enable_cxx)
  je_ac_define(JEMALLOC_ENABLE_CXX " ")
  set(src "\n#include <new>\n\nint\nmain (void)\n{\n\n\ttry {\n\t\tthrow std::bad_alloc();\n\t} catch (const std::bad_alloc &) {\n\t}\n\n  ;\n  return 0;\n}\n")
  je_probe(cxx_exceptions LANG CXX MODE link SOURCE_VAR src)
  if(cxx_exceptions)
    je_ac_define(JEMALLOC_HAVE_CXX_EXCEPTIONS " ")
    set(je_enable_cxx_exceptions 1)
  endif()
endif()
set(je_enable_cxx_infallible_new 0)
if(JEMALLOC_CXX_INFALLIBLE_NEW AND je_enable_cxx)
  set(je_enable_cxx_infallible_new 1)
  je_ac_define(JEMALLOC_INFALLIBLE_NEW 1)
endif()

# AC_C_BIGENDIAN
if(CMAKE_C_BYTE_ORDER STREQUAL "BIG_ENDIAN")
  je_ac_define(JEMALLOC_BIG_ENDIAN " ")
endif()

if(je_msvc)
  je_check_header(have_inttypes_h inttypes.h)
  if(NOT have_inttypes_h)
    list(APPEND JE_CPPFLAGS -I${je_src}/include/msvc_compat/C99)
  endif()
endif()

# AC_CHECK_SIZEOF
include(CheckTypeSize)
foreach(pair "void *:PTR" "int:INT" "long:LONG" "long long:LONG_LONG" "intmax_t:INTMAX_T")
  string(REPLACE ":" ";" pair "${pair}")
  list(GET pair 0 type)
  list(GET pair 1 tag)
  check_type_size("${type}" JE_SIZEOF_${tag} LANGUAGE C)
  set(size ${JE_SIZEOF_${tag}})
  if(size EQUAL 16)
    set(lg 4)
  elseif(size EQUAL 8)
    set(lg 3)
  elseif(size EQUAL 4)
    set(lg 2)
  else()
    message(FATAL_ERROR "Unsupported ${type} size: ${size}")
  endif()
  if(tag STREQUAL "PTR" AND lg EQUAL 4)
    message(FATAL_ERROR "Unsupported pointer size: ${size}")
  endif()
  set(LG_SIZEOF_${tag} ${lg})
  if(tag STREQUAL "PTR" AND je_msvc)
    je_ac_define(LG_SIZEOF_PTR LG_SIZEOF_PTR_WIN)
  else()
    je_ac_define(LG_SIZEOF_${tag} ${lg})
  endif()
endforeach()

# AC_CANONICAL_HOST: host_cpu.
string(TOLOWER "${CMAKE_SYSTEM_PROCESSOR}" je_host_cpu)
if(je_host_cpu MATCHES "^(amd64|x64)$")
  set(je_host_cpu x86_64)
elseif(je_host_cpu MATCHES "^(arm64)$")
  set(je_host_cpu aarch64)
elseif(je_host_cpu MATCHES "^i[3-6]86$")
  set(je_host_cpu i686)
endif()

# CPU-specific settings.
set(CPU_SPINWAIT "")
if(je_host_cpu MATCHES "^(i686|x86_64)$")
  set(HAVE_CPU_SPINWAIT 1)
  if(je_msvc)
    je_compilable(pause_msvc "" "_mm_pause(); return 0;")
    if(pause_msvc)
      set(CPU_SPINWAIT "_mm_pause()")
    endif()
  else()
    je_compilable(pause "" "__asm__ volatile(\"pause\"); return 0;")
    if(pause)
      set(CPU_SPINWAIT "__asm__ volatile(\"pause\")")
    endif()
  endif()
elseif(je_host_cpu MATCHES "^(aarch64|arm.*)$")
  set(HAVE_CPU_SPINWAIT 1)
  je_compilable(isb "" "__asm__ volatile(\"isb\"); return 0;")
  if(isb)
    set(CPU_SPINWAIT "__asm__ volatile(\"isb\")")
  endif()
  # sb is cheaper still; used at run time on CPUs that implement it.
  if(je_host_cpu STREQUAL "aarch64")
    je_compilable(hwcap_sb "\n#include <sys/auxv.h>\n"
      "\n\treturn (getauxval(AT_HWCAP) & HWCAP_SB) != 0;\n")
    if(hwcap_sb)
      je_ac_define(JEMALLOC_HAVE_HWCAP_SB " ")
    endif()
  endif()
else()
  set(HAVE_CPU_SPINWAIT 0)
endif()
je_ac_define(HAVE_CPU_SPINWAIT ${HAVE_CPU_SPINWAIT})
je_ac_define(CPU_SPINWAIT "${CPU_SPINWAIT}")

# --with-lg-vaddr
set(LG_VADDR "${JEMALLOC_LG_VADDR}")
if(LG_VADDR STREQUAL "detect")
  if(je_host_cpu STREQUAL "aarch64")
    if(LG_SIZEOF_PTR EQUAL 2)
      set(LG_VADDR 32)
    else()
      set(LG_VADDR 48)
    endif()
  elseif(je_host_cpu STREQUAL "x86_64")
    if(CMAKE_CROSSCOMPILING)
      set(LG_VADDR 57)
    else()
      je_program(src "
#include <stdio.h>
#ifdef _WIN32
#include <limits.h>
#include <intrin.h>
typedef unsigned __int32 uint32_t;
#else
#include <stdint.h>
#endif
" "
	uint32_t r[4];
	uint32_t eax_in = 0x80000008U;
#ifdef _WIN32
	__cpuid((int *)r, (int)eax_in);
#else
	asm volatile (\"cpuid\"
	    : \"=a\" (r[0]), \"=b\" (r[1]), \"=c\" (r[2]), \"=d\" (r[3])
	    : \"a\" (eax_in), \"c\" (0)
	);
#endif
	uint32_t eax_out = r[0];
	uint32_t vaddr = ((eax_out & 0x0000ff00U) >> 8);
	FILE *f = fopen(\"conftest.out\", \"w\");
	if (f == NULL) {
		return 1;
	}
	if (vaddr > (sizeof(void *) << 3)) {
		vaddr = sizeof(void *) << 3;
	}
	fprintf(f, \"%u\", vaddr);
	fclose(f);
	return 0;
")
      je_probe(lg_vaddr LANG C MODE run SOURCE_VAR src OUTPUT out)
      if(NOT lg_vaddr)
        message(FATAL_ERROR "cannot determine number of significant virtual address bits")
      endif()
      set(LG_VADDR "${out}")
    endif()
  else()
    if(LG_SIZEOF_PTR EQUAL 3)
      set(LG_VADDR 64)
    elseif(LG_SIZEOF_PTR EQUAL 2)
      set(LG_VADDR 32)
    else()
      message(FATAL_ERROR "Unsupported lg(pointer size): ${LG_SIZEOF_PTR}")
    endif()
  endif()
endif()
je_ac_define(LG_VADDR ${LG_VADDR})

# rdtscp / asm volatile run probes (cross-compiling: "no").
function(je_run_or_no var hcode mcode)
  if(CMAKE_CROSSCOMPILING)
    set(${var} 0 PARENT_SCOPE)
  else()
    je_program(src "${hcode}" "${mcode}")
    je_probe(${var} LANG C MODE run SOURCE_VAR src)
    set(${var} ${${var}} PARENT_SCOPE)
  endif()
endfunction()
if(je_host_cpu STREQUAL "x86_64")
  je_run_or_no(rdtscp "\n#include <stdint.h>\n"
    "      unsigned int dx;\n      asm volatile(\"rdtscp\" : \"=d\"(dx) ::);\n      return 0;\n")
  if(rdtscp)
    je_ac_define(JEMALLOC_HAVE_RDTSCP " ")
  endif()
endif()
je_run_or_no(asm_volatile "\n"
  "      void* ptr;\n      asm volatile(\"\" : \"+r\"(ptr));\n      return 0;\n")
if(asm_volatile)
  je_ac_define(JEMALLOC_HAVE_ASM_VOLATILE " ")
endif()
# __int128: a link test (AC_LINK_IFELSE), so it is detected when cross-compiling.
je_program(src "\n" "      __int128 temp = 0;\n      return temp;\n")
je_probe(int128 LANG C MODE link SOURCE_VAR src)
if(int128)
  je_ac_define(JEMALLOC_HAVE_INT128 " ")
endif()

# ============================================================================
# Platform-specific settings (case "${host}").
set(je_default_retain 0)
set(je_zero_realloc_default_free 0)
set(je_maps_coalesce 1)
set(je_sym_prefix "")
set(je_glibc 0)
set(je_force_tls "")
set(je_force_lazy_lock 0)
set(je_sbrk_deprecated 0)
if(CMAKE_SYSTEM_NAME STREQUAL "Linux" OR CMAKE_SYSTEM_NAME STREQUAL "Android")
  # The linux-gnu / linux-musl / linux-android triplets of config.guess.
  if(ANDROID OR CMAKE_SYSTEM_NAME STREQUAL "Android")
    set(je_host_libc android)
  else()
    je_program(src "#include <features.h>\n#ifndef __GLIBC__\n#error not glibc\n#endif" "")
    je_probe(libc_is_glibc LANG C MODE compile SOURCE_VAR src)
    if(libc_is_glibc)
      set(je_host_libc gnu)
    else()
      set(je_host_libc musl)
    endif()
  endif()
  list(APPEND JE_CPPFLAGS -D_GNU_SOURCE)
  set(je_abi elf)
  je_ac_define(JEMALLOC_PURGE_MADVISE_DONTNEED_ZEROS " ")
  je_ac_define(JEMALLOC_HAS_ALLOCA_H " ")
  je_ac_define(JEMALLOC_THREADED_INIT " ")
  if(je_host_libc STREQUAL "android")
    set(je_glibc 0)
    je_ac_define(JEMALLOC_C11_ATOMICS " ")
    set(je_force_tls 0)
  elseif(je_host_libc STREQUAL "gnu")
    set(je_glibc 1)
    je_ac_define(JEMALLOC_USE_CXX_THROW " ")
  endif()
  if(LG_SIZEOF_PTR EQUAL 3)
    set(je_default_retain 1)
  endif()
  set(je_zero_realloc_default_free 1)
elseif(CMAKE_SYSTEM_NAME STREQUAL "FreeBSD")
  list(APPEND JE_CPPFLAGS -D_BSD_SOURCE)
  set(je_abi elf)
  set(je_force_lazy_lock 1)
elseif(CMAKE_SYSTEM_NAME MATCHES "^(Windows|CYGWIN|MSYS)$")
  # *-*-mingw* | *-*-cygwin*
  set(je_abi pecoff)
  set(je_force_tls 0)
  set(je_maps_coalesce 0)
  if(je_msvc)
    set(je_dllexport 1)
  endif()
else()
  message(FATAL_ERROR "jemalloc CMake port: the Linux, FreeBSD and mingw/cygwin "
          "branches of configure.ac's host case are ported; '${CMAKE_SYSTEM_NAME}' is not.")
endif()

# malloc_usable_size() const argument
set(JEMALLOC_USABLE_SIZE_CONST const)
je_check_header(have_malloc_h malloc.h)
if(have_malloc_h)
  je_ac_define(HAVE_MALLOC_H 1)
  je_program(src "#include <malloc.h>\n     #include <stddef.h>\n    size_t malloc_usable_size(const void *ptr);\n    " "")
  je_probe(usable_size_const LANG C MODE compile SOURCE_VAR src)
  if(NOT usable_size_const)
    set(JEMALLOC_USABLE_SIZE_CONST "")
  endif()
endif()
je_ac_define(JEMALLOC_USABLE_SIZE_CONST "${JEMALLOC_USABLE_SIZE_CONST}")

# Determine whether libm must be linked to use log(3); MSVC always has log().
if(je_msvc)
  set(JE_LM "")
else()
  je_search_libs(search_log log m)
  if(search_log_lib STREQUAL "")
    message(FATAL_ERROR "Missing math functions")
  elseif(search_log_lib STREQUAL "none required")
    set(JE_LM "")
  else()
    set(JE_LM ${search_log_lib})
    list(PREPEND JE_LIBS ${search_log_lib})
  endif()
endif()

# Attributes.
je_compilable(attribute "static __attribute__((unused)) void foo(void){}" "")
if(attribute)
  je_ac_define(JEMALLOC_HAVE_ATTR " ")
  if(je_gcc AND je_abi STREQUAL "elf")
    je_cflags_add(-fvisibility=hidden)
    je_cxxflags_add(-fvisibility=hidden)
  endif()
endif()

# Probes run with -Werror added temporarily, as JE_CFLAGS_SAVE /
# JE_CFLAGS_RESTORE do.  (configure.ac adds -herror_on_warning as well, for the
# Cray compiler only, which is not ported.)
macro(je_werror_begin)
  set(_je_saved_cflags ${JE_CFLAGS})
  je_cflags_add(-Werror)
endmacro()
macro(je_werror_end)
  set(JE_CFLAGS ${_je_saved_cflags})
endmacro()

je_werror_begin()
je_compilable(tls_model "" "static __thread int\n               __attribute__((tls_model(\"initial-exec\"), unused)) foo;\n               foo = 0;")
je_werror_end()

je_werror_begin()
je_compilable(alloc_size "#include <stdlib.h>" "void *foo(size_t size) __attribute__((alloc_size(1)));")
je_werror_end()
if(alloc_size)
  je_ac_define(JEMALLOC_HAVE_ATTR_ALLOC_SIZE " ")
endif()

je_werror_begin()
je_compilable(format_gnu_printf "#include <stdlib.h>" "void *foo(const char *format, ...) __attribute__((format(gnu_printf, 1, 2)));")
je_werror_end()
if(format_gnu_printf)
  je_ac_define(JEMALLOC_HAVE_ATTR_FORMAT_GNU_PRINTF " ")
endif()

je_werror_begin()
je_compilable(format_printf "#include <stdlib.h>" "void *foo(const char *format, ...) __attribute__((format(printf, 1, 2)));")
je_werror_end()
if(format_printf)
  je_ac_define(JEMALLOC_HAVE_ATTR_FORMAT_PRINTF " ")
endif()

je_werror_begin()
je_compilable(format_arg "#include <stdlib.h>" "const char * __attribute__((__format_arg__(1))) foo(const char *format);")
je_werror_end()
if(format_arg)
  je_ac_define(JEMALLOC_HAVE_ATTR_FORMAT_ARG " ")
endif()

set(_je_saved_cflags ${JE_CFLAGS})
je_cflags_add(-Wimplicit-fallthrough)
je_compilable(fallthrough "#if !__has_attribute(fallthrough)\n               #error \"foo\"\n               #endif"
  "int x = 0;\n               switch (x) {\n               case 0: __attribute__((__fallthrough__));\n               case 1: return 1;\n               }")
set(JE_CFLAGS ${_je_saved_cflags})
if(fallthrough)
  je_ac_define(JEMALLOC_HAVE_ATTR_FALLTHROUGH " ")
  je_cflags_add(-Wimplicit-fallthrough)
  je_cxxflags_add(-Wimplicit-fallthrough)
endif()

je_werror_begin()
je_compilable(cold "" "__attribute__((__cold__)) void foo();")
je_werror_end()
if(cold)
  je_ac_define(JEMALLOC_HAVE_ATTR_COLD " ")
endif()

set(_je_saved_cflags ${JE_CFLAGS})
je_cflags_add(-Wdeprecated-declarations)
je_compilable(deprecated "#if !__has_attribute(deprecated)
               #error \"deprecated attribute not supported\"
               #endif
               struct has_deprecated_field {
                   int good;
                   int __attribute__((deprecated(\"Do not use\"))) bad;
               };
              " "struct has_deprecated_field instance;
               instance.good = 0;
               instance.bad = 1;
              ")
set(JE_CFLAGS ${_je_saved_cflags})
if(deprecated)
  je_ac_define(JEMALLOC_HAVE_ATTR_DEPRECATED " ")
  je_cflags_add(-Wdeprecated-declarations)
  je_cxxflags_add(-Wdeprecated-declarations)
endif()

je_compilable(vm_make_tag "#include <sys/mman.h>\n\t       #include <mach/vm_statistics.h>"
  "void *p;\n\t       p = mmap(0, 16, PROT_READ, MAP_ANON|MAP_PRIVATE, VM_MAKE_TAG(1), 0);\n\t       munmap(p, 16);")
if(vm_make_tag)
  je_ac_define(JEMALLOC_HAVE_VM_MAKE_TAG " ")
endif()

# ucontext fibers (gates the tcache_fiber_migration test).
je_compilable(ucontext "\n#include <ucontext.h>\n"
  "\n\tucontext_t uc, ret;\n\tgetcontext(&uc);\n\tmakecontext(&uc, (void (*)(void))0, 0);\n\tswapcontext(&ret, &uc);\n")
set(je_have_ucontext ${ucontext})

# ============================================================================
# Public API names.
set(je_mangling_map "${JEMALLOC_MANGLING}")
if(JEMALLOC_PREFIX STREQUAL "")
  je_ac_define(JEMALLOC_IS_MALLOC " ")
  set(JEMALLOC_CPREFIX "")
else()
  string(TOUPPER "${JEMALLOC_PREFIX}" JEMALLOC_CPREFIX)
  je_ac_define(JEMALLOC_PREFIX "\"${JEMALLOC_PREFIX}\"")
  je_ac_define(JEMALLOC_CPREFIX "\"${JEMALLOC_CPREFIX}\"")
endif()
if(NOT JEMALLOC_EXPORT)
  je_ac_define(JEMALLOC_EXPORT " ")
endif()

set(je_public_syms aligned_alloc calloc dallocx free free_sized free_aligned_sized
    mallctl mallctlbymib mallctlnametomib malloc malloc_conf
    malloc_conf_2_conf_harder malloc_message malloc_stats_print
    malloc_usable_size mallocx smallocx_${jemalloc_version_gid} nallocx
    posix_memalign rallocx realloc sallocx sdallocx xallocx)
foreach(pair "memalign:JEMALLOC_OVERRIDE_MEMALIGN" "valloc:JEMALLOC_OVERRIDE_VALLOC"
             "pvalloc:JEMALLOC_OVERRIDE_PVALLOC" "malloc_size:JEMALLOC_HAVE_MALLOC_SIZE")
  string(REPLACE ":" ";" pair "${pair}")
  list(GET pair 0 func)
  list(GET pair 1 def)
  je_check_func(func_${func} ${func})
  if(func_${func})
    je_ac_define(${def} " ")
    list(APPEND je_public_syms ${func})
  endif()
endforeach()

set(je_wrap_syms "")
if(JEMALLOC_PREFIX STREQUAL "")
  foreach(func __libc_calloc __libc_free __libc_free_sized __libc_free_aligned_sized
               __libc_malloc __libc_memalign __libc_realloc __libc_valloc
               __libc_pvalloc __posix_memalign)
    je_check_func(func_${func} ${func})
    if(func_${func})
      string(TOUPPER "${func}" up)
      je_ac_define(JEMALLOC_OVERRIDE_${up} " ")
      list(APPEND je_wrap_syms ${func})
    endif()
  endforeach()
endif()

if(je_abi STREQUAL "pecoff")
  list(APPEND je_wrap_syms tls_callback)
endif()

set(JEMALLOC_PRIVATE_NAMESPACE "${JEMALLOC_PRIVATE_NAMESPACE_PREFIX}je_")
je_ac_define(JEMALLOC_PRIVATE_NAMESPACE ${JEMALLOC_PRIVATE_NAMESPACE})
set(private_namespace "${JEMALLOC_PRIVATE_NAMESPACE}")
set(install_suffix "${JEMALLOC_INSTALL_SUFFIX}")
je_ac_define(JEMALLOC_CONFIG_MALLOC_CONF "\"${JEMALLOC_MALLOC_CONF}\"")
set(je_ "je_")

# ============================================================================
# Build options.
if(JEMALLOC_DEBUG)
  je_ac_define(JEMALLOC_DEBUG " ")
elseif(je_gcc)
  je_cflags_add(-O3)
  je_cxxflags_add(-O3)
  je_cflags_add(-funroll-loops)
else()
  je_cflags_add(-O2)
  je_cxxflags_add(-O2)
endif()
if(JEMALLOC_STATS)
  je_ac_define(JEMALLOC_STATS " ")
endif()
if(JEMALLOC_USER_CONFIG)
  je_ac_define(JEMALLOC_CONFIG_ENV " ")
  je_ac_define(JEMALLOC_CONFIG_FILE " ")
endif()
if(JEMALLOC_EXPERIMENTAL_SMALLOCX)
  je_ac_define(JEMALLOC_EXPERIMENTAL_SMALLOCX_API " ")
endif()
if(JEMALLOC_EXPERIMENTAL_FIBER_SAFE_TLS)
  je_ac_define(JEMALLOC_EXPERIMENTAL_FIBER_SAFE_TLS " ")
endif()

# --enable-prof and the backtrace method.
set(je_enable_prof ${JEMALLOC_PROF})
set(je_backtrace_method "N/A")
if(je_enable_prof)
  set(je_backtrace_method "")
  if(JEMALLOC_PROF_LIBUNWIND)
    je_check_header(have_libunwind_h libunwind.h)
    je_check_lib(have_libunwind unwind unw_backtrace)
    if(have_libunwind_h AND have_libunwind)
      list(APPEND JE_LIBS unwind)
      set(je_backtrace_method libunwind)
      je_ac_define(JEMALLOC_PROF_LIBUNWIND " ")
    endif()
  endif()
  if(je_backtrace_method STREQUAL "" AND JEMALLOC_PROF_LIBGCC)
    je_check_header(have_unwind_h unwind.h)
    je_check_lib(have_libgcc gcc _Unwind_Backtrace)
    if(have_unwind_h AND have_libgcc)
      list(APPEND JE_LIBS gcc)
      set(je_backtrace_method libgcc)
      je_ac_define(JEMALLOC_PROF_LIBGCC " ")
    endif()
  endif()
  if(je_backtrace_method STREQUAL "" AND JEMALLOC_PROF_GCC)
    je_cflags_add(-fno-omit-frame-pointer)
    set(je_backtrace_method "gcc intrinsics")
    je_ac_define(JEMALLOC_PROF_GCC " ")
  endif()
  if(je_backtrace_method STREQUAL "")
    set(je_backtrace_method "none (disabling profiling)")
    set(je_enable_prof 0)
  endif()
endif()
if(je_enable_prof)
  list(APPEND JE_LIBS ${JE_LM})
  je_ac_define(JEMALLOC_PROF " ")
  set(je_enable_prof 1)
else()
  set(je_enable_prof 0)
endif()

if(je_maps_coalesce)
  je_ac_define(JEMALLOC_MAPS_COALESCE " ")
endif()
if(je_default_retain)
  je_ac_define(JEMALLOC_RETAIN " ")
endif()
if(je_zero_realloc_default_free)
  je_ac_define(JEMALLOC_ZERO_REALLOC_DEFAULT_FREE " ")
endif()

# --disable-dss
je_check_func(func_sbrk sbrk)
set(je_have_dss 1)
if(func_sbrk)
  if(je_sbrk_deprecated)
    set(je_have_dss 0)
  endif()
else()
  set(je_have_dss 0)
endif()
if(je_have_dss AND JEMALLOC_DSS)
  je_ac_define(JEMALLOC_DSS " ")
endif()

if(JEMALLOC_FILL)
  je_ac_define(JEMALLOC_FILL " ")
  set(je_enable_fill 1)
else()
  set(je_enable_fill 0)
endif()

# --enable-utrace
set(je_enable_utrace ${JEMALLOC_UTRACE})
set(utrace_h "\n#include <sys/types.h>\n#include <sys/param.h>\n#include <sys/time.h>\n#include <sys/uio.h>\n#include <sys/ktrace.h>\n")
je_compilable(utrace "${utrace_h}" "\n\tutrace((void *)0, 0);\n")
if(NOT utrace)
  je_compilable(utrace_label "${utrace_h}" "\n\t  utrace((void *)0, (void *)0, 0);\n  ")
  if(NOT utrace_label)
    set(je_enable_utrace 0)
  endif()
  if(je_enable_utrace)
    je_ac_define(JEMALLOC_UTRACE_LABEL " ")
  endif()
else()
  if(je_enable_utrace)
    je_ac_define(JEMALLOC_UTRACE " ")
  endif()
endif()

# --enable-experimental-sdt
if(JEMALLOC_EXPERIMENTAL_SDT)
  je_compilable(stap_sdt "\n#include <sys/sdt.h>\n\t" "\nvoid foo(int i, void *p) { STAP_PROBE2(jemalloc, test, i, p); }\n  \t")
  if(stap_sdt)
    je_ac_define(JEMALLOC_EXPERIMENTAL_USDT_STAP " ")
  elseif(je_abi STREQUAL "elf" AND CMAKE_SYSTEM_NAME MATCHES "Linux|Android"
         AND je_host_cpu MATCHES "^(x86_64|aarch64|arm.*)$")
    je_ac_define(JEMALLOC_EXPERIMENTAL_USDT_CUSTOM " ")
  else()
    message(FATAL_ERROR "Unsupported sdt on this platform")
  endif()
endif()

foreach(pair "JEMALLOC_XMALLOC:JEMALLOC_XMALLOC"
             "JEMALLOC_CACHE_OBLIVIOUS:JEMALLOC_CACHE_OBLIVIOUS"
             "JEMALLOC_LOG:JEMALLOC_LOG"
             "JEMALLOC_READLINKAT:JEMALLOC_READLINKAT"
             "JEMALLOC_FORCE_GETENV:JEMALLOC_FORCE_GETENV"
             "JEMALLOC_OPT_SAFETY_CHECKS:JEMALLOC_OPT_SAFETY_CHECKS"
             "JEMALLOC_OPT_SIZE_CHECKS:JEMALLOC_OPT_SIZE_CHECKS"
             "JEMALLOC_UAF_DETECTION:JEMALLOC_UAF_DETECTION")
  string(REPLACE ":" ";" pair "${pair}")
  list(GET pair 0 opt)
  list(GET pair 1 def)
  if(${opt})
    je_ac_define(${def} " ")
  endif()
endforeach()

# --enable-dynamic-page-size, --with-min-lg-page, --with-max-lg-page
if(JEMALLOC_DYNAMIC_PAGE_SIZE)
  je_ac_define(DYNAMIC_PAGE_SIZE " ")
endif()
foreach(pair "MIN_LG_PAGE:min-lg-page:12" "MAX_LG_PAGE:max-lg-page:16")
  string(REPLACE ":" ";" pair "${pair}")
  list(GET pair 0 var)
  list(GET pair 1 switch)
  list(GET pair 2 default)
  if(JEMALLOC_${var} STREQUAL "")
    set(${var} ${default})
  else()
    if(NOT JEMALLOC_DYNAMIC_PAGE_SIZE)
      message(FATAL_ERROR "JEMALLOC_${var} (--with-${switch}) should only be used with "
              "JEMALLOC_DYNAMIC_PAGE_SIZE (--enable-dynamic-page-size)")
    endif()
    set(${var} "${JEMALLOC_${var}}")
  endif()
  if(NOT ${var} MATCHES "^1[2-6]$")
    message(FATAL_ERROR "bad value ${${var}} for JEMALLOC_${var} (--with-${switch}); "
            "must be 12, 13, 14, 15, or 16")
  endif()
  je_ac_define(${var} ${${var}})
endforeach()
if(MIN_LG_PAGE GREATER MAX_LG_PAGE)
  message(FATAL_ERROR "MIN_LG_PAGE (${MIN_LG_PAGE}) must not be greater than MAX_LG_PAGE (${MAX_LG_PAGE})")
endif()

je_compilable(gcc_builtin_unreachable "\nvoid foo (void) {\n  __builtin_unreachable();\n}\n" "\n\t{\n\t\tfoo();\n\t}\n")
if(gcc_builtin_unreachable)
  je_ac_define(JEMALLOC_INTERNAL_UNREACHABLE __builtin_unreachable)
else()
  je_ac_define(JEMALLOC_INTERNAL_UNREACHABLE abort)
endif()

set(ffs_h "\n#include <stdio.h>\n#include <strings.h>\n#include <string.h>\n")
je_compilable(gcc_builtin_ffsl "${ffs_h}" "\n\t{\n\t\tint rv = __builtin_ffsl(0x08);\n\t\tprintf(\"%d\\n\", rv);\n\t}\n")
if(gcc_builtin_ffsl)
  je_ac_define(JEMALLOC_INTERNAL_FFSLL __builtin_ffsll)
  je_ac_define(JEMALLOC_INTERNAL_FFSL __builtin_ffsl)
  je_ac_define(JEMALLOC_INTERNAL_FFS __builtin_ffs)
else()
  je_compilable(function_ffsl "  ${ffs_h}  " "\n\t{\n\t\tint rv = ffsl(0x08);\n\t\tprintf(\"%d\\n\", rv);\n\t}\n  ")
  if(function_ffsl)
    je_ac_define(JEMALLOC_INTERNAL_FFSLL ffsll)
    je_ac_define(JEMALLOC_INTERNAL_FFSL ffsl)
    je_ac_define(JEMALLOC_INTERNAL_FFS ffs)
  else()
    message(FATAL_ERROR "Cannot build without ffsl(3) or __builtin_ffsl()")
  endif()
endif()

je_compilable(gcc_builtin_popcountl "${ffs_h}" "\n\t{\n\t\tint rv = __builtin_popcountl(0x08);\n\t\tprintf(\"%d\\n\", rv);\n\t}\n")
if(gcc_builtin_popcountl)
  je_ac_define(JEMALLOC_INTERNAL_POPCOUNT __builtin_popcount)
  je_ac_define(JEMALLOC_INTERNAL_POPCOUNTL __builtin_popcountl)
  je_ac_define(JEMALLOC_INTERNAL_POPCOUNTLL __builtin_popcountll)
endif()

if(NOT JEMALLOC_LG_QUANTUM STREQUAL "")
  je_ac_define(LG_QUANTUM ${JEMALLOC_LG_QUANTUM})
endif()
if(NOT JEMALLOC_LG_SLAB_MAXREGS STREQUAL "")
  je_ac_define(CONFIG_LG_SLAB_MAXREGS ${JEMALLOC_LG_SLAB_MAXREGS})
endif()

# --with-lg-page (a value other than "detect" stands for the switch given)
set(LG_PAGE "${JEMALLOC_LG_PAGE}")
if(NOT LG_PAGE STREQUAL "detect" AND JEMALLOC_DYNAMIC_PAGE_SIZE)
  message(FATAL_ERROR "JEMALLOC_LG_PAGE (--with-lg-page) should not be used with "
          "JEMALLOC_DYNAMIC_PAGE_SIZE (--enable-dynamic-page-size)")
endif()
if(LG_PAGE STREQUAL "detect" AND je_host_cpu STREQUAL "aarch64"
   AND CMAKE_SYSTEM_NAME STREQUAL "Linux" AND NOT je_host_libc STREQUAL "android")
  # aarch64-unknown-linux-*: configure's fixed default.
  set(LG_PAGE 16)
endif()
if(LG_PAGE STREQUAL "detect")
  if(CMAKE_CROSSCOMPILING)
    set(LG_PAGE 12)
  else()
    je_program(src "
#include <strings.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <unistd.h>
#endif
#include <stdio.h>
" "
    int result;
    FILE *f;

#ifdef _WIN32
    SYSTEM_INFO si;
    GetSystemInfo(&si);
    result = si.dwPageSize;
#else
    result = sysconf(_SC_PAGESIZE);
#endif
    if (result == -1) {
	return 1;
    }
    result = JEMALLOC_INTERNAL_FFSL(result) - 1;

    f = fopen(\"conftest.out\", \"w\");
    if (f == NULL) {
	return 1;
    }
    fprintf(f, \"%d\", result);
    fclose(f);

    return 0;
")
    je_probe(lg_page LANG C MODE run SOURCE_VAR src OUTPUT out)
    if(NOT lg_page)
      message(FATAL_ERROR "cannot determine value for LG_PAGE")
    endif()
    set(LG_PAGE "${out}")
  endif()
endif()
je_ac_define(LG_PAGE ${LG_PAGE})
if(LG_PAGE LESS 8)
  message(FATAL_ERROR "LG_PAGE must be at least 8 (PAGE >= 256)")
endif()

# --with-lg-hugepage: /proc/meminfo "Hugepagesize:", else 21.
set(LG_HUGEPAGE "${JEMALLOC_LG_HUGEPAGE}")
if(LG_HUGEPAGE STREQUAL "")
  if(NOT CMAKE_CROSSCOMPILING AND EXISTS "/proc/meminfo")
    file(STRINGS "/proc/meminfo" hp REGEX "^Hugepagesize:[ \t]+[0-9]+ kB$")
    if(hp MATCHES "([0-9]+) kB")
      set(hpsk ${CMAKE_MATCH_1})
      set(LG_HUGEPAGE 10)
      while(hpsk GREATER 1)
        math(EXPR hpsk "${hpsk} / 2")
        math(EXPR LG_HUGEPAGE "${LG_HUGEPAGE} + 1")
      endwhile()
    endif()
  endif()
  if(LG_HUGEPAGE STREQUAL "")
    set(LG_HUGEPAGE 21)
  endif()
endif()
if(NOT LG_HUGEPAGE GREATER LG_PAGE)
  message(FATAL_ERROR "Huge page size (2^${LG_HUGEPAGE}) must be greater than page size (2^${LG_PAGE})")
endif()
# With a dynamic page size the runtime page size can grow to 2^MAX_LG_PAGE,
# so that, rather than LG_PAGE, is what has to fit inside a huge page.
if(JEMALLOC_DYNAMIC_PAGE_SIZE AND NOT LG_HUGEPAGE GREATER MAX_LG_PAGE)
  message(FATAL_ERROR "Huge page size (2^${LG_HUGEPAGE}) must be at least max page size (2^${MAX_LG_PAGE})")
endif()
je_ac_define(LG_HUGEPAGE ${LG_HUGEPAGE})

# ============================================================================
# pthreads.
set(je_have_pthread 0)
set(je_have_dlsym 0)
if(NOT je_abi STREQUAL "pecoff")
je_ac_define(JEMALLOC_HAVE_PTHREAD " ")
je_check_header(have_pthread_h pthread.h)
if(NOT have_pthread_h)
  message(FATAL_ERROR "pthread.h is missing")
endif()
je_ac_define(HAVE_PTHREAD_H 1)
je_check_lib(lib_pthread pthread pthread_create)
if(lib_pthread)
  list(APPEND JE_LIBS -pthread)
else()
  je_search_libs(search_pthread pthread_create)
  if(search_pthread_lib STREQUAL "")
    message(FATAL_ERROR "libpthread is missing")
  endif()
endif()
list(APPEND je_wrap_syms pthread_create)
set(je_have_pthread 1)

if(JEMALLOC_LIBDL)
  set(je_have_dlsym 1)
  je_check_header(have_dlfcn_h dlfcn.h)
  if(have_dlfcn_h)
    je_ac_define(HAVE_DLFCN_H 1)
    je_check_func(func_dlsym dlsym)
    if(NOT func_dlsym)
      je_check_lib(lib_dl dl dlsym)
      if(lib_dl)
        list(APPEND JE_LIBS dl)
      else()
        set(je_have_dlsym 0)
      endif()
    endif()
  else()
    set(je_have_dlsym 0)
  endif()
  if(je_have_dlsym)
    je_ac_define(JEMALLOC_HAVE_DLSYM " ")
  endif()
endif()

je_compilable(pthread_atfork "\n#include <pthread.h>\n" "\n  pthread_atfork((void *)0, (void *)0, (void *)0);\n")
if(pthread_atfork)
  je_ac_define(JEMALLOC_HAVE_PTHREAD_ATFORK " ")
endif()
je_compilable(pthread_setname_np "\n#include <pthread.h>\n" "\n  pthread_setname_np(pthread_self(), \"setname_test\");\n")
if(pthread_setname_np)
  je_ac_define(JEMALLOC_HAVE_PTHREAD_SETNAME_NP " ")
endif()
je_compilable(pthread_getname_np "\n#include <pthread.h>\n#include <stdlib.h>\n"
  "\n  {\n  \tchar *name = malloc(16);\n  \tpthread_getname_np(pthread_self(), name, 16);\n\tfree(name);\n  }\n")
if(pthread_getname_np)
  je_ac_define(JEMALLOC_HAVE_PTHREAD_GETNAME_NP " ")
endif()
je_compilable(pthread_set_name_np "\n#include <pthread.h>\n#include <pthread_np.h>\n" "\n  pthread_set_name_np(pthread_self(), \"set_name_test\");\n")
if(pthread_set_name_np)
  je_ac_define(JEMALLOC_HAVE_PTHREAD_SET_NAME_NP " ")
endif()
je_compilable(pthread_get_name_np "\n#include <pthread.h>\n#include <pthread_np.h>\n#include <stdlib.h>\n"
  "\n  {\n  \tchar *name = malloc(16);\n  \tpthread_get_name_np(pthread_self(), name, 16);\n\tfree(name);\n  }\n")
if(pthread_get_name_np)
  je_ac_define(JEMALLOC_HAVE_PTHREAD_GET_NAME_NP " ")
endif()
je_run_or_no(pthread_cond_timedwait_monotonic "
#include <pthread.h>
#include <time.h>
" "
  pthread_condattr_t attr;
  pthread_cond_t cond;
  struct timespec ts;
  int ret = pthread_condattr_init(&attr);
  if (ret != 0) {
    return 1;
  }
  ret = pthread_condattr_setclock(&attr, CLOCK_MONOTONIC);
  if (ret != 0) {
    pthread_condattr_destroy(&attr);
    return 1;
  }
  ret = pthread_cond_init(&cond, &attr);
  pthread_condattr_destroy(&attr);
  if (ret != 0) {
    return 1;
  }
  ret = clock_gettime(CLOCK_MONOTONIC, &ts);
  pthread_cond_destroy(&cond);
  return ret != 0;
")
if(pthread_cond_timedwait_monotonic)
  je_ac_define(JEMALLOC_HAVE_PTHREAD_COND_TIMEDWAIT_MONOTONIC " ")
endif()
endif()  # abi != pecoff

list(APPEND JE_CPPFLAGS -D_REENTRANT)

# clock_gettime: libc or librt.
je_search_libs(search_clock_gettime clock_gettime rt)
if(NOT search_clock_gettime_lib STREQUAL "none required" AND NOT search_clock_gettime_lib STREQUAL "")
  list(PREPEND JE_LIBS ${search_clock_gettime_lib})
endif()

je_compilable(clock_monotonic_coarse "\n#include <time.h>\n" "\n\tstruct timespec ts;\n\n\tclock_gettime(CLOCK_MONOTONIC_COARSE, &ts);\n")
if(clock_monotonic_coarse)
  je_ac_define(JEMALLOC_HAVE_CLOCK_MONOTONIC_COARSE " ")
endif()
je_compilable(clock_monotonic "\n#include <unistd.h>\n#include <time.h>\n"
  "\n\tstruct timespec ts;\n\n\tclock_gettime(CLOCK_MONOTONIC, &ts);\n#if !defined(_POSIX_MONOTONIC_CLOCK) || _POSIX_MONOTONIC_CLOCK < 0\n#  error _POSIX_MONOTONIC_CLOCK missing/invalid\n#endif\n")
if(clock_monotonic)
  je_ac_define(JEMALLOC_HAVE_CLOCK_MONOTONIC " ")
endif()
je_compilable(mach_absolute_time "\n#include <mach/mach_time.h>\n" "\n\tmach_absolute_time();\n")
if(mach_absolute_time)
  je_ac_define(JEMALLOC_HAVE_MACH_ABSOLUTE_TIME " ")
endif()
je_compilable(clock_realtime "\n#include <time.h>\n" "\n\tstruct timespec ts;\n\n\tclock_gettime(CLOCK_REALTIME, &ts);\n")
if(clock_realtime)
  je_ac_define(JEMALLOC_HAVE_CLOCK_REALTIME " ")
endif()
je_compilable(clock_gettime_nsec_np "\n#include <time.h>\n" "\n\tclock_gettime_nsec_np(CLOCK_UPTIME_RAW);\n")
if(clock_gettime_nsec_np)
  je_ac_define(JEMALLOC_HAVE_CLOCK_GETTIME_NSEC_NP " ")
endif()

if(JEMALLOC_SYSCALL)
  set(_je_saved_cflags ${JE_CFLAGS})
  je_cflags_add(-Werror)
  je_compilable(syscall "\n#include <sys/syscall.h>\n#include <unistd.h>\n" "\n\tsyscall(SYS_write, 2, \"hello\", 5);\n")
  set(JE_CFLAGS ${_je_saved_cflags})
  if(syscall)
    je_ac_define(JEMALLOC_USE_SYSCALL " ")
  endif()
endif()

foreach(pair "secure_getenv:JEMALLOC_HAVE_SECURE_GETENV"
             "sched_getcpu:JEMALLOC_HAVE_SCHED_GETCPU"
             "sched_setaffinity:JEMALLOC_HAVE_SCHED_SETAFFINITY"
             "pthread_setaffinity_np:JEMALLOC_HAVE_PTHREAD_SETAFFINITY_NP"
             "issetugid:JEMALLOC_HAVE_ISSETUGID")
  string(REPLACE ":" ";" pair "${pair}")
  list(GET pair 0 func)
  list(GET pair 1 def)
  je_check_func(func_${func} ${func})
  if(func_${func})
    je_ac_define(${def} " ")
  endif()
endforeach()
# The BSD-specific hooks are a private contract between the threading library
# and the libc malloc, defined unprefixed: only taken over when jemalloc is the
# malloc (no prefix), else they would interpose the libc malloc's own.
if(JEMALLOC_PREFIX STREQUAL "")
  je_check_func(func__malloc_thread_cleanup _malloc_thread_cleanup)
  if(func__malloc_thread_cleanup)
    je_ac_define(JEMALLOC_MALLOC_THREAD_CLEANUP " ")
    list(APPEND je_wrap_syms _malloc_thread_cleanup _malloc_tsd_cleanup_register)
    set(je_force_tls 1)
  endif()
  je_check_func(func__pthread_mutex_init_calloc_cb _pthread_mutex_init_calloc_cb)
  if(func__pthread_mutex_init_calloc_cb)
    je_ac_define(JEMALLOC_MUTEX_INIT_CB " ")
    list(APPEND je_wrap_syms _malloc_prefork _malloc_postfork)
  endif()
endif()
je_check_func(func_memcntl memcntl)
if(func_memcntl)
  je_ac_define(JEMALLOC_HAVE_MEMCNTL " ")
endif()
je_check_func(func_prctl prctl)
set(je_have_prctl ${func_prctl})
if(func_prctl)
  je_ac_define(JEMALLOC_HAVE_PRCTL " ")
endif()

# --enable-lazy-lock (unset = platform default).
if(JEMALLOC_LAZY_LOCK STREQUAL "")
  set(je_enable_lazy_lock ${je_force_lazy_lock})
elseif(JEMALLOC_LAZY_LOCK)
  set(je_enable_lazy_lock 1)
else()
  set(je_enable_lazy_lock 0)
endif()
if(je_enable_lazy_lock AND je_abi STREQUAL "pecoff")
  message(STATUS "jemalloc: forcing no lazy-lock because thread creation monitoring is unimplemented")
  set(je_enable_lazy_lock 0)
endif()
if(je_enable_lazy_lock)
  if(je_have_dlsym)
    je_ac_define(JEMALLOC_LAZY_LOCK " ")
  else()
    message(FATAL_ERROR "Missing dlsym support: lazy-lock cannot be enabled.")
  endif()
endif()

# TLS.
if(je_force_tls STREQUAL "0")
  set(je_enable_tls 0)
else()
  je_program(src "\n    __thread int x;\n" "\n    x = 42;\n\n    return 0;\n")
  je_probe(tls LANG C MODE compile SOURCE_VAR src)
  set(je_enable_tls ${tls})
endif()
if(je_enable_tls)
  je_ac_define(JEMALLOC_TLS " ")
endif()

# Atomics.
je_compilable(c11_atomics "
#include <stdint.h>
#if (__STDC_VERSION__ >= 201112L) && !defined(__STDC_NO_ATOMICS__)
#include <stdatomic.h>
#else
#error Atomics not available
#endif
" "
    uint64_t *p = (uint64_t *)0;
    uint64_t x = 1;
    volatile atomic_uint_least64_t *a = (volatile atomic_uint_least64_t *)p;
    uint64_t r = atomic_fetch_add(a, x) + x;
    return r == 0;
")
if(c11_atomics)
  je_ac_define(JEMALLOC_C11_ATOMICS " ")
endif()
je_compilable(gcc_atomic_atomics "\n" "
    int x = 0;
    int val = 1;
    int y = __atomic_fetch_add(&x, val, __ATOMIC_RELAXED);
    int after_add = x;
    return after_add == 1;
")
if(gcc_atomic_atomics)
  je_ac_define(JEMALLOC_GCC_ATOMIC_ATOMICS " ")
  je_compilable(gcc_u8_atomic_atomics "\n  " "
      unsigned char x = 0;
      int val = 1;
      int y = __atomic_fetch_add(&x, val, __ATOMIC_RELAXED);
      int after_add = (int)x;
      return after_add == 1;
  ")
  if(gcc_u8_atomic_atomics)
    je_ac_define(JEMALLOC_GCC_U8_ATOMIC_ATOMICS " ")
  endif()
endif()
je_compilable(gcc_sync_atomics "\n" "
    int x = 0;
    int before_add = __sync_fetch_and_add(&x, 1);
    int after_add = x;
    return (before_add == 0) && (after_add == 1);
")
if(gcc_sync_atomics)
  je_ac_define(JEMALLOC_GCC_SYNC_ATOMICS " ")
  je_compilable(gcc_u8_sync_atomics "\n  " "
      unsigned char x = 0;
      int before_add = __sync_fetch_and_add(&x, 1);
      int after_add = (int)x;
      return (before_add == 0) && (after_add == 1);
  ")
  if(gcc_u8_sync_atomics)
    je_ac_define(JEMALLOC_GCC_U8_SYNC_ATOMICS " ")
  endif()
endif()
je_compilable(osatomic "\n#include <libkern/OSAtomic.h>\n#include <inttypes.h>\n" "
	{
		int32_t x32 = 0;
		volatile int32_t *x32p = &x32;
		OSAtomicAdd32(1, x32p);
	}
	{
		int64_t x64 = 0;
		volatile int64_t *x64p = &x64;
		OSAtomicAdd64(1, x64p);
	}
")
if(osatomic)
  je_ac_define(JEMALLOC_OSATOMIC " ")
endif()

# madvise(2) and friends.
je_compilable(madvise "\n#include <sys/mman.h>\n" "\n\tmadvise((void *)0, 0, 0);\n")
if(madvise)
  je_ac_define(JEMALLOC_HAVE_MADVISE " ")
  je_compilable(madv_free "\n#include <sys/mman.h>\n" "\n\tmadvise((void *)0, 0, MADV_FREE);\n")
  if(madv_free)
    je_ac_define(JEMALLOC_PURGE_MADVISE_FREE " ")
  elseif(je_host_cpu MATCHES "^(i686|x86_64)$" AND CMAKE_SYSTEM_NAME STREQUAL "Linux")
    je_ac_define(JEMALLOC_PURGE_MADVISE_FREE " ")
    je_ac_define(JEMALLOC_DEFINE_MADVISE_FREE " ")
  endif()
  je_compilable(madv_dontneed "\n#include <sys/mman.h>\n" "\n\tmadvise((void *)0, 0, MADV_DONTNEED);\n")
  if(madv_dontneed)
    je_ac_define(JEMALLOC_PURGE_MADVISE_DONTNEED " ")
  endif()
  je_compilable(madv_dontdump "\n#include <sys/mman.h>\n" "\n\tmadvise((void *)0, 0, MADV_DONTDUMP);\n\tmadvise((void *)0, 0, MADV_DODUMP);\n")
  if(madv_dontdump)
    je_ac_define(JEMALLOC_MADVISE_DONTDUMP " ")
  endif()
  je_compilable(thp "\n#include <sys/mman.h>\n" "\n\tmadvise((void *)0, 0, MADV_HUGEPAGE);\n\tmadvise((void *)0, 0, MADV_NOHUGEPAGE);\n")
  if(thp AND NOT je_host_cpu MATCHES "^arm")
    je_ac_define(JEMALLOC_HAVE_MADVISE_HUGE " ")
  endif()
  je_compilable(madv_nocore "\n#include <sys/mman.h>\n" "\n\tmadvise((void *)0, 0, MADV_NOCORE);\n\tmadvise((void *)0, 0, MADV_CORE);\n")
  if(madv_nocore)
    je_ac_define(JEMALLOC_MADVISE_NOCORE " ")
  endif()
  je_compilable(madv_collapse "\n#include <sys/mman.h>\n" "\n\tmadvise((void *)0, 0, MADV_COLLAPSE);\n")
  if(madv_collapse)
    je_ac_define(JEMALLOC_HAVE_MADVISE_COLLAPSE " ")
  endif()
  je_compilable(process_madvise "\n#include <sys/pidfd.h>\n#include <sys/syscall.h>\n#include <unistd.h>\n"
    "\n\tsyscall(SYS_process_madvise, PIDFD_SELF, (void *)0, 0, 0, 0);\n")
  if(process_madvise)
    je_ac_define(JEMALLOC_HAVE_PROCESS_MADVISE " ")
  elseif(NOT JEMALLOC_EXPERIMENTAL_SYS_PROCESS_MADVISE STREQUAL "")
    je_ac_define(JEMALLOC_HAVE_PROCESS_MADVISE " ")
    je_ac_define(EXPERIMENTAL_SYS_PROCESS_MADVISE_NR ${JEMALLOC_EXPERIMENTAL_SYS_PROCESS_MADVISE})
  endif()
else()
  je_compilable(posix_madvise "\n  #include <sys/mman.h>\n  " "\n    posix_madvise((void *)0, 0, 0);\n  ")
  if(posix_madvise)
    je_ac_define(JEMALLOC_HAVE_POSIX_MADVISE " ")
    je_compilable(posix_madv_dontneed "\n  #include <sys/mman.h>\n  " "\n    posix_madvise((void *)0, 0, POSIX_MADV_DONTNEED);\n  ")
    if(posix_madv_dontneed)
      je_ac_define(JEMALLOC_PURGE_POSIX_MADVISE_DONTNEED " ")
    endif()
  endif()
endif()

je_compilable(mprotect "\n#include <sys/mman.h>\n" "\n\tmprotect((void *)0, 0, PROT_NONE);\n")
if(mprotect)
  je_ac_define(JEMALLOC_HAVE_MPROTECT " ")
endif()

je_program(src "" "
                                                {
                                                        unsigned x = 0;
                                                        int y = __builtin_clz(x);
                                                }
                                                {
                                                        unsigned long x = 0;
                                                        int y = __builtin_clzl(x);
                                                }
                                                {
                                                        unsigned long long x = 0;
                                                        int y = __builtin_clzll(x);
                                                }
                                                ")
je_probe(builtin_clz LANG C MODE link SOURCE_VAR src)
if(builtin_clz)
  je_ac_define(JEMALLOC_HAVE_BUILTIN_CLZ " ")
endif()

je_compilable(os_unfair_lock "\n#include <os/lock.h>\n#include <AvailabilityMacros.h>\n" "
	#if MAC_OS_X_VERSION_MIN_REQUIRED < 101200
	#error \"os_unfair_lock is not supported\"
	#else
	os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
	os_unfair_lock_lock(&lock);
	os_unfair_lock_unlock(&lock);
	#endif
")
if(os_unfair_lock)
  je_ac_define(JEMALLOC_OS_UNFAIR_LOCK " ")
endif()

# --disable-initial-exec-tls
if(tls_model AND JEMALLOC_INITIAL_EXEC_TLS)
  je_ac_define(JEMALLOC_TLS_MODEL "__attribute__((tls_model(\"initial-exec\")))")
else()
  je_ac_define(JEMALLOC_TLS_MODEL " ")
endif()

if(JEMALLOC_PAGEID AND je_have_prctl)
  je_ac_define(JEMALLOC_PAGEID " ")
endif()

if(JEMALLOC_TSAN)
  je_cflags_add(-fsanitize=thread)
  je_cxxflags_add(-fsanitize=thread)
  je_ldflags_add(-fsanitize=thread)
endif()
if(JEMALLOC_UBSAN)
  je_cflags_add(-fsanitize=undefined)
  je_cxxflags_add(-fsanitize=undefined)
  je_ldflags_add(-fsanitize=undefined)
endif()

# Background threads.
if(je_have_pthread AND NOT os_unfair_lock AND NOT je_abi STREQUAL "macho")
  je_ac_define(JEMALLOC_BACKGROUND_THREAD " ")
endif()

# glibc malloc hooks.
if(je_glibc)
  je_compilable(glibc_malloc_hook "
  #include <stddef.h>

  extern void (* __free_hook)(void *ptr);
  extern void *(* __malloc_hook)(size_t size);
  extern void *(* __realloc_hook)(void *ptr, size_t size);
" "
    void *ptr = 0L;
    if (__malloc_hook) ptr = __malloc_hook(1);
    if (__realloc_hook) ptr = __realloc_hook(ptr, 2);
    if (__free_hook && ptr) __free_hook(ptr);
")
  if(glibc_malloc_hook AND JEMALLOC_PREFIX STREQUAL "")
    je_ac_define(JEMALLOC_GLIBC_MALLOC_HOOK " ")
    list(APPEND je_wrap_syms __free_hook __malloc_hook __realloc_hook)
  endif()
  je_compilable(glibc_memalign_hook "
  #include <stddef.h>

  extern void *(* __memalign_hook)(size_t alignment, size_t size);
" "
    void *ptr = 0L;
    if (__memalign_hook) ptr = __memalign_hook(16, 7);
")
  if(glibc_memalign_hook AND JEMALLOC_PREFIX STREQUAL "")
    je_ac_define(JEMALLOC_GLIBC_MEMALIGN_HOOK " ")
    list(APPEND je_wrap_syms __memalign_hook)
  endif()
endif()

je_compilable(pthread_mutex_adaptive_np "\n#include <pthread.h>\n" "
  pthread_mutexattr_t attr;
  pthread_mutexattr_init(&attr);
  pthread_mutexattr_settype(&attr, PTHREAD_MUTEX_ADAPTIVE_NP);
  pthread_mutexattr_destroy(&attr);
")
if(pthread_mutex_adaptive_np)
  je_ac_define(JEMALLOC_HAVE_PTHREAD_MUTEX_ADAPTIVE_NP " ")
endif()

je_compilable(gettid "\n#include <unistd.h>\n" "\n  int tid = gettid();\n")
if(gettid)
  je_ac_define(JEMALLOC_HAVE_GETTID " ")
endif()

# strerror_r: AC_FUNC_STRERROR_R under -D_GNU_SOURCE.  It dereferences the
# result, so an int return type fails to compile whatever the warnings.
set(_je_saved_cflags ${JE_CFLAGS})
je_cflags_add(-D_GNU_SOURCE)
# AC_CHECK_DECLS([strerror_r]) with AC_INCLUDES_DEFAULT.  (The extra options
# of AC_C_UNDECLARED_BUILTIN are only computed in the Android branch of the
# LG_PAGE section, so they are empty here.)
set(includes_default "#include <stddef.h>")
foreach(h stdio.h stdlib.h string.h inttypes.h stdint.h strings.h sys/types.h sys/stat.h unistd.h)
  string(MAKE_C_IDENTIFIER "have_${h}" var)
  je_check_header(${var} ${h})
  if(${var})
    string(APPEND includes_default "\n# include <${h}>")
  endif()
endforeach()
je_program(src "${includes_default}" "#ifndef strerror_r\n#ifdef __cplusplus\n  (void) strerror_r;\n#else\n  (void) strerror_r;\n#endif\n#endif\n")
je_probe(have_decl_strerror_r LANG C MODE compile SOURCE_VAR src)
if(have_decl_strerror_r)
  je_ac_define(HAVE_DECL_STRERROR_R 1)
  je_ac_define(HAVE_STRERROR_R 1)
  je_program(src "#include <string.h>" "
\t  char buf[100];
\t  char x = *strerror_r (0, buf, sizeof buf);
\t  char *p = strerror_r (0, buf, sizeof buf);
\t  return !p || x;
")
  je_probe(func_strerror_r_char_p LANG C MODE compile SOURCE_VAR src)
else()
  je_ac_define(HAVE_DECL_STRERROR_R 0)
  set(func_strerror_r_char_p 0)
endif()
if(func_strerror_r_char_p)
  je_ac_define(STRERROR_R_CHAR_P 1)
endif()
set(JE_CFLAGS ${_je_saved_cflags})
if(func_strerror_r_char_p)
  je_ac_define(JEMALLOC_STRERROR_R_RETURNS_CHAR_WITH_GNU_SOURCE " ")
endif()
