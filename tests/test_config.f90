!> Tests de la lecture des réglages.
!> Le programme s'arrête avec un code d'erreur au premier test qui échoue.
program test_config
  use, intrinsic :: iso_fortran_env, only: error_unit, output_unit
  use api314_config, only: config_t, load_config, CONFIG_OK, CONFIG_ERR_OPEN, &
    CONFIG_ERR_READ, CONFIG_ERR_VALUE
  implicit none

  ! Dossier où les tests écrivent leurs fichiers temporaires
  character(len=*), parameter :: TMP_DIR = 'build/'

  call test_valid_file()
  call test_missing_file()
  call test_period_zero()
  call test_period_too_large()
  call test_period_absent()
  call test_malformed_file()

  write(output_unit, '(a)') 'test_config : 6 tests réussis'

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

  !> Écrit un fichier de réglages temporaire.
  subroutine write_file(path, content)
    character(len=*), intent(in) :: path
    character(len=*), intent(in) :: content
    integer :: unit

    open(newunit=unit, file=path, status='replace', action='write')
    write(unit, '(a)') content
    close(unit)
  end subroutine write_file

  subroutine test_valid_file()
    type(config_t) :: config
    integer :: status
    character(len=512) :: message
    character(len=*), parameter :: path = TMP_DIR // 'test_valide.nml'

    call write_file(path, '&scan period_ms = 20 /')
    call load_config(path, config, status, message)
    call check(status == CONFIG_OK, 'un fichier correct est accepté')
    call check(config%scan_period_ms == 20, 'la période lue vaut 20 ms')
  end subroutine test_valid_file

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
    integer :: status
    character(len=512) :: message
    character(len=*), parameter :: path = TMP_DIR // 'test_zero.nml'

    call write_file(path, '&scan period_ms = 0 /')
    call load_config(path, config, status, message)
    call check(status == CONFIG_ERR_VALUE, 'une période nulle est refusée')
  end subroutine test_period_zero

  subroutine test_period_too_large()
    type(config_t) :: config
    integer :: status
    character(len=512) :: message
    character(len=*), parameter :: path = TMP_DIR // 'test_trop_grand.nml'

    call write_file(path, '&scan period_ms = 5000 /')
    call load_config(path, config, status, message)
    call check(status == CONFIG_ERR_VALUE, 'une période trop grande est refusée')
  end subroutine test_period_too_large

  subroutine test_period_absent()
    type(config_t) :: config
    integer :: status
    character(len=512) :: message
    character(len=*), parameter :: path = TMP_DIR // 'test_absent.nml'

    call write_file(path, '&scan /')
    call load_config(path, config, status, message)
    call check(status == CONFIG_ERR_VALUE, 'une période absente est refusée')
  end subroutine test_period_absent

  subroutine test_malformed_file()
    type(config_t) :: config
    integer :: status
    character(len=512) :: message
    character(len=*), parameter :: path = TMP_DIR // 'test_mal_forme.nml'

    call write_file(path, '&scan period_ms = dix /')
    call load_config(path, config, status, message)
    call check(status == CONFIG_ERR_READ, 'un fichier mal formé est refusé')
  end subroutine test_malformed_file

end program test_config
