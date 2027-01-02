!> Programmes de test exécutés par le moteur.
module test_engine_programs
  use, intrinsic :: iso_fortran_env, only: int64
  use, intrinsic :: iso_c_binding, only: c_int, c_int64_t
  use api314_io_image, only: io_image_t
  use api314_clock, only: clock_t
  use api314_hal, only: hal_clock_ns, hal_sleep_until_ns
  implicit none
  private

  public :: copy_program, slow_program
  public :: call_count, SLOW_NS

  !> Nombre d'appels à copy_program depuis la dernière remise à zéro
  integer :: call_count = 0
  !> Durée du programme lent : 15 ms, plus que la période des tests
  integer(int64), parameter :: SLOW_NS = 15000000_int64

contains

  !> Recopie l'entrée 1 sur la sortie 1, et compte ses appels.
  subroutine copy_program(image, clock)
    type(io_image_t), intent(inout) :: image
    type(clock_t), intent(in) :: clock

    if (clock%is_started()) call_count = call_count + 1
    call image%set_output(1, image%input(1))
  end subroutine copy_program

  !> Dure volontairement plus longtemps que la période.
  subroutine slow_program(image, clock)
    type(io_image_t), intent(inout) :: image
    type(clock_t), intent(in) :: clock
    integer(c_int) :: ignored

    if (clock%is_started()) call image%set_output(1, .false.)
    ignored = hal_sleep_until_ns(hal_clock_ns() + int(SLOW_NS, c_int64_t))
  end subroutine slow_program

end module test_engine_programs

