!> Fonctions propres à la simulation, réservées aux tests.
!> Ce module déclare les fonctions de src/hal/sim/hal_sim.h.
!> Il n'est compilé qu'avec les tests : le moteur ne l'utilise jamais.
module api314_hal_sim_test
  use, intrinsic :: iso_c_binding, only: c_int, c_bool, c_char
  implicit none
  private

  public :: hal_sim_set_headless, hal_sim_inject_key
  public :: hal_sim_set_speed, hal_sim_get_speed, hal_sim_get_output

  interface

    !> Active ou non le mode sans terminal. À appeler avant hal_init.
    subroutine hal_sim_set_headless(headless) bind(C, name='hal_sim_set_headless')
      import :: c_bool
      logical(c_bool), value :: headless
    end subroutine hal_sim_set_headless

    !> Traite une touche comme si elle venait du clavier.
    subroutine hal_sim_inject_key(key) bind(C, name='hal_sim_inject_key')
      import :: c_char
      character(kind=c_char), value :: key
    end subroutine hal_sim_inject_key

    !> Fixe la vitesse du temps simulé : 1 pour le temps réel.
    function hal_sim_set_speed(speed) bind(C, name='hal_sim_set_speed') result(status)
      import :: c_int
      integer(c_int), value :: speed
      integer(c_int) :: status
    end function hal_sim_set_speed

    !> Rend la vitesse du temps simulé.
    function hal_sim_get_speed() bind(C, name='hal_sim_get_speed') result(speed)
      import :: c_int
      integer(c_int) :: speed
    end function hal_sim_get_speed

    !> Rend le dernier état écrit sur la sortie : 1 ou 0, -1 si refusé.
    !> Attention : index part de zéro, comme en C.
    function hal_sim_get_output(index) bind(C, name='hal_sim_get_output') result(state)
      import :: c_int
      integer(c_int), value :: index
      integer(c_int) :: state
    end function hal_sim_get_output

  end interface

end module api314_hal_sim_test
