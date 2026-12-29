cmake_minimum_required(VERSION 3.30)

set(CMAKE_CONFIGURATION_TYPES "Debug;Release" CACHE STRING "" FORCE)

project(SWAN LANGUAGES Fortran)

include(CTest)

enable_language(Fortran C CXX)

include(functions.cmake)
include(CTest)

#
# Handle command line options
option(USE_MPI "Use MPI for parallel computing" OFF)
option(PRECISION "Use single/double precision" SINGLE)
option(TIMING "Timing info in output" OFF)

if(USE_MPI)
    message("with MPI")
    set(CMAKE_Fortran_COMPILER mpiifx)
    set(MPI_SWITCH -mpi)
else()
    set(MPI_SWITCH)
endif(USE_MPI)

message("-- Precision: ${PRECISION}")

#
# Performance optimization,
# Introduced when switching to compiler Intel2024.2_IFX:
# OpenMP:
#     Windows:                  /arch:CORE-AVX2 /Qftz
#     Linux  :  NO fp=source    -arch CORE-AVX2  -ftz
# MPI:
#     Linux  :  NO fp=source    -arch CORE-AVX2
#

if(UNIX)
    if(PRECISION STREQUAL "DOUBLE")
        set(r8flag "-r8")
    else()
        set(r8flag "")
    endif()
    if(CMAKE_Fortran_COMPILER_ID MATCHES "GNU")
        if(NOT USE_MPI)
            set(openmp_flag1 " ${r8flag} -fopenmp -ffree-line-length-none -fallow-argument-mismatch ")
        else()
            set(openmp_flag1 " ${r8flag} -ffree-line-length-none  ")
        endif()
        set(openmp_flag2)
    else()
        if(NOT USE_MPI)
            set(openmp_flag1 " ${r8flag} -qopenmp -arch CORE-AVX2 -ftz ")
            set(openmp_flag2 -qopenmp)
        else()
            set(openmp_flag1 " ${r8flag} -arch CORE-AVX2 ")
            set(openmp_flag2)
        endif()
    endif()
    set(CMAKE_Fortran_FLAGS "${openmp_flag1} -diag-disable=8291 ")
    set(CMAKE_Fortran_FLAGS_RELEASE "-O3")
    set(CMAKE_Fortran_FLAGS_RELWITHDEBINFO "-O3 -g")
    set(OS_SWITCH -unix)
else()
    if(PRECISION STREQUAL "DOUBLE")
        set(r8flag "/real-size:64")
    else()
        set(r8flag "")
    endif()
    if(NOT USE_MPI)
        set(openmp_flag1 "/Qopenmp ${r8flag} ")
    else()
        set(openmp_flag1 "${r8flag} ")
    endif()
    set(CMAKE_Fortran_FLAGS "/libs:dll /threads /nologo /heap-arrays:20 /Qauto /traceback /fp:source ${r8flag} /arch:CORE-AVX2 /Qftz ")
    set(CMAKE_Fortran_FLAGS_DEBUG "/fpp /debug:full /Od /dbglibs /debug-parameters:used \
                                   /check:bounds /check:stack ${openmp_flag1} ")
    set(CMAKE_Fortran_FLAGS_RELEASE "/fpp /Oy- /Qfp-speculation:safe ${openmp_flag1} ")
    set(openmp_flag2 /Qopenmp)
    set(OS_SWITCH -dos -cvis)
endif(UNIX)

if(TIMING)
    message("Timing added to output")
    set(TIMING_SWITCH -timg)
else()
    set(TIMING_SWITCH)
endif(TIMING)


if(WIN32)
    if(USE_MPI)
        message(STATUS "Intel MPI")
        list(APPEND CMAKE_MESSAGE_INDENT "  ")
        message(STATUS "Using Intel 2024 folder structure.")
        set(mpi_include_path $ENV{ONEAPI_ROOT}/mpi/latest/include)
        set(mpi_module_path ${mpi_include_path}/mpi)
        set(mpi_library_path $<IF:$<CONFIG:Debug>,$ENV{ONEAPI_ROOT}/mpi/latest/lib/mpi/debug,$ENV{ONEAPI_ROOT}/mpi/latest/lib>)
        set(mpi_fortran_library "impi.lib")
        set(mpi_c_library "impi.lib;impicxx.lib")
        message(STATUS "mpi include path \"${mpi_include_path}\"")
        message(STATUS "mpi module path \"${mpi_module_path}\"")
        message(STATUS "mpi library path \"${mpi_library_path}\"")
        message(STATUS "mpi fortran library \"${mpi_fortran_library}\"")
        message(STATUS "mpi c library \"${mpi_c_library}\"")
        list(POP_BACK CMAKE_MESSAGE_INDENT)
    endif(USE_MPI)
