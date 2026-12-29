program test_sweep_optimizations
    use swcomm3, only: mdc, msc, mcgrd, icmax, micmax, mtrnp, kcgrd, ixcgrd, iycgrd, icur, idiffr, &
                       grav, depmin, imud, pmud, nstatc, ibot, iwcap, lbotmo, pnums, ladds, &
                       mgenr, pwind, icewind, idrag, mdisp, pbot, pwcap, pi, fulcir, mxc, myc, oned, &
                       isurf, ifrsrf, igen, psurf, sweep_window_t, prepare_sweep_window, mreds, &
                       iveg, iturbv, iice, ddir, frintf, jgenr, jgsxw, jreds, jrsxq, jrsxt, jrsxb, jrsxc, &
                       jtran, jtsxg, jtsxt, jtsxs, jrads, sordup_direct_ok
    use swcomm2, only: varmud, dyndep
    use swcomm4, only: testfl, kspher, nptst, iptst, kreptx
    use ocpcomm4, only: ltrace, itest, printf, prtest
    use m_parall, only: mxf, myf
    use m_propcache, only: prop_cache_reset, prop_cache_valid, prop_sinh2, prop_tanh2, prop_sinh2kd
    use m_wcap, only: actot, edrktot, etot2, etot4, km_wam, km01, sigm_10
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
    real :: rdx(micmax), rdy(micmax), trace0(ndir,nfreq,mtrnp), trace1(ndir,nfreq,mtrnp)
    real :: expected_rhs(ndir,nfreq), expected_diagonal(ndir,nfreq)
    real :: expected_lower(ndir,nfreq), expected_upper(ndir,nfreq), leak(ndir,nfreq)
    real :: old_action(ndir,nfreq), old_fast(ndir,nfreq), mat5(ndir,nfreq), mat6(ndir,nfreq)
    real :: expected_trace0(ndir,nfreq,mtrnp), expected_trace1(ndir,nfreq,mtrnp)
    real :: spcdir(ndir,6), wind_gen(ndir,nfreq,mgenr), expected_gen(ndir,nfreq,mgenr)
    real :: wind_test(ndir,nfreq,1), ice, angle
    real :: diss(ndir,nfreq,mdisp), expected_diss(ndir,nfreq,mdisp)
    real :: diss0(ndir,nfreq,mdisp), expected_diss0(ndir,nfreq,mdisp)
    real :: budget_gen0(ndir,nfreq,mgenr), budget_gen1(ndir,nfreq,mgenr)
    real :: budget_red0(ndir,nfreq,mreds), budget_red1(ndir,nfreq,mreds)
    real :: add_result(npoints,22), add_reference(npoints,22)
    real :: bottom_test(ndir,nfreq,1), ubot(npoints), friction(npoints)
    real :: disbk, expected_disbk
    logical :: anywind(ndir), active(ndir,nfreq)
    integer :: low(nfreq), high(nfreq), direction, frequency, scenario, point, wind_stop, raw, caseid, term
    integer :: rescaled(npoints), expected_rescaled(npoints)
    type(sweep_window_t) :: window
    integer :: output_grid(2,2)
    real :: output_action(ndir,nfreq)
    logical :: crossing(4), exception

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
    ladds = .true.
    low = 6
    high = 13
    call prepare_sweep_window(nfreq, low, high, window)
    if (.not.window%same_active .or. .not.window%same_all .or. .not.window%valid .or. &
        window%nseg /= 2 .or. any(window%first /= [6, 1]) .or. any(window%last /= [8, 5])) &
        error stop 'wrapped full-circle window metadata differs'
    call prepare_sweep_window(nfreq, low, high, window, .true.)
    if (.not.window%same_active .or. .not.window%same_all .or. .not.window%valid .or. &
        window%nseg /= 2 .or. any(window%first /= [6, 1]) .or. any(window%last /= [8, 5])) &
        error stop 'known uniform window metadata differs'
    low(4) = 2
    high(4) = 4
    call prepare_sweep_window(3, low, high, window)
    if (.not.window%same_active .or. window%same_all .or. .not.window%valid) &
        error stop 'active-frequency window metadata differs'
    call prepare_sweep_window(nfreq, low, high, window)
    if (window%same_active .or. window%same_all .or. window%valid) &
        error stop 'varying window metadata differs'
    low = 5
    high = 4
    call prepare_sweep_window(nfreq, low, high, window)
    if (.not.window%same_all .or. window%valid .or. window%nseg /= 0) &
        error stop 'empty window metadata differs'
    call prepare_sweep_window(0, low, high, window)
    if (window%same_active .or. window%valid) error stop 'inactive window metadata differs'
    low = -8
    high = 0
    call prepare_sweep_window(nfreq, low, high, window)
    if (window%valid .or. window%nseg /= 0) error stop 'invalid window metadata differs'
    open(newunit=printf, status='scratch')
    prtest = printf

    sigma = [0.4, 0.6, 0.9, 1.2]
    wave = 1.0
    action = 1.0
    pwind(9) = 0.0013
    icewind = 0.25
    nptst = 1
    iptst = 1
    itest = 0
    spcdir = 0.
    do direction = 1, ndir
        angle = 2.0*acos(-1.0)*real(direction-1)/real(ndir)
        spcdir(direction,1) = angle
        spcdir(direction,2) = cos(angle)
        spcdir(direction,3) = sin(angle)
    end do
    do scenario = 1, 12
        low = 1
        high = ndir
        anywind = .true.
        ladds = .true.
        idrag = 2
        ice = 0.
        wind_stop = nfreq
        if (scenario == 1) anywind = .false.
        if (scenario == 3) then
            low = -3
            high = 3
            anywind = [.true., .false., .true., .false., .true., .true., .false., .true.]
        else if (scenario == 4) then
            low = [-3, 1, 2, -2]
            high = [3, 7, 2, 4]
        else if (scenario == 5) then
            ladds = .false.
        else if (scenario == 6) then
            ladds = .false.
            idrag = 6
        else if (scenario == 7) then
            ice = 0.6
        else if (scenario == 8) then
            low = 2
            high = 4
            anywind = [.true., .false., .false., .false., .true., .true., .true., .true.]
        else if (scenario == 9) then
            low = 5
            high = 4
        else if (scenario == 10) then
            wind_stop = 0
        else if (scenario == 11) then
            low = 6
            high = 10
            anywind = [.true., .true., .false., .false., .false., .true., .false., .true.]
        else if (scenario == 12) then
            low = 6
            high = 13
        end if
        do point = 1, 2
            rhs = 0.125
            wind_gen = 0.25
            wind_test = 0.
            testfl = point == 2
            call prepare_sweep_window(wind_stop, low, high, window)
            call swind3(sigma, 0.3, wave, rhs, wind_gen, low, high, action, 1.0, &
                        1.0, wind_test, wind_stop, spcdir, anywind, ice, window)
            if (point == 1) then
                expected_rhs = rhs
                expected_gen = wind_gen
            else if (any(abs(rhs-expected_rhs) > 2.e-6*max(abs(expected_rhs),1.e-30)) .or. &
                     any(abs(wind_gen-expected_gen) > 2.e-6*max(abs(expected_gen),1.e-30))) then
                error stop 'SWIND3 fast and diagnostic paths differ'
            end if
        end do
        if (scenario == 1 .or. scenario == 8 .or. scenario == 9 .or. scenario == 10) then
            if (any(rhs /= 0.125) .or. any(wind_gen /= 0.25)) &
                error stop 'SWIND3 changed a sweep without wind input'
        else if (all(rhs == 0.125)) then
            error stop 'SWIND3 test did not exercise active wind input'
        end if
    end do
    nptst = 0
    ladds = .true.

    call prop_cache_reset()
    nptst = 1
    grav = 9.81
    depth = 10.0
    ubot = 1.0
    friction = 0.04
    ux = 0.25
    uy = -0.5
    ecos = spcdir(:,2)
    esin = spcdir(:,3)
    pbot = 0.
    pbot(1:3) = [0.01, 0.02, 0.038]
    pbot(6:9) = [0.038, 0.067, 20., 45.]
    do scenario = 1, 5
        low = -3
        high = 3
        ibot = 1
        icur = 0
        wave = 0.1
        wave(:,1) = [0.1, 1.1, 0.2, 1.3]
        if (scenario == 2) then
            ibot = 2
            icur = 1
        else if (scenario == 3) then
            ibot = 4
        else if (scenario == 4) then
            wave(:,1) = 1.1
        else if (scenario == 5) then
            wave(:,1) = [0.1, 1.0, 0.2, 0.3]
        end if
        do point = 1, 2
            diagonal = 0.25
            diss = 0.1
            bottom_test = 0.
            testfl = point == 2
            call prepare_sweep_window(nfreq, low, high, window)
            call sbot(0.5, depth, ecos, esin, action, diagonal, wave, sigma, ubot, ux, uy, &
                      low, high, 1, 1, 1, bottom_test, nfreq, diss, .false., friction, window)
            if (point == 1) then
                expected_diagonal = diagonal
                expected_diss = diss
            else if (any(diagonal /= expected_diagonal) .or. any(diss /= expected_diss)) then
                error stop 'SBOT fast and diagnostic paths differ'
            end if
        end do
        if (scenario == 4) then
            if (any(diagonal /= 0.25)) error stop 'SBOT changed deep-water bins'
        else if (all(diagonal == 0.25)) then
            error stop 'SBOT test did not exercise bottom friction'
        end if
    end do
    nptst = 0

    pi = acos(-1.0)
    isurf = 1
    ifrsrf = 0
    igen = 3
    psurf = 0.
    psurf(1) = 1.
    nptst = 1
    do scenario = 1, 6
        low = 1
        high = ndir
        if (scenario == 2) then
            low = -3
            high = 3
        else if (scenario == 3) then
            low = 6
            high = 10
        else if (scenario == 4) then
            low = 5
            high = 4
        else if (scenario == 5) then
            low = [-3, 1, 6, 2]
            high = [3, 8, 10, 4]
        else if (scenario == 6) then
            low = 6
            high = 13
        end if
        do point = 1, 2
            diagonal = 0.25
            rhs = 0.125
            diss = 0.1
            diss0 = 0.2
            wind_test = 0.
            testfl = point == 2
            call prepare_sweep_window(nfreq, low, high, window)
            call ssurf(0.1, 3.0, 0.2, 0.8, 1.0, 0.3, sigma, action, rhs, diagonal, &
                       low, high, wind_test, nfreq, diss0, diss, disbk, 1, window)
            if (point == 1) then
                expected_diagonal = diagonal
                expected_rhs = rhs
                expected_diss = diss
                expected_diss0 = diss0
                expected_disbk = disbk
            else if (any(abs(diagonal-expected_diagonal) > 2.e-6*max(abs(diagonal),1.e-30)) .or. &
                     any(abs(rhs-expected_rhs) > 2.e-6*max(abs(rhs),1.e-30)) .or. &
                     any(abs(diss-expected_diss) > 2.e-6*max(abs(diss),1.e-30)) .or. &
                     any(abs(diss0-expected_diss0) > 2.e-6*max(abs(diss0),1.e-30)) .or. &
                     disbk /= expected_disbk) then
                error stop 'SSURF fast and diagnostic paths differ'
            end if
        end do
        if (scenario /= 4 .and. all(diagonal == 0.25)) error stop 'SSURF test did not exercise breaking'
        diagonal = 0.25
        rhs = 0.125
        diss = 0.1
        diss0 = 0.2
        testfl = .false.
        ladds = .false.
        call prepare_sweep_window(nfreq, low, high, window)
        call ssurf(0.1, 3.0, 0.2, 0.8, 1.0, 0.3, sigma, action, rhs, diagonal, &
                   low, high, wind_test, nfreq, diss0, diss, disbk, 1, window)
        if (any(abs(diagonal-expected_diagonal) > 2.e-6*max(abs(diagonal),1.e-30)) .or. &
            any(abs(rhs-expected_rhs) > 2.e-6*max(abs(rhs),1.e-30)) .or. &
            any(diss /= 0.1) .or. any(diss0 /= 0.2)) error stop 'SSURF budget handling differs'
        ladds = .true.
    end do
    nptst = 0

    actot = 1.0
    edrktot = 1.0
    etot2 = 1.0
    etot4 = 1.0
    km_wam = 0.3
    km01 = 0.3
    sigm_10 = 0.8
    pi = acos(-1.0)
    pwcap = 0.
    pwcap(1) = 2.36e-5
    pwcap(2) = 0.00302
    pwcap(6) = 0.7
    pwcap(7) = 0.001
    pwcap(9) = 2.
    pwcap(10) = 0.5
    wave(:,1) = [0.1, 0.2, 0.3, 0.4]
    cgo = 1.
    cax = 0.
    low = [-3, 1, 6, 2]
    high = [3, 8, 10, 4]
    nptst = 1
    do scenario = 1, 12
        low = [-3, 1, 6, 2]
        high = [3, 8, 10, 4]
        if (scenario > 9) then
            low = -3
            high = 3
        end if
        iwcap = 1 + mod(scenario-1,2)
        if ((scenario > 6 .and. scenario <= 9) .or. scenario == 12) iwcap = 5
        pwcap(7) = 0.001
        if (scenario == 8) pwcap(7) = 1.0
        select case (mod(scenario-1,3))
        case (0)
            pwcap(11) = 1.
        case (1)
            pwcap(11) = 2.
        case (2)
            pwcap(11) = 1.3
        end select
        do point = 1, 2
            diagonal = 0.25
            rhs = 0.125
            diss = 0.1
            diss0 = 0.2
            wind_test = 0.
            testfl = point == 2
            call prepare_sweep_window(nfreq-1, low, high, window)
            call swcap(spcdir, sigma, wave, action, low, high, nfreq-1, 1.0, &
                       diagonal, rhs, wind_test, cgo, 0.3, cax, depth, diss, diss0, window)
            if (point == 1) then
                expected_diagonal = diagonal
                expected_rhs = rhs
                expected_diss = diss
                expected_diss0 = diss0
            else if (any(abs(diagonal-expected_diagonal) > 2.e-6*max(abs(diagonal),1.e-30)) .or. &
                     any(abs(rhs-expected_rhs) > 2.e-6*max(abs(rhs),1.e-30)) .or. &
                     any(abs(diss-expected_diss) > 2.e-6*max(abs(diss),1.e-30)) .or. &
                     any(abs(diss0-expected_diss0) > 2.e-6*max(abs(diss0),1.e-30))) then
                error stop 'SWCAP fast and diagnostic paths differ'
            end if
        end do
        if (all(diagonal == 0.25)) error stop 'SWCAP test did not exercise whitecapping'
    end do
    nptst = 0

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
            call prepare_sweep_window(nfreq, low, high, window)
            call solmat(low, high, action, rhs, diagonal, upper, lower, window)
            if (point == 1) then
                expected = action
            else if (any(action /= expected)) then
                error stop 'SOLMAT fast and diagnostic paths differ'
            end if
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
    call sproxy(oldx, oldy, cgo, ecos, esin, ux, uy, 1, .true., 1, nstencil, nfreq, 1, ndir)
    cax = -99.0
    cay = -99.0
    call sproxy(cax, cay, cgo, ecos, esin, ux, uy, 1, .false., 1, nstencil, nfreq, 1, ndir)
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
    call sproxy(cax, cay, cgo, ecos, esin, ux, uy, 1, .false., 1, nstencil, nfreq, 1, ndir)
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
    ibot = 0
    iwcap = 0
    lbotmo = .false.
    nptst = 0
    icur = 0
    nstatc = 0
    dyndep = .false.
    pnums(32) = 1.
    call swapre(npoints, depth, mud, sigma)
    if (allocated(prop_sinh2) .or. allocated(prop_tanh2) .or. allocated(prop_sinh2kd)) &
        error stop 'unneeded caches were allocated'
    lbotmo = .true.
    call swapre(npoints, depth, mud, sigma)
    if (.not. allocated(prop_sinh2) .or. allocated(prop_tanh2) .or. allocated(prop_sinh2kd)) &
        error stop 'output-only bottom cache is incorrect'
    ibot = 2
    iwcap = 8
    icur = 1
    direct_dmw = -99.0
    call prop_cache_reset()
    call swapar(depth, mud, direct_wave, direct_cgo, direct_dmw, sigma)
    call swapre(npoints, depth, mud, sigma)
    if (.not. prop_cache_valid) error stop 'dispersion cache was not prepared'
    if (.not. allocated(prop_sinh2) .or. .not. allocated(prop_tanh2) .or. .not. allocated(prop_sinh2kd)) &
        error stop 'bottom-motion cache was not prepared'
    do point = 3, npoints
        if (any(prop_sinh2(:,point) /= sinh(min(30., direct_wave(:,point-1)*depth(point)))**2) .or. &
            any(prop_tanh2(:,point) /= tanh(min(30., direct_wave(:,point-1)*depth(point)))**2)) &
            error stop 'cached bottom-motion factors differ from direct calculation'
        if (any(abs(prop_sinh2kd(:,point) - sinh(2.*min(30., direct_wave(:,point-1)*depth(point)))) > &
            1.e-6*max(1., abs(prop_sinh2kd(:,point))))) &
            error stop 'cached refraction factors differ from direct calculation'
    end do
    dmw = -99.0
    call swapar(depth, mud, wave, cgo, dmw, sigma)
    if (any(wave /= direct_wave) .or. any(cgo /= direct_cgo) .or. any(dmw /= direct_dmw)) &
        error stop 'cached dispersion differs from direct calculation'
    call prop_cache_reset()
    if (prop_cache_valid) error stop 'dispersion cache was not reset'
    if (allocated(prop_sinh2) .or. allocated(prop_tanh2) .or. allocated(prop_sinh2kd)) &
        error stop 'bottom-motion cache was not reset'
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
    do point = 3, npoints
        if (any(prop_sinh2(:,point) /= sinh(min(30., direct_wave(:,point-1)*depth(point)))**2) .or. &
            any(prop_tanh2(:,point) /= tanh(min(30., direct_wave(:,point-1)*depth(point)))**2)) &
            error stop 'cached muddy bottom-motion factors differ from direct calculation'
    end do
    call prop_cache_reset()

    nstatc = 0
    kspher = 0
    rdx = 0.0
    rdy = 0.0
    rdx(1:2) = [0.2, -0.3]
    rdy(1:2) = [0.1, 0.4]
    do point = 1, nstencil
        do frequency = 1, nfreq
            do direction = 1, ndir
                cax(direction,frequency,point) = 0.1*direction - 0.03*point
                cay(direction,frequency,point) = 0.05*frequency + 0.02*point
                action(direction,frequency,point) = 0.03*(direction + point) + 0.01*frequency
            end do
        end do
    end do
    do scenario = 1, 4
        low = 1
        high = ndir
        if (scenario == 2) then
            low = -3
            high = 3
        else if (scenario == 3) then
            low = [-3, 1, -2, 9]
            high = [-1, 7, 4, -9]
        else if (scenario == 4) then
            low = 2
            high = 2
        end if
        call prepare_sweep_window(nfreq, low, high, window)
        do point = 1, 2
            rhs = 0.1
            diagonal = 0.2
            trace0 = 0.3
            trace1 = 0.4
            testfl = point == 2
            itest = 120
            call sordup(nfreq, low, high, cax, cay, action, rhs, diagonal, rdx, rdy, trace0, trace1, &
                        cgo, spcdir, window, .false., .true.)
            if (point == 1) then
                expected_rhs = rhs
                expected_diagonal = diagonal
                expected_trace0 = trace0
                expected_trace1 = trace1
            else if (any(abs(rhs-expected_rhs) > 2.e-6*max(1.,abs(expected_rhs))) .or. &
                     any(abs(diagonal-expected_diagonal) > 2.e-6*max(1.,abs(expected_diagonal))) .or. &
                     any(abs(trace0-expected_trace0) > 2.e-6*max(1.,abs(expected_trace0))) .or. &
                     any(abs(trace1-expected_trace1) > 2.e-6*max(1.,abs(expected_trace1)))) then
                error stop 'SORDUP fast and diagnostic paths differ'
            end if
        end do
        rhs = 0.1
        diagonal = 0.2
        trace0 = 0.3
        trace1 = 0.4
        testfl = .false.
        ladds = .false.
        call sordup(nfreq, low, high, cax, cay, action, rhs, diagonal, rdx, rdy, trace0, trace1, &
                    cgo, spcdir, window, .false., .false.)
        if (any(abs(rhs-expected_rhs) > 2.e-6*max(1.,abs(expected_rhs))) .or. &
            any(abs(diagonal-expected_diagonal) > 2.e-6*max(1.,abs(expected_diagonal)))) &
            error stop 'SORDUP physics changed without a budget'
        if (any(trace0 /= 0.3) .or. any(trace1 /= 0.4)) &
            error stop 'SORDUP wrote an unrequested budget'
        ladds = .true.
    end do

    icur = 0
    idiffr = 0
    dyndep = .false.
    low = 1
    high = ndir
    call prepare_sweep_window(nfreq, low, high, window)
    if (.not. sordup_direct_ok(0, .false., .false., .true., window)) &
        error stop 'SORDUP direct path rejected eligible window'
    if (sordup_direct_ok(1, .false., .false., .true., window) .or. &
        sordup_direct_ok(0, .true., .false., .true., window) .or. &
        sordup_direct_ok(0, .false., .true., .true., window) .or. &
        sordup_direct_ok(0, .false., .false., .false., window)) &
        error stop 'SORDUP direct path accepted unsupported mode'
    icur = 1
    if (sordup_direct_ok(0, .false., .false., .true., window)) error stop 'SORDUP accepted currents'
    icur = 0
    idiffr = 1
    if (sordup_direct_ok(0, .false., .false., .true., window)) error stop 'SORDUP accepted diffraction'
    idiffr = 0
    mdc = 73
    if (sordup_direct_ok(0, .false., .false., .true., window)) error stop 'SORDUP accepted too many directions'
    mdc = ndir
    low(2) = 2
    call prepare_sweep_window(nfreq, low, high, window)
    if (sordup_direct_ok(0, .false., .false., .true., window)) error stop 'SORDUP accepted varying window'
    do scenario = 1, 4
        low = 1
        high = ndir
        if (scenario == 2) then
            low = -3
            high = 3
        else if (scenario == 3) then
            low = [1, 2, 1, 2]
            high = [4, 5, 4, 5]
        else if (scenario == 4) then
            low = 6
            high = 10
        end if
        kcgrd(1:nstencil) = [(point+1, point=1,nstencil)]
        if (scenario == 4) kcgrd(2) = 1
        do point = 1, nstencil
            do frequency = 1, nfreq
                cgo(frequency,point) = 0.4 + 0.07*frequency + 0.02*point
                do direction = 1, ndir
                    cax(direction,frequency,point) = cgo(frequency,point)*spcdir(direction,2)
                    cay(direction,frequency,point) = cgo(frequency,point)*spcdir(direction,3)
                end do
            end do
            if (kcgrd(point) <= 1) then
                cax(:,:,point) = 0.
                cay(:,:,point) = 0.
            end if
        end do
        call prepare_sweep_window(nfreq, low, high, window)
        oldx = cax
        oldy = cay
        do caseid = 1, 2
            do point = 1, 2
                rhs = 0.1
                diagonal = 0.2
                trace0 = 0.3
                trace1 = 0.4
                testfl = point == 2
                cax = oldx
                cay = oldy
                if (point == 1 .and. window%valid) then
                    cax(:,:,2:nstencil) = -99.
                    cay(:,:,2:nstencil) = -99.
                end if
                call sordup(nfreq, low, high, cax, cay, action, rhs, diagonal, rdx, rdy, trace0, trace1, &
                            cgo, spcdir, window, .true., caseid == 1)
                if (point == 1) then
                    expected_rhs = rhs
                    expected_diagonal = diagonal
                    expected_trace0 = trace0
                    expected_trace1 = trace1
                else if (any(abs(rhs-expected_rhs) > 2.e-6*max(1.,abs(expected_rhs))) .or. &
                         any(abs(diagonal-expected_diagonal) > 2.e-6*max(1.,abs(expected_diagonal))) .or. &
                         any(abs(trace0-expected_trace0) > 2.e-6*max(1.,abs(expected_trace0))) .or. &
                         any(abs(trace1-expected_trace1) > 2.e-6*max(1.,abs(expected_trace1)))) then
                    error stop 'SORDUP direct and diagnostic paths differ'
                end if
            end do
            if (caseid == 2 .and. (any(trace0 /= 0.3) .or. any(trace1 /= 0.4))) &
                error stop 'SORDUP direct path wrote an unrequested budget'
        end do
    end do
    kcgrd(1:nstencil) = [(point+1, point=1,nstencil)]

    iveg = 0
    iturbv = 0
    imud = 0
    iice = 0
    ddir = 0.2
    frintf = 0.1
    jgenr = 1
    jgsxw = 1
    jreds = 1
    jrsxq = 1
    jrsxt = 1
    jrsxb = 1
    jrsxc = 1
    jtran = 1
    jtsxg = 1
    jtsxt = 1
    jtsxs = 1
    jrads = 1
    do term = 1, mdisp
        do frequency = 1, nfreq
            do direction = 1, ndir
                diss0(direction,frequency,term) = 0.001*(term + direction)
                diss(direction,frequency,term) = 0.002*(term + frequency)
            end do
        end do
    end do
    budget_gen0 = 0.01
    budget_gen1 = 0.02
    budget_red0 = 0.03
    budget_red1 = 0.04
    trace0 = 0.05
    trace1 = 0.06
    leak = 0.07
    lower = 0.08
    upper = 0.09
    mat5 = 0.10
    mat6 = 0.11
    do scenario = 1, 11
        low = 1
        high = ndir
        wind_stop = nfreq
        iveg = 0
        jgenr = 1
        jreds = 1
        jtran = 1
        jrads = 1
        if (scenario == 2) then
            low = -3
            high = 3
        else if (scenario == 3) then
            low = 6
            high = 10
        else if (scenario == 4) then
            low = [1, 2, 1, 2]
            high = [4, 5, 4, 5]
        else if (scenario == 5) then
            wind_stop = nfreq-1
        else if (scenario == 6) then
            jgenr = 2
        else if (scenario == 7) then
            jtran = 2
        else if (scenario == 8) then
            iveg = 1
        else if (scenario == 9) then
            jreds = 2
        else if (scenario == 10) then
            jrads = 2
        end if
        active = .false.
        do frequency = 1, wind_stop
            do raw = low(frequency), high(frequency)
                direction = raw
                if (direction < 1) direction = direction+ndir
                if (direction > ndir) direction = direction-ndir
                active(direction,frequency) = .true.
            end do
        end do
        call prepare_sweep_window(wind_stop, low, high, window)
        testfl = scenario == 11
        call calculate_adddis(.false., add_reference)
        call calculate_adddis(.true., add_result)
        if (any(abs(add_result-add_reference) > 2.e-6*max(1.e-8,abs(add_reference)))) &
            error stop 'ADDDIS fast and scalar paths differ'
        if (add_result(kcgrd(1),1) == 0.125) error stop 'ADDDIS did not accumulate dissipation'
        if (add_result(kcgrd(1),2) == 0.125) error stop 'ADDDIS did not accumulate leak'
        if (add_result(kcgrd(1),10) == 0.125) error stop 'ADDDIS did not accumulate swell dissipation'
    end do
    iveg = 0
    jgenr = 1
    jreds = 1
    jtran = 1
    jrads = 1
    testfl = .false.

    fulcir = .true.
    ladds = .false.
    pnums(6) = 0.5
    do frequency = 1, nfreq
        do direction = 1, ndir
            cax(direction,frequency,1) = 0.1*sin(real(direction+frequency))
        end do
    end do
    cax(2,1,1) = 1.e-8
    cax(3,1,1) = -1.e-8
    do scenario = 1, 10
        ladds = scenario > 5
        caseid = mod(scenario-1,5)+1
        low = 1
        high = ndir
        if (caseid == 2) then
            low = -3
            high = 3
        else if (caseid == 3) then
            low = [2, -3, 5, 6]
            high = [2, 3, 4, 10]
        else if (caseid == 4) then
            low = 3
            high = 5
        else if (caseid == 5) then
            low = 6
            high = 13
        end if
        active = .false.
        do frequency = 1, nfreq
            do raw = low(frequency), high(frequency)
                direction = raw
                if (direction < 1) direction = direction+ndir
                if (direction > ndir) direction = direction-ndir
                active(direction,frequency) = .true.
            end do
        end do
        do point = 1, 2
            lower = 0.1
            upper = 0.2
            diagonal = 0.3
            rhs = 0.4
            leak = 0.5
            trace0 = 0.6
            trace1 = 0.7
            call prepare_sweep_window(nfreq, low, high, window)
            call strsd(0.1, low, high, cax, lower, diagonal, upper, rhs, action, nfreq, &
                       active, leak, trace0, trace1, point == 1, window)
            if (point == 1) then
                expected_lower = lower
                expected_upper = upper
                expected_diagonal = diagonal
                expected_rhs = rhs
                expected_trace0 = trace0
                expected_trace1 = trace1
            else if (any(abs(lower-expected_lower) > 2.e-6*max(abs(lower),1.e-30)) .or. &
                     any(abs(upper-expected_upper) > 2.e-6*max(abs(upper),1.e-30)) .or. &
                     any(abs(diagonal-expected_diagonal) > 2.e-6*max(abs(diagonal),1.e-30)) .or. &
                     any(abs(rhs-expected_rhs) > 2.e-6*max(abs(rhs),1.e-30)) .or. &
                     any(abs(trace0-expected_trace0) > 2.e-6*max(abs(trace0),1.e-30)) .or. &
                     any(abs(trace1-expected_trace1) > 2.e-6*max(abs(trace1),1.e-30))) then
                error stop 'STRSD fast and scalar paths differ'
            end if
            if (any(leak /= 0.5)) error stop 'STRSD changed leak for a full circle'
            if (.not.ladds .and. (any(trace0 /= 0.6) .or. any(trace1 /= 0.7))) &
                error stop 'STRSD changed an unrequested budget'
        end do
    end do
    ladds = .true.

    do scenario = 1, 2
        low = [-3, 1, 6, 2]
        high = [3, 8, 10, 4]
        if (scenario == 2) then
            low = 6
            high = 13
        end if
        active = .false.
        do frequency = 1, nfreq
            do raw = low(frequency), high(frequency)
                direction = raw
                if (direction < 1) direction = direction+ndir
                if (direction > ndir) direction = direction-ndir
                active(direction,frequency) = .true.
            end do
        end do
        icur = 0
        nstatc = 0
        fulcir = .true.
        testfl = .false.
        pnums(30) = 0.05
        do point = 1, 2
            old_action = -10.
            lower = 0.1
            upper = 0.2
            diagonal = 0.3
            rhs = 0.4
            mat5 = 0.5
            mat6 = 0.6
            call prepare_sweep_window(nfreq-1, low, high, window)
            call solpre(action, old_action, rhs, lower, diagonal, upper, mat5, mat6, &
                        low, high, active, 1, 1, 1, ndir, nfreq-1, sigma, point == 1, window)
            if (point == 1) then
                old_fast = old_action
                expected_lower = lower
                expected_upper = upper
                expected_diagonal = diagonal
                expected_rhs = rhs
            else
                if (any(abs(diagonal-expected_diagonal) > 2.e-6*max(abs(diagonal),1.e-30)) .or. &
                    any(abs(rhs-expected_rhs) > 2.e-6*max(abs(rhs),1.e-30)) .or. &
                    any(lower /= expected_lower) .or. any(upper /= expected_upper)) &
                    error stop 'SOLPRE fast and scalar matrices differ'
                if (any(active .and. old_fast /= old_action) .or. &
                    any(.not.active .and. old_fast /= -10.)) error stop 'SOLPRE sector copy mismatch'
            end if
        end do
    end do

    testfl = .false.
    low = [-3, 1, -2, 6]
    high = [3, 8, -1, 10]
    do scenario = 1, 3
        action = 1.0
        if (scenario == 2) action(7,1,kcgrd(1)) = -0.25
        if (scenario == 2) action(3,2,kcgrd(1)) = -0.5
        if (scenario == 2) action(8,3,kcgrd(1)) = -0.75
        if (scenario == 2) action(2,4,kcgrd(1)) = -0.1
        if (scenario == 3) action(:,:,kcgrd(1)) = -1.0
        expected = action
        rescaled = 0
        expected_rescaled = 0
        call reference_rescale(expected, low, high, expected_rescaled)
        call prepare_sweep_window(nfreq, low, high, window)
        call rescale(action, nfreq, low, high, rescaled, window)
        if (any(action /= expected) .or. any(rescaled /= expected_rescaled)) &
            error stop 'RESCALE changed the spectrum or negative-bin count'
    end do
    do scenario = 1, 5
        low = 1
        high = ndir
        if (scenario == 2) then
            low = -3
            high = 3
        else if (scenario == 3) then
            low = 6
            high = 10
        else if (scenario == 5) then
            low = 6
            high = 13
        end if
        action = 1.
        action(7,1,kcgrd(1)) = -0.25
        action(2,2,kcgrd(1)) = -0.5
        action(:,3,kcgrd(1)) = -1.
        if (scenario == 4) action = 1.e-16
        if (scenario == 4) action(2,1,kcgrd(1)) = -1.e-17
        expected = action
        rescaled = 5
        expected_rescaled = 5
        call reference_rescale(expected, low, high, expected_rescaled)
        call prepare_sweep_window(nfreq, low, high, window)
        call rescale(action, nfreq, low, high, rescaled, window)
        if (any(abs(action-expected) > 2.e-6*max(abs(expected),1.e-30)) .or. &
            any(rescaled /= expected_rescaled)) error stop 'RESCALE shared window mismatch'
    end do
    mxc = 2
    myc = 2
    oned = .false.
    kreptx = 0
    depmin = 0.05
    depth = 20.
    output_grid = reshape([2, 3, 4, 5], [2, 2])
    crossing = .false.
    do point = 1, npoints
        action(:,:,point) = real(point)
    end do
    call swoina(0., 0., action, output_action, output_grid, depth, crossing, exception)
    if (exception .or. any(output_action /= 2.)) error stop 'SWOINA grid point copy differs'
    call swoina(0.5, 0.5, action, output_action, output_grid, depth, crossing, exception)
    if (exception .or. any(output_action /= 3.5)) error stop 'SWOINA interpolation differs'
    crossing(1) = .true.
    call swoina(0.5, 0.5, action, output_action, output_grid, depth, crossing, exception)
    if (exception .or. any(abs(output_action-4.) > 1.e-6)) &
        error stop 'SWOINA obstacle interpolation differs'
    crossing = .false.
    depth(3) = 0.
    output_action = -1.
    call swoina(0.5, 0.5, action, output_action, output_grid, depth, crossing, exception)
    if (.not.exception .or. any(output_action /= 0.)) error stop 'SWOINA dry point is not cleared'
    close(printf)
    print *, 'Sweep optimization regression passed'
