# 仓库内可复现的 Windows 插件编译期补丁（不修改 pub cache）。

function(litang_write_if_changed DEST_FILE CONTENT)
  if(EXISTS "${DEST_FILE}")
    file(READ "${DEST_FILE}" _existing)
    if(_existing STREQUAL "${CONTENT}")
      return()
    endif()
  endif()
  get_filename_component(_parent "${DEST_FILE}" DIRECTORY)
  file(MAKE_DIRECTORY "${_parent}")
  file(WRITE "${DEST_FILE}" "${CONTENT}")
endfunction()

function(litang_replace_target_source TARGET_NAME BASENAME NEW_FILE INCLUDE_DIR)
  get_target_property(_srcs "${TARGET_NAME}" SOURCES)
  if(NOT _srcs)
    message(FATAL_ERROR "[litang] Target ${TARGET_NAME} has no SOURCES property")
  endif()
  set(_updated_srcs)
  set(_replaced FALSE)
  foreach(_src IN LISTS _srcs)
    if(_src MATCHES "(^|/|\\\\)${BASENAME}$")
      list(APPEND _updated_srcs "${NEW_FILE}")
      set(_replaced TRUE)
    else()
      list(APPEND _updated_srcs "${_src}")
    endif()
  endforeach()
  if(NOT _replaced)
    message(FATAL_ERROR "[litang] Failed to find ${BASENAME} in target ${TARGET_NAME}")
  endif()
  set_target_properties("${TARGET_NAME}" PROPERTIES SOURCES "${_updated_srcs}")
  target_include_directories("${TARGET_NAME}" PRIVATE "${INCLUDE_DIR}")
endfunction()

function(litang_apply_checked_replacement CONTENT_VAR OLD_STR NEW_STR LABEL)
  set(_text "${${CONTENT_VAR}}")
  string(FIND "${_text}" "${OLD_STR}" _pos)
  if(_pos EQUAL -1)
    message(FATAL_ERROR "[litang] Patch pattern not found (${LABEL})")
  endif()
  string(REPLACE "${OLD_STR}" "${NEW_STR}" _text "${_text}")
  set(${CONTENT_VAR} "${_text}" PARENT_SCOPE)
endfunction()

# 1. flutter_local_notifications_windows: 防止 C++ / WinRT 异常穿透 FFI 导致进程闪退
if(TARGET flutter_local_notifications_windows)
  set(_fln_src_dir "${CMAKE_CURRENT_SOURCE_DIR}/flutter/ephemeral/.plugin_symlinks/flutter_local_notifications_windows/src")
  set(_fln_patch_file "${CMAKE_CURRENT_SOURCE_DIR}/patches/flutter_local_notifications_windows_ffi_api.cpp")
  if(NOT EXISTS "${_fln_patch_file}")
    message(FATAL_ERROR "[litang] Missing patch file: ${_fln_patch_file}")
  endif()
  litang_replace_target_source(
    flutter_local_notifications_windows
    "ffi_api\\.cpp"
    "${_fln_patch_file}"
    "${_fln_src_dir}"
  )
  message(STATUS "[litang] Applied FFI exception guard to flutter_local_notifications_windows")
endif()

