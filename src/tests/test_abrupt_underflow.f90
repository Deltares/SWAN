program test_abrupt_underflow
    use, intrinsic :: ieee_arithmetic, only: ieee_support_underflow_control, &
        ieee_get_underflow_mode, ieee_set_underflow_mode
    use, intrinsic :: iso_fortran_env, only: real64
    implicit none

    integer :: unit, status, first, last, count_values, small_values, subnormal_values
    real(real64) :: value
    logical :: gradual, all_gradual
    character(len=2048) :: line

    if (.not. ieee_support_underflow_control(1.0)) then
        print *, 'Underflow control not supported'
        stop 77
    end if

    open(newunit=unit, file='norm_end', status='old', iostat=status)
    if (status == 0) close(unit, status='delete')
    open(newunit=unit, file='sources.spc', status='old', iostat=status)
    if (status == 0) close(unit, status='delete')

    open(newunit=unit, file='INPUT', status='replace', action='write')
    write(unit,'(a)') "PROJECT 'UNDERFLOW' '001'"
    write(unit,'(a)') 'SET LEVEL 0.0 NAUTICAL'
    write(unit,'(a)') 'MODE STATIONARY TWODIMENSIONAL'
    write(unit,'(a)') 'COORDINATES CARTESIAN'
    write(unit,'(a)') 'CGRID REGULAR 0. 0. 0. 5000. 3000. 10 6 CIRCLE 36 0.04 1.0 24'
    write(unit,'(a)') 'INPGRID BOTTOM REGULAR 0. 0. 0. 1 1 5000. 3000.'
    write(unit,'(a)') "READINP BOTTOM 1.0 'box.bot' 1 0 FREE"
    write(unit,'(a)') 'WIND 15.0 270.0'
    write(unit,'(a)') 'BOUND SHAPESPEC JONSWAP 3.3 PEAK DSPR DEGREES'
    write(unit,'(a)') 'BOUNDSPEC SIDE WEST CONSTANT PAR 2.0 7.5 270.0 25.0'
    write(unit,'(a)') 'GEN3 KOMEN'
    write(unit,'(a)') 'BREAKING CONSTANT 1.0 0.73'
    write(unit,'(a)') 'FRICTION JONSWAP CONSTANT 0.038'
    write(unit,'(a)') "TEST 1 0 POINTS XY 2500. 1000. 2500. 1500. 2500. 2000. S1D 'sources.spc'"
    write(unit,'(a)') 'NUMERIC STOPC NPNTS=101 STAT MXITST=5'
    write(unit,'(a)') 'COMPUTE'
    write(unit,'(a)') 'STOP'
    close(unit)
    open(newunit=unit, file='box.bot', status='replace', action='write')
    write(unit,'(a)') '20. 20.'
    write(unit,'(a)') '20. 20.'
    close(unit)

    ! Create the team before SWAN so its threads inherit gradual underflow.
    call ieee_set_underflow_mode(gradual=.true.)
    all_gradual = .true.
    !$omp parallel private(gradual) reduction(.and.:all_gradual)
    call ieee_get_underflow_mode(gradual)
    all_gradual = all_gradual .and. gradual
    !$omp end parallel
    if (.not. all_gradual) error stop 'Cannot establish gradual underflow on every thread'

    call swan_lib(0)

    all_gradual = .true.
    !$omp parallel private(gradual) reduction(.and.:all_gradual)
    call ieee_get_underflow_mode(gradual)
    all_gradual = all_gradual .and. gradual
    !$omp end parallel
    if (.not. all_gradual) error stop 'SWAN did not restore the caller underflow modes'

    open(newunit=unit, file='norm_end', status='old', iostat=status)
    if (status /= 0) error stop 'SWAN did not complete normally'
    close(unit)
    open(newunit=unit, file='sources.spc', status='old', action='read', iostat=status)
    if (status /= 0) error stop 'SWAN did not write source terms'
    count_values = 0
    small_values = 0
    subnormal_values = 0
    do
        read(unit,'(a)',iostat=status) line
        if (status /= 0) exit
        first = 1
        do while (first <= len_trim(line))
            first = first + verify(line(first:), ' ') - 1
            if (first < 1 .or. first > len_trim(line)) exit
            last = scan(line(first:), ' ')
            if (last == 0) then
                last = len_trim(line)
            else
                last = first + last - 2
            end if
            if (index(line(first:last), 'E') > 0 .and. index(line(first:last), '.') > 0) then
                read(line(first:last),*,iostat=status) value
                if (status == 0) then
                    value = abs(value)
                    count_values = count_values + 1
                    if (value > 0.0_real64 .and. value < 1.0e-30_real64) small_values = small_values + 1
                    if (value > 0.0_real64 .and. value < real(tiny(1.0),real64)) &
                        subnormal_values = subnormal_values + 1
                end if
            end if
            first = last + 1
        end do
    end do
    close(unit)
    if (count_values <= 4000 .or. small_values == 0) error stop 'Insufficient small source values'
    if (subnormal_values /= 0) error stop 'Source terms contain subnormal numbers'
    print *, 'Abrupt underflow and caller mode restoration passed'
end program test_abrupt_underflow
