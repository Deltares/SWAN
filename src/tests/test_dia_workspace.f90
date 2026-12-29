program test_dia_workspace
    use swcomm3, only: mdc, msc, mcgrd, mdc4mi, mdc4ma, msc4mi, msc4ma, &
                       mreds, kcgrd, pi, pquad, sweep_window_t, prepare_sweep_window
    use swcomm4, only: nptst, testfl, iptst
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
    real :: x, cons, e00, ep1, em1, ep2, em2, factor, expected1, expected2
    real :: tail_reference
    integer :: wwint(20), idmin(nfreq), idmax(nfreq)
    integer :: method, sector, run, i, j, iddlow, iddtop, failures, idlo, idhi, extension, stopfreq, mapped
    type(sweep_window_t) :: window

    mdc = ndir
    msc = nfreq
    mcgrd = 1
    mdc4mi = dlo
    mdc4ma = dhi
    msc4mi = flo
    msc4ma = fhi
    kcgrd(1) = 1
    nptst = 1
    iptst = 1
    testfl = .false.
    ltrace = .false.
    itest = 0
    pi = acos(-1.0)
    pquad = 0.0
    pquad(2:5) = [0.61, 1.0, 1.0, -1.0]
    allocate(af11(flo:fhi))
    af11 = 1.0
    sigma = [(0.5 + 0.1*i, i=1,nfreq)]
    do i = 1, nfreq
        do j = 1, ndir
            ac2(j,i,1) = 0.01 * (i + 2*j)
        end do
    end do
    depth = 10.0
    weights = [0.21, 0.09, 0.49, 0.21, 0.08, 0.32, 0.12, 0.48]
    squared = weights**2
    failures = 0

    do method = 1, 3
        do sector = 1, 5
            if (method /= 2 .and. sector > 2) cycle
            if (method == 3 .and. sector == 2) cycle
            iddlow = 1
            iddtop = ndir
            idmin = 1
            idmax = ndir
            stopfreq = nfreq
            if (sector == 1 .and. method /= 3) then
                ! A full-circle sweep with a wrapped frequency window.
                idmin(2) = -4
                idmax(2) = 3
            else if (sector == 2) then
                iddtop = 4
                idmax = 4
            else if (sector == 3) then
                idmin = -4
                idmax = 3
            else if (sector == 4) then
                idmin = 6
                idmax = 10
            else if (sector == 5) then
                iddtop = 4
                idmax = 4
                stopfreq = 4
            end if
            wwint = 0
            wwint(1:14) = [1, 2, 1, 2, 1, 2, -1, -2, flo, fhi, 1, 8, &
                            iddlow-2, iddtop+2]
            if (sector == 5) then
                wwint(4) = 3
                wwint(13:14) = [iddlow-5, iddtop+5]
            end if

            do run = 1, 2
                testfl = method == 2 .and. run == 2
                poison = 0.0
                if (sector == 5 .and. run == 1) poison = 1234.0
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
                    call prepare_sweep_window(stopfreq, idmin, idmax, window)
                    call swsnl2(iddlow, iddtop, wwint, weights, ue, sa1, stopfreq, sa2, &
                        sigma, 0.1, 0.7, 0.8, 1.2, sfnl, depth, ac2, 0.2, red0, &
                        red1, matrix_d, matrix_a, 0.8, plot_s, idmin, idmax, window)
                    extension = 0
                    idlo = 1
                    idhi = ndir
                    if (iddtop /= ndir) then
                        extension = max(wwint(2),wwint(4))
                        idlo = wwint(13)
                        idhi = wwint(14)
                    end if
                    do j = wwint(13)-extension, wwint(14)+extension
                        if (sector == 5 .and. run == 1 .and. (j < -4 .or. j > 9)) cycle
                        mapped = modulo(j-1,ndir)+1
                        do i = 1, nfreq
                            if (abs(ue(i,j)-ac2(mapped,i,1)*(sigma(i)*2.*pi)) > &
                                2.e-6*max(abs(ue(i,j)),1.e-30)) error stop 'DIA2 copy mismatch'
                        end do
                    end do
                    if (sector == 5 .and. run == 1) then
                        if (ue(1,wwint(13)-extension) /= poison .or. ue(fhi,1) /= poison .or. &
                            sa1(7,1) /= poison) error stop 'DIA2 did not restrict workspace ranges'
                    end if
                    x = max(0.75*depth(1)*0.2, 0.5)
                    cons = 0.1*(1.0+pquad(3)/x*(1.0-pquad(4)*x)*exp(pquad(5)*x))
                    do j = wwint(13)-extension, wwint(14)+extension
                        if (sector == 5 .and. run == 1) cycle
                        tail_reference = ue(nfreq,j)
                        do i = nfreq+1, fhi
                            tail_reference = tail_reference*0.8
                            if (abs(ue(i,j)-tail_reference) > &
                                2.e-6*max(abs(tail_reference),1.e-30)) &
                                error stop 'DIA2 tail mismatch'
                        end do
                    end do
                    do j = idlo, idhi
                        do i = 1, 8
                            if (sector == 5 .and. run == 1) cycle
                            e00 = ue(i,j)
                            ep1 = weights(1)*ue(i+wwint(6),j+wwint(2))+weights(2)*ue(i+wwint(6),j+wwint(1))+ &
                                  weights(3)*ue(i+wwint(5),j+wwint(2))+weights(4)*ue(i+wwint(5),j+wwint(1))
                            ep2 = weights(1)*ue(i+wwint(6),j-wwint(2))+weights(2)*ue(i+wwint(6),j-wwint(1))+ &
                                  weights(3)*ue(i+wwint(5),j-wwint(2))+weights(4)*ue(i+wwint(5),j-wwint(1))
                            em1 = weights(5)*ue(i+wwint(8),j-wwint(4))+weights(6)*ue(i+wwint(8),j-wwint(3))+ &
                                  weights(7)*ue(i+wwint(7),j-wwint(4))+weights(8)*ue(i+wwint(7),j-wwint(3))
                            em2 = weights(5)*ue(i+wwint(8),j+wwint(4))+weights(6)*ue(i+wwint(8),j+wwint(3))+ &
                                  weights(7)*ue(i+wwint(7),j+wwint(4))+weights(8)*ue(i+wwint(7),j+wwint(3))
                            factor = cons*af11(i)*e00
                            expected1 = factor*(e00*(ep1*0.7+em1*0.8)*pquad(2)-ep1*em1*1.2*pquad(2))
                            expected2 = factor*(e00*(ep2*0.7+em2*0.8)*pquad(2)-ep2*em2*1.2*pquad(2))
                            if (abs(sa1(i,j)-expected1) > 2.e-5*max(abs(expected1),1.e-15) .or. &
                                abs(sa2(i,j)-expected2) > 2.e-5*max(abs(expected2),1.e-15)) then
                                print *, 'DIA2 interaction:', sector, run, i, j, sa1(i,j), expected1, sa2(i,j), expected2
                                error stop 'DIA2 interaction mismatch'
                            end if
                        end do
                    end do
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
                    if (method == 2) then
                        if (any(abs(matrix_a-ref_a) > 2.e-6*max(abs(ref_a),1.e-30)) .or. &
                            any(abs(matrix_d-ref_d) > 2.e-6*max(abs(ref_d),1.e-30)) .or. &
                            any(abs(red0-ref_red0) > 2.e-6*max(abs(ref_red0),1.e-30)) .or. &
                            any(abs(red1-ref_red1) > 2.e-6*max(abs(ref_red1),1.e-30))) then
                            print *, 'DIA2 fast/diagnostic mismatch:', sector
                            failures = failures + 1
                        end if
                    else if (any(matrix_a /= ref_a) .or. any(matrix_d /= ref_d) .or. &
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
    call test_large_frequency_copy()
    print *, 'DIA workspace regression passed'
contains
    subroutine test_large_frequency_copy()
        integer, parameter :: nf = 65, fmax = nf+4
        real :: spectrum(ndir,nf,1), freq(nf), u(flo:fmax,dlo:dhi)
        real :: s1(flo:fmax,dlo:dhi), s2(flo:fmax,dlo:dhi), source(flo:fmax,dlo:dhi)
        real :: a(ndir,nf), d(ndir,nf), r0(ndir,nf,mreds), r1(ndir,nf,mreds), plot(ndir,nf,1)
        real :: a_ref(ndir,nf), d_ref(ndir,nf), r0_ref(ndir,nf,mreds), r1_ref(ndir,nf,mreds)
        integer :: lo(nf), hi(nf), iw(20), pass, is, id, jraw
        type(sweep_window_t) :: win

        msc = nf
        msc4ma = fmax
        deallocate(af11)
        allocate(af11(flo:fmax))
        af11 = 1.
        freq = [(0.5+0.01*is,is=1,nf)]
        do is = 1, nf
            do id = 1, ndir
                spectrum(id,is,1) = 0.001*(is+2*id)
            end do
        end do
        lo = -4
        hi = 3
        iw = 0
        iw(1:14) = [1, 2, 1, 2, 1, 2, -1, -2, flo, fmax, 1, nf+2, -1, ndir+2]
        call prepare_sweep_window(nf, lo, hi, win)
        do pass = 1, 2
            testfl = pass == 2
            u = -9876.
            s1 = -9876.
            s2 = -9876.
            source = -9876.
            a = 0.
            d = 0.
            r0 = 0.
            r1 = 0.
            plot = 0.
            call swsnl2(1, ndir, iw, weights, u, s1, nf, s2, freq, 0.1, 0.7, 0.8, 1.2, &
                        source, depth, spectrum, 0.2, r0, r1, d, a, 0.8, plot, lo, hi, win)
            do jraw = iw(13), iw(14)
                id = modulo(jraw-1,ndir)+1
                do is = 1, nf
                    if (abs(u(is,jraw)-spectrum(id,is,1)*(freq(is)*2.*pi)) > &
                        2.e-6*max(abs(u(is,jraw)),1.e-30)) error stop 'DIA2 large copy mismatch'
                end do
            end do
            if (pass == 1) then
                a_ref = a
                d_ref = d
                r0_ref = r0
                r1_ref = r1
            else if (any(abs(a-a_ref) > 2.e-6*max(abs(a_ref),1.e-30)) .or. &
                     any(abs(d-d_ref) > 2.e-6*max(abs(d_ref),1.e-30)) .or. &
                     any(abs(r0-r0_ref) > 2.e-6*max(abs(r0_ref),1.e-30)) .or. &
                     any(abs(r1-r1_ref) > 2.e-6*max(abs(r1_ref),1.e-30))) then
                error stop 'DIA2 large fast/diagnostic mismatch'
            end if
        end do
    end subroutine test_large_frequency_copy
end program test_dia_workspace
