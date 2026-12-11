# WaylandProtocolsHelpers.cmake
#
# Reusable CMake helpers for generating C protocol headers and glue sources from
# wayland-protocols XML specifications using Wayland::Scanner or WAYLAND_SCANNER_EXECUTABLE.

include_guard(GLOBAL)

function(_wayland_protocols_resolve_scanner out_cmd out_dep explicit_scanner)
    if(explicit_scanner)
        set(${out_cmd} "${explicit_scanner}" PARENT_SCOPE)
        set(${out_dep} "${explicit_scanner}" PARENT_SCOPE)
        return()
    endif()

    # When cross-compiling without an emulator, prefer an explicit host WAYLAND_SCANNER_EXECUTABLE
    # over a non-imported Wayland::Scanner target compiled for the target machine.
    set(_use_target FALSE)
    if(TARGET Wayland::Scanner)
        get_target_property(_scanner_imported Wayland::Scanner IMPORTED)
        if(_scanner_imported OR NOT CMAKE_CROSSCOMPILING OR CMAKE_CROSSCOMPILING_EMULATOR)
            set(_use_target TRUE)
        endif()
    endif()

    if(_use_target)
        set(${out_cmd} Wayland::Scanner PARENT_SCOPE)
        set(${out_dep} Wayland::Scanner PARENT_SCOPE)
        return()
    endif()

    if(WAYLAND_SCANNER_EXECUTABLE)
        set(${out_cmd} "${WAYLAND_SCANNER_EXECUTABLE}" PARENT_SCOPE)
        set(${out_dep} "${WAYLAND_SCANNER_EXECUTABLE}" PARENT_SCOPE)
        return()
    endif()

    find_program(_wp_host_scanner wayland-scanner NO_CMAKE_FIND_ROOT_PATH)
    if(_wp_host_scanner)
        set(${out_cmd} "${_wp_host_scanner}" PARENT_SCOPE)
        set(${out_dep} "${_wp_host_scanner}" PARENT_SCOPE)
        return()
    endif()

    message(FATAL_ERROR
        "wayland-protocols code generation requires wayland-scanner: define an executable target "
        "Wayland::Scanner, set WAYLAND_SCANNER_EXECUTABLE, or ensure wayland-scanner is on PATH.")
endfunction()

