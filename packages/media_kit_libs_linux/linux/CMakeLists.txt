# This file is a part of media_kit (https://github.com/media-kit/media-kit).
#
# Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
# All rights reserved.
# Use of this source code is governed by MIT license that can be found in the LICENSE file.

cmake_minimum_required(VERSION 3.18)

# This option is read by the other packages which are part of package:media_kit.
option(MEDIA_KIT_LIBS_AVAILABLE "package:media_kit libraries are available." ON)

# This is the public option enabling dynamic linking on request of applications.
option(MIMALLOC_USE_STATIC_LIBS "Whether to prefer linking to mimalloc statically" ON)

set(PROJECT_NAME "media_kit_libs_linux")
project(${PROJECT_NAME} LANGUAGES CXX)

if(MIMALLOC_USE_STATIC_LIBS)

  # We use the mimalloc's object file (mimalloc.o) & link the final executable with it.
  # This ensures that the standard malloc interface resolves to the mimalloc library.
  #
  # Refer to "Static Override" section in mimalloc's documentation:
  # https://github.com/microsoft/mimalloc#static-override
  function(download_and_verify url md5 locationForArchive)
    # Check if the archive exists.
    if(EXISTS "${locationForArchive}")
      file(MD5 "${locationForArchive}" ARCHIVE_MD5)

      # If MD5 doesn't match, delete the archive to download again.
      if(NOT md5 STREQUAL ARCHIVE_MD5)
        file(REMOVE "${locationForArchive}")
        message(STATUS "MD5 mismatch. File deleted.")
      endif()
    endif()

    # Download the archive if it doesn't exist.
    if(NOT EXISTS "${locationForArchive}")
      message(STATUS "Downloading archive from ${url}...")
      file(DOWNLOAD "${url}" "${locationForArchive}")
      message(STATUS "Downloaded archive to ${locationForArchive}.")

      # Verify MD5 of the newly downloaded file.
      file(MD5 "${locationForArchive}" ARCHIVE_MD5)

      if(md5 STREQUAL ARCHIVE_MD5)
        message(STATUS "${locationForArchive} Verification successful.")
      else()
        message(FATAL_ERROR "${locationForArchive} Integrity check failed, please try to rebuild project again.")
      endif()
    endif()
  endfunction()

  # ------------------------------------------------------------------------------
  set(MIMALLOC "mimalloc-2.1.2.tar.gz")

  set(MIMALLOC_URL "https://github.com/microsoft/mimalloc/archive/refs/tags/v2.1.2.tar.gz")
  set(MIMALLOC_MD5 "5179c8f5cf1237d2300e2d8559a7bc55")

  set(MIMALLOC_ARCHIVE "${CMAKE_BINARY_DIR}/${MIMALLOC}")
  set(MIMALLOC_SRC "${CMAKE_BINARY_DIR}/mimalloc")

  download_and_verify(
    ${MIMALLOC_URL}
    ${MIMALLOC_MD5}
    ${MIMALLOC_ARCHIVE}
  )

  function(check_directory_exists_and_not_empty dir result_var)
    # Check if the directory exists
    if(EXISTS "${dir}")
      # Check if the directory is not empty
      file(GLOB dir_contents "${dir}/*")

      if(dir_contents)
        set(${result_var} TRUE PARENT_SCOPE)
      else()
        set(${result_var} FALSE PARENT_SCOPE)
        message(STATUS "Directory ${dir} exists but is empty!")
      endif()
    else()
      set(${result_var} FALSE PARENT_SCOPE)
      message(STATUS "Directory ${dir} does not exist!")
    endif()
  endfunction()

  # Extract
  # https://stackoverflow.com/a/19859882/12825435
  set(MIMALLOC_LIB "${MIMALLOC_SRC}/out/release/mimalloc.o" CACHE INTERNAL "")

  check_directory_exists_and_not_empty(${MIMALLOC_SRC} MIMALLOC_VALID)

  if(NOT MIMALLOC_VALID)
    message(STATUS "Extracting ${MIMALLOC}...")
    make_directory("${MIMALLOC_SRC}")
    add_custom_command(
      OUTPUT ${MIMALLOC_LIB}
      COMMAND "${CMAKE_COMMAND}" -E tar xzf "${MIMALLOC_ARCHIVE}"

      # add_subdirectory() is too much work. Alternatively building it through command line.
      COMMAND "mkdir" "-p" "out/release"
      COMMAND "cd" "out/release"
      COMMAND "${CMAKE_COMMAND}" "../../mimalloc-2.1.2"
      COMMAND "make"
      WORKING_DIRECTORY "${MIMALLOC_SRC}"
    )
  endif()

  add_custom_target("MIMALLOC_TARGET" ALL DEPENDS ${MIMALLOC_LIB})

