program test_philim
    use swcomm3, only: mdc, msc, mcgrd, micmax, kcgrd, pnums
    implicit none

    integer, parameter :: ndir = 6, nfreq = 4, npoints = 2
    real :: ac2(ndir,nfreq,npoints), expected(ndir,nfreq,npoints)
    real :: old(ndir,nfreq), cgo(nfreq,micmax), kwave(nfreq,micmax)
    real :: sigma(nfreq), delta, qb
    logical :: active(ndir,nfreq)
    integer :: is, nlim(npoints), ismin(npoints), mode

    interface
        subroutine philim(ac2, ac2old, cgo, kwave, spcsig, anybin, islmin, nflim, qb_loc)
            use swcomm3, only: mdc, msc, mcgrd, micmax
            real :: ac2(mdc,msc,mcgrd), ac2old(mdc,msc)
            real :: cgo(msc,micmax), kwave(msc,micmax), spcsig(msc), qb_loc
            logical :: anybin(mdc,msc)
            integer :: islmin(mcgrd), nflim(mcgrd)
        end subroutine philim
    end interface

    mdc = ndir
    msc = nfreq
    mcgrd = npoints
    kcgrd(1) = 2
    pnums(20) = 1.0
    pnums(28) = 0.1
    old = 4.0
    cgo = 1.0
    kwave = 1.0
    sigma = 1.0
    delta = abs((pnums(20)*0.0081)/(2.0*sigma(1)*kwave(1,1)**3*cgo(1,1)))
    active = .true.
    active(:,1) = .false.
    active(5,:) = .false.

    do mode = 1, 3
        ac2 = 9.0
        do is = 1, nfreq
            ac2(:,is,2) = [4.0 + 2.0*delta, 4.0 - 2.0*delta, &
                           4.0 + delta, 4.0 - delta, 4.0 + 2.0*delta, 4.0]
        end do
        expected = ac2
        do is = 2, nfreq
            expected(1,is,2) = old(1,is) + delta
            if (mode == 1) expected(2,is,2) = old(2,is) - delta
        end do
        nlim = [11, 7]
        ismin = [9, 4]
        if (mode == 3) ismin(2) = 1
        if (mode == 1) then
            qb = 0.0
        else if (mode == 2) then
            qb = pnums(28)
        else
            qb = 1.0
        end if
        call philim(ac2, old, cgo, kwave, sigma, active, ismin, nlim, qb)
        if (any(ac2 /= expected)) error stop 'PHILIM action mismatch'
        if (mode == 1) then
            if (any(nlim /= [11, 13])) error stop 'PHILIM two-sided count mismatch'
        else
            if (any(nlim /= [11, 10])) error stop 'PHILIM upper count mismatch'
        end if
        if (mode == 3) then
            if (any(ismin /= [9, 1])) error stop 'PHILIM changed earlier minimum frequency'
        else
            if (any(ismin /= [9, 2])) error stop 'PHILIM minimum frequency mismatch'
        end if
    end do

    active = .false.
    expected = ac2
    nlim = [11, 7]
    ismin = [9, 4]
    call philim(ac2, old, cgo, kwave, sigma, active, ismin, nlim, 0.0)
    if (any(ac2 /= expected) .or. any(nlim /= [11, 7]) .or. any(ismin /= [9, 4])) &
        error stop 'PHILIM changed masked bins'

    active = .true.
    msc = 3
    expected = ac2
    nlim = [11, 7]
    ismin = [9, 4]
    call philim(ac2, old, cgo, kwave, sigma, active, ismin, nlim, 0.0)
    if (any(ac2 /= expected) .or. any(nlim /= [11, 7]) .or. any(ismin /= [9, 4])) &
        error stop 'PHILIM changed a spectrum with three frequencies'
    print *, 'PHILIM regression passed'
end program test_philim
