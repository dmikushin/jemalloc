# cmake -P script: generate private_namespace[_jet].h from compiled objects.
#
# Reproduces the upstream Makefile pipeline
#   $(DUMP_SYMS) <obj> | awk -f private_symbols[_jet].awk > <obj>.sym
#   private_namespace.sh <all .sym files> > private_namespace[_jet].gen.h
#   cp private_namespace[_jet].gen.h private_namespace[_jet].h   (if changed)
# with DUMP_SYMS = 'nm -P -t d' (POSIX output: name, type, value[, size]) and
# the awk filter of private_symbols.sh written out here: keep the lines with
# three or four fields whose type is one of ABCDGLNRSTVW, whose name is not an
# exported symbol and is a C identifier, and whose value is a decimal number,
# and strip the platform symbol prefix.  (GNU nm omits the size field when the
# ELF symbol size is zero.)  (The dumpbin branch of the awk script serves
# Windows/cygwin and is not reproduced.)
#
# Inputs (-D):
#   NM          nm executable (configure: AC_CHECK_TOOL(NM, nm))
#   OBJECTS     '|'-separated object files, in source order
#   EXPORTED_FILE  file listing the exported symbol names (public + wrapped),
#               one per line
#   SYM_PREFIX  platform symbol prefix ("" on ELF, "_" on Mach-O)
#   OUT         the private_namespace header to produce
cmake_minimum_required(VERSION 3.20)

string(REPLACE "|" ";" OBJECTS "${OBJECTS}")
file(STRINGS "${EXPORTED_FILE}" EXPORTED)
foreach(sym IN LISTS EXPORTED)
  set(_je_exported_${SYM_PREFIX}${sym} 1)
endforeach()

string(LENGTH "${SYM_PREFIX}" prefix_len)
set(text "")
foreach(obj IN LISTS OBJECTS)
  execute_process(COMMAND "${NM}" -P -t d "${obj}"
                  OUTPUT_VARIABLE dump
                  RESULT_VARIABLE rc
                  ERROR_VARIABLE err)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "JemallocPrivateNamespace: '${NM} -P -t d ${obj}' failed (${rc}): ${err}")
  endif()
  string(REPLACE ";" "" dump "${dump}")
  string(REPLACE "\n" ";" dump "${dump}")
  foreach(line IN LISTS dump)
    string(STRIP "${line}" line)
    string(REGEX REPLACE "[ \t]+" ";" fields "${line}")
    list(LENGTH fields nf)
    if(NOT nf EQUAL 3 AND NOT nf EQUAL 4)
      continue()
    endif()
    list(GET fields 0 name)
    list(GET fields 1 type)
    list(GET fields 2 value)
    if(NOT type MATCHES "^[ABCDGLNRSTVW]$")
      continue()
    endif()
    if(DEFINED _je_exported_${name})
      continue()
    endif()
    if(NOT name MATCHES "^[A-Za-z_][A-Za-z0-9_]*$")
      continue()
    endif()
    if(NOT value MATCHES "^[0-9]+$")
      continue()
    endif()
    string(SUBSTRING "${name}" ${prefix_len} -1 symbol)
    string(APPEND text "#define ${symbol} JEMALLOC_N(${symbol})\n")
  endforeach()
endforeach()

set(gen "${OUT}.gen")
file(WRITE "${gen}" "${text}")
execute_process(COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${gen}" "${OUT}")
