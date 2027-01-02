!> Tests de la réalisation "simulation" de l'interface matériel.
!> Ils tournent sans terminal : ni clavier, ni affichage.
!> Le programme s'arrête avec un code d'erreur au premier test qui échoue.
program test_hal_sim
  use, intrinsic :: iso_fortran_env, only: error_unit, output_unit, int64
  use, intrinsic :: iso_c_binding, only: c_int, c_int64_t, c_bool, c_char, c_null_char
  use api314_hal, only: hal_init, hal_read_inputs, hal_write_outputs, &
    hal_clock_ns, hal_sleep_until_ns, hal_watchdog_kick, hal_stop_requested, &
    hal_shutdown, hal_retain_save, hal_retain_load, &
    HAL_OK, HAL_ERR_ARGUMENT, HAL_ERR_NOT_READY, HAL_ERR_SYSTEM, &
    HAL_ERR_NO_DATA, HAL_ERR_BAD_DATA, HAL_ERR_MISMATCH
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
  ! Signature utilisée par les tests de la mémoire rémanente : 2**32 - 1,
  ! la plus grande qu'une table de variables puisse rendre
  integer(c_int64_t), parameter :: SIG = 4294967295_c_int64_t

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
  call test_retain_file()
  call test_retain_file_damaged()

  write(output_unit, '(a)') 'test_hal_sim : 11 tests réussis'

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

  !> Supprime un fichier s'il existe.
  subroutine delete_file(path)
    character(len=*), intent(in) :: path
    integer :: unit, ios

    open(newunit=unit, file=path, status='old', iostat=ios)
    if (ios == 0) close(unit, status='delete')
  end subroutine delete_file

  !> Écrit un fichier fait d'un seul texte, sans rien ajouter.
  subroutine write_raw(path, text)
    character(len=*), intent(in) :: path
    character(len=*), intent(in) :: text
    integer :: unit

    open(newunit=unit, file=path, status='replace', access='stream', action='write')
    write(unit) text
    close(unit)
  end subroutine write_raw

  !> Rend le contenu d'un fichier.
  function read_raw(path) result(text)
    character(len=*), intent(in) :: path
    character(len=:), allocatable :: text
    integer :: unit, length

    open(newunit=unit, file=path, status='old', access='stream', action='read')
    inquire(unit=unit, size=length)
    allocate(character(len=length) :: text)
    read(unit) text
    close(unit)
  end function read_raw

  subroutine test_retain_file()
    character(len=*), parameter :: PATH = 'build/test_retain.dat'
    character(len=*), parameter :: NAME = PATH // c_null_char
    logical(c_bool) :: saved(6), loaded(6)
    logical :: exists

    call delete_file(PATH)
    loaded = .true._c_bool
    call check(hal_retain_load(NAME, SIG, loaded, 6_c_int) == HAL_ERR_NO_DATA, &
      'relire un fichier absent rend HAL_ERR_NO_DATA')
    call check(all(logical(loaded)), 'une relecture refusée ne modifie pas les bits')

    saved = [.false._c_bool, .true._c_bool, .true._c_bool, .false._c_bool, &
      .false._c_bool, .true._c_bool]
    call check(hal_retain_save(NAME, SIG, saved, 6_c_int) == HAL_OK, &
      'enregistrer dans un fichier réussit')
    inquire(file=PATH, exist=exists)
    call check(exists, 'le fichier existe après l''enregistrement')
    inquire(file=PATH // '.tmp', exist=exists)
    call check(.not. exists, 'le fichier temporaire a disparu')
    call check(index(read_raw(PATH), '011001') > 0, &
      'le fichier est un texte où les bits se lisent')

    loaded = .false._c_bool
    call check(hal_retain_load(NAME, SIG, loaded, 6_c_int) == HAL_OK, 'relire le fichier réussit')
    call check(all(logical(loaded .eqv. saved)), 'les bits relus sont les bits enregistrés')

    ! Un second enregistrement remplace le premier
    saved = .not. saved
    call check(hal_retain_save(NAME, SIG, saved, 6_c_int) == HAL_OK, &
      'un second enregistrement réussit')
    call check(hal_retain_load(NAME, SIG, loaded, 6_c_int) == HAL_OK, 'la seconde relecture réussit')
    call check(all(logical(loaded .eqv. saved)), 'les bits relus sont ceux du second enregistrement')

    call check(hal_retain_load(NAME, SIG, loaded, 5_c_int) == HAL_ERR_BAD_DATA, &
      'relire avec un autre nombre de bits rend HAL_ERR_BAD_DATA')
    call check(index(read_raw(PATH), '4294967295') > 0, 'la signature se lit dans le fichier')
    call check(hal_retain_load(NAME, SIG - 1, loaded, 6_c_int) == HAL_ERR_MISMATCH, &
      'relire avec une autre signature rend HAL_ERR_MISMATCH')
    call check(all(logical(loaded .eqv. saved)), 'une signature refusée ne modifie pas les bits')
    call check(hal_retain_save(NAME, 0_c_int64_t, saved, 6_c_int) == HAL_OK &
      .and. hal_retain_load(NAME, 0_c_int64_t, loaded, 6_c_int) == HAL_OK, &
      'la signature zéro est acceptée')
    call check(hal_retain_save(NAME, SIG, saved, 6_c_int) == HAL_OK, &
      'préparation : retour à la signature des tests')
    call check(hal_retain_save('' // c_null_char, SIG, saved, 6_c_int) == HAL_ERR_ARGUMENT, &
      'enregistrer sans nom de fichier est refusé')
    call check(hal_retain_save('build/dossier_absent/r.dat' // c_null_char, SIG, saved, 6_c_int) &
      == HAL_ERR_SYSTEM, 'enregistrer dans un dossier absent rend HAL_ERR_SYSTEM')

    ! Zéro bit : le fichier est valide, et vide de bits
    call check(hal_retain_save(NAME, SIG, saved, 0_c_int) == HAL_OK, 'enregistrer zéro bit réussit')
    call check(hal_retain_load(NAME, SIG, loaded, 0_c_int) == HAL_OK, 'relire zéro bit réussit')
    call delete_file(PATH)
  end subroutine test_retain_file

  subroutine test_retain_file_damaged()
    character(len=*), parameter :: PATH = 'build/test_retain_abime.dat'
    character(len=*), parameter :: NAME = PATH // c_null_char
    logical(c_bool) :: saved(6), loaded(6)
    character(len=:), allocatable :: good, bad
    integer :: pos

    saved = [.false._c_bool, .true._c_bool, .true._c_bool, .false._c_bool, &
      .false._c_bool, .true._c_bool]
    call check(hal_retain_save(NAME, SIG, saved, 6_c_int) == HAL_OK, 'préparation : enregistrer réussit')
    good = read_raw(PATH)
    loaded = .false._c_bool

    ! Un bit changé à la main : la somme de contrôle ne correspond plus
    bad = good
    pos = index(bad, '011001')
    bad(pos:pos) = '1'
    call write_raw(PATH, bad)
    call check(hal_retain_load(NAME, SIG, loaded, 6_c_int) == HAL_ERR_BAD_DATA, &
      'un bit modifié dans le fichier est détecté')

    ! Un fichier coupé en deux, comme après une écriture interrompue
    call write_raw(PATH, good(1:len(good) / 2))
    call check(hal_retain_load(NAME, SIG, loaded, 6_c_int) == HAL_ERR_BAD_DATA, &
      'un fichier tronqué est détecté')

    call write_raw(PATH, good // 'x')
    call check(hal_retain_load(NAME, SIG, loaded, 6_c_int) == HAL_ERR_BAD_DATA, &
      'un fichier trop long est détecté')

    bad = good
    bad(pos + 1:pos + 1) = '2'
    call write_raw(PATH, bad)
    call check(hal_retain_load(NAME, SIG, loaded, 6_c_int) == HAL_ERR_BAD_DATA, &
      'un caractère qui n''est ni 0 ni 1 est détecté')

    ! La signature changée à la main : la somme de contrôle ne correspond plus
    bad = good
    pos = index(bad, '4294967295')
    bad(pos:pos) = '3'
    call write_raw(PATH, bad)
    call check(hal_retain_load(NAME, SIG, loaded, 6_c_int) == HAL_ERR_BAD_DATA, &
      'une signature modifiée dans le fichier est détectée')
    call check(hal_retain_load(NAME, 3294967295_c_int64_t, loaded, 6_c_int) &
      == HAL_ERR_BAD_DATA, 'une signature falsifiée ne fait pas accepter le fichier')

    ! Un fichier de l'ancien format, sans signature
    call write_raw(PATH, 'API314-RETAIN 1' // new_line('a') // '6' // new_line('a') &
      // '011001' // new_line('a') // '00000000' // new_line('a'))
    call check(hal_retain_load(NAME, SIG, loaded, 6_c_int) == HAL_ERR_BAD_DATA, &
      'un fichier de l''ancien format est refusé')

    call write_raw(PATH, 'bonjour')
    call check(hal_retain_load(NAME, SIG, loaded, 6_c_int) == HAL_ERR_BAD_DATA, &
      'un fichier sans en-tête est détecté')
    call write_raw(PATH, '')
    call check(hal_retain_load(NAME, SIG, loaded, 6_c_int) == HAL_ERR_BAD_DATA, &
      'un fichier vide est détecté')
    call check(.not. any(logical(loaded)), 'aucune relecture refusée n''a modifié les bits')

    ! Le fichier intact est de nouveau accepté
    call write_raw(PATH, good)
    call check(hal_retain_load(NAME, SIG, loaded, 6_c_int) == HAL_OK, &
      'le fichier intact est de nouveau accepté')
    call delete_file(PATH)
  end subroutine test_retain_file_damaged

end program test_hal_sim