contains
    subroutine calculate_adddis(exact, values)
        logical, intent(in) :: exact
        real, intent(out) :: values(npoints,22)
        values = 0.125
        call adddis(values(:,1), values(:,2), action, active, diss0, diss, budget_gen0, budget_gen1, &
                    budget_red0, budget_red1, trace0, trace1, lower, upper, mat5, mat6, &
                    values(:,3), values(:,4), values(:,5), values(:,6), values(:,7), values(:,8), &
                    values(:,9), values(:,10), values(:,11), values(:,12), values(:,13), values(:,14), &
                    values(:,15), values(:,16), values(:,17), values(:,18), values(:,19), values(:,20), &
                    values(:,21), leak, values(:,22), sigma, wind_stop, exact, window)
    end subroutine calculate_adddis

    subroutine reference_rescale(spectrum, first, last, counts)
        real, intent(inout) :: spectrum(ndir,nfreq,npoints)
        integer, intent(in) :: first(nfreq), last(nfreq)
        integer, intent(inout) :: counts(npoints)
        integer :: is, raw, id, ip
        real :: total, positive, factor
        logical :: negative
        ip = kcgrd(1)
        do is = 1, nfreq
            total = 0.
            positive = 0.
            negative = .false.
            do raw = first(is), last(is)
                id = raw
                if (id < 1) id = id + ndir
                if (id > ndir) id = id - ndir
                total = total + spectrum(id,is,ip)
                if (spectrum(id,is,ip) < 0.) then
                    counts(ip) = counts(ip) + 1
                    negative = .true.
                else
                    positive = positive + spectrum(id,is,ip)
                end if
            end do
            if (.not. negative) cycle
            factor = total / max(positive,1.e-15)
            do raw = first(is), last(is)
                id = raw
                if (id < 1) id = id + ndir
                if (id > ndir) id = id - ndir
                if (spectrum(id,is,ip) < 0.) spectrum(id,is,ip) = 0.
                if (factor >= 0.) spectrum(id,is,ip) = factor*spectrum(id,is,ip)
            end do
        end do
    end subroutine reference_rescale
end program test_sweep_optimizations
