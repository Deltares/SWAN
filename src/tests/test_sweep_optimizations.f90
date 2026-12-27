program test_sweep_optimizations
    use swcomm3, only: mdc, msc, mcgrd, icmax, kcgrd, ixcgrd, iycgrd, icur, idiffr, &
                       grav, depmin, imud, pmud
    use swcomm2, only: varmud
    use swcomm4, only: testfl
    use ocpcomm4, only: ltrace, itest, printf, prtest
    use m_parall, only: mxf, myf
    use m_propcache, only: prop_cache_reset, prop_cache_valid
    implicit none

    integer, parameter :: ndir = 8, nfreq = 4, nstencil = 7, npoints = 8
    real :: action(ndir,nfreq,npoints), expected(ndir,nfreq,npoints)
    real :: lower(ndir,nfreq), upper(ndir,nfreq), diagonal(ndir,nfreq), rhs(ndir,nfreq)
    real :: cax(ndir,nfreq,nstencil), cay(ndir,nfreq,nstencil)
    real :: oldx(ndir,nfreq,nstencil), oldy(ndir,nfreq,nstencil)
    real :: cgo(nfreq,nstencil), ecos(ndir), esin(ndir), ux(npoints), uy(npoints)
    real :: depth(npoints), mud(npoints), sigma(nfreq)
    real :: wave(nfreq,nstencil), direct_wave(nfreq,nstencil)
    real :: direct_cgo(nfreq,nstencil), dmw(nfreq,nstencil), direct_dmw(nfreq,nstencil)
    integer :: low(nfreq), high(nfreq), direction, frequency, scenario, point

    mdc = ndir
    msc = nfreq
    mcgrd = npoints
    icmax = nstencil
    kcgrd(1:nstencil) = [(point+1, point=1,nstencil)]
    ixcgrd = 1
    iycgrd = 1
    mxf = 1
    myf = 1
    ltrace = .false.
    open(newunit=printf, status='scratch')
    prtest = printf

    do scenario = 1, 4
        low = 1
        high = ndir
        if (scenario == 2) then
            low = -3
            high = 3
        else if (scenario == 3) then
            low = 2
            high = 2
        else if (scenario == 4) then
            low = [-3, 1, 2, -2]
            high = [3, 7, 2, 4]
        end if
        do point = 1, 2
            action = -2.0
            do frequency = 1, nfreq
                do direction = 1, ndir
                    lower(direction,frequency) = 0.02 * direction
                    upper(direction,frequency) = -0.01 * frequency
                    diagonal(direction,frequency) = 2.0 + 0.1 * direction
                    rhs(direction,frequency) = 0.2 * (direction + frequency)
                end do
            end do
            diagonal(8,1) = -1.e-25
            testfl = point == 2
            itest = 120
            call solmat(low, high, action, rhs, diagonal, upper, lower)
            if (point == 1) then
                expected = action
            else if (any(action /= expected)) then
                error stop 'SOLMAT fast and diagnostic paths differ'
            end if
            if (any(rhs /= 0.0) .or. any(diagonal /= 0.0)) &
                error stop 'SOLMAT did not clear the matrix'
        end do
    end do

    icur = 1
    idiffr = 0
    cgo = 2.0
    ecos = [(0.1*direction, direction=1,ndir)]
    esin = -ecos
    ux = 0.25
    uy = -0.5
    testfl = .false.
    itest = 0
    call sproxy(oldx, oldy, cgo, ecos, esin, ux, uy, 1, .true.)
    cax = -99.0
    cay = -99.0
    call sproxy(cax, cay, cgo, ecos, esin, ux, uy, 1, .false.)
    do point = 1, nstencil
        if (point == 4 .or. point == 5) then
            if (any(cax(:,:,point) /= -99.0) .or. any(cay(:,:,point) /= -99.0)) &
                error stop 'SPROXY changed unused current-level points'
        else
            if (any(cax(:,:,point) /= oldx(:,:,point)) .or. &
                any(cay(:,:,point) /= oldy(:,:,point))) &
                error stop 'SPROXY changed a required current-level point'
        end if
    end do
    testfl = .true.
    itest = 120
    call sproxy(cax, cay, cgo, ecos, esin, ux, uy, 1, .false.)
    if (any(cax /= oldx) .or. any(cay /= oldy)) &
        error stop 'SPROXY diagnostic points were not computed'

    grav = 9.81
    depmin = 0.05
    imud = 0
    varmud = .false.
    testfl = .false.
    sigma = [0.4, 0.6, 0.9, 1.2]
    depth = [0.0, 0.01, 1.0, 2.0, 4.0, 8.0, 16.0, 32.0]
    mud = 0.0
    direct_dmw = -99.0
    call prop_cache_reset()
    call swapar(depth, mud, direct_wave, direct_cgo, direct_dmw, sigma)
    call swapre(npoints, depth, mud, sigma)
    if (.not. prop_cache_valid) error stop 'dispersion cache was not prepared'
    dmw = -99.0
    call swapar(depth, mud, wave, cgo, dmw, sigma)
    if (any(wave /= direct_wave) .or. any(cgo /= direct_cgo) .or. any(dmw /= direct_dmw)) &
        error stop 'cached dispersion differs from direct calculation'
    call prop_cache_reset()
    if (prop_cache_valid) error stop 'dispersion cache was not reset'
    depth(3) = 3.0
    call swapre(npoints, depth, mud, sigma)
    call swapar(depth, mud, wave, cgo, dmw, sigma)
    if (all(wave(:,2) == direct_wave(:,2))) error stop 'dispersion cache retained old depth'
    call prop_cache_reset()

    imud = 1
    varmud = .true.
    pmud(1:5) = [0.2, 1200.0, 0.01, 1025.0, 1.e-6]
    mud = [0.0, 0.0, 0.05, 0.1, 0.2, 0.3, 0.4, 0.5]
    direct_dmw = -99.0
    call swapar(depth, mud, direct_wave, direct_cgo, direct_dmw, sigma)
    call swapre(npoints, depth, mud, sigma)
    dmw = -99.0
    call swapar(depth, mud, wave, cgo, dmw, sigma)
    if (any(wave /= direct_wave) .or. any(cgo /= direct_cgo) .or. any(dmw /= direct_dmw)) &
        error stop 'cached muddy dispersion differs from direct calculation'
    call prop_cache_reset()
    close(printf)
    print *, 'Sweep optimization regression passed'
end program test_sweep_optimizations
