!> Lecture et contrôle des réglages de l'automate.
module api314_config
  use, intrinsic :: iso_fortran_env, only: int32
  implicit none
  private

  public :: config_t
  public :: load_config
  public :: CONFIG_OK, CONFIG_ERR_OPEN, CONFIG_ERR_READ, CONFIG_ERR_VALUE
  public :: SCAN_PERIOD_MIN_MS, SCAN_PERIOD_MAX_MS

  ! Codes de retour de load_config
  integer, parameter :: CONFIG_OK = 0
  integer, parameter :: CONFIG_ERR_OPEN = 1
  integer, parameter :: CONFIG_ERR_READ = 2
  integer, parameter :: CONFIG_ERR_VALUE = 3

  ! Bornes de validité de la période de scrutation
  integer(int32), parameter :: SCAN_PERIOD_MIN_MS = 1_int32
  integer(int32), parameter :: SCAN_PERIOD_MAX_MS = 1000_int32

  ! Valeur placée avant la lecture, pour détecter un réglage absent du fichier
  integer(int32), parameter :: PERIOD_NOT_SET = -1_int32

  !> Réglages de l'automate.
  type :: config_t
    !> Période du cycle de scrutation, en millisecondes
    integer(int32) :: scan_period_ms = PERIOD_NOT_SET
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
    integer(int32) :: period_ms

    namelist /scan/ period_ms

    status = CONFIG_OK
    message = ''
    period_ms = PERIOD_NOT_SET

    open(newunit=unit, file=path, status='old', action='read', &
         iostat=ios, iomsg=iomsg)
    if (ios /= 0) then
      status = CONFIG_ERR_OPEN
      message = 'ouverture impossible de "' // path // '" : ' // trim(iomsg)
      return
    end if

    read(unit, nml=scan, iostat=ios, iomsg=iomsg)
    close(unit)
    if (ios /= 0) then
      status = CONFIG_ERR_READ
      message = 'lecture impossible de "' // path // '" : ' // trim(iomsg)
      return
    end if

    if (period_ms == PERIOD_NOT_SET) then
      status = CONFIG_ERR_VALUE
      message = 'period_ms est absent du groupe scan'
      return
    end if

    if (period_ms < SCAN_PERIOD_MIN_MS .or. period_ms > SCAN_PERIOD_MAX_MS) then
      status = CONFIG_ERR_VALUE
      write(message, '(a,i0,a,i0,a,i0,a)') 'period_ms = ', period_ms, &
        ' est hors des bornes [', SCAN_PERIOD_MIN_MS, ', ', SCAN_PERIOD_MAX_MS, ']'
      return
    end if

    config%scan_period_ms = period_ms
  end subroutine load_config

end module api314_config
