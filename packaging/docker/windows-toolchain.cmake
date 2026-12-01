# clang-cl cross toolchain (MSVC ABI). INCLUDE and LIB are set by windows.sh.
set(CMAKE_SYSTEM_NAME Windows)
set(CMAKE_SYSTEM_PROCESSOR AMD64)

set(CMAKE_C_COMPILER clang-cl)
set(CMAKE_CXX_COMPILER clang-cl)
set(CMAKE_C_COMPILER_TARGET x86_64-pc-windows-msvc)
set(CMAKE_CXX_COMPILER_TARGET x86_64-pc-windows-msvc)
set(CMAKE_LINKER lld-link)
set(CMAKE_AR llvm-lib)
set(CMAKE_RC_COMPILER llvm-rc)
set(CMAKE_MT llvm-mt)
set(CMAKE_RC_FLAGS_INIT "/C 65001")

# Narrowing is a warning for MSVC and an error for clang (desktop_webview_window).
set(CMAKE_CXX_FLAGS_INIT "/EHsc -Wno-c++11-narrowing")

set(CMAKE_TRY_COMPILE_CONFIGURATION Release)
