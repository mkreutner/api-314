!> Horloge globale de l'automate.
!>
!> Base de temps unique du moteur. Le temps part de zéro au démarrage, ne
!> recule jamais et ne dépend pas de l'heure du jour. Il est figé une fois
!> par tour de scrutation : pendant un tour, toutes les lectures rendent la
!> même valeur.
module api314_clock
  use, intrinsic :: iso_fortran_env, only: int64
  use api314_hal, only: hal_clock_ns
  implicit none
  private

  public :: clock_t

  !> Horloge de l'automate. Les temps sont en nanosecondes.
  type :: clock_t
    private
    !> Vrai une fois l'horloge démarrée
    logical :: started = .false.
    !> Temps du matériel qui correspond au zéro de l'automate
    integer(int64) :: origin_ns = 0_int64
    !> Dernier temps du matériel pris en compte
    integer(int64) :: last_raw_ns = 0_int64
    !> Temps de l'automate figé pour le tour en cours
    integer(int64) :: now_ns = 0_int64
    !> Nombre de fois où le matériel a rendu un temps en recul
    integer(int64) :: regressions = 0_int64
  contains
    procedure :: start => clock_start
    procedure :: start_at => clock_start_at
    procedure :: latch => clock_latch
    procedure :: update => clock_update
    procedure :: now => clock_now
    procedure :: is_started => clock_is_started
    procedure :: regression_count => clock_regression_count
  end type clock_t

contains

  !> Démarre l'horloge : le temps de l'automate repart de zéro.
  subroutine clock_start(this)
    class(clock_t), intent(inout) :: this

    call this%start_at(int(hal_clock_ns(), int64))
  end subroutine clock_start

  !> Démarre l'horloge à partir d'un temps du matériel donné.
  !> Sert aux tests ; le moteur utilise start.
  subroutine clock_start_at(this, raw_ns)
    class(clock_t), intent(inout) :: this
    integer(int64), intent(in) :: raw_ns

    this%origin_ns = raw_ns
    this%last_raw_ns = raw_ns
    this%now_ns = 0_int64
    this%regressions = 0_int64
    this%started = .true.
  end subroutine clock_start_at

  !> Fige le temps pour le tour qui commence. À appeler une fois par tour.
  subroutine clock_latch(this)
    class(clock_t), intent(inout) :: this

    call this%update(int(hal_clock_ns(), int64))
  end subroutine clock_latch

  !> Fige le temps à partir d'un temps du matériel donné.
  !> Sert aux tests ; le moteur utilise latch.
  subroutine clock_update(this, raw_ns)
    class(clock_t), intent(inout) :: this
    integer(int64), intent(in) :: raw_ns

    ! Une horloge non démarrée reste à zéro
    if (.not. this%started) return

    if (raw_ns < this%last_raw_ns) then
      ! Le matériel a reculé : cela ne doit jamais arriver.
      ! Le temps de l'automate est gardé tel quel, et l'origine est décalée
      ! pour que la suite reparte de là, sans recul ni saut.
      this%regressions = this%regressions + 1_int64
      this%origin_ns = raw_ns - this%now_ns
    else
      this%now_ns = raw_ns - this%origin_ns
    end if

    this%last_raw_ns = raw_ns
  end subroutine clock_update

  !> Rend le temps figé de l'automate, en nanosecondes depuis le démarrage.
  pure function clock_now(this) result(now_ns)
    class(clock_t), intent(in) :: this
    integer(int64) :: now_ns

    now_ns = this%now_ns
  end function clock_now

  !> Dit si l'horloge a été démarrée.
  pure function clock_is_started(this) result(started)
    class(clock_t), intent(in) :: this
    logical :: started

    started = this%started
  end function clock_is_started

  !> Rend le nombre de reculs du matériel constatés depuis le démarrage.
  pure function clock_regression_count(this) result(count)
    class(clock_t), intent(in) :: this
    integer(int64) :: count

    count = this%regressions
  end function clock_regression_count

end module api314_clock
