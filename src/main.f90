!> API-314 : automate programmable sur Raspberry Pi.
!> À ce stade, le programme lit ses réglages, les affiche et s'arrête.
program api314
  use, intrinsic :: iso_fortran_env, only: error_unit, output_unit
  use api314_config, only: config_t, load_config, CONFIG_OK
  implicit none

  ! Fichier de réglages lu quand aucun chemin n'est donné en argument
  character(len=*), parameter :: DEFAULT_CONFIG_PATH = 'config/defaut.nml'
  integer, parameter :: PATH_MAX_LEN = 1024

  type(config_t) :: config
  character(len=PATH_MAX_LEN) :: config_path
  character(len=512) :: message
  integer :: status, arg_length

  ! Le premier argument, s'il existe, est le chemin du fichier de réglages
  call get_command_argument(1, config_path, arg_length)
  if (arg_length == 0) config_path = DEFAULT_CONFIG_PATH

  call load_config(trim(config_path), config, status, message)
  if (status /= CONFIG_OK) then
    write(error_unit, '(a,a)') 'api314 : ', trim(message)
    stop 1, quiet=.true.
  end if

  write(output_unit, '(a,a)') 'API-314 : réglages lus dans ', trim(config_path)
  write(output_unit, '(a,i0,a)') 'API-314 : période de scrutation = ', &
    config%scan_period_ms, ' ms'
end program api314
