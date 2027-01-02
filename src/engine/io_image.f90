!> Image mémoire des entrées, des sorties et des bits de mémoire interne.
!>
!> Isole le programme du matériel pendant un tour de scrutation. Les entrées
!> sont copiées du matériel vers l'image en début de tour, les sorties de
!> l'image vers le matériel en fin de tour. Entre les deux, le programme ne
!> travaille que sur l'image.
!>
!> Les bits de mémoire interne (zone %M) ne sont reliés à aucune borne.
!> Chacun est ordinaire ou rémanent :
!>   - une réinitialisation à chaud remet à faux les bits ordinaires ;
!>   - une réinitialisation à froid remet à faux tous les bits.
!>
!> Les voies et les bits sont numérotés à partir de 1.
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

  !> Image des entrées, des sorties et des bits de mémoire interne.
  type :: io_image_t
    private
    logical :: ready = .false.
    logical, allocatable :: inputs(:)
    logical, allocatable :: outputs(:)
    ! Bits de mémoire interne, et leur drapeau "rémanent"
    logical, allocatable :: memory(:)
    logical, allocatable :: retain(:)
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
    procedure :: memory_bit => image_memory_bit
    procedure :: set_memory_bit => image_set_memory_bit
    procedure :: memory_count => image_memory_count
    procedure :: is_retain => image_is_retain
    procedure :: set_retain => image_set_retain
    procedure :: retain_count => image_retain_count
    procedure :: reset_warm => image_reset_warm
    procedure :: reset_cold => image_reset_cold
    procedure :: get_retained => image_get_retained
    procedure :: restore_retained => image_restore_retained
  end type io_image_t

