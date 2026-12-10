@echo off
setlocal
set LOG=E:\DSH\eval\build-tab2.log
set SRC=E:\Strata\src\Strata-rdna3-main
set BLD=E:\Strata\build-tab2
set SDK=E:\Strata\src\.rocm-1010\Lib\site-packages\_rocm_sdk_devel
set CLANG=%SDK%\lib\llvm\bin\clang++.exe
set NINJA=E:\Strata\data\terminal\current\python\Scripts\ninja.exe

call "D:\C++\VC\Auxiliary\Build\vcvars64.bat" >nul 2>&1
if errorlevel 1 (
  echo [%TIME%] vcvars64 FAILED >> "%LOG%"
  exit /b 1
)
set PATH=D:\C++\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin;E:\Strata\data\terminal\current\python\Scripts;%PATH%

echo [%TIME%] vcvars ok, configure start >> "%LOG%"
cmake -B "%BLD%" -S "%SRC%" -G Ninja ^
  -DCMAKE_BUILD_TYPE=Release ^
  -DCMAKE_CXX_COMPILER="%CLANG%" ^
  -DCMAKE_HIP_COMPILER="%CLANG%" ^
  -DCMAKE_PREFIX_PATH="%SDK%" ^
  -DCMAKE_MAKE_PROGRAM="%NINJA%" ^
  -DCMAKE_CXX_FLAGS="-Wno-invalid-specialization -DSTRATA_NO_HSA=1 -DSTRATA_HIP_NAME_SHIM=1" ^
  -DCMAKE_HIP_FLAGS="--rocm-path=%SDK% --rocm-device-lib-path=%SDK%\lib\llvm\amdgcn\bitcode -Wno-invalid-specialization" ^
  -DGPU_TARGETS=gfx1100 ^
  -DSTRATA_ENABLE_HIP=ON ^
  -DSTRATA_ENABLE_CUDA=OFF ^
  -DSTRATA_ENABLE_SYCL=OFF ^
  -DSTRATA_BUILD_TESTS=OFF ^
  -DSTRATA_BUILD_CONVERSATION_TESTS=OFF ^
  -DSTRATA_WERROR=OFF ^
  -DSTRATA_GGML_DIR=E:/Strata/src/llama.cpp-3cf03257f219afbe7334045ff7c6a06ac68c627d ^
  -DSTRATA_ROCWMMA_INCLUDE_DIR=E:/Strata/src/rocWMMA-1ab208f49945c38626b79e3f0c284d65ac44a781/library/include ^
  -DSTRATA_PLE_FIXTURE_DIR=E:/Strata/src/Strata-rdna3-main/bench/micro ^
  -DSTRATA_MMQ_KQUANTS=ON ^
  -DSTRATA_MMQ_TQ_OVERLAY=ON ^
  -DSTRATA_MMQ_TAB=ON ^
  -DSTRATA_ORCA_Q4KS_MMQ=ON ^
  -DSTRATA_NATIVE_EXPERTS=ON ^
  -DSTRATA_PORTABLE=ON ^
  -DSTRATA_PREFILL_MMQ=ON >> "%LOG%" 2>&1
if errorlevel 1 (
  echo [%TIME%] configure FAILED >> "%LOG%"
  exit /b 1
)
echo [%TIME%] configure ok, build start >> "%LOG%"
cmake --build "%BLD%" --target strata -j 12 >> "%LOG%" 2>&1
if errorlevel 1 (
  echo [%TIME%] build FAILED >> "%LOG%"
  exit /b 1
)
echo [%TIME%] build ok >> "%LOG%"
dir /b "%BLD%\strata*.exe" >> "%LOG%" 2>&1
endlocal
