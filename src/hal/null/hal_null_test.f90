!> Fonctions propres à la réalisation vide, réservées aux tests.
!> Ce module déclare les fonctions de src/hal/null/hal_null.h.
!> Il n'est compilé qu'avec les tests : le moteur ne l'utilise jamais.
module api314_hal_null_test
  use, intrinsic :: iso_c_binding, only: c_int, c_long, c_bool
  implicit none
  private

  public :: hal_null_set_input, hal_null_get_output
  public :: hal_null_get_watchdog_kicks, hal_null_request_stop

  interface

    !> Fixe la valeur que l'entrée rendra à la prochaine lecture.
    !> Attention : index part de zéro, comme en C.
    function hal_null_set_input(index, value) &
        bind(C, name='hal_null_set_input') result(status)
      import :: c_int, c_bool
      integer(c_int), value :: index
      logical(c_bool), value :: value
      integer(c_int) :: status
    end function hal_null_set_input

    !> Rend le dernier état écrit sur la sortie : 1 ou 0, -1 si refusé.
    !> Attention : index part de zéro, comme en C.
    function hal_null_get_output(index) &
        bind(C, name='hal_null_get_output') result(state)
      import :: c_int
      integer(c_int), value :: index
      integer(c_int) :: state
    end function hal_null_get_output

    !> Rend le nombre d'appels à hal_watchdog_kick depuis hal_init.
    function hal_null_get_watchdog_kicks() &
        bind(C, name='hal_null_get_watchdog_kicks') result(kicks)
      import :: c_long
      integer(c_long) :: kicks
    end function hal_null_get_watchdog_kicks

    !> Simule une demande d'arrêt venue de l'extérieur.
    subroutine hal_null_request_stop() bind(C, name='hal_null_request_stop')
    end subroutine hal_null_request_stop

  end interface

end module api314_hal_null_test
