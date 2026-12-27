!> Tests de l'horloge globale.
!> Le programme s'arrête avec un code d'erreur au premier test qui échoue.
program test_clock
  use, intrinsic :: iso_fortran_env, only: error_unit, output_unit, int64
  use, intrinsic :: iso_c_binding, only: c_int64_t
  use api314_clock, only: clock_t
  use api314_hal, only: hal_clock_ns, hal_sleep_until_ns, HAL_OK
  implicit none

  ! Une milliseconde, en nanosecondes
  integer(int64), parameter :: MS = 1000000_int64
  ! Temps du matériel de départ, arbitraire, utilisé par les tests
  integer(int64), parameter :: RAW_START = 5000_int64 * MS

  call test_not_started()
  call test_starts_at_zero()
  call test_follows_hardware()
  call test_frozen_between_latches()
  call test_hardware_regression()
  call test_restart()
  call test_real_hardware()

  write(output_unit, '(a)') 'test_clock : 7 tests réussis'

contains

  !> Arrête le programme si la condition est fausse.
  subroutine check(condition, label)
    logical, intent(in) :: condition
    character(len=*), intent(in) :: label

    if (.not. condition) then
      write(error_unit, '(a,a)') 'ECHEC : ', label
      error stop 1
    end if
  end subroutine check

  subroutine test_not_started()
    type(clock_t) :: clock

    call check(.not. clock%is_started(), 'une horloge neuve n''est pas démarrée')
    call clock%update(RAW_START)
    call check(clock%now() == 0_int64, 'une horloge non démarrée reste à zéro')
  end subroutine test_not_started

  subroutine test_starts_at_zero()
    type(clock_t) :: clock

    call clock%start_at(RAW_START)
    call check(clock%is_started(), 'l''horloge est démarrée')
    call check(clock%now() == 0_int64, 'le temps part de zéro')
  end subroutine test_starts_at_zero

  subroutine test_follows_hardware()
    type(clock_t) :: clock

    call clock%start_at(RAW_START)
    call clock%update(RAW_START + 5_int64 * MS)
    call check(clock%now() == 5_int64 * MS, 'le temps suit le matériel : 5 ms')
    call clock%update(RAW_START + 12_int64 * MS)
    call check(clock%now() == 12_int64 * MS, 'le temps suit le matériel : 12 ms')
  end subroutine test_follows_hardware

  subroutine test_frozen_between_latches()
    type(clock_t) :: clock
    integer(int64) :: first, second

    call clock%start_at(RAW_START)
    call clock%update(RAW_START + 7_int64 * MS)
    first = clock%now()
    second = clock%now()
    call check(first == second, 'deux lectures dans un même tour sont égales')
  end subroutine test_frozen_between_latches

  subroutine test_hardware_regression()
    type(clock_t) :: clock

    call clock%start_at(RAW_START)
    call clock%update(RAW_START + 10_int64 * MS)

    ! Le matériel recule de 4 ms
    call clock%update(RAW_START + 6_int64 * MS)
    call check(clock%now() == 10_int64 * MS, 'un recul du matériel ne fait pas reculer le temps')
    call check(clock%regression_count() == 1_int64, 'le recul est compté')

    ! Le matériel repart : 2 ms de plus
    call clock%update(RAW_START + 8_int64 * MS)
    call check(clock%now() == 12_int64 * MS, 'après un recul, le temps repart sans saut')
    call check(clock%regression_count() == 1_int64, 'un seul recul a été compté')
  end subroutine test_hardware_regression

  subroutine test_restart()
    type(clock_t) :: clock

    call clock%start_at(RAW_START)
    call clock%update(RAW_START + 30_int64 * MS)
    call clock%update(RAW_START + 20_int64 * MS)

    call clock%start_at(RAW_START + 40_int64 * MS)
    call check(clock%now() == 0_int64, 'un redémarrage remet le temps à zéro')
    call check(clock%regression_count() == 0_int64, 'un redémarrage remet le compteur de reculs à zéro')
  end subroutine test_restart

  subroutine test_real_hardware()
    type(clock_t) :: clock
    integer(int64) :: before
    integer(c_int64_t) :: deadline
    integer(int64), parameter :: WAIT_NS = 20_int64 * MS

    call clock%start()
    call check(clock%now() == 0_int64, 'avec le matériel, le temps part de zéro')

    deadline = hal_clock_ns() + int(WAIT_NS, c_int64_t)
    call check(hal_sleep_until_ns(deadline) == HAL_OK, 'l''attente réussit')

    before = clock%now()
    call check(before == 0_int64, 'sans nouvel appel à latch, le temps reste figé')

    call clock%latch()
    call check(clock%now() >= WAIT_NS, 'après latch, le temps a avancé d''au moins 20 ms')
    call check(clock%regression_count() == 0_int64, 'aucun recul avec le vrai matériel')
  end subroutine test_real_hardware

end program test_clock
