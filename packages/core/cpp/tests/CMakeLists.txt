cmake_minimum_required(VERSION 3.14)
project(enriched_markdown_core_tests CXX C)

# Host-only unit tests for the shared C++ core. Not part of any app build.
#
#   cmake -S packages/core/cpp/tests -B build/core-tests
#   cmake --build build/core-tests
#   ctest --test-dir build/core-tests --output-on-failure
#
# or simply `yarn core:test` from the repo root.
#
# Layout: one subdirectory per area of the core (repair/, latex/, input/, later
# parser/, highlight/ ...), each compiled into its own test executable by
# add_core_test() below, all sharing TestMain.cpp.

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
# The module ships inside optimised app builds, so that is the configuration
# tested by default. CI also runs a Debug leg so assert()s are exercised.
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE RelWithDebInfo)
endif()

# doctest is a test-only dependency, fetched at configure time and pinned by
# checksum. For an offline build, point CMake at a local checkout with
# -DFETCHCONTENT_SOURCE_DIR_DOCTEST=/path/to/doctest-2.4.12.
include(FetchContent)
if(POLICY CMP0135)
  cmake_policy(SET CMP0135 NEW)  # extracted files get extraction-time timestamps
endif()
# doctest 2.4.12 declares cmake_minimum_required(3.0); tell CMake 4 it is fine.
set(CMAKE_POLICY_VERSION_MINIMUM 3.10)
FetchContent_Declare(doctest
  URL https://github.com/doctest/doctest/archive/refs/tags/v2.4.12.tar.gz
  URL_HASH SHA256=73381c7aa4dee704bd935609668cf41880ea7f19fa0504a200e13b74999c2d70
)
set(DOCTEST_WITH_TESTS OFF CACHE BOOL "" FORCE)
set(DOCTEST_NO_INSTALL ON CACHE BOOL "" FORCE)
FetchContent_MakeAvailable(doctest)

