#!/bin/bash
set -ex

# scalapack.pc requires the pkg-config modules mpi, lapack, and blas which are not provided
# by conda-forge (only mpich.pc/ompi.pc and openblas.pc), thus provide them via a shim directory.
# The mpi module is left empty, because MPI is linked via FindMPI and mpich.pc would add libraries
# like -lfabric whose unversioned libfabric.so is not present in the host environment.
mkdir -p "${SRC_DIR}/pc-shim"
cat > "${SRC_DIR}/pc-shim/mpi.pc" << EOF
Name: mpi
Description: MPI (linked via CMake FindMPI)
Version: 0
EOF
ln -sf "${PREFIX}/lib/pkgconfig/openblas.pc" "${SRC_DIR}/pc-shim/lapack.pc"
ln -sf "${PREFIX}/lib/pkgconfig/openblas.pc" "${SRC_DIR}/pc-shim/blas.pc"
export PKG_CONFIG_PATH="${SRC_DIR}/pc-shim:${PKG_CONFIG_PATH}"

# On macOS the GNU Fortran runtime (libgfortran, libemutls_w, libheapt_w, ...)
# lives under a gcc-version-specific subdirectory that is not on the default
# linker search path.
if [[ "$(uname)" == "Darwin" ]]; then
  GFORTRAN_LIBDIR="$(dirname "$("${FC}" -print-file-name=libgfortran.dylib)")"
  export LDFLAGS="${LDFLAGS} -L${GFORTRAN_LIBDIR}"
fi

# FindMPI cannot execute its try_run() checks when cross-compiling
if [[ "${CONDA_BUILD_CROSS_COMPILATION:-}" == "1" ]]; then
  CMAKE_ARGS="${CMAKE_ARGS} -DMPI_RUN_RESULT_C_libver_mpi_normal=0 -DMPI_RUN_RESULT_C_libver_mpi_normal__TRYRUN_OUTPUT="
  CMAKE_ARGS="${CMAKE_ARGS} -DMPI_RUN_RESULT_CXX_libver_mpi_normal=0 -DMPI_RUN_RESULT_CXX_libver_mpi_normal__TRYRUN_OUTPUT="
fi

# The Release build type uses -march=native which would tie the binaries to the CPU of the build host
CMAKE_ARGS="${CMAKE_ARGS} -DCMAKE_BUILD_TYPE=Generic"

# conda-forge's cross-compiled elpa 2026.02.002 for osx-arm64 returns NaN for larger matrices;
# fall back to ScaLAPACK on osx-arm64 until elpa is fixed upstream.
if [[ "${target_platform}" == "osx-arm64" ]]; then
  CP2K_USE_ELPA="OFF"
else
  CP2K_USE_ELPA="ON"
fi

# Build CP2K
# CMAKE_INSTALL_LIBDIR needs the PATH type, because the untyped value from CMAKE_ARGS
# would be turned into a path relative to the work dir by the CACHE PATH definition of CP2K
cmake -B build -S . \
  ${CMAKE_ARGS} \
  -DCMAKE_INSTALL_LIBDIR:PATH="lib" \
  -DCP2K_BLAS_VENDOR="OpenBLAS" \
  -DCP2K_USE_EVERYTHING="OFF" \
  -DCP2K_USE_COSMA="ON" \
  -DCP2K_USE_DFTD4="OFF" \
  -DCP2K_USE_ELPA="${CP2K_USE_ELPA}" \
  -DCP2K_USE_FFTW3="ON" \
  -DCP2K_USE_HDF5="ON" \
  -DCP2K_USE_LIBINT2="ON" \
  -DCP2K_USE_LIBTORCH="ON" \
  -DCP2K_USE_LIBXC="ON" \
  -DCP2K_USE_LIBXS="ON" \
  -DCP2K_USE_LIBXSMM="ON" \
  -DCP2K_USE_MPI="ON" \
  -DCP2K_USE_MPI_F08="ON" \
  -DCP2K_USE_PLUMED="ON" \
  -DCP2K_USE_SIRIUS="ON" \
  -DCP2K_USE_SPGLIB="ON" \
  -DCP2K_USE_SPLA="ON" \
  -DCP2K_USE_TBLITE="OFF" \
  -DCP2K_USE_TREXIO="ON" \
  -GNinja
cmake --build build --parallel "${CPU_COUNT}"
cmake --install build

ln -sf cp2k.psmp "${PREFIX}/bin/cp2k"
