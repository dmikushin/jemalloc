# Text generators that replace configure's output processing
# (AC_CONFIG_HEADERS, AC_CONFIG_FILES and the AC_CONFIG_COMMANDS that run the
# include/jemalloc/*.sh scripts).  Each function names the upstream mechanism it
# reproduces; the generated files are byte-identical to configure's except for
# the "Generated from X by configure." banner of config headers, which names
# CMake instead.

# je_define(NAME [VALUE...])
#   AC_DEFINE / AC_DEFINE_UNQUOTED: record NAME for config-header processing.
#   No VALUE (or a blank one) gives "#define NAME".
function(je_define name)
  set(value "${ARGN}")
  set(JE_DEF_${name} "${value}" PARENT_SCOPE)
  set(JE_DEFINED_${name} 1 PARENT_SCOPE)
endfunction()

# je_undefine(NAME): forget an earlier je_define (configure never does this,
# but option handling below needs to drop defaults).
function(je_undefine name)
  unset(JE_DEF_${name} PARENT_SCOPE)
  unset(JE_DEFINED_${name} PARENT_SCOPE)
endfunction()

# je_config_header(IN OUT RELOUT)
#   AC_CONFIG_HEADERS: every line "#undef NAME" of the template becomes
#   "#define NAME VALUE" (trailing blanks removed) when NAME was je_define()d,
#   otherwise "/* #undef NAME */".  A banner line naming the template is put
#   first, as autoconf does.
function(je_config_header in out relout)
  file(READ "${in}" text)
  get_filename_component(inname "${in}" NAME)
  set(result "/* ${relout}.  Generated from ${inname} by CMake.  */\n")
  # Lines are walked by position: CMake lists would mis-split on ';' and on
  # unbalanced '[' in C text.
  set(rest "${text}")
  while(NOT rest STREQUAL "")
    string(FIND "${rest}" "\n" nl)
    if(nl EQUAL -1)
      set(line "${rest}")
      set(rest "")
      set(eol "")
    else()
      string(SUBSTRING "${rest}" 0 ${nl} line)
      math(EXPR next "${nl} + 1")
      string(SUBSTRING "${rest}" ${next} -1 rest)
      set(eol "\n")
    endif()
    if(line MATCHES "^#undef ([A-Za-z0-9_]+)$")
      set(name "${CMAKE_MATCH_1}")
      if(JE_DEFINED_${name})
        set(line "#define ${name} ${JE_DEF_${name}}")
        string(REGEX REPLACE "[ \t]+$" "" line "${line}")
      else()
        set(line "/* #undef ${name} */")
      endif()
    endif()
    string(APPEND result "${line}${eol}")
  endwhile()
  je_write_if_changed("${out}" "${result}")
endfunction()

# je_config_file(IN OUT VAR...)
#   AC_CONFIG_FILES: substitute @VAR@ for the listed AC_SUBST variables only;
#   any other @...@ token is left as is, exactly as config.status does.
function(je_config_file in out)
  file(READ "${in}" text)
  foreach(var IN LISTS ARGN)
    string(REPLACE "@${var}@" "${${var}}" text "${text}")
  endforeach()
  je_write_if_changed("${out}" "${text}")
endfunction()

function(je_write_if_changed path text)
  if(EXISTS "${path}")
    file(READ "${path}" old)
    if(old STREQUAL text)
      return()
    endif()
  endif()
  file(WRITE "${path}" "${text}")
endfunction()

# The include/jemalloc/*.sh scripts iterate over the "name:mangled" words of
# public_symbols.txt; these helpers do the same over a CMake list of pairs.

# public_namespace.sh
function(je_gen_public_namespace pairs out)
  set(text "")
  foreach(nm IN LISTS pairs)
    string(REGEX REPLACE ":.*" "" n "${nm}")
    string(APPEND text "#define je_${n} JEMALLOC_N(${n})\n")
  endforeach()
  je_write_if_changed("${out}" "${text}")
endfunction()

