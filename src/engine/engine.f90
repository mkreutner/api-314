!> Moteur de l'automate : le cycle de scrutation.
!>
!> Un tour enchaîne toujours les mêmes temps :
!>   1. figer l'horloge ;
!>   2. lire les entrées dans l'image ;
!>   3. exécuter le programme, si l'automate est en marche ;
!>   4. écrire les sorties de l'image vers le matériel ;
!>   5. nourrir le chien de garde ;
!>   6. mesurer la durée du tour, puis attendre la fin de la période.
!>
!> À l'arrêt, le cycle tourne quand même : les entrées sont lues, le
!> programme n'est pas exécuté et toutes les sorties sont forcées à zéro.
module api314_engine
  use, intrinsic :: iso_fortran_env, only: int64
  use, intrinsic :: iso_c_binding, only: c_int, c_int64_t
  use api314_config, only: config_t
  use api314_clock, only: clock_t
  use api314_io_image, only: io_image_t, IO_OK
  use api314_hal, only: hal_init, hal_clock_ns, hal_sleep_until_ns, &
    hal_watchdog_kick, hal_stop_requested, hal_shutdown, HAL_OK
  implicit none
  private

  public :: engine_t, scan_program
  public :: ENGINE_OK, ENGINE_ERR_NOT_READY, ENGINE_ERR_HAL, ENGINE_ERR_IO
  public :: STATE_STOPPED, STATE_RUNNING

  ! Codes de retour
  integer, parameter :: ENGINE_OK = 0
  integer, parameter :: ENGINE_ERR_NOT_READY = 1  ! init n'a pas été appelé
  integer, parameter :: ENGINE_ERR_HAL = 2        ! le matériel a refusé une opération
  integer, parameter :: ENGINE_ERR_IO = 3         ! lecture ou écriture de l'image refusée

  ! États de l'automate
  integer, parameter :: STATE_STOPPED = 0
  integer, parameter :: STATE_RUNNING = 1

  ! Nombre de nanosecondes dans une milliseconde
  integer(int64), parameter :: NS_PER_MS = 1000000_int64

  abstract interface
    !> Programme exécuté à chaque tour quand l'automate est en marche.
    !> Il lit les entrées et écrit les sorties dans l'image, jamais ailleurs.
    subroutine scan_program(image, clock)
      import :: io_image_t, clock_t
      type(io_image_t), intent(inout) :: image
      type(clock_t), intent(in) :: clock
    end subroutine scan_program
  end interface

  !> Moteur de l'automate.
  type :: engine_t
    private
    logical :: ready = .false.
    integer :: state = STATE_STOPPED
    !> Période de scrutation, en nanosecondes
    integer(int64) :: period_ns = 0_int64
    !> Début de la période en cours, en temps du matériel
    integer(int64) :: period_start_ns = 0_int64
    integer(int64) :: scan_count = 0_int64
    integer(int64) :: overrun_count = 0_int64
    integer(int64) :: last_duration_ns = 0_int64
    integer(int64) :: max_duration_ns = 0_int64
    type(clock_t) :: clock
    type(io_image_t) :: image
    procedure(scan_program), pointer, nopass :: program => null()
  contains
    procedure :: init => engine_init
    procedure :: set_program => engine_set_program
    procedure :: start => engine_start
    procedure :: stop => engine_stop
    procedure :: scan => engine_scan
    procedure :: shutdown => engine_shutdown
    procedure :: stop_requested => engine_stop_requested
    procedure :: get_state => engine_get_state
    procedure :: get_scan_count => engine_get_scan_count
    procedure :: get_overrun_count => engine_get_overrun_count
    procedure :: get_last_duration_ns => engine_get_last_duration_ns
    procedure :: get_max_duration_ns => engine_get_max_duration_ns
  end type engine_t

