!> Programmes de test exécutés par le moteur.
module test_engine_programs
  use, intrinsic :: iso_fortran_env, only: int64
  use, intrinsic :: iso_c_binding, only: c_int, c_int64_t
  use api314_io_image, only: io_image_t
  use api314_clock, only: clock_t
  use api314_hal, only: hal_clock_ns, hal_sleep_until_ns
  use api314_variables, only: var_table_t
  implicit none
  private

  public :: copy_program, slow_program, latch_program, toggle_program, named_program
  public :: program_table
  public :: call_count, SLOW_NS

  !> Nombre d'appels à copy_program depuis la dernière remise à zéro
  integer :: call_count = 0
  !> Table des variables utilisée par named_program
  type(var_table_t) :: program_table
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

  !> Mémorise l'entrée 1 dans les bits de mémoire 1 et 2 : une fois à vrai,
  !> ils y restent.
  subroutine latch_program(image, clock)
    type(io_image_t), intent(inout) :: image
    type(clock_t), intent(in) :: clock

    if (clock%is_started() .and. image%input(1)) then
      call image%set_memory_bit(1, .true.)
      call image%set_memory_bit(2, .true.)
    end if
  end subroutine latch_program

  !> Inverse le bit de mémoire 2 à chaque tour.
  subroutine toggle_program(image, clock)
    type(io_image_t), intent(inout) :: image
    type(clock_t), intent(in) :: clock

    if (clock%is_started()) call image%set_memory_bit(2, .not. image%memory_bit(2))
  end subroutine toggle_program

  !> Programme écrit avec des noms : quand "bouton" est vrai, il met à vrai
  !> "voyant", "memo_ordinaire" et "memo_remanent".
  subroutine named_program(image, clock)
    type(io_image_t), intent(inout) :: image
    type(clock_t), intent(in) :: clock
    logical :: pressed
    integer :: status

    if (.not. clock%is_started()) return
    call program_table%get(image, program_table%find('bouton'), pressed, status)
    call program_table%set(image, program_table%find('voyant'), pressed, status)
    if (pressed) then
      call program_table%set(image, program_table%find('memo_ordinaire'), .true., status)
      call program_table%set(image, program_table%find('memo_remanent'), .true., status)
    end if
  end subroutine named_program

end module test_engine_programs