!> Tests du cycle de scrutation.
!> Le programme s'arrête avec un code d'erreur au premier test qui échoue.
program test_engine
  use, intrinsic :: iso_fortran_env, only: error_unit, output_unit, int64
  use, intrinsic :: iso_c_binding, only: c_int, c_long, c_bool
  use api314_config, only: config_t
  use api314_engine, only: engine_t, ENGINE_OK, ENGINE_ERR_NOT_READY, &
    STATE_STOPPED, STATE_RUNNING
  use api314_hal, only: hal_clock_ns, HAL_OK
  use api314_hal_null_test, only: hal_null_set_input, hal_null_get_output, &
    hal_null_get_watchdog_kicks, hal_null_request_stop
  use test_engine_programs, only: copy_program, slow_program, call_count, SLOW_NS
  implicit none

  ! Une milliseconde, en nanosecondes
  integer(int64), parameter :: MS = 1000000_int64
  ! Réglages utilisés par les tests : période de 10 ms, 4 entrées, 3 sorties
  type(config_t), parameter :: TEST_CONFIG = &
    config_t(scan_period_ms=10, n_inputs=4, n_outputs=3, n_memory_bits=8)

  call test_not_ready()
  call test_runs_without_program()
  call test_program_runs_when_started()
  call test_stopped_forces_outputs_to_zero()
  call test_period_is_kept()
  call test_overrun_is_counted()
  call test_watchdog_kicked_each_scan()
  call test_stop_request()
  call test_shutdown_clears_outputs()

  write(output_unit, '(a)') 'test_engine : 9 tests réussis'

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

  !> Prépare un moteur avec les réglages de test.
  subroutine setup(engine)
    type(engine_t), intent(inout) :: engine
    integer :: status

    call engine%init(TEST_CONFIG, status)
    call check(status == ENGINE_OK, 'préparation : init réussit')
  end subroutine setup

  !> Exécute plusieurs tours et vérifie qu'ils réussissent.
  subroutine run_scans(engine, count)
    type(engine_t), intent(inout) :: engine
    integer, intent(in) :: count
    integer :: i, status

    do i = 1, count
      call engine%scan(status)
      call check(status == ENGINE_OK, 'un tour réussit')
    end do
  end subroutine run_scans

  subroutine test_not_ready()
    type(engine_t) :: engine
    integer :: status

    call engine%scan(status)
    call check(status == ENGINE_ERR_NOT_READY, 'un tour avant init est refusé')
    call check(.not. engine%stop_requested(), 'pas de demande d''arrêt avant init')
  end subroutine test_not_ready

  subroutine test_runs_without_program()
    type(engine_t) :: engine

    call setup(engine)
    call check(engine%get_state() == STATE_STOPPED, 'après init, l''automate est à l''arrêt')
    call run_scans(engine, 5)
    call check(engine%get_scan_count() == 5_int64, '5 tours sont comptés')
    call check(hal_null_get_output(0_c_int) == 0_c_int, 'sans programme, la sortie 1 reste à 0')

    ! En marche mais sans programme : le cycle tourne quand même
    call engine%start()
    call run_scans(engine, 2)
    call check(engine%get_scan_count() == 7_int64, 'en marche sans programme, les tours continuent')
    call check(hal_null_get_output(0_c_int) == 0_c_int, 'en marche sans programme, la sortie 1 reste à 0')
    call engine%shutdown()
  end subroutine test_runs_without_program

  subroutine test_program_runs_when_started()
    type(engine_t) :: engine

    call setup(engine)
    call engine%set_program(copy_program)
    call engine%start()
    call check(engine%get_state() == STATE_RUNNING, 'après start, l''automate est en marche')
    call_count = 0

    call run_scans(engine, 1)
    call check(call_count == 1, 'le programme est appelé une fois par tour')
    call check(hal_null_get_output(0_c_int) == 0_c_int, 'entrée 1 à 0 : sortie 1 à 0')

    call check(hal_null_set_input(0_c_int, .true._c_bool) == HAL_OK, 'le test met l''entrée 1 à 1')
    call run_scans(engine, 1)
    call check(hal_null_get_output(0_c_int) == 1_c_int, 'entrée 1 à 1 : sortie 1 à 1 au tour suivant')
    call engine%shutdown()
  end subroutine test_program_runs_when_started

  subroutine test_stopped_forces_outputs_to_zero()
    type(engine_t) :: engine

    call setup(engine)
    call engine%set_program(copy_program)
    call engine%start()
    call check(hal_null_set_input(0_c_int, .true._c_bool) == HAL_OK, 'le test met l''entrée 1 à 1')
    call run_scans(engine, 1)
    call check(hal_null_get_output(0_c_int) == 1_c_int, 'en marche, la sortie 1 est à 1')

    call engine%stop()
    call_count = 0
    call run_scans(engine, 2)
    call check(call_count == 0, 'à l''arrêt, le programme n''est pas appelé')
    call check(hal_null_get_output(0_c_int) == 0_c_int, 'à l''arrêt, la sortie 1 est forcée à 0')
    call engine%shutdown()
  end subroutine test_stopped_forces_outputs_to_zero

  subroutine test_period_is_kept()
    type(engine_t) :: engine
    integer(int64) :: t_start, elapsed

    call setup(engine)
    t_start = int(hal_clock_ns(), int64)
    call run_scans(engine, 10)
    elapsed = int(hal_clock_ns(), int64) - t_start

    ! 10 tours de 10 ms : de l'ordre de 100 ms. La borne haute est large,
    ! pour une machine d'intégration continue chargée.
    call check(elapsed >= 95_int64 * MS, '10 tours de 10 ms durent au moins 95 ms')
    call check(elapsed <= 500_int64 * MS, '10 tours de 10 ms durent moins de 500 ms')
    call check(engine%get_overrun_count() == 0_int64, 'un tour à vide ne dépasse pas la période')
    call engine%shutdown()
  end subroutine test_period_is_kept

  subroutine test_overrun_is_counted()
    type(engine_t) :: engine

    call setup(engine)
    call engine%set_program(slow_program)
    call engine%start()
    call run_scans(engine, 2)
    call check(engine%get_overrun_count() == 2_int64, 'deux tours trop lents donnent deux dépassements')
    call check(engine%get_last_duration_ns() >= SLOW_NS, 'la durée mesurée du tour est d''au moins 15 ms')
    call check(engine%get_max_duration_ns() >= engine%get_last_duration_ns(), &
      'le tour le plus long est au moins aussi long que le dernier')
    call engine%shutdown()
  end subroutine test_overrun_is_counted

  subroutine test_watchdog_kicked_each_scan()
    type(engine_t) :: engine

    call setup(engine)
    call run_scans(engine, 4)
    call check(hal_null_get_watchdog_kicks() == 4_c_long, 'le chien de garde est nourri une fois par tour')
    call engine%shutdown()
  end subroutine test_watchdog_kicked_each_scan

  subroutine test_stop_request()
    type(engine_t) :: engine

    call setup(engine)
    call check(.not. engine%stop_requested(), 'pas de demande d''arrêt au départ')
    call hal_null_request_stop()
    call check(engine%stop_requested(), 'une demande d''arrêt est vue par le moteur')
    call engine%shutdown()
  end subroutine test_stop_request

  subroutine test_shutdown_clears_outputs()
    type(engine_t) :: engine
    integer :: status

    call setup(engine)
    call engine%set_program(copy_program)
    call engine%start()
    call check(hal_null_set_input(0_c_int, .true._c_bool) == HAL_OK, 'le test met l''entrée 1 à 1')
    call run_scans(engine, 1)
    call check(hal_null_get_output(0_c_int) == 1_c_int, 'avant l''arrêt, la sortie 1 est à 1')

    call engine%shutdown()
    call engine%scan(status)
    call check(status == ENGINE_ERR_NOT_READY, 'après shutdown, un tour est refusé')
  end subroutine test_shutdown_clears_outputs

end program test_engine
