program test_dia_workspace
    use swcomm3, only: mdc, msc, mcgrd, mdc4mi, mdc4ma, msc4mi, msc4ma, &
                       mreds, kcgrd, pi, pquad
    use swcomm4, only: nptst, testfl
    use ocpcomm4, only: ltrace, itest
    use m_snl4, only: af11
    implicit none

    integer, parameter :: ndir = 8, nfreq = 6, flo = -1, fhi = 10, dlo = -9, dhi = 18
    real :: ue(flo:fhi,dlo:dhi), sa1(flo:fhi,dlo:dhi), sa2(flo:fhi,dlo:dhi)
    real :: da1c(flo:fhi,dlo:dhi), da1p(flo:fhi,dlo:dhi), da1m(flo:fhi,dlo:dhi)
    real :: da2c(flo:fhi,dlo:dhi), da2p(flo:fhi,dlo:dhi), da2m(flo:fhi,dlo:dhi)
    real :: sfnl(flo:fhi,dlo:dhi), dsnl(flo:fhi,dlo:dhi)
    real :: ac2(ndir,nfreq,1), depth(1), sigma(nfreq), weights(8), squared(8)
    real :: matrix_a(ndir,nfreq), matrix_d(ndir,nfreq), memnl(ndir,nfreq,1)
    real :: red0(ndir,nfreq,mreds), red1(ndir,nfreq,mreds)
    real :: plot_s(ndir,nfreq,1), plot_d(ndir,nfreq,1)
    real :: ref_a(ndir,nfreq), ref_d(ndir,nfreq), ref_mem(ndir,nfreq,1)
    real :: ref_red0(ndir,nfreq,mreds), ref_red1(ndir,nfreq,mreds), poison
    integer :: wwint(20), idmin(nfreq), idmax(nfreq)
    integer :: method, sector, run, i, j, iddlow, iddtop, failures

    mdc = ndir
    msc = nfreq
    mcgrd = 1
    mdc4mi = dlo
    mdc4ma = dhi
    msc4mi = flo
    msc4ma = fhi
    kcgrd(1) = 1
    nptst = 1
    testfl = .false.
    ltrace = .false.
    itest = 0
    pi = acos(-1.0)
    pquad = 0.0
    pquad(2:5) = [1.0, 1.0, 1.0, -1.0]
    allocate(af11(flo:fhi))
    af11 = 1.0
    sigma = [(0.5 + 0.1*i, i=1,nfreq)]
    do i = 1, nfreq
        do j = 1, ndir
            ac2(j,i,1) = 0.01 * (i + 2*j)
        end do
    end do
    depth = 10.0
    weights = 0.25
    squared = weights**2
    failures = 0

    do method = 1, 3
        do sector = 1, 2
            if (method == 3 .and. sector == 2) cycle
            iddlow = 1
            iddtop = ndir
            idmin = 1
            idmax = ndir
            if (sector == 1 .and. method /= 3) then
                ! A full-circle sweep with a wrapped frequency window.
                idmin(2) = -4
                idmax(2) = 3
            else if (sector == 2) then
                iddtop = 4
                idmax = 4
            end if
            wwint = 0
            wwint(1:14) = [1, 2, 1, 2, 1, 2, -1, -2, flo, fhi, 1, 8, &
                            iddlow-2, iddtop+2]

            do run = 1, 2
                poison = 0.0
                if (run == 2) poison = -9876.0
                ue = poison
                sa1 = poison
                sa2 = poison
                sfnl = poison
                dsnl = poison
                da1c = poison
                da1p = poison
                da1m = poison
                da2c = poison
                da2p = poison
                da2m = poison
                matrix_a = 0.0
                matrix_d = 0.0
                red0 = 0.0
                red1 = 0.0
                memnl = 0.0
                plot_s = 0.0
                plot_d = 0.0
                select case (method)
                case (1)
                    call swsnl1(wwint, weights, squared, idmin, idmax, ue, sa1, sa2, &
                        da1c, da1p, da1m, da2c, da2p, da2m, sigma, 0.1, 0.2, 0.8, &
                        nfreq, 0.7, 0.8, 1.2, sfnl, dsnl, depth, ac2, matrix_d, &
                        matrix_a, plot_s, plot_d, iddlow, iddtop, red0, red1)
                case (2)
                    call swsnl2(iddlow, iddtop, wwint, weights, ue, sa1, nfreq, sa2, &
                        sigma, 0.1, 0.7, 0.8, 1.2, sfnl, depth, ac2, 0.2, red0, &
                        red1, matrix_d, matrix_a, 0.8, plot_s, idmin, idmax)
                case (3)
                    call swsnl3(wwint, weights, ue, sa1, sa2, sigma, 0.1, 0.7, 0.8, &
                        1.2, sfnl, depth, ac2, 0.2, memnl, 0.8)
                end select
                if (run == 1) then
                    if (method == 3) then
                        if (.not. any(memnl /= 0.0)) error stop 'DIA3 produced no source'
                    else
                        if (.not. any(matrix_a /= 0.0) .and. .not. any(matrix_d /= 0.0)) &
                            error stop 'DIA produced no source'
                    end if
                    ref_a = matrix_a
                    ref_d = matrix_d
                    ref_red0 = red0
                    ref_red1 = red1
                    ref_mem = memnl
                else
                    if (any(matrix_a /= ref_a) .or. any(matrix_d /= ref_d) .or. &
                        any(red0 /= ref_red0) .or. any(red1 /= ref_red1) .or. &
                        any(memnl /= ref_mem)) then
                        print *, 'Workspace initialization mismatch:', method, sector
                        failures = failures + 1
                    end if
                end if
            end do
        end do
    end do
    if (failures /= 0) error stop 1
    print *, 'DIA workspace regression passed'
end program test_dia_workspace
