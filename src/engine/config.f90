!> Lecture et contrôle des réglages de l'automate.
!> Chaque erreur rend un code et un message en anglais.
module api314_config
  use, intrinsic :: iso_fortran_env, only: int32
  implicit none
  private

  public :: config_t
  public :: load_config
  public :: CONFIG_OK, CONFIG_ERR_OPEN, CONFIG_ERR_READ, CONFIG_ERR_VALUE
  public :: SCAN_PERIOD_MIN_MS, SCAN_PERIOD_MAX_MS, IO_COUNT_MAX
  public :: RETAIN_PERIOD_MIN_MS, RETAIN_PERIOD_MAX_MS, CONFIG_PATH_LEN

  ! Codes de retour de load_config
  integer, parameter :: CONFIG_OK = 0
  integer, parameter :: CONFIG_ERR_OPEN = 1
  integer, parameter :: CONFIG_ERR_READ = 2
  integer, parameter :: CONFIG_ERR_VALUE = 3

  ! Bornes de validité de la période de scrutation
  integer(int32), parameter :: SCAN_PERIOD_MIN_MS = 1_int32
  integer(int32), parameter :: SCAN_PERIOD_MAX_MS = 1000_int32

  ! Nombre maximal d'entrées, de sorties, de bits de mémoire interne, et de
  ! bits de la zone locale
  integer(int32), parameter :: IO_COUNT_MAX = 1024_int32

  ! Bornes du délai minimal entre deux enregistrements des bits rémanents
  integer(int32), parameter :: RETAIN_PERIOD_MIN_MS = 10_int32
  integer(int32), parameter :: RETAIN_PERIOD_MAX_MS = 3600000_int32

  ! Longueur maximale d'un chemin de fichier dans les réglages
  integer, parameter :: CONFIG_PATH_LEN = 256

  ! Valeur placée avant la lecture, pour détecter un réglage absent du fichier
  integer(int32), parameter :: NOT_SET = -1_int32

  !> Réglages de l'automate.
  type :: config_t
    !> Période du cycle de scrutation, en millisecondes
    integer(int32) :: scan_period_ms = NOT_SET
    !> Nombre d'entrées tout ou rien
    integer(int32) :: n_inputs = NOT_SET
    !> Nombre de sorties tout ou rien
    integer(int32) :: n_outputs = NOT_SET
    !> Nombre de bits de mémoire interne, zone %M
    integer(int32) :: n_memory_bits = NOT_SET
    !> Nombre de bits de la zone locale, celle des variables sans adresse
    integer(int32) :: n_local_bits = NOT_SET
    !> Fichier où sont enregistrés les bits de mémoire rémanents
    character(len=CONFIG_PATH_LEN) :: retain_file = ''
    !> Délai minimal entre deux enregistrements, en millisecondes
    integer(int32) :: retain_save_period_ms = NOT_SET
  end type config_t

contains

  !> Lit les réglages dans un fichier namelist et les contrôle.
  !> En cas d'erreur, status est différent de CONFIG_OK et message dit pourquoi.
  subroutine load_config(path, config, status, message)
    character(len=*), intent(in) :: path
    type(config_t), intent(out) :: config
    integer, intent(out) :: status
    character(len=*), intent(out) :: message

    integer :: unit, ios
    character(len=256) :: iomsg
    integer(int32) :: period_ms, n_inputs, n_outputs, n_memory_bits, n_local_bits
    integer(int32) :: save_period_ms
    ! Plus long que la limite, pour détecter un chemin trop long
    character(len=4 * CONFIG_PATH_LEN) :: file

    namelist /scan/ period_ms
    namelist /io/ n_inputs, n_outputs, n_memory_bits, n_local_bits
    namelist /retain/ file, save_period_ms

    status = CONFIG_OK
    message = ''
    period_ms = NOT_SET
    n_inputs = NOT_SET
    n_outputs = NOT_SET
    n_memory_bits = NOT_SET
    n_local_bits = NOT_SET
    file = ''
    save_period_ms = NOT_SET

    open(newunit=unit, file=path, status='old', action='read', &
         iostat=ios, iomsg=iomsg)
    if (ios /= 0) then
      status = CONFIG_ERR_OPEN
      message = 'cannot open "' // path // '": ' // trim(iomsg)
      return
    end if

    read(unit, nml=scan, iostat=ios, iomsg=iomsg)
    if (ios == 0) then
      ! Les groupes peuvent être dans n'importe quel ordre dans le fichier
      rewind(unit)
      read(unit, nml=io, iostat=ios, iomsg=iomsg)
    end if
    if (ios == 0) then
      rewind(unit)
      read(unit, nml=retain, iostat=ios, iomsg=iomsg)
    end if
    close(unit)
    if (ios /= 0) then
      status = CONFIG_ERR_READ
      message = 'cannot read "' // path // '": ' // trim(iomsg)
      return
    end if

    call check_range('period_ms', 'scan', period_ms, SCAN_PERIOD_MIN_MS, &
      SCAN_PERIOD_MAX_MS, status, message)
    if (status /= CONFIG_OK) return
    call check_range('n_inputs', 'io', n_inputs, 0_int32, IO_COUNT_MAX, status, message)
    if (status /= CONFIG_OK) return
    call check_range('n_outputs', 'io', n_outputs, 0_int32, IO_COUNT_MAX, status, message)
    if (status /= CONFIG_OK) return
    call check_range('n_memory_bits', 'io', n_memory_bits, 0_int32, IO_COUNT_MAX, &
      status, message)
    if (status /= CONFIG_OK) return

    call check_range('n_local_bits', 'io', n_local_bits, 0_int32, IO_COUNT_MAX, &
      status, message)
    if (status /= CONFIG_OK) return

    if (len_trim(file) == 0) then
      status = CONFIG_ERR_VALUE
      message = 'file is missing from group retain'
      return
    else if (len_trim(file) > CONFIG_PATH_LEN) then
      status = CONFIG_ERR_VALUE
      write(message, '(a,i0,a)') 'file in group retain is longer than ', &
        CONFIG_PATH_LEN, ' characters'
      return
    end if
    call check_range('save_period_ms', 'retain', save_period_ms, RETAIN_PERIOD_MIN_MS, &
      RETAIN_PERIOD_MAX_MS, status, message)
    if (status /= CONFIG_OK) return

    config%scan_period_ms = period_ms
    config%n_inputs = n_inputs
    config%n_outputs = n_outputs
    config%n_memory_bits = n_memory_bits
    config%n_local_bits = n_local_bits
    config%retain_file = trim(file)
    config%retain_save_period_ms = save_period_ms
  end subroutine load_config

  !> Contrôle qu'un réglage est présent et dans ses bornes.
  subroutine check_range(name, group, value, min_value, max_value, status, message)
    character(len=*), intent(in) :: name
    character(len=*), intent(in) :: group
    integer(int32), intent(in) :: value
    integer(int32), intent(in) :: min_value
    integer(int32), intent(in) :: max_value
    integer, intent(out) :: status
    character(len=*), intent(out) :: message

    status = CONFIG_OK
    message = ''

    if (value == NOT_SET) then
      status = CONFIG_ERR_VALUE
      message = name // ' is missing from group ' // group
    else if (value < min_value .or. value > max_value) then
      status = CONFIG_ERR_VALUE
      write(message, '(a,a,i0,a,i0,a,i0,a)') name, ' = ', value, &
        ' is out of bounds [', min_value, ', ', max_value, ']'
    end if
  end subroutine check_range

end module api314_config
