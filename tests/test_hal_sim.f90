!> Tests de la réalisation "simulation" de l'interface matériel.
!> Ils tournent sans terminal : ni clavier, ni affichage.
!> Le programme s'arrête avec un code d'erreur au premier test qui échoue.
program test_hal_sim
  use, intrinsic :: iso_fortran_env, only: error_unit, output_unit, int64
  use, intrinsic :: iso_c_binding, only: c_int, c_int64_t, c_bool, c_char
  use api314_hal, only: hal_init, hal_read_inputs, hal_write_outputs, &
    hal_clock_ns, hal_sleep_until_ns, hal_watchdog_kick, hal_stop_requested, &
    hal_shutdown, HAL_OK, HAL_ERR_ARGUMENT, HAL_ERR_NOT_READY
  use api314_hal_sim_test, only: hal_sim_set_headless, hal_sim_inject_key, &
    hal_sim_set_speed, hal_sim_get_speed, hal_sim_get_output
  implicit none

  ! Nombre de voies utilisé par les tests
  integer(c_int), parameter :: N_IN = 4_c_int
  integer(c_int), parameter :: N_OUT = 3_c_int
  ! Une seconde et une heure, en nanosecondes
  integer(c_int64_t), parameter :: SECOND_NS = 1000000000_c_int64_t
  integer(c_int64_t), parameter :: HOUR_NS = 3600_c_int64_t * SECOND_NS
  ! Vitesse du test d'accélération : une heure simulée dure un dixième de seconde
  integer(c_int), parameter :: FAST_SPEED = 36000_c_int

  ! Aucun terminal pendant les tests
  call hal_sim_set_headless(.true._c_bool)

  call test_before_init()
  call test_init_and_inputs_at_zero()
  call test_key_toggles_input()
  call test_outputs()
  call test_speed_keys()
  call test_one_hour_in_seconds()
  call test_clock_never_goes_back()
  call test_quit_key()
  call test_shutdown()

  write(output_unit, '(a)') 'test_hal_sim : 9 tests réussis'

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

  !> Prépare la simulation avec N_IN entrées et N_OUT sorties.
  subroutine setup()
    call check(hal_init(N_IN, N_OUT) == HAL_OK, 'préparation : hal_init réussit')
  end subroutine setup

  subroutine test_before_init()
    logical(c_bool) :: inputs(N_IN)

    call check(hal_read_inputs(inputs, N_IN) == HAL_ERR_NOT_READY, &
      'lire avant hal_init est refusé')
    call check(hal_sim_set_speed(10_c_int) == HAL_ERR_NOT_READY, &
      'changer la vitesse avant hal_init est refusé')
  end subroutine test_before_init

  subroutine test_init_and_inputs_at_zero()
    logical(c_bool) :: inputs(N_IN)

    call check(hal_init(-1_c_int, N_OUT) == HAL_ERR_ARGUMENT, &
      'un nombre d''entrées négatif est refusé')
    call setup()
    inputs = .true.
    call check(hal_read_inputs(inputs, N_IN) == HAL_OK, 'la lecture réussit')
    call check(.not. any(logical(inputs)), 'au départ, toutes les entrées valent zéro')
    call check(hal_sim_get_speed() == 1_c_int, 'au départ, la vitesse est x1')
    call check(hal_watchdog_kick() == HAL_OK, 'le chien de garde est nourri')
    call hal_shutdown()
  end subroutine test_init_and_inputs_at_zero

  subroutine test_key_toggles_input()
    logical(c_bool) :: inputs(N_IN)

    call setup()

    call hal_sim_inject_key('2')
    call check(hal_read_inputs(inputs, N_IN) == HAL_OK, 'la lecture réussit')
    call check(logical(inputs(2)), 'la touche 2 met l''entrée 2 à 1')
    call check(.not. logical(inputs(1)), 'la touche 2 ne touche pas l''entrée 1')

    call hal_sim_inject_key('2')
    call check(hal_read_inputs(inputs, N_IN) == HAL_OK, 'la lecture réussit')
    call check(.not. logical(inputs(2)), 'un second appui remet l''entrée 2 à 0')

    ! Il n'y a que 4 entrées : la touche 9 ne correspond à rien
    call hal_sim_inject_key('9')
    call hal_sim_inject_key('z')
    call check(hal_read_inputs(inputs, N_IN) == HAL_OK, 'la lecture réussit')
    call check(.not. any(logical(inputs)), 'une touche sans entrée est ignorée')

    call hal_shutdown()
  end subroutine test_key_toggles_input

  subroutine test_outputs()
    logical(c_bool) :: outputs(N_OUT)

    call setup()
    outputs = .false.
    outputs(2) = .true.
    call check(hal_write_outputs(outputs, N_OUT) == HAL_OK, 'l''écriture réussit')
    call check(hal_sim_get_output(0_c_int) == 0_c_int, 'la sortie 1 est à 0')
    call check(hal_sim_get_output(1_c_int) == 1_c_int, 'la sortie 2 est à 1')
    call check(hal_write_outputs(outputs, N_OUT + 1_c_int) == HAL_ERR_ARGUMENT, &
      'un mauvais nombre de sorties est refusé')
    call hal_shutdown()
  end subroutine test_outputs

  subroutine test_speed_keys()
    integer :: i

    call setup()

    call hal_sim_inject_key('-')
    call check(hal_sim_get_speed() == 1_c_int, 'la touche - ne descend pas sous x1')
    call hal_sim_inject_key('+')
    call check(hal_sim_get_speed() == 10_c_int, 'la touche + passe à x10')
    call hal_sim_inject_key('+')
    call check(hal_sim_get_speed() == 100_c_int, 'la touche + passe à x100')
    do i = 1, 5
      call hal_sim_inject_key('+')
    end do
    call check(hal_sim_get_speed() == 1000_c_int, 'la touche + ne dépasse pas x1000')
    call hal_sim_inject_key('-')
    call check(hal_sim_get_speed() == 100_c_int, 'la touche - redescend à x100')

    call check(hal_sim_set_speed(0_c_int) == HAL_ERR_ARGUMENT, 'une vitesse nulle est refusée')
    call hal_shutdown()
  end subroutine test_speed_keys

  subroutine test_one_hour_in_seconds()
    integer(c_int64_t) :: sim_start, sim_end
    integer(int64) :: real_start, real_end, ticks_per_second
    real :: real_seconds

    call setup()
    call check(hal_sim_set_speed(FAST_SPEED) == HAL_OK, 'la vitesse est acceptée')

    call system_clock(real_start, ticks_per_second)
    sim_start = hal_clock_ns()
    call check(hal_sleep_until_ns(sim_start + HOUR_NS) == HAL_OK, &
      'l''attente d''une heure simulée réussit')
    sim_end = hal_clock_ns()
    call system_clock(real_end)

    real_seconds = real(real_end - real_start) / real(ticks_per_second)
    call check(sim_end - sim_start >= HOUR_NS, 'le temps simulé a avancé d''au moins une heure')
    call check(real_seconds < 5.0, 'une heure simulée dure moins de 5 secondes réelles')
    call hal_shutdown()
  end subroutine test_one_hour_in_seconds

  subroutine test_clock_never_goes_back()
    integer(c_int64_t) :: t1, t2, t3

    call setup()
    t1 = hal_clock_ns()
    call check(hal_sim_set_speed(1000_c_int) == HAL_OK, 'passage à x1000')
    t2 = hal_clock_ns()
    call check(hal_sim_set_speed(1_c_int) == HAL_OK, 'retour à x1')
    t3 = hal_clock_ns()
    call check(t2 >= t1, 'accélérer ne fait pas reculer le temps')
    call check(t3 >= t2, 'ralentir ne fait pas reculer le temps')
    call check(hal_sleep_until_ns(t1) == HAL_OK, &
      'une attente jusqu''à un instant passé revient aussitôt')
    call hal_shutdown()
  end subroutine test_clock_never_goes_back

  subroutine test_quit_key()
    call setup()
    call check(.not. logical(hal_stop_requested()), 'pas de demande d''arrêt au départ')
    call hal_sim_inject_key('q')
    call check(logical(hal_stop_requested()), 'la touche q demande l''arrêt')
    call hal_shutdown()

    call setup()
    call check(.not. logical(hal_stop_requested()), 'hal_init efface la demande d''arrêt')
    call hal_shutdown()
  end subroutine test_quit_key

  subroutine test_shutdown()
    logical(c_bool) :: inputs(N_IN)

    call setup()
    call hal_shutdown()
    call check(hal_read_inputs(inputs, N_IN) == HAL_ERR_NOT_READY, &
      'lire après hal_shutdown est refusé')
  end subroutine test_shutdown

end program test_hal_sim