contains

  !> Prépare le matériel, l'image et l'horloge. L'automate est à l'arrêt.
  subroutine engine_init(this, config, status)
    class(engine_t), intent(inout) :: this
    type(config_t), intent(in) :: config
    integer, intent(out) :: status
    integer :: image_status

    this%ready = .false.

    if (hal_init(int(config%n_inputs, c_int), int(config%n_outputs, c_int)) /= HAL_OK) then
      status = ENGINE_ERR_HAL
      return
    end if

    call this%image%init(int(config%n_inputs), int(config%n_outputs), image_status)
    if (image_status /= IO_OK) then
      call hal_shutdown()
      status = ENGINE_ERR_IO
      return
    end if

    call this%clock%start()

    this%period_ns = int(config%scan_period_ms, int64) * NS_PER_MS
    this%period_start_ns = int(hal_clock_ns(), int64)
    this%state = STATE_STOPPED
    this%scan_count = 0_int64
    this%overrun_count = 0_int64
    this%last_duration_ns = 0_int64
    this%max_duration_ns = 0_int64
    this%ready = .true.
    status = ENGINE_OK
  end subroutine engine_init

  !> Fournit le programme à exécuter à chaque tour, en marche.
  subroutine engine_set_program(this, program)
    class(engine_t), intent(inout) :: this
    procedure(scan_program) :: program

    this%program => program
  end subroutine engine_set_program

  !> Passe l'automate en marche : le programme sera exécuté à chaque tour.
  subroutine engine_start(this)
    class(engine_t), intent(inout) :: this

    if (this%ready) this%state = STATE_RUNNING
  end subroutine engine_start

  !> Passe l'automate à l'arrêt : les sorties seront à zéro dès le tour suivant.
  subroutine engine_stop(this)
    class(engine_t), intent(inout) :: this

    this%state = STATE_STOPPED
  end subroutine engine_stop

  !> Exécute un tour de scrutation complet, attente de fin de période comprise.
  subroutine engine_scan(this, status)
    class(engine_t), intent(inout) :: this
    integer, intent(out) :: status
    integer :: io_status
    integer(int64) :: scan_start_ns, scan_end_ns, deadline_ns

    if (.not. this%ready) then
      status = ENGINE_ERR_NOT_READY
      return
    end if

    status = ENGINE_OK
    scan_start_ns = int(hal_clock_ns(), int64)

    ! 1. Figer l'horloge
    call this%clock%latch()

    ! 2. Lire les entrées. Sans entrées fiables, l'automate passe à l'arrêt.
    call this%image%read_inputs(io_status)
    if (io_status /= IO_OK) then
      this%state = STATE_STOPPED
      status = ENGINE_ERR_IO
    end if

    ! 3. Exécuter le programme, ou forcer les sorties à zéro à l'arrêt
    if (this%state == STATE_RUNNING) then
      if (associated(this%program)) call this%program(this%image, this%clock)
    else
      call this%image%clear_outputs()
    end if

    ! 4. Écrire les sorties
    call this%image%write_outputs(io_status)
    if (io_status /= IO_OK) status = ENGINE_ERR_IO

    ! 5. Nourrir le chien de garde
    if (hal_watchdog_kick() /= HAL_OK) status = ENGINE_ERR_HAL

    ! 6. Mesurer la durée du tour
    scan_end_ns = int(hal_clock_ns(), int64)
    this%last_duration_ns = scan_end_ns - scan_start_ns
    this%max_duration_ns = max(this%max_duration_ns, this%last_duration_ns)
    this%scan_count = this%scan_count + 1_int64

    ! Puis attendre la fin de la période
    deadline_ns = this%period_start_ns + this%period_ns
    if (scan_end_ns > deadline_ns) then
      ! Dépassement : il est compté, et le tour suivant part aussitôt.
      ! Le retard n'est pas rattrapé.
      this%overrun_count = this%overrun_count + 1_int64
      this%period_start_ns = scan_end_ns
    else
      if (hal_sleep_until_ns(int(deadline_ns, c_int64_t)) /= HAL_OK) status = ENGINE_ERR_HAL
      this%period_start_ns = deadline_ns
    end if
  end subroutine engine_scan

  !> Arrête l'automate : sorties à zéro sur le matériel, puis matériel libéré.
  subroutine engine_shutdown(this)
    class(engine_t), intent(inout) :: this
    integer :: io_status

    if (.not. this%ready) return

    this%state = STATE_STOPPED
    call this%image%clear_outputs()
    call this%image%write_outputs(io_status)
    call hal_shutdown()
    this%ready = .false.
  end subroutine engine_shutdown

  !> Dit si un arrêt a été demandé de l'extérieur, par exemple par Ctrl-C.
  function engine_stop_requested(this) result(requested)
    class(engine_t), intent(in) :: this
    logical :: requested

    requested = this%ready .and. logical(hal_stop_requested())
  end function engine_stop_requested

  !> Rend l'état de l'automate : STATE_STOPPED ou STATE_RUNNING.
  pure function engine_get_state(this) result(state)
    class(engine_t), intent(in) :: this
    integer :: state

    state = this%state
  end function engine_get_state

  !> Rend le nombre de tours exécutés depuis init.
  pure function engine_get_scan_count(this) result(count)
    class(engine_t), intent(in) :: this
    integer(int64) :: count

    count = this%scan_count
  end function engine_get_scan_count

  !> Rend le nombre de tours qui ont dépassé la période depuis init.
  pure function engine_get_overrun_count(this) result(count)
    class(engine_t), intent(in) :: this
    integer(int64) :: count

    count = this%overrun_count
  end function engine_get_overrun_count

  !> Rend la durée du dernier tour, hors attente, en nanosecondes.
  pure function engine_get_last_duration_ns(this) result(duration_ns)
    class(engine_t), intent(in) :: this
    integer(int64) :: duration_ns

    duration_ns = this%last_duration_ns
  end function engine_get_last_duration_ns

  !> Rend la durée du tour le plus long depuis init, en nanosecondes.
  pure function engine_get_max_duration_ns(this) result(duration_ns)
    class(engine_t), intent(in) :: this
    integer(int64) :: duration_ns

    duration_ns = this%max_duration_ns
  end function engine_get_max_duration_ns

end module api314_engine