contains

  !> Réserve l'image. Les entrées, les sorties et les bits de mémoire valent
  !> faux. Aucun bit de mémoire n'est rémanent.
  subroutine image_init(this, n_inputs, n_outputs, n_memory_bits, status)
    class(io_image_t), intent(inout) :: this
    integer, intent(in) :: n_inputs
    integer, intent(in) :: n_outputs
    integer, intent(in) :: n_memory_bits
    integer, intent(out) :: status

    if (n_inputs < 0 .or. n_outputs < 0 .or. n_memory_bits < 0) then
      status = IO_ERR_ARGUMENT
      return
    end if

    ! Un second appel repart d'un état propre
    if (allocated(this%inputs)) deallocate(this%inputs)
    if (allocated(this%outputs)) deallocate(this%outputs)
    if (allocated(this%raw_inputs)) deallocate(this%raw_inputs)
    if (allocated(this%raw_outputs)) deallocate(this%raw_outputs)
    if (allocated(this%memory)) deallocate(this%memory)
    if (allocated(this%retain)) deallocate(this%retain)

    allocate(this%inputs(n_inputs), source=.false.)
    allocate(this%outputs(n_outputs), source=.false.)
    allocate(this%raw_inputs(n_inputs), source=.false._c_bool)
    allocate(this%raw_outputs(n_outputs), source=.false._c_bool)
    allocate(this%memory(n_memory_bits), source=.false.)
    allocate(this%retain(n_memory_bits), source=.false.)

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

  !> Rend l'état d'un bit de mémoire. Rend faux si l'appel est refusé.
  function image_memory_bit(this, index, status) result(value)
    class(io_image_t), intent(in) :: this
    integer, intent(in) :: index
    integer, intent(out), optional :: status
    logical :: value
    integer :: code

    value = .false.
    if (.not. this%ready) then
      code = IO_ERR_NOT_READY
    else if (index < 1 .or. index > size(this%memory)) then
      code = IO_ERR_INDEX
    else
      value = this%memory(index)
      code = IO_OK
    end if

    if (present(status)) status = code
  end function image_memory_bit

  !> Écrit un bit de mémoire.
  subroutine image_set_memory_bit(this, index, value, status)
    class(io_image_t), intent(inout) :: this
    integer, intent(in) :: index
    logical, intent(in) :: value
    integer, intent(out), optional :: status
    integer :: code

    if (.not. this%ready) then
      code = IO_ERR_NOT_READY
    else if (index < 1 .or. index > size(this%memory)) then
      code = IO_ERR_INDEX
    else
      this%memory(index) = value
      code = IO_OK
    end if

    if (present(status)) status = code
  end subroutine image_set_memory_bit

  !> Rend le nombre de bits de mémoire, zéro si l'image n'est pas prête.
  pure function image_memory_count(this) result(count)
    class(io_image_t), intent(in) :: this
    integer :: count

    count = 0
    if (this%ready) count = size(this%memory)
  end function image_memory_count

  !> Dit si un bit de mémoire est rémanent. Rend faux si l'appel est refusé.
  function image_is_retain(this, index, status) result(value)
    class(io_image_t), intent(in) :: this
    integer, intent(in) :: index
    integer, intent(out), optional :: status
    logical :: value
    integer :: code

    value = .false.
    if (.not. this%ready) then
      code = IO_ERR_NOT_READY
    else if (index < 1 .or. index > size(this%retain)) then
      code = IO_ERR_INDEX
    else
      value = this%retain(index)
      code = IO_OK
    end if

    if (present(status)) status = code
  end function image_is_retain

  !> Rend un bit de mémoire rémanent, ou ordinaire. Sa valeur ne change pas.
  subroutine image_set_retain(this, index, value, status)
    class(io_image_t), intent(inout) :: this
    integer, intent(in) :: index
    logical, intent(in) :: value
    integer, intent(out), optional :: status
    integer :: code

    if (.not. this%ready) then
      code = IO_ERR_NOT_READY
    else if (index < 1 .or. index > size(this%retain)) then
      code = IO_ERR_INDEX
    else
      this%retain(index) = value
      code = IO_OK
    end if

    if (present(status)) status = code
  end subroutine image_set_retain

  !> Rend le nombre de bits de mémoire rémanents.
  pure function image_retain_count(this) result(n_retain)
    class(io_image_t), intent(in) :: this
    integer :: n_retain

    n_retain = 0
    if (this%ready) n_retain = count(this%retain)
  end function image_retain_count

  !> Réinitialisation à chaud : les bits ordinaires reviennent à faux,
  !> les bits rémanents gardent leur valeur.
  subroutine image_reset_warm(this)
    class(io_image_t), intent(inout) :: this

    if (this%ready) this%memory = this%memory .and. this%retain
  end subroutine image_reset_warm

  !> Réinitialisation à froid : tous les bits de mémoire reviennent à faux.
  !> Les drapeaux "rémanent" ne changent pas.
  subroutine image_reset_cold(this)
    class(io_image_t), intent(inout) :: this

    if (this%ready) this%memory = .false.
  end subroutine image_reset_cold

  !> Rend ce qu'il faut enregistrer : la valeur des bits rémanents, et faux
  !> pour les bits ordinaires. values doit avoir la taille de la zone.
  subroutine image_get_retained(this, values, status)
    class(io_image_t), intent(in) :: this
    logical, intent(out) :: values(:)
    integer, intent(out) :: status

    values = .false.
    if (.not. this%ready) then
      status = IO_ERR_NOT_READY
    else if (size(values) /= size(this%memory)) then
      status = IO_ERR_ARGUMENT
    else
      values = this%memory .and. this%retain
      status = IO_OK
    end if
  end subroutine image_get_retained

  !> Remet dans les bits rémanents les valeurs enregistrées.
  !> Les bits ordinaires ne sont pas touchés.
  subroutine image_restore_retained(this, values, status)
    class(io_image_t), intent(inout) :: this
    logical, intent(in) :: values(:)
    integer, intent(out) :: status

    if (.not. this%ready) then
      status = IO_ERR_NOT_READY
    else if (size(values) /= size(this%memory)) then
      status = IO_ERR_ARGUMENT
    else
      where (this%retain) this%memory = values
      status = IO_OK
    end if
  end subroutine image_restore_retained

end module api314_io_image
