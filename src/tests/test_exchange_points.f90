program test_exchange_points
    use swcomm3, only: mxc, myc
    use m_parall, only: iblkad
    implicit none
    integer :: grid(4,3), points(8), i

    mxc = 4
    myc = 3
    grid = reshape([(i, i=11,22)], shape(grid))
    grid(1,1) = 1
    allocate(iblkad(17))
    iblkad = 0
    iblkad(1) = 2
    iblkad(4) = 8
    iblkad(7) = 13
    iblkad(8:12) = [2, 1, 5, 6, 9]
    iblkad(13:17) = [2, 5, 12, 1, 8]
    points = -1
    call swexpt(grid, points)
    if (any(points /= [1, 15, 16, 19, 15, 22, 1, 18])) &
        error stop 'Incorrect exchange point addresses'

    iblkad(1) = 0
    points = -1
    call swexpt(grid, points)
    if (any(points /= -1)) error stop 'Empty exchange changed points'
    deallocate(iblkad)
    print *, 'Exchange point regression passed'
end program test_exchange_points
