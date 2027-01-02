!> Tests de la lecture des réglages.
!> Le programme s'arrête avec un code d'erreur au premier test qui échoue.
program test_config
  use, intrinsic :: iso_fortran_env, only: error_unit, output_unit
  use api314_config, only: config_t, load_config, CONFIG_OK, CONFIG_ERR_OPEN, &
    CONFIG_ERR_READ, CONFIG_ERR_VALUE
  implicit none

  ! Dossier où les tests écrivent leurs fichiers temporaires
  character(len=*), parameter :: TMP_DIR = 'build/'
  ! Groupes corrects, utilisés par les tests qui portent sur l'autre groupe
  character(len=*), parameter :: SCAN_OK = '&scan period_ms = 20 /'
  character(len=*), parameter :: IO_GROUP_OK = '&io n_inputs = 4, n_outputs = 3, n_memory_bits = 16 /'

  call test_valid_file()
  call test_groups_in_any_order()
  call test_missing_file()
  call test_period_zero()
  call test_period_too_large()
  call test_period_absent()
  call test_malformed_file()
  call test_io_group_absent()
  call test_io_negative()
  call test_io_too_large()
  call test_io_zero_allowed()
  call test_memory_bits_absent()
  call test_memory_bits_too_large()
  call test_messages()

  write(output_unit, '(a)') 'test_config : 14 tests réussis'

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

  !> Écrit un fichier de réglages temporaire de deux lignes.
  subroutine write_file(path, line1, line2)
    character(len=*), intent(in) :: path
    character(len=*), intent(in) :: line1
    character(len=*), intent(in) :: line2
    integer :: unit

    open(newunit=unit, file=path, status='replace', action='write')
    write(unit, '(a)') line1
    write(unit, '(a)') line2
    close(unit)
  end subroutine write_file

  !> Charge un fichier de deux lignes et rend le code de retour.
  function load(name, line1, line2, config) result(status)
    character(len=*), intent(in) :: name
    character(len=*), intent(in) :: line1
    character(len=*), intent(in) :: line2
    type(config_t), intent(out) :: config
    integer :: status
    character(len=512) :: message

    call write_file(TMP_DIR // name, line1, line2)
    call load_config(TMP_DIR // name, config, status, message)
  end function load

  subroutine test_valid_file()
    type(config_t) :: config

    call check(load('test_valide.nml', SCAN_OK, IO_GROUP_OK, config) == CONFIG_OK, &
      'un fichier correct est accepté')
    call check(config%scan_period_ms == 20, 'la période lue vaut 20 ms')
    call check(config%n_inputs == 4, 'le nombre d''entrées lu vaut 4')
    call check(config%n_outputs == 3, 'le nombre de sorties lu vaut 3')
    call check(config%n_memory_bits == 16, 'le nombre de bits de mémoire lu vaut 16')
  end subroutine test_valid_file

  subroutine test_groups_in_any_order()
    type(config_t) :: config

    call check(load('test_ordre.nml', IO_GROUP_OK, SCAN_OK, config) == CONFIG_OK, &
      'les groupes sont acceptés dans l''ordre inverse')
    call check(config%scan_period_ms == 20, 'dans l''ordre inverse, la période vaut 20 ms')
  end subroutine test_groups_in_any_order

  subroutine test_missing_file()
    type(config_t) :: config
    integer :: status
    character(len=512) :: message

    call load_config(TMP_DIR // 'fichier_absent.nml', config, status, message)
    call check(status == CONFIG_ERR_OPEN, 'un fichier absent est refusé')
    call check(len_trim(message) > 0, 'un fichier absent donne un message')
  end subroutine test_missing_file

  subroutine test_period_zero()
    type(config_t) :: config

    call check(load('test_zero.nml', '&scan period_ms = 0 /', IO_GROUP_OK, config) &
      == CONFIG_ERR_VALUE, 'une période nulle est refusée')
  end subroutine test_period_zero

  subroutine test_period_too_large()
    type(config_t) :: config

    call check(load('test_trop_grand.nml', '&scan period_ms = 5000 /', IO_GROUP_OK, config) &
      == CONFIG_ERR_VALUE, 'une période trop grande est refusée')
  end subroutine test_period_too_large

  subroutine test_period_absent()
    type(config_t) :: config

    call check(load('test_absent.nml', '&scan /', IO_GROUP_OK, config) &
      == CONFIG_ERR_VALUE, 'une période absente est refusée')
  end subroutine test_period_absent

  subroutine test_malformed_file()
    type(config_t) :: config

    call check(load('test_mal_forme.nml', '&scan period_ms = dix /', IO_GROUP_OK, config) &
      == CONFIG_ERR_READ, 'un fichier mal formé est refusé')
  end subroutine test_malformed_file

  subroutine test_io_group_absent()
    type(config_t) :: config

    call check(load('test_sans_io.nml', SCAN_OK, '', config) == CONFIG_ERR_READ, &
      'un fichier sans groupe io est refusé')
  end subroutine test_io_group_absent

  subroutine test_io_negative()
    type(config_t) :: config

    call check(load('test_io_negatif.nml', SCAN_OK, '&io n_inputs = -2, n_outputs = 3, n_memory_bits = 16 /', &
      config) == CONFIG_ERR_VALUE, 'un nombre d''entrées négatif est refusé')
  end subroutine test_io_negative

  subroutine test_io_too_large()
    type(config_t) :: config

    call check(load('test_io_trop.nml', SCAN_OK, '&io n_inputs = 4, n_outputs = 99999, n_memory_bits = 16 /', &
      config) == CONFIG_ERR_VALUE, 'un nombre de sorties trop grand est refusé')
  end subroutine test_io_too_large

  subroutine test_io_zero_allowed()
    type(config_t) :: config

    call check(load('test_io_zero.nml', SCAN_OK, '&io n_inputs = 0, n_outputs = 0, n_memory_bits = 0 /', &
      config) == CONFIG_OK, 'zéro entrée, zéro sortie et zéro bit de mémoire sont acceptés')
  end subroutine test_io_zero_allowed

  subroutine test_memory_bits_absent()
    type(config_t) :: config

    call check(load('test_mem_absent.nml', SCAN_OK, '&io n_inputs = 4, n_outputs = 3 /', &
      config) == CONFIG_ERR_VALUE, 'un nombre de bits de mémoire absent est refusé')
  end subroutine test_memory_bits_absent

  subroutine test_memory_bits_too_large()
    type(config_t) :: config

    call check(load('test_mem_trop.nml', SCAN_OK, &
      '&io n_inputs = 4, n_outputs = 3, n_memory_bits = 2000 /', config) &
      == CONFIG_ERR_VALUE, 'un nombre de bits de mémoire trop grand est refusé')
  end subroutine test_memory_bits_too_large

  !> Un message accompagne chaque erreur, et seulement les erreurs.
  subroutine test_messages()
    type(config_t) :: config
    integer :: status
    character(len=512) :: message

    call write_file(TMP_DIR // 'test_msg.nml', SCAN_OK, IO_GROUP_OK)
    call load_config(TMP_DIR // 'test_msg.nml', config, status, message)
    call check(status == CONFIG_OK .and. len_trim(message) == 0, &
      'un fichier correct ne donne aucun message')

    call load_config(TMP_DIR // 'fichier_absent.nml', config, status, message)
    call check(index(message, 'cannot open') == 1, &
      'un fichier absent donne le message "cannot open"')

    call write_file(TMP_DIR // 'test_msg.nml', '&scan period_ms = dix /', IO_GROUP_OK)
    call load_config(TMP_DIR // 'test_msg.nml', config, status, message)
    call check(index(message, 'cannot read') == 1, &
      'un fichier mal formé donne le message "cannot read"')

    call write_file(TMP_DIR // 'test_msg.nml', '&scan /', IO_GROUP_OK)
    call load_config(TMP_DIR // 'test_msg.nml', config, status, message)
    call check(trim(message) == 'period_ms is missing from group scan', &
      'un réglage absent donne le message "is missing from group"')

    call write_file(TMP_DIR // 'test_msg.nml', '&scan period_ms = 5000 /', IO_GROUP_OK)
    call load_config(TMP_DIR // 'test_msg.nml', config, status, message)
    call check(trim(message) == 'period_ms = 5000 is out of bounds [1, 1000]', &
      'un réglage hors bornes donne le message "is out of bounds"')
  end subroutine test_messages

end program test_config