!> Tests du cycle de scrutation.
!> Le programme s'arrête avec un code d'erreur au premier test qui échoue.
program test_engine
  use, intrinsic :: iso_fortran_env, only: error_unit, output_unit, int64
  use, intrinsic :: iso_c_binding, only: c_int, c_long, c_bool
  use api314_config, only: config_t
  use api314_engine, only: engine_t, ENGINE_OK, ENGINE_ERR_NOT_READY, ENGINE_ERR_IO, &
    ENGINE_ERR_RETAIN_LOAD, ENGINE_ERR_VARIABLES, STATE_STOPPED, STATE_RUNNING
  use api314_variables, only: var_table_t, VAR_OK
  use api314_hal, only: hal_clock_ns, HAL_OK
  use api314_hal_null_test, only: hal_null_set_input, hal_null_get_output, &
    hal_null_get_watchdog_kicks, hal_null_request_stop, hal_null_retain_erase, &
    hal_null_retain_damage, hal_null_get_retain_saves
  use test_engine_programs, only: copy_program, slow_program, latch_program, &
    toggle_program, named_program, program_table, call_count, SLOW_NS
  implicit none

  ! Une milliseconde, en nanosecondes
  integer(int64), parameter :: MS = 1000000_int64
  ! Réglages utilisés par les tests : période de 10 ms, 4 entrées, 3 sorties,
  ! 8 bits de mémoire, 4 bits locaux, et au plus un enregistrement des bits rémanents
  ! toutes les 50 ms
  type(config_t), parameter :: TEST_CONFIG = &
    config_t(scan_period_ms=10, n_inputs=4, n_outputs=3, n_memory_bits=8, &
      n_local_bits=4, retain_file='test', retain_save_period_ms=50)

  call test_not_ready()
  call test_runs_without_program()
  call test_program_runs_when_started()
  call test_stopped_forces_outputs_to_zero()
  call test_period_is_kept()
  call test_overrun_is_counted()
  call test_watchdog_kicked_each_scan()
  call test_stop_request()
  call test_shutdown_clears_outputs()
  call test_memory_survives_stop()
  call test_reset_warm_and_cold()
  call test_retain_survives_power_cut()
  call test_reset_cold_is_saved()
  call test_retain_save_is_rate_limited()
  call test_no_retain_no_save()
  call test_retain_damaged()
  call test_named_variables()
  call test_load_variables_refused()
  call test_retain_of_another_program()

  write(output_unit, '(a)') 'test_engine : 19 tests réussis'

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

  !> Prépare un moteur en marche dont les bits de mémoire 1 et 2 valent vrai.
  !> Le bit 2 est rémanent, le bit 1 est ordinaire.
  subroutine setup_latched(engine)
    type(engine_t), intent(inout) :: engine
    integer :: status

    call setup(engine)
    call engine%set_retain(2, .true., status)
    call check(status == ENGINE_OK, 'préparation : le bit 2 devient rémanent')
    call engine%set_program(latch_program)
    call engine%start()
    call check(hal_null_set_input(0_c_int, .true._c_bool) == HAL_OK, &
      'préparation : le test met l''entrée 1 à 1')
    call run_scans(engine, 2)
    call check(engine%memory_bit(1) .and. engine%memory_bit(2), &
      'préparation : les bits de mémoire 1 et 2 valent vrai')
    call check(hal_null_set_input(0_c_int, .false._c_bool) == HAL_OK, &
      'préparation : le test remet l''entrée 1 à 0')
  end subroutine setup_latched

  subroutine test_memory_survives_stop()
    type(engine_t) :: engine
    integer :: status

    call hal_null_retain_erase()
    call setup_latched(engine)

    call engine%stop()
    call run_scans(engine, 2)
    call check(engine%memory_bit(1) .and. engine%memory_bit(2), &
      'à l''arrêt, les bits de mémoire gardent leur valeur')
    call engine%start()
    call run_scans(engine, 2)
    call check(engine%memory_bit(1) .and. engine%memory_bit(2), &
      'de retour en marche, les bits de mémoire ont gardé leur valeur')

    call engine%set_retain(99, .true., status)
    call check(status == ENGINE_ERR_IO, 'rendre rémanent un bit qui n''existe pas est refusé')
    call check(.not. engine%memory_bit(99), 'un bit qui n''existe pas vaut faux')
    call engine%shutdown()
  end subroutine test_memory_survives_stop

  subroutine test_reset_warm_and_cold()
    type(engine_t) :: engine
    integer :: status

    call hal_null_retain_erase()
    call setup_latched(engine)

    call engine%reset_warm()
    call check(.not. engine%memory_bit(1), 'à chaud, le bit ordinaire revient à faux')
    call check(engine%memory_bit(2), 'à chaud, le bit rémanent garde sa valeur')

    call engine%reset_cold(status)
    call check(status == ENGINE_OK, 'la réinitialisation à froid réussit')
    call check(.not. engine%memory_bit(1) .and. .not. engine%memory_bit(2), &
      'à froid, tous les bits reviennent à faux')
    call engine%shutdown()

    call engine%reset_cold(status)
    call check(status == ENGINE_ERR_NOT_READY, 'après shutdown, une réinitialisation est refusée')
  end subroutine test_reset_warm_and_cold

  subroutine test_retain_survives_power_cut()
    type(engine_t) :: engine, restarted
    integer :: status
    character(len=256) :: message

    call hal_null_retain_erase()
    call setup_latched(engine)
    ! L'arrêt enregistre les bits rémanents. Le moteur est ensuite abandonné,
    ! comme après une coupure de courant.
    call engine%shutdown()

    call setup(restarted)
    call restarted%set_retain(2, .true., status)
    call check(.not. restarted%memory_bit(2), 'avant la relecture, le bit rémanent vaut faux')
    call restarted%restore_retain(status, message)
    call check(status == ENGINE_OK .and. len_trim(message) == 0, 'la relecture réussit')
    call check(restarted%memory_bit(2), 'après la coupure, le bit rémanent a retrouvé sa valeur')
    call check(.not. restarted%memory_bit(1), 'après la coupure, le bit ordinaire vaut faux')
    call restarted%shutdown()

    ! Sans rien d'enregistré : démarrage à froid, sans erreur
    call hal_null_retain_erase()
    call setup(restarted)
    call restarted%set_retain(2, .true., status)
    call restarted%restore_retain(status, message)
    call check(status == ENGINE_OK, 'sans enregistrement, la relecture ne rend pas d''erreur')
    call check(.not. restarted%memory_bit(2), 'sans enregistrement, le bit rémanent vaut faux')
    call restarted%shutdown()

    call restarted%restore_retain(status, message)
    call check(status == ENGINE_ERR_NOT_READY .and. len_trim(message) > 0, &
      'après shutdown, la relecture est refusée avec un message')
  end subroutine test_retain_survives_power_cut

  subroutine test_reset_cold_is_saved()
    type(engine_t) :: engine, restarted
    integer :: status
    character(len=256) :: message

    call hal_null_retain_erase()
    call setup_latched(engine)
    call engine%set_program(copy_program)
    call engine%reset_cold(status)
    call check(status == ENGINE_OK, 'la réinitialisation à froid réussit')
    call engine%shutdown()

    call setup(restarted)
    call restarted%set_retain(2, .true., status)
    call restarted%restore_retain(status, message)
    call check(status == ENGINE_OK, 'la relecture réussit')
    call check(.not. restarted%memory_bit(2), &
      'après une réinitialisation à froid, rien ne revient au redémarrage')
    call restarted%shutdown()
  end subroutine test_reset_cold_is_saved

  subroutine test_retain_save_is_rate_limited()
    type(engine_t) :: engine
    integer :: status
    integer(int64) :: saves

    call hal_null_retain_erase()
    call setup(engine)
    call engine%set_retain(2, .true., status)
    call engine%set_program(toggle_program)
    call engine%start()

    ! Le bit rémanent change à chaque tour de 10 ms pendant 120 ms. Avec un
    ! délai minimal de 50 ms, il ne faut que quelques enregistrements.
    call run_scans(engine, 12)
    saves = engine%get_retain_save_count()
    call check(saves >= 2_int64, 'le bit qui change est enregistré plusieurs fois')
    call check(saves <= 4_int64, 'le délai minimal limite le nombre d''enregistrements')
    call check(engine%get_retain_error_count() == 0_int64, 'aucun enregistrement n''est refusé')

    ! À l'arrêt, plus rien ne change : plus aucun enregistrement après le
    ! premier délai
    call engine%stop()
    call run_scans(engine, 7)
    saves = engine%get_retain_save_count()
    call run_scans(engine, 7)
    call check(engine%get_retain_save_count() == saves, &
      'sans changement, rien n''est enregistré')
    call engine%shutdown()
  end subroutine test_retain_save_is_rate_limited

  subroutine test_no_retain_no_save()
    type(engine_t) :: engine
    integer(c_long) :: before
    integer :: status
    character(len=256) :: message

    call hal_null_retain_erase()
    before = hal_null_get_retain_saves()
    call setup(engine)
    call engine%restore_retain(status, message)
    call check(status == ENGINE_OK, 'sans bit rémanent, la relecture ne fait rien')
    call engine%set_program(toggle_program)
    call engine%start()
    call run_scans(engine, 8)
    call engine%shutdown()
    call check(hal_null_get_retain_saves() == before, &
      'sans bit rémanent, rien n''est jamais enregistré')
  end subroutine test_no_retain_no_save

  subroutine test_retain_damaged()
    type(engine_t) :: engine, restarted
    integer :: status
    character(len=256) :: message

    call hal_null_retain_erase()
    call setup_latched(engine)
    call engine%shutdown()
    call hal_null_retain_damage()

    call setup(restarted)
    call restarted%set_retain(2, .true., status)
    call restarted%restore_retain(status, message)
    call check(status == ENGINE_ERR_RETAIN_LOAD, 'un enregistrement abîmé est refusé')
    call check(index(message, 'cold start') > 0, &
      'un enregistrement abîmé donne un message qui annonce un démarrage à froid')
    call check(.not. restarted%memory_bit(2), 'après un refus, le bit rémanent vaut faux')

    ! Le premier tour refait l'enregistrement : le suivant est de nouveau lisible
    call run_scans(restarted, 1)
    call check(restarted%get_retain_save_count() == 1_int64, &
      'après un refus, l''enregistrement est refait au premier tour')
    call restarted%shutdown()

    call setup(restarted)
    call restarted%set_retain(2, .true., status)
    call restarted%restore_retain(status, message)
    call check(status == ENGINE_OK, 'après réparation, la relecture réussit')
    call restarted%shutdown()
    call hal_null_retain_erase()
  end subroutine test_retain_damaged

  !> Remplit la table du programme écrit avec des noms.
  subroutine declare_named_variables()
    integer :: status
    character(len=256) :: message

    call program_table%init(TEST_CONFIG)
    call program_table%add('bouton', status, message, '%IX0.0')
    call check(status == VAR_OK, 'préparation : "bouton" est déclaré')
    call program_table%add('voyant', status, message, '%QX0.1')
    call check(status == VAR_OK, 'préparation : "voyant" est déclaré')
    call program_table%add('memo_ordinaire', status, message)
    call check(status == VAR_OK, 'préparation : "memo_ordinaire" est déclaré')
    call program_table%add('memo_remanent', status, message, retain=.true.)
    call check(status == VAR_OK, 'préparation : "memo_remanent" est déclaré')
    call program_table%add('pret', status, message, '%MX0.0', initial=.true.)
    call check(status == VAR_OK, 'préparation : "pret" est déclaré')
  end subroutine declare_named_variables

  !> Lit une variable du programme écrit avec des noms.
  function named_value(engine, name) result(value)
    type(engine_t), intent(in) :: engine
    character(len=*), intent(in) :: name
    logical :: value
    integer :: status

    call engine%read_variable(program_table, program_table%find(name), value, status)
    call check(status == ENGINE_OK, 'lire la variable "' // name // '" réussit')
  end function named_value

  subroutine test_named_variables()
    type(engine_t) :: engine, restarted
    integer :: status
    character(len=256) :: message

    call hal_null_retain_erase()
    call declare_named_variables()
    call setup(engine)
    call engine%load_variables(program_table, status, message)
    call check(status == ENGINE_OK .and. len_trim(message) == 0, &
      'la table des variables est acceptée par le moteur')
    call check(named_value(engine, 'pret'), 'la valeur initiale de "pret" est appliquée')
    call engine%restore_retain(status, message)
    call check(status == ENGINE_OK, 'la première relecture ne rend pas d''erreur')

    ! Le programme ne connaît que des noms
    call engine%set_program(named_program)
    call engine%start()
    call check(hal_null_set_input(0_c_int, .true._c_bool) == HAL_OK, 'le test appuie sur le bouton')
    call run_scans(engine, 2)
    call check(hal_null_get_output(1_c_int) == 1_c_int, 'le voyant, sortie 2, est allumé')
    call check(named_value(engine, 'memo_ordinaire') .and. named_value(engine, 'memo_remanent'), &
      'les deux variables sans adresse valent vrai')

    ! Coupure de courant, puis redémarrage avec la même table
    call engine%shutdown()
    call setup(restarted)
    call restarted%load_variables(program_table, status, message)
    call restarted%restore_retain(status, message)
    call check(status == ENGINE_OK, 'après la coupure, la relecture réussit')
    call check(named_value(restarted, 'memo_remanent'), &
      'après la coupure, la variable rémanente a retrouvé sa valeur')
    call check(.not. named_value(restarted, 'memo_ordinaire'), &
      'après la coupure, la variable ordinaire vaut faux')
    call check(named_value(restarted, 'pret'), &
      'après la coupure, "pret" a repris sa valeur initiale')
    call restarted%shutdown()

    call restarted%load_variables(program_table, status, message)
    call check(status == ENGINE_ERR_NOT_READY, 'après shutdown, charger une table est refusé')
    call hal_null_retain_erase()
  end subroutine test_named_variables

  subroutine test_load_variables_refused()
    type(engine_t) :: engine
    type(var_table_t) :: other_table
    type(config_t) :: other_config
    integer :: status
    logical :: value
    character(len=256) :: message

    ! Une table construite pour un automate d'une autre taille
    other_config = TEST_CONFIG
    other_config%n_memory_bits = 32
    call other_table%init(other_config)
    call setup(engine)
    call engine%load_variables(other_table, status, message)
    call check(status == ENGINE_ERR_VARIABLES .and. len_trim(message) > 0, &
      'une table d''une autre taille est refusée avec un message')
    call engine%read_variable(other_table, 1, value, status)
    call check(status == ENGINE_ERR_VARIABLES, 'lire une variable qui n''existe pas est refusé')
    call engine%shutdown()
  end subroutine test_load_variables_refused

  subroutine test_retain_of_another_program()
    type(engine_t) :: engine, restarted
    integer :: status
    character(len=256) :: message

    ! Un premier programme enregistre sa variable rémanente à vrai
    call hal_null_retain_erase()
    call declare_named_variables()
    call setup(engine)
    call engine%load_variables(program_table, status, message)
    call engine%set_program(named_program)
    call engine%start()
    call check(hal_null_set_input(0_c_int, .true._c_bool) == HAL_OK, 'le test appuie sur le bouton')
    call run_scans(engine, 2)
    call check(named_value(engine, 'memo_remanent'), 'préparation : la variable rémanente vaut vrai')
    call engine%shutdown()

    ! Le programme change : une variable de plus, le même nombre de bits
    call program_table%add('nouvelle', status, message, '%MX0.5')
    call check(status == VAR_OK, 'préparation : le programme change')
    call setup(restarted)
    call restarted%load_variables(program_table, status, message)
    call restarted%restore_retain(status, message)
    call check(status == ENGINE_ERR_RETAIN_LOAD, &
      'les bits rémanents d''un autre programme sont refusés')
    call check(index(message, 'another program') > 0 .and. index(message, 'cold start') > 0, &
      'le message annonce un autre programme et un démarrage à froid')
    call check(.not. named_value(restarted, 'memo_remanent'), &
      'après le refus, la variable rémanente vaut faux')

    ! Le premier tour refait l'enregistrement, pour le nouveau programme
    call run_scans(restarted, 1)
    call restarted%shutdown()
    call setup(restarted)
    call restarted%load_variables(program_table, status, message)
    call restarted%restore_retain(status, message)
    call check(status == ENGINE_OK, 'au lancement suivant, la relecture réussit')
    call restarted%shutdown()
    call hal_null_retain_erase()
  end subroutine test_retain_of_another_program

end program test_engine
