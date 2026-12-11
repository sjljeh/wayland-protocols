# CMake build for wayland-protocols, coexisting alongside meson.build.
#
# Exposes:
#   WaylandProtocols::WaylandProtocols   INTERFACE target with target property WAYLAND_PROTOCOLS_DATADIR
#                                        pointing to the source tree (add_subdirectory) or installed datadir
#                                        (find_package(WaylandProtocols)).
#   wayland_protocols_generate_client()  CMake helper function (also wayland_protocols_generate_server())
#                                        to run Wayland::Scanner / WAYLAND_SCANNER_EXECUTABLE on protocol XMLs.
#
# Options:
#   WAYLAND_PROTOCOLS_INSTALL               Install XML files, pkg-config file, and CMake package
#                                           (defaults to PROJECT_IS_TOP_LEVEL).
#   WAYLAND_PROTOCOLS_INSTALL_EXPERIMENTAL  Also install experimental/ protocol XMLs (default OFF, matching Meson).

cmake_minimum_required(VERSION 3.27...4.3)

# Single source of truth for version: project() in meson.build.
file(READ "${CMAKE_CURRENT_LIST_DIR}/meson.build" _wp_meson_build)
if(NOT _wp_meson_build MATCHES "project\\([^)]*version:[ \t]*'([0-9]+\\.[0-9]+(\\.[0-9]+)?)'")
    message(FATAL_ERROR "Could not read the wayland-protocols version from meson.build")
endif()
set(_wp_version "${CMAKE_MATCH_1}")
unset(_wp_meson_build)

project(wayland-protocols
    VERSION ${_wp_version}
    DESCRIPTION "Wayland protocol specifications"
    HOMEPAGE_URL "https://wayland.freedesktop.org/"
    LANGUAGES NONE)

include(CMakePackageConfigHelpers)

# Avoid GNUInstallDirs warning on LANGUAGES NONE while honoring any parent-defined CMAKE_INSTALL_DATADIR.
if(NOT DEFINED CMAKE_INSTALL_DATADIR)
    set(CMAKE_INSTALL_DATADIR "share" CACHE PATH "Read-only architecture-independent data")
endif()

option(WAYLAND_PROTOCOLS_INSTALL
       "Install wayland-protocols XML files, pkg-config file, and CMake package"
       ${PROJECT_IS_TOP_LEVEL})
option(WAYLAND_PROTOCOLS_INSTALL_EXPERIMENTAL
       "Install experimental Wayland protocol XML files in addition to stable/staging/unstable"
       OFF)

add_library(wayland-protocols INTERFACE)
add_library(WaylandProtocols::WaylandProtocols ALIAS wayland-protocols)
set_target_properties(wayland-protocols PROPERTIES
    EXPORT_NAME WaylandProtocols
    WAYLAND_PROTOCOLS_DATADIR "${CMAKE_CURRENT_SOURCE_DIR}")

# Provide reusable code-generation helpers both when used via add_subdirectory() and when installed.
include("${CMAKE_CURRENT_LIST_DIR}/cmake/WaylandProtocolsHelpers.cmake")

if(NOT WAYLAND_PROTOCOLS_INSTALL)
    return()
endif()

set(WAYLAND_PROTOCOLS_INSTALL_DATADIR "${CMAKE_INSTALL_DATADIR}/wayland-protocols")
set(_wp_package_dir "${CMAKE_INSTALL_DATADIR}/cmake/WaylandProtocols")

set(_wp_install_trees stable staging unstable)
if(WAYLAND_PROTOCOLS_INSTALL_EXPERIMENTAL)
    list(APPEND _wp_install_trees experimental)
endif()

foreach(_wp_tree IN LISTS _wp_install_trees)
    file(GLOB_RECURSE _wp_xmls RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}" "${CMAKE_CURRENT_SOURCE_DIR}/${_wp_tree}/*.xml")
    foreach(_wp_xml IN LISTS _wp_xmls)
        cmake_path(GET _wp_xml PARENT_PATH _wp_xml_dir)
        install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/${_wp_xml}"
                DESTINATION "${WAYLAND_PROTOCOLS_INSTALL_DATADIR}/${_wp_xml_dir}")
    endforeach()
endforeach()

install(TARGETS wayland-protocols EXPORT WaylandProtocolsTargets)
install(EXPORT WaylandProtocolsTargets
        NAMESPACE WaylandProtocols::
        DESTINATION "${_wp_package_dir}")

configure_package_config_file(
    "${CMAKE_CURRENT_LIST_DIR}/cmake/WaylandProtocolsConfig.cmake.in"
    "${CMAKE_CURRENT_BINARY_DIR}/WaylandProtocolsConfig.cmake"
    INSTALL_DESTINATION "${_wp_package_dir}"
    PATH_VARS WAYLAND_PROTOCOLS_INSTALL_DATADIR)

write_basic_package_version_file(
    "${CMAKE_CURRENT_BINARY_DIR}/WaylandProtocolsConfigVersion.cmake"
    VERSION "${PROJECT_VERSION}"
    COMPATIBILITY SameMajorVersion
    ARCH_INDEPENDENT)

install(FILES
    "${CMAKE_CURRENT_BINARY_DIR}/WaylandProtocolsConfig.cmake"
    "${CMAKE_CURRENT_BINARY_DIR}/WaylandProtocolsConfigVersion.cmake"
    "${CMAKE_CURRENT_LIST_DIR}/cmake/WaylandProtocolsHelpers.cmake"
    DESTINATION "${_wp_package_dir}")

# Data-only pkg-config file, matching meson.build.
block()
    set(_wp_prefix "${CMAKE_INSTALL_PREFIX}")
    if(IS_ABSOLUTE "${CMAKE_INSTALL_DATADIR}")
        set(_wp_datarootdir "${CMAKE_INSTALL_DATADIR}")
    else()
        set(_wp_datarootdir "\${prefix}/${CMAKE_INSTALL_DATADIR}")
    endif()
    set(_wp_pc_content
        "prefix=${_wp_prefix}\n"
        "datarootdir=${_wp_datarootdir}\n"
        "pkgdatadir=\${pc_sysrootdir}\${datarootdir}/wayland-protocols\n"
        "\n"
        "Name: Wayland Protocols\n"
        "Description: Wayland protocol files\n"
        "Version: ${PROJECT_VERSION}\n")
    string(CONCAT _wp_pc_text ${_wp_pc_content})
    file(GENERATE OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/wayland-protocols.pc" CONTENT "${_wp_pc_text}")
endblock()
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/wayland-protocols.pc"
        DESTINATION "${CMAKE_INSTALL_DATADIR}/pkgconfig")