function(_wayland_protocols_resolve_xml out_xml xml_arg)
    if(IS_ABSOLUTE "${xml_arg}")
        set(_resolved "${xml_arg}")
    else()
        set(_datadir "")
        if(TARGET WaylandProtocols::WaylandProtocols)
            get_target_property(_datadir WaylandProtocols::WaylandProtocols WAYLAND_PROTOCOLS_DATADIR)
        endif()
        if(NOT _datadir AND DEFINED WAYLAND_PROTOCOLS_DATADIR)
            set(_datadir "${WAYLAND_PROTOCOLS_DATADIR}")
        endif()
        if(_datadir AND EXISTS "${_datadir}/${xml_arg}")
            set(_resolved "${_datadir}/${xml_arg}")
        elseif(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/${xml_arg}")
            set(_resolved "${CMAKE_CURRENT_SOURCE_DIR}/${xml_arg}")
        else()
            set(_resolved "${_datadir}/${xml_arg}")
        endif()
    endif()

    if(NOT EXISTS "${_resolved}")
        message(FATAL_ERROR "Wayland protocol XML not found: '${xml_arg}' (resolved to '${_resolved}')")
    endif()
    set(${out_xml} "${_resolved}" PARENT_SCOPE)
endfunction()

function(_wayland_protocols_generate_impl header_mode)
    cmake_parse_arguments(PARSE_ARGV 1 _wp
        "CORE_HEADERS"
        "TARGET;XML;OUT_HEADER;OUT_SOURCE;CODE_MODE;INCLUDE_VISIBILITY;SCANNER"
        "")

    if(NOT _wp_TARGET)
        message(FATAL_ERROR "wayland_protocols_generate_*: TARGET is required")
    endif()
    if(NOT _wp_XML)
        message(FATAL_ERROR "wayland_protocols_generate_*: XML is required")
    endif()

    _wayland_protocols_resolve_xml(_xml_path "${_wp_XML}")
    _wayland_protocols_resolve_scanner(_scanner_cmd _scanner_dep "${_wp_SCANNER}")

    cmake_path(GET _xml_path STEM _xml_stem)

    if(NOT _wp_CODE_MODE)
        set(_wp_CODE_MODE "private-code")
    endif()
    if(NOT _wp_CODE_MODE STREQUAL "private-code" AND NOT _wp_CODE_MODE STREQUAL "public-code")
        message(FATAL_ERROR "wayland_protocols_generate_*: CODE_MODE must be 'private-code' or 'public-code'")
    endif()

    if(NOT _wp_INCLUDE_VISIBILITY)
        set(_wp_INCLUDE_VISIBILITY "PRIVATE")
    endif()

    if(header_mode STREQUAL "client-header")
        set(_default_header_suffix "-client-protocol.h")
    else()
        set(_default_header_suffix "-server-protocol.h")
    endif()

    if(_wp_OUT_HEADER)
        if(IS_ABSOLUTE "${_wp_OUT_HEADER}")
            set(_out_header "${_wp_OUT_HEADER}")
        else()
            set(_out_header "${CMAKE_CURRENT_BINARY_DIR}/${_wp_OUT_HEADER}")
        endif()
    else()
        set(_out_header "${CMAKE_CURRENT_BINARY_DIR}/wayland-protocols/${_xml_stem}${_default_header_suffix}")
    endif()

    if(_wp_OUT_SOURCE)
        if(IS_ABSOLUTE "${_wp_OUT_SOURCE}")
            set(_out_source "${_wp_OUT_SOURCE}")
        else()
            set(_out_source "${CMAKE_CURRENT_BINARY_DIR}/${_wp_OUT_SOURCE}")
        endif()
    else()
        set(_out_source "${CMAKE_CURRENT_BINARY_DIR}/wayland-protocols/${_xml_stem}-protocol.c")
    endif()

    cmake_path(GET _out_header PARENT_PATH _header_dir)
    cmake_path(GET _out_source PARENT_PATH _source_dir)
    file(MAKE_DIRECTORY "${_header_dir}" "${_source_dir}")

    set(_header_args ${header_mode})
    if(_wp_CORE_HEADERS)
        list(APPEND _header_args -c)
    endif()

    cmake_path(GET _out_header FILENAME _header_name)
    cmake_path(GET _out_source FILENAME _source_name)

    add_custom_command(
        OUTPUT "${_out_header}"
        COMMAND ${_scanner_cmd} ${_header_args} "${_xml_path}" "${_out_header}"
        DEPENDS "${_xml_path}" ${_scanner_dep}
        COMMENT "Generating ${_header_name}"
        VERBATIM)

    add_custom_command(
        OUTPUT "${_out_source}"
        COMMAND ${_scanner_cmd} ${_wp_CODE_MODE} "${_xml_path}" "${_out_source}"
        DEPENDS "${_xml_path}" ${_scanner_dep}
        COMMENT "Generating ${_source_name}"
        VERBATIM)

    target_sources(${_wp_TARGET} PRIVATE "${_out_header}" "${_out_source}")
    target_include_directories(${_wp_TARGET} ${_wp_INCLUDE_VISIBILITY} "${_header_dir}")
endfunction()

# wayland_protocols_generate_client(
#     TARGET <target>
#     XML <path-relative-to-WAYLAND_PROTOCOLS_DATADIR-or-absolute>
#     [OUT_HEADER <header-path>]
#     [OUT_SOURCE <source-path>]
#     [CODE_MODE private-code|public-code]
#     [CORE_HEADERS]
#     [INCLUDE_VISIBILITY PRIVATE|PUBLIC|INTERFACE]
#     [SCANNER <target-or-executable>]
# )
function(wayland_protocols_generate_client)
    _wayland_protocols_generate_impl("client-header" ${ARGN})
endfunction()

# wayland_protocols_generate_server(
#     TARGET <target>
#     XML <path-relative-to-WAYLAND_PROTOCOLS_DATADIR-or-absolute>
#     [OUT_HEADER <header-path>]
#     [OUT_SOURCE <source-path>]
#     [CODE_MODE private-code|public-code]
#     [CORE_HEADERS]
#     [INCLUDE_VISIBILITY PRIVATE|PUBLIC|INTERFACE]
#     [SCANNER <target-or-executable>]
# )
function(wayland_protocols_generate_server)
    _wayland_protocols_generate_impl("server-header" ${ARGN})
endfunction()
