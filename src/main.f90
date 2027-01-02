!> API-314 : automate programmable sur Raspberry Pi.
!>
!> Usage : api314 [--demo] [fichier de réglages]
!>
!> Sans option, l'automate tourne à l'arrêt, sans programme, jusqu'à Ctrl-C.
!> Avec --demo, il tourne en marche avec le programme de démonstration.
program api314
  use, intrinsic :: iso_fortran_env, only: error_unit, output_unit, int64
  use api314_config, only: config_t, load_config, CONFIG_OK
  use api314_engine, only: engine_t, ENGINE_OK, ENGINE_ERR_RETAIN_SAVE
  use api314_demo, only: demo_program
  implicit none

  ! Fichier de réglages lu quand aucun chemin n'est donné en argument
  character(len=*), parameter :: DEFAULT_CONFIG_PATH = 'config/defaut.nml'
  ! Option qui lance le programme de démonstration. PROVISOIRE.
  character(len=*), parameter :: DEMO_OPTION = '--demo'
  integer, parameter :: PATH_MAX_LEN = 1024
  ! Nombre de nanosecondes dans une microseconde
  integer(int64), parameter :: NS_PER_US = 1000_int64

  type(config_t) :: config
  type(engine_t) :: engine
  character(len=PATH_MAX_LEN) :: config_path, argument
  character(len=512) :: message
  integer :: status, i
  logical :: demo

  ! Lecture des arguments : --demo, ou le chemin du fichier de réglages
  config_path = DEFAULT_CONFIG_PATH
  demo = .false.
  do i = 1, command_argument_count()
    call get_command_argument(i, argument)
    if (trim(argument) == DEMO_OPTION) then
      demo = .true.
    else
      config_path = argument
    end if
  end do

  call load_config(trim(config_path), config, status, message)
  if (status /= CONFIG_OK) then
    write(error_unit, '(a,a)') 'api314 : ', trim(message)
    stop 1, quiet=.true.
  end if

  write(output_unit, '(a,a)') 'API-314 : réglages lus dans ', trim(config_path)
  write(output_unit, '(a,i0,a)') 'API-314 : période de scrutation = ', &
    config%scan_period_ms, ' ms'
  write(output_unit, '(a,i0,a,i0,a)') 'API-314 : ', config%n_inputs, &
    ' entrées, ', config%n_outputs, ' sorties'
  write(output_unit, '(a,i0,a,i0,a)') 'API-314 : ', config%n_memory_bits, &
    ' bits de mémoire interne, ', config%n_local_bits, ' bits pour les variables sans adresse'
  write(output_unit, '(a,a)') 'API-314 : bits rémanents enregistrés dans ', &
    trim(config%retain_file)
  if (demo) then
    write(output_unit, '(a)') 'API-314 : automate en marche, programme de démonstration. Ctrl-C pour quitter.'
  else
    write(output_unit, '(a)') 'API-314 : automate à l''arrêt, cycle en cours. Ctrl-C pour quitter.'
  end if
  write(output_unit, '(a)') ''
  flush(output_unit)

  call engine%init(config, status)
  if (status /= ENGINE_OK) then
    write(error_unit, '(a,i0)') 'api314 : cannot start, code ', status
    stop 1, quiet=.true.
  end if

  ! Relecture des bits rémanents. Un refus donne un démarrage à froid.
  call engine%restore_retain(status, message)
  if (status /= ENGINE_OK) write(error_unit, '(a,a)') 'api314 : ', trim(message)

  if (demo) then
    call engine%set_program(demo_program)
    call engine%start()
  end if

  do while (.not. engine%stop_requested())
    call engine%scan(status)
    ! Un enregistrement refusé des bits rémanents n'arrête pas l'automate :
    ! il est compté, et annoncé à la fin.
    if (status == ENGINE_ERR_RETAIN_SAVE) status = ENGINE_OK
    if (status /= ENGINE_OK) exit
  end do

  ! Le matériel est libéré avant tout affichage : en simulation, c'est ce
  ! qui rend le terminal à son état normal.
  call engine%shutdown()

  if (status /= ENGINE_OK) then
    write(error_unit, '(a,i0)') 'api314 : scan failed, code ', status
  end if
  if (engine%get_retain_error_count() > 0_int64) then
    write(error_unit, '(a,i0,a)') 'api314 : retained memory could not be saved ', &
      engine%get_retain_error_count(), ' time(s)'
  end if
  write(output_unit, '(a)') ''
  write(output_unit, '(a,i0)') 'API-314 : tours exécutés = ', engine%get_scan_count()
  write(output_unit, '(a,i0)') 'API-314 : dépassements de période = ', &
    engine%get_overrun_count()
  write(output_unit, '(a,i0,a)') 'API-314 : tour le plus long = ', &
    engine%get_max_duration_ns() / NS_PER_US, ' µs'
  write(output_unit, '(a)') 'API-314 : sorties à zéro, arrêt propre.'
end program api314
