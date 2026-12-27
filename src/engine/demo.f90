!> Programme de démonstration. PROVISOIRE.
!>
!> Il est écrit en dur, à l'opposé de ce que vise API-314. Il ne sert qu'à
!> montrer la chaîne complète, du clavier à l'écran, tant que l'automate ne
!> sait pas charger un programme. À supprimer dès que l'étape 2 le permet.
module api314_demo
  use api314_io_image, only: io_image_t
  use api314_clock, only: clock_t
  implicit none
  private

  public :: demo_program

contains

  !> Recopie chaque entrée sur la sortie de même numéro.
  subroutine demo_program(image, clock)
    type(io_image_t), intent(inout) :: image
    type(clock_t), intent(in) :: clock
    integer :: i

    ! L'horloge ne sert pas à ce programme
    if (.not. clock%is_started()) return

    do i = 1, min(image%input_count(), image%output_count())
      call image%set_output(i, image%input(i))
    end do
  end subroutine demo_program

end module api314_demo
