!> Image mémoire des entrées et des sorties.
!>
!> Isole le programme du matériel pendant un tour de scrutation. Les entrées
!> sont copiées du matériel vers l'image en début de tour, les sorties de
!> l'image vers le matériel en fin de tour. Entre les deux, le programme ne
!> travaille que sur l'image.
!>
!> Les voies sont numérotées à partir de 1.
module api314_io_image
  use, intrinsic :: iso_c_binding, only: c_bool, c_int
  use api314_hal, only: hal_read_inputs, hal_write_outputs, HAL_OK
  implicit none
  private

  public :: io_image_t
  public :: IO_OK, IO_ERR_ARGUMENT, IO_ERR_NOT_READY, IO_ERR_INDEX, IO_ERR_HAL

  ! Codes de retour
  integer, parameter :: IO_OK = 0
  integer, parameter :: IO_ERR_ARGUMENT = 1   ! argument refusé
  integer, parameter :: IO_ERR_NOT_READY = 2  ! init n'a pas été appelé
  integer, parameter :: IO_ERR_INDEX = 3      ! numéro de voie hors des bornes
  integer, parameter :: IO_ERR_HAL = 4        ! le matériel a refusé l'opération

  !> Image des entrées et des sorties.
  type :: io_image_t
    private
    logical :: ready = .false.
    logical, allocatable :: inputs(:)
    logical, allocatable :: outputs(:)
    ! Tampons d'échange avec le matériel, au format du C
    logical(c_bool), allocatable :: raw_inputs(:)
    logical(c_bool), allocatable :: raw_outputs(:)
  contains
    procedure :: init => image_init
    procedure :: read_inputs => image_read_inputs
    procedure :: write_outputs => image_write_outputs
    procedure :: input => image_input
    procedure :: output => image_output
    procedure :: set_output => image_set_output
    procedure :: clear_outputs => image_clear_outputs
    procedure :: input_count => image_input_count
    procedure :: output_count => image_output_count
  end type io_image_t

contains

  !> Réserve l'image. Toutes les entrées et toutes les sorties valent faux.
  subroutine image_init(this, n_inputs, n_outputs, status)
    class(io_image_t), intent(inout) :: this
    integer, intent(in) :: n_inputs
    integer, intent(in) :: n_outputs
    integer, intent(out) :: status

    if (n_inputs < 0 .or. n_outputs < 0) then
      status = IO_ERR_ARGUMENT
      return
    end if

    ! Un second appel repart d'un état propre
    if (allocated(this%inputs)) deallocate(this%inputs)
    if (allocated(this%outputs)) deallocate(this%outputs)
    if (allocated(this%raw_inputs)) deallocate(this%raw_inputs)
    if (allocated(this%raw_outputs)) deallocate(this%raw_outputs)

    allocate(this%inputs(n_inputs), source=.false.)
    allocate(this%outputs(n_outputs), source=.false.)
    allocate(this%raw_inputs(n_inputs), source=.false._c_bool)
    allocate(this%raw_outputs(n_outputs), source=.false._c_bool)

    this%ready = .true.
    status = IO_OK
  end subroutine image_init

  !> Copie les entrées du matériel vers l'image. À appeler en début de tour.
  !> Si le matériel refuse, l'image garde ses valeurs précédentes.
  subroutine image_read_inputs(this, status)
    class(io_image_t), intent(inout) :: this
    integer, intent(out) :: status

    if (.not. this%ready) then
      status = IO_ERR_NOT_READY
      return
    end if

    if (hal_read_inputs(this%raw_inputs, size(this%raw_inputs, kind=c_int)) /= HAL_OK) then
      status = IO_ERR_HAL
      return
    end if

    this%inputs = logical(this%raw_inputs)
    status = IO_OK
  end subroutine image_read_inputs

  !> Copie les sorties de l'image vers le matériel. À appeler en fin de tour.
  subroutine image_write_outputs(this, status)
    class(io_image_t), intent(inout) :: this
    integer, intent(out) :: status

    if (.not. this%ready) then
      status = IO_ERR_NOT_READY
      return
    end if

    this%raw_outputs = logical(this%outputs, kind=c_bool)

    if (hal_write_outputs(this%raw_outputs, size(this%raw_outputs, kind=c_int)) /= HAL_OK) then
      status = IO_ERR_HAL
      return
    end if

    status = IO_OK
  end subroutine image_write_outputs

  !> Rend l'état d'une entrée dans l'image. Rend faux si l'appel est refusé.
  function image_input(this, index, status) result(value)
    class(io_image_t), intent(in) :: this
    integer, intent(in) :: index
    integer, intent(out), optional :: status
    logical :: value
    integer :: code

    value = .false.
    if (.not. this%ready) then
      code = IO_ERR_NOT_READY
    else if (index < 1 .or. index > size(this%inputs)) then
      code = IO_ERR_INDEX
    else
      value = this%inputs(index)
      code = IO_OK
    end if

    if (present(status)) status = code
  end function image_input

  !> Rend l'état d'une sortie dans l'image. Rend faux si l'appel est refusé.
  function image_output(this, index, status) result(value)
    class(io_image_t), intent(in) :: this
    integer, intent(in) :: index
    integer, intent(out), optional :: status
    logical :: value
    integer :: code

    value = .false.
    if (.not. this%ready) then
      code = IO_ERR_NOT_READY
    else if (index < 1 .or. index > size(this%outputs)) then
      code = IO_ERR_INDEX
    else
      value = this%outputs(index)
      code = IO_OK
    end if

    if (present(status)) status = code
  end function image_output

  !> Écrit une sortie dans l'image. Le matériel n'est pas touché.
  subroutine image_set_output(this, index, value, status)
    class(io_image_t), intent(inout) :: this
    integer, intent(in) :: index
    logical, intent(in) :: value
    integer, intent(out), optional :: status
    integer :: code

    if (.not. this%ready) then
      code = IO_ERR_NOT_READY
    else if (index < 1 .or. index > size(this%outputs)) then
      code = IO_ERR_INDEX
    else
      this%outputs(index) = value
      code = IO_OK
    end if

    if (present(status)) status = code
  end subroutine image_set_output

  !> Met toutes les sorties de l'image à faux. Le matériel n'est pas touché.
  subroutine image_clear_outputs(this)
    class(io_image_t), intent(inout) :: this

    if (this%ready) this%outputs = .false.
  end subroutine image_clear_outputs

  !> Rend le nombre d'entrées de l'image, zéro si elle n'est pas prête.
  pure function image_input_count(this) result(count)
    class(io_image_t), intent(in) :: this
    integer :: count

    count = 0
    if (this%ready) count = size(this%inputs)
  end function image_input_count

  !> Rend le nombre de sorties de l'image, zéro si elle n'est pas prête.
  pure function image_output_count(this) result(count)
    class(io_image_t), intent(in) :: this
    integer :: count

    count = 0
    if (this%ready) count = size(this%outputs)
  end function image_output_count

end module api314_io_image
