!> Interface matériel d'API-314, vue du Fortran.
!> Ce module déclare les opérations de src/hal/hal.h. Il ne contient aucun
!> code : la réalisation (vide, simulation, Raspberry Pi) est choisie à la
!> compilation.
module api314_hal
  use, intrinsic :: iso_c_binding, only: c_int, c_int64_t, c_bool, c_char
  implicit none
  private

  public :: hal_init, hal_read_inputs, hal_write_outputs
  public :: hal_clock_ns, hal_sleep_until_ns
  public :: hal_watchdog_kick, hal_stop_requested, hal_shutdown
  public :: hal_retain_save, hal_retain_load
  public :: HAL_OK, HAL_ERR_ARGUMENT, HAL_ERR_NOT_READY, HAL_ERR_SYSTEM
  public :: HAL_ERR_NO_DATA, HAL_ERR_BAD_DATA, HAL_ERR_MISMATCH

  ! Codes de retour. Les mêmes valeurs sont définies dans hal.h.
  integer(c_int), parameter :: HAL_OK = 0_c_int
  integer(c_int), parameter :: HAL_ERR_ARGUMENT = 1_c_int
  integer(c_int), parameter :: HAL_ERR_NOT_READY = 2_c_int
  integer(c_int), parameter :: HAL_ERR_SYSTEM = 3_c_int
  integer(c_int), parameter :: HAL_ERR_NO_DATA = 4_c_int
  integer(c_int), parameter :: HAL_ERR_BAD_DATA = 5_c_int
  integer(c_int), parameter :: HAL_ERR_MISMATCH = 6_c_int

  interface

    !> Prépare les entrées et les sorties. Toutes les sorties sont mises à zéro.
    function hal_init(n_inputs, n_outputs) bind(C, name='hal_init') result(status)
      import :: c_int
      integer(c_int), value :: n_inputs
      integer(c_int), value :: n_outputs
      integer(c_int) :: status
    end function hal_init

    !> Lit toutes les entrées d'un coup.
    function hal_read_inputs(inputs, n_inputs) &
        bind(C, name='hal_read_inputs') result(status)
      import :: c_int, c_bool
      logical(c_bool), intent(out) :: inputs(*)
      integer(c_int), value :: n_inputs
      integer(c_int) :: status
    end function hal_read_inputs

    !> Écrit toutes les sorties d'un coup.
    function hal_write_outputs(outputs, n_outputs) &
        bind(C, name='hal_write_outputs') result(status)
      import :: c_int, c_bool
      logical(c_bool), intent(in) :: outputs(*)
      integer(c_int), value :: n_outputs
      integer(c_int) :: status
    end function hal_write_outputs

    !> Rend le temps de l'horloge monotone, en nanosecondes.
    function hal_clock_ns() bind(C, name='hal_clock_ns') result(now_ns)
      import :: c_int64_t
      integer(c_int64_t) :: now_ns
    end function hal_clock_ns

    !> Attend jusqu'à l'instant donné. Revient aussitôt s'il est déjà passé.
    function hal_sleep_until_ns(deadline_ns) &
        bind(C, name='hal_sleep_until_ns') result(status)
      import :: c_int, c_int64_t
      integer(c_int64_t), value :: deadline_ns
      integer(c_int) :: status
    end function hal_sleep_until_ns

    !> Signale que l'automate est vivant.
    function hal_watchdog_kick() bind(C, name='hal_watchdog_kick') result(status)
      import :: c_int
      integer(c_int) :: status
    end function hal_watchdog_kick

    !> Dit si un arrêt a été demandé de l'extérieur, par exemple par Ctrl-C.
    function hal_stop_requested() bind(C, name='hal_stop_requested') result(requested)
      import :: c_bool
      logical(c_bool) :: requested
    end function hal_stop_requested

    !> Met les sorties à zéro et libère le matériel.
    subroutine hal_shutdown() bind(C, name='hal_shutdown')
    end subroutine hal_shutdown

    !> Enregistre les bits rémanents, avec la signature du programme.
    !> name est une chaîne du C, terminée par un caractère nul.
    function hal_retain_save(name, signature, bits, n_bits) &
        bind(C, name='hal_retain_save') result(status)
      import :: c_int, c_int64_t, c_bool, c_char
      character(kind=c_char), intent(in) :: name(*)
      integer(c_int64_t), value :: signature
      logical(c_bool), intent(in) :: bits(*)
      integer(c_int), value :: n_bits
      integer(c_int) :: status
    end function hal_retain_save

    !> Relit les bits rémanents, et contrôle la signature du programme.
    !> name est une chaîne du C, terminée par un caractère nul.
    !> En cas d'erreur, bits n'est pas modifié.
    function hal_retain_load(name, signature, bits, n_bits) &
        bind(C, name='hal_retain_load') result(status)
      import :: c_int, c_int64_t, c_bool, c_char
      character(kind=c_char), intent(in) :: name(*)
      integer(c_int64_t), value :: signature
      logical(c_bool), intent(inout) :: bits(*)
      integer(c_int), value :: n_bits
      integer(c_int) :: status
    end function hal_retain_load

  end interface

end module api314_hal