else()

  find_library(MIMALLOC_PATH "libmimalloc.so")
  if(MIMALLOC_PATH)
    set(MIMALLOC_LIB "${MIMALLOC_PATH}" CACHE INTERNAL "")
  endif()

endif()

unset(MIMALLOC_USE_STATIC_LIBS CACHE)

# ------------------------------------------------------------------------------
# Sentorr: libmpv + shared FFmpeg from https://github.com/SenZmaKi/sentorr_media_libs.
# The prefix tarball is downloaded (or taken from SENTORR_MEDIA_LIBS_LINUX_PREFIX)
# and put on PKG_CONFIG_PATH for this configure run, so media_kit_video's
# pkg_check_modules(mpv) finds it. scripts/update_packages.sh rewrites the
# release tag and checksums.
set(SENTORR_MEDIA_LIBS_TAG "v0.1.0-pre.1")
set(SENTORR_MEDIA_LIBS_SHA256_x86_64 "0000000000000000000000000000000000000000000000000000000000000000")
set(SENTORR_MEDIA_LIBS_SHA256_aarch64 "0000000000000000000000000000000000000000000000000000000000000000")

if(DEFINED ENV{SENTORR_MEDIA_LIBS_LINUX_PREFIX})
  set(SENTORR_MEDIA_LIBS_PREFIX "$ENV{SENTORR_MEDIA_LIBS_LINUX_PREFIX}")
