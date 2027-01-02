!> Tests de l'interface matériel, sur la réalisation vide.
!> Le programme s'arrête avec un code d'erreur au premier test qui échoue.
program test_hal
  use, intrinsic :: iso_fortran_env, only: error_unit, output_unit
  use, intrinsic :: iso_c_binding, only: c_int, c_int64_t, c_bool, c_null_char
  use api314_hal, only: hal_init, hal_read_inputs, hal_write_outputs, &
    hal_clock_ns, hal_sleep_until_ns, hal_watchdog_kick, hal_shutdown, &
    hal_retain_save, hal_retain_load, &
    HAL_OK, HAL_ERR_ARGUMENT, HAL_ERR_NOT_READY, HAL_ERR_NO_DATA, HAL_ERR_BAD_DATA, &
    HAL_ERR_MISMATCH
  use api314_hal_null_test, only: hal_null_retain_erase, hal_null_retain_damage, &
    hal_null_get_retain_saves
  implicit none

  ! Nombre de voies utilisé par les tests
  integer(c_int), parameter :: N_IN = 4_c_int
  integer(c_int), parameter :: N_OUT = 3_c_int
  ! Durée d'attente utilisée par le test de l'horloge : 20 ms
  integer(c_int64_t), parameter :: WAIT_NS = 20000000_c_int64_t
  ! Signature utilisée par le test de la mémoire rémanente
  integer(c_int64_t), parameter :: SIG = 123456789_c_int64_t

  call test_before_init()
  call test_init_arguments()
  call test_inputs()
  call test_outputs()
  call test_clock_and_sleep()
  call test_watchdog()
  call test_shutdown()
  call test_retain()

  write(output_unit, '(a)') 'test_hal : 8 tests réussis'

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

  subroutine test_before_init()
    logical(c_bool) :: inputs(N_IN), outputs(N_OUT)

    outputs = .false.
    call check(hal_read_inputs(inputs, N_IN) == HAL_ERR_NOT_READY, &
      'lire avant hal_init est refusé')
    call check(hal_write_outputs(outputs, N_OUT) == HAL_ERR_NOT_READY, &
      'écrire avant hal_init est refusé')
    call check(hal_watchdog_kick() == HAL_ERR_NOT_READY, &
      'le chien de garde avant hal_init est refusé')
  end subroutine test_before_init

  subroutine test_init_arguments()
    call check(hal_init(-1_c_int, N_OUT) == HAL_ERR_ARGUMENT, &
      'un nombre d''entrées négatif est refusé')
    call check(hal_init(N_IN, -1_c_int) == HAL_ERR_ARGUMENT, &
      'un nombre de sorties négatif est refusé')
    call check(hal_init(N_IN, N_OUT) == HAL_OK, 'hal_init réussit')
  end subroutine test_init_arguments

  subroutine test_inputs()
    logical(c_bool) :: inputs(N_IN)

    inputs = .true.
    call check(hal_read_inputs(inputs, N_IN) == HAL_OK, 'la lecture réussit')
    call check(.not. any(logical(inputs)), 'toutes les entrées valent zéro')
    call check(hal_read_inputs(inputs, N_IN + 1_c_int) == HAL_ERR_ARGUMENT, &
      'un mauvais nombre d''entrées est refusé')
  end subroutine test_inputs

  subroutine test_outputs()
    logical(c_bool) :: outputs(N_OUT)

    outputs = .true.
    call check(hal_write_outputs(outputs, N_OUT) == HAL_OK, 'l''écriture réussit')
    call check(hal_write_outputs(outputs, N_OUT - 1_c_int) == HAL_ERR_ARGUMENT, &
      'un mauvais nombre de sorties est refusé')
  end subroutine test_outputs

  subroutine test_clock_and_sleep()
    integer(c_int64_t) :: t1, t2, t3, deadline

    t1 = hal_clock_ns()
    t2 = hal_clock_ns()
    call check(t1 > 0_c_int64_t, 'l''horloge rend un temps positif')
    call check(t2 >= t1, 'l''horloge ne recule pas')

    deadline = t2 + WAIT_NS
    call check(hal_sleep_until_ns(deadline) == HAL_OK, 'l''attente réussit')
    t3 = hal_clock_ns()
    call check(t3 >= deadline, 'l''attente dure jusqu''à l''instant demandé')

    call check(hal_sleep_until_ns(t1) == HAL_OK, &
      'une attente jusqu''à un instant passé revient aussitôt')
    call check(hal_sleep_until_ns(-1_c_int64_t) == HAL_ERR_ARGUMENT, &
      'un instant négatif est refusé')
  end subroutine test_clock_and_sleep

  subroutine test_watchdog()
    call check(hal_watchdog_kick() == HAL_OK, 'le chien de garde est nourri')
  end subroutine test_watchdog

  subroutine test_shutdown()
    logical(c_bool) :: inputs(N_IN)

    call hal_shutdown()
    call check(hal_read_inputs(inputs, N_IN) == HAL_ERR_NOT_READY, &
      'lire après hal_shutdown est refusé')
    call check(hal_init(N_IN, N_OUT) == HAL_OK, &
      'hal_init réussit de nouveau après hal_shutdown')
    call hal_shutdown()
  end subroutine test_shutdown

  subroutine test_retain()
    character(len=*), parameter :: NAME = 'test' // c_null_char
    logical(c_bool) :: saved(5), loaded(5)

    call hal_null_retain_erase()
    loaded = .true._c_bool
    call check(hal_retain_load(NAME, SIG, loaded, 5_c_int) == HAL_ERR_NO_DATA, &
      'relire sans enregistrement rend HAL_ERR_NO_DATA')
    call check(all(logical(loaded)), 'une relecture refusée ne modifie pas les bits')
    call check(hal_retain_save(NAME, SIG, saved, -1_c_int) == HAL_ERR_ARGUMENT, &
      'enregistrer un nombre de bits négatif est refusé')

    saved = [.true._c_bool, .false._c_bool, .true._c_bool, .true._c_bool, .false._c_bool]
    call check(hal_retain_save(NAME, SIG, saved, 5_c_int) == HAL_OK, 'enregistrer réussit')
    call check(hal_null_get_retain_saves() >= 1, 'l''enregistrement est compté')
    loaded = .false._c_bool
    call check(hal_retain_load(NAME, SIG, loaded, 5_c_int) == HAL_OK, 'relire réussit')
    call check(all(logical(loaded .eqv. saved)), 'les bits relus sont les bits enregistrés')

    ! La mémoire rémanente survit à l'arrêt et au redémarrage du matériel
    call check(hal_init(N_IN, N_OUT) == HAL_OK, 'hal_init réussit')
    call hal_shutdown()
    loaded = .false._c_bool
    call check(hal_retain_load(NAME, SIG, loaded, 5_c_int) == HAL_OK, &
      'relire après hal_shutdown réussit')
    call check(all(logical(loaded .eqv. saved)), 'les bits ont survécu à hal_shutdown')

    call check(hal_retain_load(NAME, SIG, loaded, 4_c_int) == HAL_ERR_BAD_DATA, &
      'relire un autre nombre de bits rend HAL_ERR_BAD_DATA')
    loaded = .false._c_bool
    call check(hal_retain_load(NAME, SIG + 1, loaded, 5_c_int) == HAL_ERR_MISMATCH, &
      'relire avec une autre signature rend HAL_ERR_MISMATCH')
    call check(.not. any(logical(loaded)), 'une signature refusée ne modifie pas les bits')
    call hal_null_retain_damage()
    call check(hal_retain_load(NAME, SIG, loaded, 5_c_int) == HAL_ERR_BAD_DATA, &
      'relire un enregistrement abîmé rend HAL_ERR_BAD_DATA')
    call check(hal_retain_save(NAME, SIG, saved, 5_c_int) == HAL_OK, &
      'un nouvel enregistrement répare un enregistrement abîmé')
    call check(hal_retain_load(NAME, SIG, loaded, 5_c_int) == HAL_OK, &
      'relire après réparation réussit')
    call hal_null_retain_erase()
  end subroutine test_retain

end program test_hal
