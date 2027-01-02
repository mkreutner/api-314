!> Moteur de l'automate : le cycle de scrutation.
!>
!> Un tour enchaîne toujours les mêmes temps :
!>   1. figer l'horloge ;
!>   2. lire les entrées dans l'image ;
!>   3. exécuter le programme, si l'automate est en marche ;
!>   4. écrire les sorties de l'image vers le matériel ;
!>   5. nourrir le chien de garde ;
!>   6. enregistrer les bits de mémoire rémanents, s'ils ont changé ;
!>   7. mesurer la durée du tour, puis attendre la fin de la période.
!>
!> À l'arrêt, le cycle tourne quand même : les entrées sont lues, le
!> programme n'est pas exécuté et toutes les sorties sont forcées à zéro.
!> Les bits de mémoire, eux, gardent leur valeur pendant l'arrêt.
!>
!> Les bits de mémoire rémanents survivent à l'arrêt du programme et à une
!> coupure de courant : ils sont enregistrés par le matériel, puis relus
!> au lancement par restore_retain.
module api314_engine
  use, intrinsic :: iso_fortran_env, only: int64
  use, intrinsic :: iso_c_binding, only: c_int, c_int64_t, c_bool, c_null_char
  use api314_config, only: config_t
  use api314_clock, only: clock_t
  use api314_io_image, only: io_image_t, IO_OK
  use api314_variables, only: var_table_t, VAR_OK
  use api314_hal, only: hal_init, hal_clock_ns, hal_sleep_until_ns, &
    hal_watchdog_kick, hal_stop_requested, hal_shutdown, hal_retain_save, &
    hal_retain_load, HAL_OK, HAL_ERR_NO_DATA, HAL_ERR_MISMATCH
  implicit none
  private

  public :: engine_t, scan_program
  public :: ENGINE_OK, ENGINE_ERR_NOT_READY, ENGINE_ERR_HAL, ENGINE_ERR_IO
  public :: ENGINE_ERR_RETAIN_SAVE, ENGINE_ERR_RETAIN_LOAD, ENGINE_ERR_VARIABLES
  public :: STATE_STOPPED, STATE_RUNNING

  ! Codes de retour
  integer, parameter :: ENGINE_OK = 0
  integer, parameter :: ENGINE_ERR_NOT_READY = 1  ! init n'a pas été appelé
  integer, parameter :: ENGINE_ERR_HAL = 2        ! le matériel a refusé une opération
  integer, parameter :: ENGINE_ERR_IO = 3         ! lecture ou écriture de l'image refusée
  integer, parameter :: ENGINE_ERR_RETAIN_SAVE = 4  ! enregistrement des bits rémanents refusé
  integer, parameter :: ENGINE_ERR_RETAIN_LOAD = 5  ! relecture des bits rémanents refusée
  integer, parameter :: ENGINE_ERR_VARIABLES = 6    ! table des variables refusée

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
    !> Nom de l'enregistrement des bits rémanents, au format du C
    character(len=:), allocatable :: retain_name
    !> Signature du programme, enregistrée avec les bits rémanents.
    !> Zéro tant qu'aucune table de variables n'est chargée.
    integer(int64) :: retain_signature = 0_int64
    !> Délai minimal entre deux enregistrements, en nanosecondes
    integer(int64) :: retain_period_ns = 0_int64
    !> Instant du dernier enregistrement tenté, en temps du matériel
    integer(int64) :: retain_last_save_ns = 0_int64
    !> Vrai tant que retain_saved décrit ce que le matériel a enregistré
    logical :: retain_saved_valid = .false.
    !> Dernières valeurs enregistrées, et tampons de travail
    logical, allocatable :: retain_saved(:)
    logical, allocatable :: retain_current(:)
    logical(c_bool), allocatable :: retain_raw(:)
    integer(int64) :: retain_save_count = 0_int64
    integer(int64) :: retain_error_count = 0_int64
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
    procedure :: reset_warm => engine_reset_warm
    procedure :: reset_cold => engine_reset_cold
    procedure :: load_variables => engine_load_variables
    procedure :: read_variable => engine_read_variable
    procedure :: restore_retain => engine_restore_retain
    procedure :: set_retain => engine_set_retain
    procedure :: memory_bit => engine_memory_bit
    procedure :: get_retain_save_count => engine_get_retain_save_count
    procedure :: get_retain_error_count => engine_get_retain_error_count
    procedure, private :: save_retained => engine_save_retained
  end type engine_t