set(CPP_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/..")
enable_testing()

# -DCORE_SANITIZE=address,undefined builds the libraries and tests with those
# sanitizers. CI runs this on Linux; on macOS AddressSanitizer can deadlock
# during its own start-up, so use undefined alone there.
set(CORE_SANITIZE "" CACHE STRING "Comma-separated list for -fsanitize=, empty for none")
if(CORE_SANITIZE)
  add_compile_options(-fsanitize=${CORE_SANITIZE} -fno-omit-frame-pointer)
  add_link_options(-fsanitize=${CORE_SANITIZE})
endif()

# add_core_test(<area> <library targets...>): builds every .cpp under
# tests/<area>/ into <area>_tests, linked against the given core libraries,
# and registers it with ctest.
function(add_core_test area)
  file(GLOB sources CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/${area}/*.cpp")
  add_executable(${area}_tests ${sources} TestMain.cpp)
  target_include_directories(${area}_tests PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/${area}")
  target_link_libraries(${area}_tests PRIVATE ${ARGN} doctest::doctest)
  add_test(NAME ${area}_tests COMMAND ${area}_tests)
endfunction()

# --- Core libraries under test ---------------------------------------------

file(GLOB REPAIR_SOURCES CONFIGURE_DEPENDS "${CPP_ROOT}/repair/*.cpp")
add_library(enriched_markdown_repair STATIC ${REPAIR_SOURCES} "${CPP_ROOT}/parser/BlockKinds.cpp")
target_include_directories(enriched_markdown_repair PUBLIC "${CPP_ROOT}/repair" "${CPP_ROOT}/parser")
target_compile_options(enriched_markdown_repair PRIVATE -Wall -Wextra -Wpedantic)

file(GLOB LATEX_SOURCES CONFIGURE_DEPENDS "${CPP_ROOT}/latex/*.cpp")
add_library(enriched_markdown_latex STATIC ${LATEX_SOURCES})
target_include_directories(enriched_markdown_latex PUBLIC "${CPP_ROOT}/latex")
target_compile_options(enriched_markdown_latex PRIVATE -Wall -Wextra -Wpedantic)

add_library(enriched_markdown_effects STATIC "${CPP_ROOT}/parser/StreamingEffects.cpp" "${CPP_ROOT}/parser/StreamingPacer.cpp")
target_include_directories(enriched_markdown_effects PUBLIC "${CPP_ROOT}/parser")
target_compile_options(enriched_markdown_effects PRIVATE -Wall -Wextra -Wpedantic)

# Markdown import/export of the input: the module itself plus what it parses
# with, the vendored md4c fork and the AST wrapper around it (compiled the way
# scripts/test-core-parser.sh does).
file(GLOB INPUT_SOURCES CONFIGURE_DEPENDS "${CPP_ROOT}/input/*.cpp")
set(ENRMRKD_SOURCES "${CPP_ROOT}/enrmrkd/enrmrkd.c" "${CPP_ROOT}/enrmrkd/enrmrkd-entity.c")
set_source_files_properties(${ENRMRKD_SOURCES} PROPERTIES COMPILE_DEFINITIONS ENRMRKD_USE_UTF8=1)
add_library(enriched_markdown_input STATIC ${INPUT_SOURCES} "${CPP_ROOT}/parser/MD4CParser.cpp" ${ENRMRKD_SOURCES})
target_include_directories(enriched_markdown_input PUBLIC "${CPP_ROOT}/input" "${CPP_ROOT}/parser")
target_include_directories(enriched_markdown_input PRIVATE "${CPP_ROOT}/enrmrkd")
# Warnings for our sources only, not the vendored parser's.
set_source_files_properties(${INPUT_SOURCES} PROPERTIES COMPILE_OPTIONS "-Wall;-Wextra;-Wpedantic")
set_target_properties(enriched_markdown_input PROPERTIES C_STANDARD 99 C_STANDARD_REQUIRED ON)

# The streamed document: everything in parser/ that is no binding, with repair and the vendored parser.
file(GLOB DOCUMENT_SOURCES CONFIGURE_DEPENDS "${CPP_ROOT}/parser/*.cpp")
add_library(enriched_markdown_document STATIC ${DOCUMENT_SOURCES} ${REPAIR_SOURCES} ${ENRMRKD_SOURCES})
target_include_directories(enriched_markdown_document PUBLIC "${CPP_ROOT}/parser")
target_include_directories(enriched_markdown_document PRIVATE "${CPP_ROOT}/repair" "${CPP_ROOT}/enrmrkd")
set_target_properties(enriched_markdown_document PROPERTIES C_STANDARD 99 C_STANDARD_REQUIRED ON)

# Highlighting with every vendored grammar; skipped without node or the grammars
# restored by `node vendor/vendor-grammars.mjs`.
set(HIGHLIGHT_VENDOR "${CPP_ROOT}/highlight/vendor")
# yarn runs scripts through a temporary node shim, so never reuse a cached path.
unset(NODE_EXECUTABLE CACHE)
find_program(NODE_EXECUTABLE node)
if(EXISTS "${HIGHLIGHT_VENDOR}/grammars/.stamp" AND NODE_EXECUTABLE)
  file(GLOB HIGHLIGHT_GRAMMAR_DIRS LIST_DIRECTORIES true "${HIGHLIGHT_VENDOR}/grammars/*")
  set(HIGHLIGHT_LANGUAGES "")
  foreach(dir ${HIGHLIGHT_GRAMMAR_DIRS})
    if(IS_DIRECTORY "${dir}")
      get_filename_component(lang "${dir}" NAME)
      list(APPEND HIGHLIGHT_LANGUAGES ${lang})
    endif()
  endforeach()
  set(HIGHLIGHT_GENERATED "${CMAKE_CURRENT_BINARY_DIR}/highlight-registry")
  set(HIGHLIGHT_REGISTRY_INPUTS "${HIGHLIGHT_VENDOR}/grammars/.stamp" "${CPP_ROOT}/../../../vendor/gen-registry.mjs")
  foreach(lang ${HIGHLIGHT_LANGUAGES})
    list(APPEND HIGHLIGHT_REGISTRY_INPUTS "${HIGHLIGHT_VENDOR}/grammars/${lang}/highlights.scm")
    if(EXISTS "${HIGHLIGHT_VENDOR}/grammars/${lang}/locals.scm")
      list(APPEND HIGHLIGHT_REGISTRY_INPUTS "${HIGHLIGHT_VENDOR}/grammars/${lang}/locals.scm")
    endif()
  endforeach()
  # Regenerate the registry when the vendored grammars change.
  set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${HIGHLIGHT_REGISTRY_INPUTS})
  list(JOIN HIGHLIGHT_LANGUAGES "," HIGHLIGHT_LANGUAGE_LIST)
  execute_process(
    COMMAND "${NODE_EXECUTABLE}" "${CPP_ROOT}/../../../vendor/gen-registry.mjs"
      --vendor-dir "${HIGHLIGHT_VENDOR}" --languages ${HIGHLIGHT_LANGUAGE_LIST} --out "${HIGHLIGHT_GENERATED}"
    OUTPUT_QUIET RESULT_VARIABLE HIGHLIGHT_REGISTRY_RESULT)
  if(NOT HIGHLIGHT_REGISTRY_RESULT EQUAL 0)
    message(FATAL_ERROR "vendor/gen-registry.mjs failed: ${HIGHLIGHT_REGISTRY_RESULT}")
  endif()
  set(HIGHLIGHT_OWN_SOURCES "${CPP_ROOT}/highlight/CodeBlockHighlighter.cpp" "${CPP_ROOT}/highlight/CodeBlockLanguages.cpp")
  set_source_files_properties(${HIGHLIGHT_OWN_SOURCES} PROPERTIES COMPILE_OPTIONS "-Wall;-Wextra;-Wpedantic")
  set(HIGHLIGHT_SOURCES ${HIGHLIGHT_OWN_SOURCES}
    "${HIGHLIGHT_GENERATED}/generated_registry.cpp"
    "${HIGHLIGHT_VENDOR}/tree-sitter/src/lib.c")
  foreach(lang ${HIGHLIGHT_LANGUAGES})
    file(GLOB grammar_sources CONFIGURE_DEPENDS "${HIGHLIGHT_VENDOR}/grammars/${lang}/*.c")
    set_source_files_properties(${grammar_sources} PROPERTIES INCLUDE_DIRECTORIES "${HIGHLIGHT_VENDOR}/grammars/${lang}")
    list(APPEND HIGHLIGHT_SOURCES ${grammar_sources})
  endforeach()
  add_library(enriched_markdown_highlight STATIC ${HIGHLIGHT_SOURCES})
  target_compile_definitions(enriched_markdown_highlight PUBLIC ENRICHED_MARKDOWN_CODE_HIGHLIGHT)
  target_include_directories(enriched_markdown_highlight PUBLIC "${CPP_ROOT}/highlight" "${HIGHLIGHT_VENDOR}/tree-sitter/include")
  target_include_directories(enriched_markdown_highlight PRIVATE "${HIGHLIGHT_VENDOR}/tree-sitter/src" "${HIGHLIGHT_GENERATED}")
  set_target_properties(enriched_markdown_highlight PROPERTIES C_STANDARD 11 C_STANDARD_REQUIRED ON)
else()
  message(STATUS "Skipping highlight tests: needs node and `node vendor/vendor-grammars.mjs`")
endif()

# --- Test areas --------------------------------------------------------------

add_core_test(repair enriched_markdown_repair)
add_core_test(latex enriched_markdown_latex)
add_core_test(effects enriched_markdown_effects)
add_core_test(document enriched_markdown_document)
# The long run of the same checks, started by hand: document_fuzz <first seed> <count> [file...]
add_executable(document_fuzz EXCLUDE_FROM_ALL document_fuzz.cpp document/TestedParser.cpp)
target_include_directories(document_fuzz PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/document")
target_link_libraries(document_fuzz PRIVATE enriched_markdown_document)
add_core_test(input enriched_markdown_input)
target_compile_definitions(input_tests PRIVATE INPUT_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/input")
if(TARGET enriched_markdown_highlight)
  add_core_test(highlight enriched_markdown_highlight)
  target_compile_definitions(highlight_tests PRIVATE HIGHLIGHT_LANGUAGES="${HIGHLIGHT_LANGUAGE_LIST}")
endif()