endif(WIN32)
if(UNIX)
    find_package(MPI REQUIRED)
    add_definitions(-DHAVE_MPI)
    set(mpi_module_path ${mpi_include_path})
endif(UNIX)


# Conan: add the CMakeDeps generator output to the search path and find all explicit dependencies.
# In the CMakeDeps generator, transitively depending on a dll counts as an explicit dependency,
# because we need to install the dll and deliver it to a user.
list(PREPEND CMAKE_PREFIX_PATH "${CMAKE_BINARY_DIR}/conan/generators")
find_package(netCDF CONFIG REQUIRED)
find_package(netCDF-Fortran CONFIG REQUIRED)

# generate directory where we place the generated code
file(MAKE_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}/generated)
set(SWANMOD_MODULE_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}/mod/swanmod)
file(MAKE_DIRECTORY ${SWANMOD_MODULE_DIRECTORY})
foreach(config ${CMAKE_CONFIGURATION_TYPES})
    file(MAKE_DIRECTORY ${SWANMOD_MODULE_DIRECTORY}/${config})
endforeach()

set(SWANMOD
    ${CMAKE_CURRENT_BINARY_DIR}/generated/m_constants.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/m_fileio.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/serv_xnl4v5.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/mod_xnl4v5.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanCompdata.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanGridobjects.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanGriddata.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swmod1.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swmod2.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/netcdf_tools.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/nctablemd.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/agioncmd.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swn_outnc.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/HRextensions.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanQCM.f90
)
# The SWANMOD files are split in 5 blocks, dependent on each other, 
# to be able to compile on Windows (in one go). 
# Compiling the fifth block, SWANMOD_EXTENSIONS (with project name "swanmod"), 
# will result in all SWANMOD files being compiled, ready to be used by the rest of the swan code.

set(SWANMOD_BASE
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swmod1.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/nctablemd.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/serv_xnl4v5.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanGriddata.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanGridobjects.f90
)

set(SWANMOD_CORE
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swmod2.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/m_constants.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/netcdf_tools.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanCompdata.f90
)

set(SWANMOD_IO
    ${CMAKE_CURRENT_BINARY_DIR}/generated/m_fileio.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/agioncmd.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanQCM.f90
)

set(SWANMOD_XNL
    ${CMAKE_CURRENT_BINARY_DIR}/generated/mod_xnl4v5.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swn_outnc.f90
)

set(SWANMOD_EXTENSIONS
    ${CMAKE_CURRENT_BINARY_DIR}/generated/HRextensions.f90
)

set(SWANF
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swanmain.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanVertlist.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanTranspX.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanTranspAc.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanThreadBounds.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanSweepSel.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanSpectPart.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swanser.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanReadTriangleGrid.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanReadGrid.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanReadEasymeshGrid.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanReadADCGrid.f90
    # Disabled:    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanParallel.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanPropvelX.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanPropvelS.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanPrintGridInfo.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanPrepComp.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swanpre2.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swanpre1.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swan_coordinate_input.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanPointinMesh.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swanparll.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swanout2.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swanout1.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanIntgratSpc.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanInterpolatePoint.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanInterpolateOutput.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanInterpolateAc.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanInitCompGrid.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanGSECorr.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanGridVert.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanGridTopology.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanGridFace.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanGridCell.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanGradVel.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanGradDepthorK.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanFindPoint.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanFindObstacles.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanDispParm.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanDiffPar.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanCrossObstacle.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanCreateEdges.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanConvStopc.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanConvAccur.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanComputeForce.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanCompUnstruc.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swancom5.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swancom4.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swancom3.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swancom2.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swancom1.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanCheckGrid.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanBpntlist.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanBndStruc.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SdsBabanin.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/ocpmix.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/ocpids.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/ocpcre.for
    ${CMAKE_CURRENT_BINARY_DIR}/generated/fftpack51.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanVTKPDataSets.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanVTKWriteData.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanIEM.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanVTKWriteHeader.f90
    ${CMAKE_CURRENT_BINARY_DIR}/generated/SwanBraggScat.f90
)