# 2. flutter_secure_storage_windows_plugin: 捕获 std::exception、修复路径与缓冲边界
if(TARGET flutter_secure_storage_windows_plugin)
  set(_fss_src_dir "${CMAKE_CURRENT_SOURCE_DIR}/flutter/ephemeral/.plugin_symlinks/flutter_secure_storage_windows/windows")
  set(_fss_orig "${_fss_src_dir}/flutter_secure_storage_windows_plugin.cpp")
  if(NOT EXISTS "${_fss_orig}")
    message(FATAL_ERROR "[litang] Missing plugin source: ${_fss_orig}")
  endif()
  file(READ "${_fss_orig}" _fss_code)

  litang_apply_checked_replacement(
    _fss_code
    "      LPWSTR appdataPath;\n      std::wostringstream stream;\n\n      SHGetKnownFolderPath(FOLDERID_RoamingAppData,KF_FLAG_DEFAULT,NULL,&appdataPath);"
    "      LPWSTR appdataPath = NULL;\n      std::wostringstream stream;"
    "fss:init-appdata"
  )
  litang_apply_checked_replacement(
    _fss_code
    "          stream << appdataPath << \"\\\\\" << companyName << \"\\\\\" << productName;"
    "          if (FAILED(SHGetKnownFolderPath(FOLDERID_RoamingAppData, KF_FLAG_DEFAULT, NULL, &appdataPath)) || appdataPath == NULL) {\n              free(infoBuffer);\n              return ERROR_PATH_NOT_FOUND;\n          }\n          stream << appdataPath << L\"\\\\\" << companyName << L\"\\\\\" << productName;\n          CoTaskMemFree(appdataPath);\n          appdataPath = NULL;"
    "fss:known-folder"
  )
  litang_apply_checked_replacement(
    _fss_code
    "    catch (DWORD e)\n    {\n      auto str_code = this->GetErrorString(e);\n      result->Error(\"Exception encountered: \" + str_code, method);\n    }"
    "    catch (DWORD e)\n    {\n      auto str_code = this->GetErrorString(e);\n      result->Error(\"Exception encountered: \" + str_code, method);\n    }\n    catch (const std::exception &e)\n    {\n      result->Error(\"Exception encountered: \" + std::string(e.what()), method);\n    }\n    catch (...)\n    {\n      result->Error(\"Unknown native exception\", method);\n    }"
    "fss:catch-std-exception"
  )
  litang_apply_checked_replacement(
    _fss_code
    "              auto val = std::string((char*)pcred->CredentialBlob);"
    "              auto val = std::string(reinterpret_cast<const char*>(pcred->CredentialBlob), pcred->CredentialBlobSize);\n              while (!val.empty() && val.back() == '\\0') {\n                  val.pop_back();\n              }"
    "fss:cred-blob-len"
  )
  litang_apply_checked_replacement(
    _fss_code
    "      fileSize = fs.tellg();\n      fs.seekg(0, std::ios::beg);"
    "      fileSize = fs.tellg();\n      if (fileSize <= 0) {\n          fs.close();\n          goto cleanup;\n      }\n      fs.seekg(0, std::ios::beg);"
    "fss:file-size-check"
  )
  litang_apply_checked_replacement(
    _fss_code
    "      returnVal = (char*)plaintext;"
    "      {\n          std::string decoded(reinterpret_cast<const char*>(plaintext), static_cast<size_t>(bytesWritten));\n          while (!decoded.empty() && decoded.back() == '\\0') {\n              decoded.pop_back();\n          }\n          returnVal = std::move(decoded);\n      }"
    "fss:plaintext-len"
  )

  set(_fss_patched "${CMAKE_CURRENT_BINARY_DIR}/patched_plugins/flutter_secure_storage_windows/flutter_secure_storage_windows_plugin.cpp")
  litang_write_if_changed("${_fss_patched}" "${_fss_code}")
  litang_replace_target_source(
    flutter_secure_storage_windows_plugin
    "flutter_secure_storage_windows_plugin\\.cpp"
    "${_fss_patched}"
    "${_fss_src_dir}"
  )
  message(STATUS "[litang] Applied safety patch to flutter_secure_storage_windows_plugin")
endif()

# 3. flutter_timezone_plugin: 修复漏 return 导致的未初始化栈内存读取与重复回调崩溃
if(TARGET flutter_timezone_plugin)
  set(_ftz_src_dir "${CMAKE_CURRENT_SOURCE_DIR}/flutter/ephemeral/.plugin_symlinks/flutter_timezone/windows")
  set(_ftz_orig "${_ftz_src_dir}/flutter_timezone_plugin.cpp")
  if(NOT EXISTS "${_ftz_orig}")
    message(FATAL_ERROR "[litang] Missing plugin source: ${_ftz_orig}")
  endif()
  file(READ "${_ftz_orig}" _ftz_code)

  litang_apply_checked_replacement(
    _ftz_code
    "        DYNAMIC_TIME_ZONE_INFORMATION tzInfo;\n        GetDynamicTimeZoneInformation(&tzInfo);\n\n        // Get the user's region\n        wchar_t geoBuffer[4];"
    "        DYNAMIC_TIME_ZONE_INFORMATION tzInfo{};\n        GetDynamicTimeZoneInformation(&tzInfo);\n\n        // Get the user's region\n        wchar_t geoBuffer[4]{};"
    "ftz:zero-init-tzinfo"
  )
  litang_apply_checked_replacement(
    _ftz_code
    "        UErrorCode status = U_ZERO_ERROR;\n        UChar buffer[128];"
    "        UErrorCode status = U_ZERO_ERROR;\n        UChar buffer[128]{};"
    "ftz:zero-init-buffer"
  )
  litang_apply_checked_replacement(
    _ftz_code
    "        if (length == 0) {\n            // No mapping found between Windows and IANA time zone ids\n            result->Success(flutter::EncodableValue(std::string(UCAL_UNKNOWN_ZONE_ID)));\n        }"
    "        if (U_FAILURE(status) || length <= 0 || length >= static_cast<int32_t>(ARRAYSIZE(buffer))) {\n            // No mapping found between Windows and IANA time zone ids\n            result->Success(flutter::EncodableValue(std::string(UCAL_UNKNOWN_ZONE_ID)));\n            return;\n        }"
    "ftz:missing-return-local"
  )
  litang_apply_checked_replacement(
    _ftz_code
    "        if (U_FAILURE(status)) {\n            result->Error(std::string(u_errorName(status)), \"Could not fetch available timezones.\");\n        }"
    "        if (U_FAILURE(status)) {\n            result->Error(std::string(u_errorName(status)), \"Could not fetch available timezones.\");\n            return;\n        }"
    "ftz:missing-return-available"
  )

  set(_ftz_patched "${CMAKE_CURRENT_BINARY_DIR}/patched_plugins/flutter_timezone/flutter_timezone_plugin.cpp")
  litang_write_if_changed("${_ftz_patched}" "${_ftz_code}")
  litang_replace_target_source(
    flutter_timezone_plugin
    "flutter_timezone_plugin\\.cpp"
    "${_ftz_patched}"
    "${_ftz_src_dir}"
  )
  message(STATUS "[litang] Applied missing-return fix to flutter_timezone_plugin")
endif()