# public_unnamespace.sh
function(je_gen_public_unnamespace pairs out)
  set(text "")
  foreach(nm IN LISTS pairs)
    string(REGEX REPLACE ":.*" "" n "${nm}")
    string(APPEND text "#undef je_${n}\n")
  endforeach()
  je_write_if_changed("${out}" "${text}")
endfunction()

# jemalloc_rename.sh
function(je_gen_rename pairs out)
  set(text "/*
 * Name mangling for public symbols is controlled by --with-mangling and
 * --with-jemalloc-prefix.  With default settings the je_ prefix is stripped by
 * these macro definitions.
 */
#ifndef JEMALLOC_NO_RENAME
")
  foreach(nm IN LISTS pairs)
    string(REGEX REPLACE ":.*" "" n "${nm}")
    string(REGEX REPLACE "^[^:]*:" "" m "${nm}")
    string(APPEND text "#  define je_${n} ${m}\n")
  endforeach()
  string(APPEND text "#endif\n")
  je_write_if_changed("${out}" "${text}")
endfunction()

# jemalloc_mangle.sh <public_symbols.txt> <symbol_prefix>
function(je_gen_mangle pairs prefix out)
  set(text "/*
 * By default application code must explicitly refer to mangled symbol names,
 * so that it is possible to use jemalloc in conjunction with another allocator
 * in the same application.  Define JEMALLOC_MANGLE in order to cause automatic
 * name mangling that matches the API prefixing that happened as a result of
 * --with-mangling and/or --with-jemalloc-prefix configuration settings.
 */
#ifdef JEMALLOC_MANGLE
#  ifndef JEMALLOC_NO_DEMANGLE
#    define JEMALLOC_NO_DEMANGLE
#  endif
")
  foreach(nm IN LISTS pairs)
    string(REGEX REPLACE ":.*" "" n "${nm}")
    string(APPEND text "#  define ${n} ${prefix}${n}\n")
  endforeach()
  string(APPEND text "#endif

/*
 * The ${prefix}* macros can be used as stable alternative names for the
 * public jemalloc API if JEMALLOC_NO_DEMANGLE is defined.  This is primarily
 * meant for use in jemalloc itself, but it can be used by application code to
 * provide isolation from the name mangling specified via --with-mangling
 * and/or --with-jemalloc-prefix.
 */
#ifndef JEMALLOC_NO_DEMANGLE
")
  foreach(nm IN LISTS pairs)
    string(REGEX REPLACE ":.*" "" n "${nm}")
    string(APPEND text "#  undef ${prefix}${n}\n")
  endforeach()
  string(APPEND text "#endif\n")
  je_write_if_changed("${out}" "${text}")
endfunction()

# jemalloc.sh: concatenate the public headers into jemalloc.h, dropping the
# config-header banner line and one trailing blank of every line.
function(je_gen_jemalloc_h dir out)
  set(text "#ifndef JEMALLOC_H_
#define JEMALLOC_H_
#if defined(__GNUC__) || defined(__clang__)
#pragma GCC system_header
#endif

")
  foreach(hdr jemalloc_defs.h jemalloc_rename.h jemalloc_macros.h
              jemalloc_protos.h jemalloc_typedefs.h jemalloc_mangle.h)
    file(READ "${dir}/${hdr}" rest)
    while(NOT rest STREQUAL "")
      string(FIND "${rest}" "\n" nl)
      if(nl EQUAL -1)
        set(line "${rest}")
        set(rest "")
      else()
        string(SUBSTRING "${rest}" 0 ${nl} line)
        math(EXPR next "${nl} + 1")
        string(SUBSTRING "${rest}" ${next} -1 rest)
      endif()
      if(line MATCHES "Generated from .* by (configure|CMake)\\.")
        continue()
      endif()
      string(REGEX REPLACE " $" "" line "${line}")
      string(APPEND text "${line}\n")
    endwhile()
    string(APPEND text "\n")
  endforeach()
  string(APPEND text "#endif /* JEMALLOC_H_ */\n")
  je_write_if_changed("${out}" "${text}")
endfunction()