set(HCAT
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swanhcat.for
)

set(SWANPROGRAM_FILE
    ${CMAKE_CURRENT_BINARY_DIR}/generated/swanprogram.f90
)

file(GLOB SWAN_SOURCE_FILES
    ${CMAKE_CURRENT_SOURCE_DIR}/../*.ftn
    ${CMAKE_CURRENT_SOURCE_DIR}/../*.ftn90
)

file(GLOB SWAN_SCRIPTS_LNX
    ${CMAKE_CURRENT_SOURCE_DIR}/../scripts/*.py
    ${CMAKE_CURRENT_SOURCE_DIR}/../scripts/*.sh
)

file(GLOB SWAN_SCRIPTS_WIN
    ${CMAKE_CURRENT_SOURCE_DIR}/../scripts/*.py
    ${CMAKE_CURRENT_SOURCE_DIR}/../scripts/*.bat
)
# generate code using switch.py
add_custom_command(
    OUTPUT
    ${SWANF} ${HCAT} ${SWANMOD} ${SWANPROGRAM_FILE}
    COMMAND
    python ${CMAKE_CURRENT_SOURCE_DIR}/../switch.py -netcdf ${OS_SWITCH} ${MPI_SWITCH} ${TIMING_SWITCH} buildir=${CMAKE_CURRENT_BINARY_DIR} *.ftn*
    WORKING_DIRECTORY
    ${CMAKE_CURRENT_SOURCE_DIR}/..
    DEPENDS
    ${CMAKE_CURRENT_SOURCE_DIR}/../switch.py
    ${SWAN_SOURCE_FILES}
)

add_custom_target(swan_sources DEPENDS ${SWANF} ${HCAT} ${SWANMOD} ${SWANPROGRAM_FILE})

add_library(swanmod_base "")
add_dependencies(swanmod_base swan_sources)
target_sources(swanmod_base PRIVATE ${SWANMOD_BASE})

add_library(swanmod_core "")
target_sources(swanmod_core PRIVATE ${SWANMOD_CORE})
target_link_libraries(swanmod_core PUBLIC swanmod_base)

add_library(swanmod_io "")
target_sources(swanmod_io PRIVATE ${SWANMOD_IO})
target_link_libraries(swanmod_io PUBLIC swanmod_core)

add_library(swanmod_xnl "")
target_sources(swanmod_xnl PRIVATE ${SWANMOD_XNL})
target_link_libraries(swanmod_xnl PUBLIC swanmod_io)

add_library(swanmod "")
target_sources(swanmod PRIVATE ${SWANMOD_EXTENSIONS})
target_link_libraries(swanmod PUBLIC swanmod_xnl)

set(SWANMOD_TARGETS swanmod_base swanmod_core swanmod_io swanmod_xnl swanmod)
foreach(target ${SWANMOD_TARGETS})
    set_target_properties(${target} PROPERTIES
        Fortran_MODULE_DIRECTORY ${SWANMOD_MODULE_DIRECTORY}
    )
    target_include_directories(${target} PUBLIC
        ${CMAKE_CURRENT_BINARY_DIR}/generated
        ${SWANMOD_MODULE_DIRECTORY}
    )
endforeach()

set(SWANBASE "swan")
if(USE_MPI)
    set(SWANBASE "${SWANBASE}_mpi")
else()
    set(SWANBASE "${SWANBASE}_omp")
endif()
if(PRECISION STREQUAL "DOUBLE")
    set(SWANBASE "${SWANBASE}_doubleprecision")
endif()
if(TIMING)
    set(SWANBASE "${SWANBASE}_timing")
endif()
set(SWANLIB "${SWANBASE}_lib")
set(SWANEXE ${SWANBASE})
if(UNIX)
    set(SWANEXE "${SWANEXE}.exe")
endif()

add_library(${SWANLIB} STATIC "")
target_sources(${SWANLIB} PRIVATE ${SWANF})
set_target_properties(${SWANLIB} PROPERTIES
    Fortran_MODULE_DIRECTORY ${SWANMOD_MODULE_DIRECTORY})
target_include_directories(${SWANLIB} PRIVATE ${SWANMOD_MODULE_DIRECTORY})


# Add dependencies
if(UNIX)
    # the `pkg_check_modules` function is created with this call
    find_package(PkgConfig REQUIRED)
    foreach(target ${SWANMOD_TARGETS})
        target_link_libraries(${target} PUBLIC netCDF::netcdff)
    endforeach()
    target_link_libraries(${SWANLIB} PUBLIC swanmod netCDF::netcdff)
    add_definitions(-DHAVE_CONFIG_H=1)
endif(UNIX)

target_include_directories(${SWANLIB} PRIVATE ${CMAKE_CURRENT_BINARY_DIR}/generated .)

add_executable(${SWANEXE} "")
target_sources(${SWANEXE} PRIVATE ${SWANPROGRAM_FILE})
target_link_libraries(${SWANEXE} PRIVATE ${SWANLIB})
target_include_directories(${SWANEXE} PRIVATE ${SWANMOD_MODULE_DIRECTORY} ${CMAKE_CURRENT_BINARY_DIR}/generated .)

if(NOT USE_MPI)
    if(UNIX)
        foreach(target ${SWANMOD_TARGETS})
            target_link_options(${target} PRIVATE ${openmp_flag2})
        endforeach()
        target_link_options(${SWANLIB} PRIVATE ${openmp_flag2})
        target_link_options(${SWANEXE} PRIVATE ${openmp_flag2})
    endif(UNIX)
endif()

if(WIN32)
    foreach(target ${SWANMOD_TARGETS})
        target_link_libraries(${target} PUBLIC netCDF::netcdff)
    endforeach()
    target_link_libraries(${SWANLIB} PUBLIC swanmod netCDF::netcdff)
endif(WIN32)

if(USE_MPI)
    add_executable(hcat "")
    target_sources(hcat PRIVATE ${HCAT})
    target_include_directories(${SWANLIB} PRIVATE ${mpi_module_path})
    target_include_directories(${SWANEXE} PRIVATE ${mpi_module_path})
    target_link_directories(${SWANLIB} PRIVATE "${mpi_library_path}")
    target_link_directories(${SWANEXE} PRIVATE "${mpi_library_path}")
    if(WIN32)
        target_link_libraries(${SWANLIB} PUBLIC "${mpi_fortran_library}")
        target_link_libraries(${SWANEXE} PUBLIC "${mpi_fortran_library}")
    endif(WIN32)
endif(USE_MPI)

if(BUILD_TESTING)
    find_package(Python3 REQUIRED COMPONENTS Interpreter)
    add_executable(swan_coordinate_test ../tests/test_coordinate_input.f90)
    target_include_directories(swan_coordinate_test PRIVATE
        ${SWANMOD_MODULE_DIRECTORY}
        ${SWANMOD_MODULE_DIRECTORY}/$<CONFIG>)
    if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        # HRextensions and SWAN's main library have circular static dependencies.
        target_link_libraries(swan_coordinate_test PRIVATE
            "$<LINK_GROUP:RESCAN,${SWANLIB},swanmod,swanmod_xnl,swanmod_io,swanmod_core,swanmod_base>"
            netCDF::netcdff)
    else()
        target_link_libraries(swan_coordinate_test PRIVATE ${SWANLIB} swanmod netCDF::netcdff)
    endif()
    if(WIN32 AND USE_MPI)
        target_link_directories(swan_coordinate_test PRIVATE "${mpi_library_path}")
        target_link_libraries(swan_coordinate_test PRIVATE "${mpi_fortran_library}")
    endif()
    add_test(NAME swan_coordinate_input COMMAND swan_coordinate_test)
    add_test(NAME swan_coordinate_model
        COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/../tests/test_coordinate_model.py
            $<TARGET_FILE:${SWANEXE}>)
    if(NOT USE_MPI)
        add_test(NAME swan_structured_wavefront
            COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/../tests/test_structured_wavefront.py
                $<TARGET_FILE:${SWANEXE}>)
        add_test(NAME swan_output_optimizations
            COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/../tests/test_output_optimizations.py
                $<TARGET_FILE:${SWANEXE}>)
        add_test(NAME swan_budget_points
            COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/../tests/test_budget_points.py
                $<TARGET_FILE:${SWANEXE}>)
        add_test(NAME swan_unstructured_openmp
            COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/../tests/test_unstructured_openmp.py
                $<TARGET_FILE:${SWANEXE}>)
    endif()

    add_executable(swan_philim_test ../tests/test_philim.f90)
    target_include_directories(swan_philim_test PRIVATE
        ${SWANMOD_MODULE_DIRECTORY}
        ${SWANMOD_MODULE_DIRECTORY}/$<CONFIG>)
    if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        target_link_libraries(swan_philim_test PRIVATE
            "$<LINK_GROUP:RESCAN,${SWANLIB},swanmod,swanmod_xnl,swanmod_io,swanmod_core,swanmod_base>"
            netCDF::netcdff)
    else()
        target_link_libraries(swan_philim_test PRIVATE ${SWANLIB} swanmod netCDF::netcdff)
    endif()
    if(WIN32 AND USE_MPI)
        target_link_directories(swan_philim_test PRIVATE "${mpi_library_path}")
        target_link_libraries(swan_philim_test PRIVATE "${mpi_fortran_library}")
    endif()
    add_test(NAME swan_philim COMMAND swan_philim_test)

    add_executable(swan_dia_workspace_test ../tests/test_dia_workspace.f90)
    target_include_directories(swan_dia_workspace_test PRIVATE
        ${SWANMOD_MODULE_DIRECTORY}
        ${SWANMOD_MODULE_DIRECTORY}/$<CONFIG>)
    if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        target_link_libraries(swan_dia_workspace_test PRIVATE
            "$<LINK_GROUP:RESCAN,${SWANLIB},swanmod,swanmod_xnl,swanmod_io,swanmod_core,swanmod_base>"
            netCDF::netcdff)
    else()
        target_link_libraries(swan_dia_workspace_test PRIVATE ${SWANLIB} swanmod netCDF::netcdff)
    endif()
    if(WIN32 AND USE_MPI)
        target_link_directories(swan_dia_workspace_test PRIVATE "${mpi_library_path}")
        target_link_libraries(swan_dia_workspace_test PRIVATE "${mpi_fortran_library}")
    endif()
    add_test(NAME swan_dia_workspace COMMAND swan_dia_workspace_test)

    add_executable(swan_sweep_optimizations_test ../tests/test_sweep_optimizations.f90)
    target_include_directories(swan_sweep_optimizations_test PRIVATE
        ${SWANMOD_MODULE_DIRECTORY}
        ${SWANMOD_MODULE_DIRECTORY}/$<CONFIG>)
    if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        target_link_libraries(swan_sweep_optimizations_test PRIVATE
            "$<LINK_GROUP:RESCAN,${SWANLIB},swanmod,swanmod_xnl,swanmod_io,swanmod_core,swanmod_base>"
            netCDF::netcdff)
    else()
        target_link_libraries(swan_sweep_optimizations_test PRIVATE ${SWANLIB} swanmod netCDF::netcdff)
    endif()
    if(WIN32 AND USE_MPI)
        target_link_directories(swan_sweep_optimizations_test PRIVATE "${mpi_library_path}")
        target_link_libraries(swan_sweep_optimizations_test PRIVATE "${mpi_fortran_library}")
    endif()
    add_test(NAME swan_sweep_optimizations COMMAND swan_sweep_optimizations_test)

    add_executable(swan_exchange_points_test ../tests/test_exchange_points.f90)
    target_include_directories(swan_exchange_points_test PRIVATE
        ${SWANMOD_MODULE_DIRECTORY}
        ${SWANMOD_MODULE_DIRECTORY}/$<CONFIG>)
    if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        target_link_libraries(swan_exchange_points_test PRIVATE
            "$<LINK_GROUP:RESCAN,${SWANLIB},swanmod,swanmod_xnl,swanmod_io,swanmod_core,swanmod_base>"
            netCDF::netcdff)
    else()
        target_link_libraries(swan_exchange_points_test PRIVATE ${SWANLIB} swanmod netCDF::netcdff)
    endif()
    if(WIN32 AND USE_MPI)
        target_link_directories(swan_exchange_points_test PRIVATE "${mpi_library_path}")
        target_link_libraries(swan_exchange_points_test PRIVATE "${mpi_fortran_library}")
    endif()
    add_test(NAME swan_exchange_points COMMAND swan_exchange_points_test)

    if(USE_MPI)
        add_executable(swan_exchange_action_test ../tests/test_exchange_action.f90)
        target_include_directories(swan_exchange_action_test PRIVATE
            ${SWANMOD_MODULE_DIRECTORY}
            ${SWANMOD_MODULE_DIRECTORY}/$<CONFIG>
            ${mpi_module_path})
        if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
            target_link_libraries(swan_exchange_action_test PRIVATE
                "$<LINK_GROUP:RESCAN,${SWANLIB},swanmod,swanmod_xnl,swanmod_io,swanmod_core,swanmod_base>"
                netCDF::netcdff)
        else()
            target_link_libraries(swan_exchange_action_test PRIVATE ${SWANLIB} swanmod netCDF::netcdff)
        endif()
        if(WIN32)
            target_link_directories(swan_exchange_action_test PRIVATE "${mpi_library_path}")
            target_link_libraries(swan_exchange_action_test PRIVATE "${mpi_fortran_library}")
        endif()
        if(MPIEXEC_EXECUTABLE)
            add_test(NAME swan_exchange_action COMMAND ${MPIEXEC_EXECUTABLE}
                ${MPIEXEC_NUMPROC_FLAG} 3 ${MPIEXEC_PREFLAGS}
                $<TARGET_FILE:swan_exchange_action_test> ${MPIEXEC_POSTFLAGS})
        else()
            message(STATUS "MPI launcher not found: swan_exchange_action test not registered")
        endif()
    endif()

    if(NOT USE_MPI)
        add_executable(swan_abrupt_underflow_test ../tests/test_abrupt_underflow.f90)
        if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
            target_link_libraries(swan_abrupt_underflow_test PRIVATE
                "$<LINK_GROUP:RESCAN,${SWANLIB},swanmod,swanmod_xnl,swanmod_io,swanmod_core,swanmod_base>"
                netCDF::netcdff)
        else()
            target_link_libraries(swan_abrupt_underflow_test PRIVATE ${SWANLIB} swanmod netCDF::netcdff)
        endif()
        foreach(threads 1 4)
            set(underflow_test_dir "${CMAKE_CURRENT_BINARY_DIR}/tests/underflow-${threads}")
            file(MAKE_DIRECTORY "${underflow_test_dir}")
            add_test(NAME swan_abrupt_underflow_${threads} COMMAND swan_abrupt_underflow_test)
            set_tests_properties(swan_abrupt_underflow_${threads} PROPERTIES
                WORKING_DIRECTORY "${underflow_test_dir}"
                ENVIRONMENT "OMP_NUM_THREADS=${threads};OMP_DYNAMIC=FALSE"
                SKIP_RETURN_CODE 77)
        endforeach()
    endif()
endif()

#
# Install
# Basicly copied from Delft3D
if(UNIX)
    set(platform_extension sh)
    set(library_suffix so)
    set(library_prefix lib)
elseif(WIN32)
    set(platform_extension bat)
    set(library_suffix dll)
    set(CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS_NO_WARNINGS TRUE) # Ignore warnings about missing ifort libs, we use ifx
    set(library_prefix "")
    include(InstallRequiredSystemLibraries)
    # CMake doesn't like back slashes entering via environment parameters
    STRING(REGEX REPLACE "\\\\" "/" DLL_PATHS_IMPI "$ENV{ONEAPI_ROOT}/mpi/latest/bin/impi.dll")
    STRING(REGEX REPLACE "\\\\" "/" DLL_PATHS_ILP "$ENV{ONEAPI_ROOT}/mpi/latest/bin/libmpi_ilp64.dll")
    STRING(REGEX REPLACE "\\\\" "/" DLL_PATHS_MPIEXEC "$ENV{ONEAPI_ROOT}/mpi/latest/bin/mpiexec.exe")
    STRING(REGEX REPLACE "\\\\" "/" DLL_PATHS_HYDRABSTRAP "$ENV{ONEAPI_ROOT}/mpi/latest/bin/hydra_bstrap_proxy.exe")
    STRING(REGEX REPLACE "\\\\" "/" DLL_PATHS_HYDRAPMI "$ENV{ONEAPI_ROOT}/mpi/latest/bin/hydra_pmi_proxy.exe")
    STRING(REGEX REPLACE "\\\\" "/" DLL_PATHS_HYDRASERVICE "$ENV{ONEAPI_ROOT}/mpi/latest/bin/hydra_service.exe")
    STRING(REGEX REPLACE "\\\\" "/" DLL_PATHS_FABRIC "$ENV{ONEAPI_ROOT}/mpi/latest/opt/mpi/libfabric/bin/libfabric.dll")
    STRING(REGEX REPLACE "\\\\" "/" DLL_PATHS_IFCOREMD "$ENV{ONEAPI_ROOT}/compiler/latest/bin/libifcoremd.dll")
    STRING(REGEX REPLACE "\\\\" "/" DLL_PATHS_MMD "$ENV{ONEAPI_ROOT}/compiler/latest/bin/libmmd.dll")
    STRING(REGEX REPLACE "\\\\" "/" DLL_PATHS_DISPMD "$ENV{ONEAPI_ROOT}/compiler/latest/bin/svml_dispmd.dll")
    STRING(REGEX REPLACE "\\\\" "/" DLL_PATHS_IOMP5 "$ENV{ONEAPI_ROOT}/compiler/latest/bin/libiomp5md.dll")
    STRING(REGEX REPLACE "\\\\" "/" DLL_PATHS_VCRUNTIME140 "c:/Windows/System32/vcruntime140.dll")
    set(DLL_PATHS
        "${DLL_PATHS_IMPI}"
        "${DLL_PATHS_ILP}"
        "${DLL_PATHS_MPIEXEC}"
        "${DLL_PATHS_HYDRABSTRAP}"
        "${DLL_PATHS_HYDRAPMI}"
        "${DLL_PATHS_HYDRASERVICE}"
        "${DLL_PATHS_FABRIC}"
        "${DLL_PATHS_IFCOREMD}"
        "${DLL_PATHS_MMD}"
        "${DLL_PATHS_DISPMD}"
        "${DLL_PATHS_IOMP5}"
        "${DLL_PATHS_VCRUNTIME140}"
    )
endif()

install(TARGETS ${SWANLIB} ${SWANMOD_TARGETS} ARCHIVE DESTINATION lib LIBRARY DESTINATION lib)
install(TARGETS ${SWANEXE} RUNTIME DESTINATION bin)
install(FILES $<TARGET_RUNTIME_DLLS:${SWANEXE}> DESTINATION bin)
if(UNIX)
    install(FILES ${SWAN_SCRIPTS_LNX} DESTINATION scripts)
    install(CODE "
        include(\"${CMAKE_CURRENT_SOURCE_DIR}/functions.cmake\")
        execute_process(
            COMMAND bash
                \"${CMAKE_CURRENT_SOURCE_DIR}/copy_libs.sh\"
                \"${CMAKE_INSTALL_PREFIX}/bin\"
                \"${CMAKE_BINARY_DIR}/conan/generators\"
            RESULT_VARIABLE result
        )
        if(NOT result EQUAL 0)
            message(FATAL_ERROR \"copy_libs.sh failed with exit code \${result}\")
        endif()

        set_rpath(\"${CMAKE_INSTALL_PREFIX}/bin\" \"$ORIGIN:$ORIGIN/../lib\")
        set_rpath(\"${CMAKE_INSTALL_PREFIX}/lib\" \"$ORIGIN\")
        file(REMOVE \"${CMAKE_INSTALL_PREFIX}/lib/libc.so.6\")
        file(REMOVE \"${CMAKE_INSTALL_PREFIX}/lib/libgcc_s.so.1\")
    ")
elseif(WIN32)
    install(FILES ${SWAN_SCRIPTS_WIN} DESTINATION scripts)
    install(PROGRAMS ${CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS} DESTINATION bin)
    install(PROGRAMS ${DLL_PATHS} DESTINATION bin)
endif()

if(BUILD_TESTING)
    add_subdirectory(../tests/prep tests/prep)
endif()