contains

  !> Prépare le matériel, l'image et l'horloge. L'automate est à l'arrêt.
  subroutine engine_init(this, config, status)
    class(engine_t), intent(inout) :: this
    type(config_t), intent(in) :: config
    integer, intent(out) :: status
    integer :: image_status, n_retained

    this%ready = .false.

    if (hal_init(int(config%n_inputs, c_int), int(config%n_outputs, c_int)) /= HAL_OK) then
      status = ENGINE_ERR_HAL
      return
    end if

    call this%image%init(int(config%n_inputs), int(config%n_outputs), &
      int(config%n_memory_bits), int(config%n_local_bits), image_status)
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

    ! Mémoire rémanente : rien n'est encore enregistré par ce moteur. Tant
    ! qu'aucun bit rémanent ne passe à vrai, il n'y a rien à enregistrer.
    this%retain_name = trim(config%retain_file) // c_null_char
    this%retain_signature = 0_int64
    this%retain_period_ns = int(config%retain_save_period_ms, int64) * NS_PER_MS
    this%retain_last_save_ns = this%period_start_ns - this%retain_period_ns
    if (allocated(this%retain_saved)) deallocate(this%retain_saved)
    if (allocated(this%retain_current)) deallocate(this%retain_current)
    if (allocated(this%retain_raw)) deallocate(this%retain_raw)
    n_retained = this%image%retained_size()
    allocate(this%retain_saved(n_retained), source=.false.)
    allocate(this%retain_current(n_retained), source=.false.)
    allocate(this%retain_raw(n_retained), source=.false._c_bool)
    this%retain_saved_valid = .true.
    this%retain_save_count = 0_int64
    this%retain_error_count = 0_int64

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
    integer :: io_status, retain_status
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

    ! 6. Enregistrer les bits rémanents, s'ils ont changé et si le délai
    !    minimal est écoulé. Un échec n'arrête pas l'automate.
    call this%save_retained(.false., retain_status)
    if (retain_status /= ENGINE_OK) status = retain_status

    ! 7. Mesurer la durée du tour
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

  !> Arrête l'automate : bits rémanents enregistrés, sorties à zéro sur le
  !> matériel, puis matériel libéré.
  subroutine engine_shutdown(this)
    class(engine_t), intent(inout) :: this
    integer :: io_status, retain_status

    if (.not. this%ready) return

    call this%save_retained(.true., retain_status)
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

  !> Applique une table de variables à l'image : valeurs initiales et
  !> variables rémanentes. Les bits sans borne prennent leur valeur initiale.
  !> À appeler après init, et avant restore_retain.
  subroutine engine_load_variables(this, table, status, message)
    class(engine_t), intent(inout) :: this
    type(var_table_t), intent(in) :: table
    integer, intent(out) :: status
    character(len=*), intent(out) :: message
    integer :: table_status

    status = ENGINE_OK
    message = ''
    if (.not. this%ready) then
      status = ENGINE_ERR_NOT_READY
      message = 'engine is not ready'
      return
    end if

    call table%configure_image(this%image, table_status, message)
    if (table_status /= VAR_OK) then
      status = ENGINE_ERR_VARIABLES
      return
    end if
    this%retain_signature = table%signature()
  end subroutine engine_load_variables

  !> Lit la valeur d'une variable dans l'image du moteur. Rend faux si refusé.
  subroutine engine_read_variable(this, table, index, value, status)
    class(engine_t), intent(in) :: this
    type(var_table_t), intent(in) :: table
    integer, intent(in) :: index
    logical, intent(out) :: value
    integer, intent(out) :: status
    integer :: table_status

    value = .false.
    if (.not. this%ready) then
      status = ENGINE_ERR_NOT_READY
      return
    end if

    call table%get(this%image, index, value, table_status)
    status = merge(ENGINE_OK, ENGINE_ERR_VARIABLES, table_status == VAR_OK)
  end subroutine engine_read_variable

  !> Réinitialisation à chaud : les bits ordinaires reprennent leur valeur
  !> initiale, les bits rémanents gardent leur valeur.
  subroutine engine_reset_warm(this)
    class(engine_t), intent(inout) :: this

    if (this%ready) call this%image%reset_warm()
  end subroutine engine_reset_warm

  !> Réinitialisation à froid : tous les bits sans borne reprennent leur
  !> valeur initiale, et l'enregistrement des bits rémanents est refait aussitôt.
  subroutine engine_reset_cold(this, status)
    class(engine_t), intent(inout) :: this
    integer, intent(out) :: status

    if (.not. this%ready) then
      status = ENGINE_ERR_NOT_READY
      return
    end if

    call this%image%reset_cold()
    call this%save_retained(.true., status)
  end subroutine engine_reset_cold

  !> Relit les bits rémanents enregistrés. À appeler une fois au lancement,
  !> après avoir déclaré les variables rémanentes avec load_variables.
  !> S'il n'y a rien à relire, c'est un démarrage à froid, sans erreur.
  !> Si l'enregistrement est refusé (abîmé, d'une autre taille, ou écrit pour
  !> un autre programme), c'est un démarrage à froid, status vaut
  !> ENGINE_ERR_RETAIN_LOAD et message dit pourquoi.
  subroutine engine_restore_retain(this, status, message)
    class(engine_t), intent(inout) :: this
    integer, intent(out) :: status
    character(len=*), intent(out) :: message
    integer :: io_status
    integer(c_int) :: hal_status

    status = ENGINE_OK
    message = ''

    if (.not. this%ready) then
      status = ENGINE_ERR_NOT_READY
      message = 'engine is not ready'
      return
    end if

    ! Sans bit rémanent, il n'y a rien à relire
    if (this%image%retain_count() == 0) return

    hal_status = hal_retain_load(this%retain_name, int(this%retain_signature, c_int64_t), &
      this%retain_raw, size(this%retain_raw, kind=c_int))
    if (hal_status == HAL_ERR_NO_DATA) return

    if (hal_status /= HAL_OK) then
      status = ENGINE_ERR_RETAIN_LOAD
      if (hal_status == HAL_ERR_MISMATCH) then
        message = 'retained memory "' // this%retain_name(1:len(this%retain_name) - 1) &
          // '" was saved for another program: cold start'
      else
        message = 'retained memory "' // this%retain_name(1:len(this%retain_name) - 1) &
          // '" is damaged or was saved for another number of bits: cold start'
      end if
      ! L'enregistrement sera refait au premier tour
      this%retain_saved_valid = .false.
      return
    end if

    call this%image%restore_retained(logical(this%retain_raw), io_status)
    call this%image%get_retained(this%retain_saved, io_status)
    this%retain_saved_valid = .true.
  end subroutine engine_restore_retain

  !> Rend un bit de mémoire rémanent, ou ordinaire.
  subroutine engine_set_retain(this, index, value, status)
    class(engine_t), intent(inout) :: this
    integer, intent(in) :: index
    logical, intent(in) :: value
    integer, intent(out) :: status
    integer :: io_status

    if (.not. this%ready) then
      status = ENGINE_ERR_NOT_READY
      return
    end if

    call this%image%set_retain(index, value, io_status)
    status = merge(ENGINE_OK, ENGINE_ERR_IO, io_status == IO_OK)
  end subroutine engine_set_retain

  !> Rend l'état d'un bit de mémoire. Rend faux si l'appel est refusé.
  function engine_memory_bit(this, index) result(value)
    class(engine_t), intent(in) :: this
    integer, intent(in) :: index
    logical :: value

    value = .false.
    if (this%ready) value = this%image%memory_bit(index)
  end function engine_memory_bit

  !> Rend le nombre d'enregistrements réussis des bits rémanents depuis init.
  pure function engine_get_retain_save_count(this) result(count)
    class(engine_t), intent(in) :: this
    integer(int64) :: count

    count = this%retain_save_count
  end function engine_get_retain_save_count

  !> Rend le nombre d'enregistrements refusés par le matériel depuis init.
  pure function engine_get_retain_error_count(this) result(count)
    class(engine_t), intent(in) :: this
    integer(int64) :: count

    count = this%retain_error_count
  end function engine_get_retain_error_count

  !> Enregistre les bits rémanents s'ils ont changé depuis le dernier
  !> enregistrement. Sans force, le délai minimal doit aussi être écoulé.
  subroutine engine_save_retained(this, force, status)
    class(engine_t), intent(inout) :: this
    logical, intent(in) :: force
    integer, intent(out) :: status
    integer :: io_status
    integer(int64) :: now_ns

    status = ENGINE_OK
    if (size(this%retain_current) == 0) return

    call this%image%get_retained(this%retain_current, io_status)
    if (io_status /= IO_OK) return
    if (this%retain_saved_valid) then
      if (all(this%retain_current .eqv. this%retain_saved)) return
    end if

    now_ns = int(hal_clock_ns(), int64)
    if (.not. force) then
      if (now_ns - this%retain_last_save_ns < this%retain_period_ns) return
    end if

    ! Réussi ou non, l'essai suivant attendra le délai minimal
    this%retain_last_save_ns = now_ns
    this%retain_raw = logical(this%retain_current, kind=c_bool)
    if (hal_retain_save(this%retain_name, int(this%retain_signature, c_int64_t), &
        this%retain_raw, size(this%retain_raw, kind=c_int)) /= HAL_OK) then
      this%retain_error_count = this%retain_error_count + 1_int64
      status = ENGINE_ERR_RETAIN_SAVE
      return
    end if

    this%retain_saved = this%retain_current
    this%retain_saved_valid = .true.
    this%retain_save_count = this%retain_save_count + 1_int64
  end subroutine engine_save_retained

end module api314_engine