else()
  if(CMAKE_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64|ARM64)$")
    set(SENTORR_MEDIA_LIBS_ARCH "aarch64")
  else()
    set(SENTORR_MEDIA_LIBS_ARCH "x86_64")
  endif()
  set(SENTORR_MEDIA_LIBS_SHA256 "${SENTORR_MEDIA_LIBS_SHA256_${SENTORR_MEDIA_LIBS_ARCH}}")
  set(SENTORR_MEDIA_LIBS_ASSET "sentorr-media-libs-linux-${SENTORR_MEDIA_LIBS_ARCH}.tar.gz")
  set(SENTORR_MEDIA_LIBS_URL "https://github.com/SenZmaKi/sentorr_media_libs/releases/download/${SENTORR_MEDIA_LIBS_TAG}/${SENTORR_MEDIA_LIBS_ASSET}")
  set(SENTORR_MEDIA_LIBS_ARCHIVE "${CMAKE_BINARY_DIR}/${SENTORR_MEDIA_LIBS_TAG}-${SENTORR_MEDIA_LIBS_ASSET}")
  set(SENTORR_MEDIA_LIBS_ROOT "${CMAKE_BINARY_DIR}/sentorr-media-libs-${SENTORR_MEDIA_LIBS_ARCH}")
  set(SENTORR_MEDIA_LIBS_PREFIX "${SENTORR_MEDIA_LIBS_ROOT}/sentorr-media-libs")
  set(SENTORR_MEDIA_LIBS_STAMP "${SENTORR_MEDIA_LIBS_ROOT}/.sha256")

  if(EXISTS "${SENTORR_MEDIA_LIBS_ARCHIVE}")
    file(SHA256 "${SENTORR_MEDIA_LIBS_ARCHIVE}" SENTORR_MEDIA_LIBS_ARCHIVE_SHA256)
    if(NOT SENTORR_MEDIA_LIBS_ARCHIVE_SHA256 STREQUAL SENTORR_MEDIA_LIBS_SHA256)
      file(REMOVE "${SENTORR_MEDIA_LIBS_ARCHIVE}")
    endif()
  endif()
  if(NOT EXISTS "${SENTORR_MEDIA_LIBS_ARCHIVE}")
    message(STATUS "Downloading ${SENTORR_MEDIA_LIBS_URL}...")
    file(DOWNLOAD "${SENTORR_MEDIA_LIBS_URL}" "${SENTORR_MEDIA_LIBS_ARCHIVE}"
      EXPECTED_HASH SHA256=${SENTORR_MEDIA_LIBS_SHA256}
      TLS_VERIFY ON
      STATUS SENTORR_MEDIA_LIBS_DOWNLOAD_STATUS)
    list(GET SENTORR_MEDIA_LIBS_DOWNLOAD_STATUS 0 SENTORR_MEDIA_LIBS_DOWNLOAD_CODE)
    if(NOT SENTORR_MEDIA_LIBS_DOWNLOAD_CODE EQUAL 0)
      file(REMOVE "${SENTORR_MEDIA_LIBS_ARCHIVE}")
      message(FATAL_ERROR "Failed to download ${SENTORR_MEDIA_LIBS_URL}: ${SENTORR_MEDIA_LIBS_DOWNLOAD_STATUS}")
    endif()
  endif()

  set(SENTORR_MEDIA_LIBS_EXTRACTED_SHA256 "")
  if(EXISTS "${SENTORR_MEDIA_LIBS_STAMP}")
    file(READ "${SENTORR_MEDIA_LIBS_STAMP}" SENTORR_MEDIA_LIBS_EXTRACTED_SHA256)
  endif()
  if(NOT SENTORR_MEDIA_LIBS_EXTRACTED_SHA256 STREQUAL SENTORR_MEDIA_LIBS_SHA256)
    file(REMOVE_RECURSE "${SENTORR_MEDIA_LIBS_ROOT}")
    file(ARCHIVE_EXTRACT INPUT "${SENTORR_MEDIA_LIBS_ARCHIVE}" DESTINATION "${SENTORR_MEDIA_LIBS_ROOT}")
    file(WRITE "${SENTORR_MEDIA_LIBS_STAMP}" "${SENTORR_MEDIA_LIBS_SHA256}")
  endif()
endif()

if(NOT EXISTS "${SENTORR_MEDIA_LIBS_PREFIX}/lib/pkgconfig/mpv.pc")
  message(FATAL_ERROR "sentorr_media_libs prefix not found at ${SENTORR_MEDIA_LIBS_PREFIX}")
endif()
# Environment changes persist for the rest of this CMake run, including the
# media_kit_video plugin that is configured after this one.
set(ENV{PKG_CONFIG_PATH} "${SENTORR_MEDIA_LIBS_PREFIX}/lib/pkgconfig:$ENV{PKG_CONFIG_PATH}")
file(GLOB SENTORR_MEDIA_LIBS_LIBRARIES "${SENTORR_MEDIA_LIBS_PREFIX}/lib/lib*.so.*")

# ------------------------------------------------------------------------------
set(PLUGIN_NAME "media_kit_libs_linux_plugin")

add_library(
  ${PLUGIN_NAME} SHARED
  "media_kit_libs_linux_plugin.cc"
)

apply_standard_settings(${PLUGIN_NAME})
set_target_properties(${PLUGIN_NAME} PROPERTIES CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)

target_include_directories(
  ${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include"
)

target_link_libraries(${PLUGIN_NAME} PRIVATE flutter)

set(
  media_kit_libs_linux_bundled_libraries
  ${SENTORR_MEDIA_LIBS_LIBRARIES}
  PARENT_SCOPE
)
