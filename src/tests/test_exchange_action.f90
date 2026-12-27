program test_exchange_action
    use mpi
    use swcomm3, only: mdc, msc, mcgrd, mxc, myc
    use m_parall, only: iblkad, comm, swreal, parll
    implicit none
    integer, parameter :: ndir = 3, nfreq = 2, npoints = 6
    integer :: ierr, rank, nproc, peers(2), i, j, k, n, start, peer_index
    integer :: grid(npoints)
    real :: action(ndir,nfreq,npoints), expected(ndir,nfreq,npoints)

    call MPI_Init(ierr)
    call MPI_Comm_rank(MPI_COMM_WORLD, rank, ierr)
    call MPI_Comm_size(MPI_COMM_WORLD, nproc, ierr)
    if (nproc /= 3) error stop 'This test requires three MPI processes'
    comm = MPI_COMM_WORLD
    swreal = MPI_REAL
    parll = .true.
    mdc = ndir
    msc = nfreq
    mcgrd = npoints
    mxc = npoints
    myc = 1
    grid = [(i, i=1,npoints)]
    n = 0
    do i = 0, nproc-1
        if (i == rank) cycle
        n = n + 1
        peers(n) = i
    end do
    allocate(iblkad(17))
    iblkad = 0
    iblkad(1) = 2
    do i = 1, 2
        start = 3 + 5*i
        iblkad(3*i-1) = peers(i) + 1
        iblkad(3*i+1) = start
        iblkad(start:start+4) = [2, i, i+1, i+3, i+4]
    end do
    do k = 1, npoints
        do j = 1, nfreq
            do i = 1, ndir
                action(i,j,k) = value(rank,k,j,i)
            end do
        end do
    end do
    expected = action
    do n = 1, 2
        peer_index = rank + 1
        if (rank > peers(n)) peer_index = rank
        do k = 1, 2
            do j = 1, nfreq
                do i = 1, ndir
                    expected(i,j,n+3+k-1) = value(peers(n),peer_index+k-1,j,i)
                end do
            end do
        end do
    end do
    call swexac(action,grid)
    if (any(action /= expected)) error stop 'Incorrect batched action-density exchange'
    iblkad(8) = 0
    iblkad(13) = 0
    call swexac(action,grid)
    if (any(action /= expected)) error stop 'Empty exchange changed action density'
    deallocate(iblkad)
    call MPI_Finalize(ierr)
contains
    real function value(owner, point, frequency, direction)
        integer, intent(in) :: owner, point, frequency, direction
        value = real(10000*owner + 100*point + 10*frequency + direction)
    end function value
end program test_exchange_action
